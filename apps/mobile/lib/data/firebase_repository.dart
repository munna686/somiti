import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart' as fbs;
import 'package:flutter/foundation.dart';

import '../core/dates.dart';
import '../core/errors.dart';
import '../core/permissions.dart';
import '../core/phone.dart';
import 'models.dart';
import 'repository.dart';

int _money(Object? v) => v == null ? 0 : (v as num).toInt();

/// Firestore implementation of [SamitiRepository].
///
/// Every business setting (contribution rules, due day, late fee, grace
/// period, partial payments, payment numbers, charges, member visibility,
/// organisation info) is read from the Firestore document `settings/system`.
/// Nothing financial is hardcoded and nothing falls back to demo data: if the
/// settings are missing the app shows a "settings not configured" error.
///
/// See `firebase/README.md` for the document layout and the security caveats
/// of running money logic in the client.
class FirebaseSamitiRepository implements SamitiRepository {
  FirebaseFirestore get _db => FirebaseFirestore.instance;
  fb.FirebaseAuth get _auth => fb.FirebaseAuth.instance;

  Me? _currentMember;

  /// Kept in memory only, so a forced password change right after login can
  /// re-authenticate without asking for the temporary password again.
  String? _lastPassword;

  /// Set once "I have verified" succeeds. On the web the cached login can
  /// keep reporting an unverified e-mail until the next sign-in.
  bool _verifiedThisSession = false;

  /// Internal Firebase Auth address for members without their own e-mail.
  /// Members sign in with their member code, phone or own e-mail;
  /// `loginLookup/{code}.email` holds the address actually used.
  /// `firebase/tools` uses the same format.
  static String authEmailFor(String memberNumber) => '${memberNumber.trim().toLowerCase()}@members.somiti.app';

  // ---------------------------------------------------------------------------
  // Plumbing
  // ---------------------------------------------------------------------------

  bool get _isFirebaseConfigured {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Runs a Firestore operation, turning Firebase errors into [AppException]s.
  Future<T> _run<T>(Future<T> Function() body) async {
    if (!_isFirebaseConfigured) {
      throw const AppException(ErrorCodes.network, 'Firebase is not initialised');
    }
    try {
      return await body();
    } on AppException {
      rethrow;
    } on fb.FirebaseAuthException catch (e) {
      debugPrint('Firebase Auth error [${e.code}]: ${e.message}');
      throw switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' || 'invalid-email' =>
          const AppException(ErrorCodes.authInvalidCredentials, 'Invalid member code or password'),
        'user-disabled' => const AppException(ErrorCodes.authAccountDisabled, 'Login disabled'),
        'too-many-requests' => const AppException(ErrorCodes.authTooManyAttempts, 'Too many attempts'),
        'network-request-failed' => const AppException(ErrorCodes.network, 'Network unavailable'),
        'requires-recent-login' => const AppException(ErrorCodes.authSessionExpired, 'Please log in again'),
        'weak-password' => const AppException(ErrorCodes.validationError, 'Password is too weak'),
        'email-already-in-use' => const AppException(ErrorCodes.applicationDuplicate, 'This member code already has a login'),
        'operation-not-allowed' => const AppException(
            ErrorCodes.settingsNotConfigured, 'Firebase Authentication → Email/Password is not enabled'),
        _ => AppException(ErrorCodes.unknown, e.message ?? e.code),
      };
    } on FirebaseException catch (e) {
      debugPrint('Firebase error [${e.plugin}/${e.code}]: ${e.message}');
      throw switch (e.code) {
        'permission-denied' || 'unauthenticated' =>
          AppException(ErrorCodes.permissionDenied, e.message ?? 'Permission denied'),
        'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
          AppException(ErrorCodes.network, e.message ?? 'Network unavailable'),
        'not-found' => AppException(ErrorCodes.notFound, e.message ?? 'Not found'),
        _ => AppException(ErrorCodes.unknown, e.message ?? e.code),
      };
    }
  }

  static Never _unavailable(String feature) =>
      throw AppException(ErrorCodes.featureUnavailable, '$feature is not implemented on Firebase yet');

  Future<Me> _requireMember() async {
    if (_currentMember == null) await hasSession();
    final m = _currentMember;
    if (m == null) throw const AppException(ErrorCodes.authSessionExpired, 'Not logged in');
    return m;
  }

  /// UI-level role check, mirroring the mock backend. Real enforcement must
  /// live in Firestore security rules / Cloud Functions.
  Future<Me> _require(Permission p) async {
    final m = await _requireMember();
    if (!can(m.roles, p)) throw const AppException(ErrorCodes.permissionDenied, 'Permission denied');
    return m;
  }

  String _thisMonth() => cycleMonthOf(DateTime.now());

  Future<void> _audit(Me actor, String action, String entity, String entityId, String summary,
      [Map<String, dynamic> extra = const {}]) async {
    await _db.collection('auditLogs').add({
      'action': action,
      'entity': entity,
      'entityId': entityId,
      'summary': summary,
      'actorId': actor.id,
      'actorName': actor.name,
      'actorRole': (actor.roles.where((r) => r != UserRole.member).firstOrNull ?? UserRole.member).wire,
      'at': DateTime.now().toUtc().toIso8601String(),
      ...extra,
    });
  }

  /// Writes an inbox notification and pushes it to the member's phones.
  Future<void> _notify(String memberId, String type, String title, String body, {String? route}) async {
    if (memberId.isEmpty) return;
    final ref = await _db.collection('notifications').add(_notificationDoc(memberId, type, title, body, route));
    _push({'notificationIds': [ref.id]});
  }

  Map<String, dynamic> _notificationDoc(String memberId, String type, String title, String body, String? route) => {
        'memberId': memberId,
        'type': type,
        'title': title,
        'body': body,
        if (route != null) 'route': route,
        'read': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        // The push sender only sends documents the caller wrote.
        'createdByUid': _auth.currentUser?.uid,
      };

  /// Asks the push sender (`settings/system.pushEndpoint`, see apps/push) to
  /// send. Fire and forget: the inbox already has the notification, so a
  /// missing sender or a network error never fails the action itself.
  void _push(Map<String, dynamic> body) {
    unawaited(() async {
      try {
        final endpoint = (await _settings()).pushEndpoint;
        if (endpoint == null) return;
        final token = await _auth.currentUser?.getIdToken();
        await Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 20)))
            .post<dynamic>(endpoint,
                data: body,
                options: Options(headers: {if (token != null) 'Authorization': 'Bearer $token'}));
      } catch (e) {
        debugPrint('Push not sent: $e');
      }
    }());
  }

  Future<String?> _uploadOrBase64(String? filePath, String storagePath) async {
    if (filePath == null || filePath.trim().isEmpty) return null;
    // XFile reads both a phone file path and a browser blob URL.
    final bytes = await XFile(filePath).readAsBytes();
    try {
      final ref = fbs.FirebaseStorage.instance.ref().child(storagePath);
      await ref.putData(bytes, fbs.SettableMetadata(contentType: 'image/jpeg'));
      return await ref.getDownloadURL();
    } catch (e) {
      // Firebase Storage needs the Blaze plan; small images are stored inline.
      debugPrint('Firebase Storage unavailable ($e), storing image inline');
    }
    if (bytes.length > 500 * 1024) {
      throw const AppException(ErrorCodes.validationError, 'Image is too large to store without Firebase Storage');
    }
    return 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }

  // ---------------------------------------------------------------------------
  // Settings — the single source of truth is Firestore `settings/system`
  // ---------------------------------------------------------------------------

  static const _settingsCacheTtl = Duration(seconds: 30);
  _SystemSettings? _settingsCache;
  DateTime? _settingsCachedAt;

  DocumentReference<Map<String, dynamic>> get _settingsRef => _db.collection('settings').doc('system');

  Future<_SystemSettings> _settings() async {
    final cachedAt = _settingsCachedAt;
    if (_settingsCache != null && cachedAt != null && DateTime.now().difference(cachedAt) < _settingsCacheTtl) {
      return _settingsCache!;
    }
    final snap = await _settingsRef.get();
    final data = snap.data();
    if (!snap.exists || data == null || data.isEmpty) {
      throw const AppException(ErrorCodes.settingsNotConfigured, 'settings/system');
    }
    final parsed = _SystemSettings.parse(data);
    _settingsCache = parsed;
    _settingsCachedAt = DateTime.now();
    return parsed;
  }

  /// Raw document for admin edits; empty when the society is being set up.
  Future<Map<String, dynamic>> _settingsForUpdate() async {
    final snap = await _settingsRef.get();
    return Map<String, dynamic>.from(snap.data() ?? const {});
  }

  void _invalidateSettings() {
    _settingsCache = null;
    _settingsCachedAt = null;
  }

  static Me _meFrom(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data()!;
    data['id'] = (data['id'] as String?)?.isNotEmpty == true ? data['id'] : snap.id;
    return Me.fromJson(data);
  }

  /// `users/{uid}` links a Firebase Auth login to a member and holds the
  /// roles that security rules check. Only staff can write it.
  Future<Me> _loadMemberFor(fb.User user) async {
    final link = await _db.collection('users').doc(user.uid).get();
    final memberId = link.data()?['memberId'] as String?;
    if (memberId == null || memberId.isEmpty) {
      throw const AppException(ErrorCodes.authInvalidCredentials, 'No member is linked to this login');
    }
    final snap = await _db.collection('members').doc(memberId).get();
    if (!snap.exists || snap.data() == null) {
      throw const AppException(ErrorCodes.notFound, 'Member record not found');
    }
    return _meFrom(snap);
  }

  // ---------------------------------------------------------------------------
  // Auth — Firebase Authentication (email/password provider, free on Spark)
  // ---------------------------------------------------------------------------

  @override
  Future<void> login(String memberCode, String password) => _run(() async {
        final input = memberCode.trim();
        if (input.isEmpty || password.isEmpty) {
          throw const AppException(ErrorCodes.authInvalidCredentials, 'Invalid member code or password');
        }
        final String email;
        if (input.contains('@')) {
          // Members with their own e-mail sign in with it (and can reset by mail).
          email = input.toLowerCase();
        } else {
          // Member code, or phone number → member code.
          var memberNumber = input.toUpperCase();
          final phone = normalizeBdPhone(input);
          if (phone != null) {
            final lookup = await _db.collection('loginLookup').doc(phone).get();
            final n = lookup.data()?['memberNumber'] as String?;
            if (n == null) throw const AppException(ErrorCodes.authInvalidCredentials, 'Invalid member code or password');
            memberNumber = n;
          }
          // loginLookup/{code}.email is the member's login address: their own
          // e-mail, or an internal one (also after a staff password reset).
          final codeLookup = (await _db.collection('loginLookup').doc(memberNumber).get()).data();
          final known = codeLookup?['email'] as String?;
          if (known == null && codeLookup?['usesEmail'] == true) {
            throw const AppException(ErrorCodes.authUseEmail, 'Log in with your e-mail address');
          }
          email = known ?? authEmailFor(memberNumber);
        }

        final cred = await _auth.signInWithEmailAndPassword(email: email, password: password);
        final Me me;
        try {
          me = await _loadMemberFor(cred.user!);
          if (me.status != MemberStatus.active) {
            throw const AppException(ErrorCodes.authAccountDisabled, 'Membership is not active');
          }
        } catch (_) {
          await _auth.signOut();
          rethrow;
        }
        _currentMember = me;
        _lastPassword = password;

        // First sign-in with a real e-mail (e.g. after verifying a new address
        // from the profile): the member code now leads to this address too.
        if (input.contains('@') && !me.emailLogin) {
          try {
            await (_db.batch()
                  ..update(_db.collection('members').doc(me.id), {'emailLogin': true})
                  ..set(_db.collection('loginLookup').doc(me.memberNumber),
                      {'memberNumber': me.memberNumber, 'email': email}))
                .commit();
            _currentMember = await _loadMemberFor(cred.user!);
          } catch (e) {
            debugPrint('Could not switch to e-mail login: $e');
          }
        }
      });

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Sends Firebase's password-reset e-mail (free). Firebase does not say
  /// whether the address exists, so neither do we.
  @override
  Future<void> sendPasswordResetEmail(String identifier) => _run(() async {
        var target = identifier.trim().toLowerCase();
        if (!target.contains('@')) {
          // Member code or phone → the member's login address.
          var memberNumber = target.toUpperCase();
          final phone = normalizeBdPhone(target);
          if (phone != null) {
            memberNumber =
                (await _db.collection('loginLookup').doc(phone).get()).data()?['memberNumber'] as String? ?? '';
          }
          final lookup =
              memberNumber.isEmpty ? null : (await _db.collection('loginLookup').doc(memberNumber).get()).data();
          final known = lookup?['email'] as String?;
          // Internal addresses receive no mail: the secretary resets those.
          if (known == null || known.endsWith('@members.somiti.app')) {
            throw const AppException(ErrorCodes.authNoEmail, 'No e-mail login; ask the secretary');
          }
          target = known;
        }
        if (!_emailPattern.hasMatch(target)) {
          throw const AppException(ErrorCodes.validationError, 'Invalid e-mail address');
        }
        await _auth.setLanguageCode('bn');
        await _auth.sendPasswordResetEmail(email: target);
      });

  @override
  Future<void> logout() async {
    _currentMember = null;
    _lastPassword = null;
    _verifiedThisSession = false;
    _invalidateSettings();
    if (_isFirebaseConfigured) await _auth.signOut();
  }

  @override
  Future<bool> hasSession() async {
    if (_currentMember != null) return true;
    if (!_isFirebaseConfigured) return false;
    try {
      // Firebase restores the signed-in user asynchronously at start-up.
      final user = _auth.currentUser ??
          await _auth.authStateChanges().first.timeout(const Duration(seconds: 5), onTimeout: () => null);
      if (user == null) return false;
      final me = await _loadMemberFor(user);
      if (me.status != MemberStatus.active) {
        await _auth.signOut();
        return false;
      }
      _currentMember = me;
      return true;
    } catch (e) {
      debugPrint('hasSession restore error: $e');
      return false;
    }
  }

  // Password reset needs an OTP delivery channel (SMS) that is verified on a
  // server. Without one, resetting by member code would let anyone take over
  // any account, so it is disabled: the secretary resets passwords instead.
  @override
  Future<void> requestPasswordResetOtp(String memberCode) async => _unavailable('Password reset by OTP');

  @override
  Future<void> resetPassword(String memberCode, String otp, String newPassword) async =>
      _unavailable('Password reset by OTP');

  @override
  Future<void> changePassword(String oldPassword, String newPassword) => _run(() async {
        final me = await _requireMember();
        final trimmedNew = newPassword.trim();
        if (trimmedNew.length < 6) {
          throw const AppException(ErrorCodes.validationError, 'Password must be at least 6 characters');
        }
        if (trimmedNew == '123456') {
          throw const AppException(ErrorCodes.validationError, 'New password cannot be 123456');
        }
        final user = _auth.currentUser;
        if (user == null) throw const AppException(ErrorCodes.authSessionExpired, 'Please log in again');

        Future<void> reauth(String pass) => user.reauthenticateWithCredential(
            fb.EmailAuthProvider.credential(email: user.email ?? authEmailFor(me.memberNumber), password: pass));
        try {
          await reauth(oldPassword.trim());
        } on fb.FirebaseAuthException catch (e) {
          final wrong = e.code == 'invalid-credential' || e.code == 'wrong-password';
          final retry = _lastPassword;
          // A forced change right after login may not ask for the temporary
          // password again; use the one just signed in with.
          if (wrong && retry != null && retry != oldPassword.trim()) {
            await reauth(retry);
          } else if (wrong) {
            throw const AppException(ErrorCodes.authInvalidCredentials, 'বর্তমান পাসওয়ার্ডটি সঠিক নয়');
          } else {
            rethrow;
          }
        }
        await user.updatePassword(trimmedNew);
        _lastPassword = trimmedNew;

        await _db.collection('members').doc(me.id).set({
          'mustChangePassword': false,
          'passwordChangedAt': DateTime.now().toUtc().toIso8601String(),
        }, SetOptions(merge: true));
        _currentMember = me.copyWith(mustChangePassword: false);
      });

  // ---------------------------------------------------------------------------
  // Membership applications
  // ---------------------------------------------------------------------------

  @override
  Future<MembershipApplication> submitApplication(ApplicationRequest request) => _run(() async {
        final docRef = _db.collection('applications').doc();
        final photoUrl = await _uploadOrBase64(request.photoPath, 'applications/${docRef.id}.jpg');
        final now = DateTime.now();
        final data = {
          'id': docRef.id,
          'reference': 'APP-${cycleMonthOf(now).replaceAll('-', '')}-${docRef.id.substring(0, 4).toUpperCase()}',
          'name': request.name,
          'phone': request.phone,
          'email': request.email,
          'nid': request.nid,
          'dateOfBirth': request.dateOfBirth?.toIso8601String(),
          'address': request.address,
          'accounts': request.accounts,
          'nominee': request.nominee.toJson(),
          'photoUrl': photoUrl,
          'status': ApplicationStatus.pending.wire,
          'submittedAt': now.toUtc().toIso8601String(),
        };
        await docRef.set(data);
        _push({'event': 'APPLICATION_SUBMITTED', 'id': docRef.id});
        return MembershipApplication.fromJson(data);
      });

  @override
  Future<Paged<MembershipApplication>> applications({ApplicationStatus? status, String? cursor}) =>
      _run(() async {
        await _require(Permission.viewAdmin);
        Query<Map<String, dynamic>> query = _db.collection('applications');
        if (status != null) query = query.where('status', isEqualTo: status.wire);
        final snap = await query.get();
        final items = snap.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id;
          return MembershipApplication.fromJson(data);
        }).toList()
          ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
        return Paged(items, null);
      });

  @override
  Future<String?> approveApplication(
    String applicationId, {
    List<UserRole>? roles,
    String? startMonth,
    bool includeLateFee = false,
  }) =>
      _run(() async {
        final actor = await _require(Permission.reviewApplications);
        final settings = await _settings();
        final docRef = _db.collection('applications').doc(applicationId);
        final snapshot = await docRef.get();
        if (!snapshot.exists) throw const AppException(ErrorCodes.notFound, 'Application not found');
        final data = snapshot.data() ?? {};
        if (data['status'] != ApplicationStatus.pending.wire) {
          throw const AppException(ErrorCodes.validationError, 'Application was already reviewed');
        }

        final staffRoles = roles?.where((r) => r != UserRole.member).toList() ?? const <UserRole>[];
        if (staffRoles.isNotEmpty && !can(actor.roles, Permission.manageRoles)) {
          throw const AppException(ErrorCodes.permissionDenied, 'Only the admin can assign staff roles');
        }
        final assignedRoles = [UserRole.member, ...staffRoles];
        final memberNo = await _nextMemberNumber();
        final memberId = 'mem_${docRef.id}';
        final accountsCount = data['accounts'] as int? ?? 1;

        final now = DateTime.now();
        final effectiveStart = startMonth ?? _thisMonth();
        final perAccount = settings.contributionFor(effectiveStart);
        final parts = effectiveStart.split('-');
        final startDate = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
        final pastMonths = ((now.year - startDate.year) * 12 + (now.month - startDate.month)).clamp(0, 120);
        final baseDue = perAccount * accountsCount * (pastMonths + 1);
        final lateFee = includeLateFee ? pastMonths * settings.lateFee * accountsCount : 0;

        final memberDoc = {
          'id': memberId,
          'memberNumber': memberNo,
          'name': data['name'] as String? ?? 'Member',
          'phone': data['phone'] as String? ?? '',
          'mustChangePassword': true,
          'email': data['email'],
          'address': data['address'],
          'nid': data['nid'],
          'joinedAt': startDate.toIso8601String(),
          'startMonth': effectiveStart,
          'includeLateFee': includeLateFee,
          // Without the late-fee option, months before approval carry no late fee.
          if (!includeLateFee) 'noLateFeeBefore': _thisMonth(),
          'status': MemberStatus.active.wire,
          'roles': assignedRoles.map((r) => r.wire).toList(),
          'nominee': data['nominee'],
          'photoUrl': data['photoUrl'],
          'summary': {
            'totalAccounts': accountsCount,
            'activeAccounts': accountsCount,
            'totalDeposited': 0,
            'currentBalance': 0,
            'pendingVerification': 0,
            'paidThisMonth': 0,
            'nextDue': perAccount * accountsCount,
            'arrearMonths': pastMonths,
            'totalOutstanding': baseDue + lateFee,
            'lateFee': lateFee,
          },
        };

        // The login is created first; if the batch below is refused the
        // secretary can retry, and `email-already-in-use` explains why.
        final tempPassword = _temporaryPassword();
        // Use the applicant's own e-mail as the login when it is free, so they
        // can reset a forgotten password by mail; otherwise the member code.
        final ownEmail = (data['email'] as String?)?.trim().toLowerCase();
        String loginEmail = authEmailFor(memberNo);
        String uid;
        var emailLogin = false;
        if (ownEmail != null && _emailPattern.hasMatch(ownEmail)) {
          try {
            uid = await _createLogin(ownEmail, tempPassword);
            loginEmail = ownEmail;
            emailLogin = true;
          } on fb.FirebaseAuthException catch (e) {
            if (e.code != 'email-already-in-use') rethrow;
            uid = await _createLogin(loginEmail, tempPassword); // shared address
          }
        } else {
          uid = await _createLogin(loginEmail, tempPassword);
        }
        memberDoc['authUid'] = uid;
        memberDoc['emailLogin'] = emailLogin;
        final phone = normalizeBdPhone(memberDoc['phone'] as String);

        final batch = _db.batch()
          ..update(docRef, {
            'status': ApplicationStatus.approved.wire,
            'reviewedByName': actor.name,
            'memberNumber': memberNo,
            'assignedRoles': assignedRoles.map((r) => r.wire).toList(),
            'startMonth': effectiveStart,
            'includeLateFee': includeLateFee,
            'reviewedAt': now.toUtc().toIso8601String(),
          })
          ..set(_db.collection('members').doc(memberId), memberDoc)
          ..set(_db.collection('users').doc(uid), {
            'memberId': memberId,
            'memberNumber': memberNo,
            'roles': assignedRoles.map((r) => r.wire).toList(),
          })
          ..set(_db.collection('loginLookup').doc(memberNo), {'memberNumber': memberNo, 'email': loginEmail});
        if (phone != null) {
          batch.set(_db.collection('loginLookup').doc(phone), {'memberNumber': memberNo});
        }
        for (var i = 0; i < accountsCount; i++) {
          final accId = 'acc_${docRef.id}_$i';
          batch.set(_db.collection('accounts').doc(accId), {
            'id': accId,
            'memberId': memberId,
            'memberNumber': memberNo,
            'accountNumber': 'ACC-${memberNo.replaceAll('MEM-', '')}-0${i + 1}',
            'label': i == 0 ? 'প্রধান হিসাব' : 'হিসাব ${i + 1}',
            'status': AccountStatus.active.wire,
            'openedAt': startDate.toIso8601String(),
            'monthlyContribution': perAccount,
            'currentBalance': 0,
            'totalContributed': 0,
          });
        }
        await batch.commit();
        await _audit(actor, 'APPLICATION_APPROVED', 'members', memberId, '${memberDoc['name']} → $memberNo');
        await _notify(memberId, 'WELCOME', 'স্বাগতম!',
            'আপনার সদস্যপদ অনুমোদিত হয়েছে। সদস্য নম্বর $memberNo, হিসাব $accountsCountটি।');
        try {
          await _persistCycles(
              await _memberCycleMaps(memberId, Map<String, dynamic>.from(memberDoc), settings), const []);
        } catch (e) {
          debugPrint('First months not written yet: $e');
        }
        if (emailLogin) {
          // Lets the new member set their own password from their inbox.
          try {
            await _auth.setLanguageCode('bn');
            await _auth.sendPasswordResetEmail(email: loginEmail);
          } catch (e) {
            debugPrint('Welcome e-mail failed: $e');
          }
        }
        return tempPassword;
      });

  /// Next member code from `counters/members` (MEM-001001, MEM-001002 …).
  Future<String> _nextMemberNumber() async {
    final ref = _db.collection('counters').doc('members');
    final next = await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final n = ((snap.data()?['last'] as num?)?.toInt() ?? 1000) + 1;
      tx.set(ref, {'last': n});
      return n;
    });
    return 'MEM-${next.toString().padLeft(6, '0')}';
  }

  static String _temporaryPassword() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O/1/I/L
    final r = Random.secure();
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// Creates the member's Firebase Auth login on a secondary app instance,
  /// so the secretary stays signed in.
  Future<String> _createLogin(String email, String password) async {
    final app = Firebase.apps.where((a) => a.name == 'provisioning').firstOrNull ??
        await Firebase.initializeApp(name: 'provisioning', options: Firebase.app().options);
    final auth = fb.FirebaseAuth.instanceFor(app: app);
    try {
      final cred = await auth.createUserWithEmailAndPassword(email: email, password: password);
      return cred.user!.uid;
    } finally {
      await auth.signOut();
    }
  }

  @override
  Future<void> rejectApplication(String applicationId, String reason) => _run(() async {
        final actor = await _require(Permission.reviewApplications);
        final docRef = _db.collection('applications').doc(applicationId);
        if (!(await docRef.get()).exists) throw const AppException(ErrorCodes.notFound, 'Application not found');
        await docRef.update({
          'status': ApplicationStatus.rejected.wire,
          'reviewNote': reason,
          'reviewedByName': actor.name,
          'reviewedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'APPLICATION_REJECTED', 'applications', applicationId, reason);
      });

  // ---------------------------------------------------------------------------
  // Profile & settings
  // ---------------------------------------------------------------------------

  @override
  Future<Me> me() => _run(() async {
        final current = await _requireMember();
        final snap = await _db.collection('members').doc(current.id).get();
        if (!snap.exists || snap.data() == null) {
          throw const AppException(ErrorCodes.authSessionExpired, 'Member record not found');
        }
        var me = _meFrom(snap);
        // Dues figures come from the monthly records, not stored totals.
        try {
          final s = await _settings();
          final pays = await _paymentsOf(me.id);
          final cycles = [for (final c in await _memberCycleMaps(me.id, snap.data()!, s)) _cycleModel(c, s, pays)];
          final month = _thisMonth();
          final open = cycles.where((c) => !c.status.isSettled).toList();
          final owed = open.fold(0, (t, c) => t + c.outstanding);
          final thisMonth = cycles.where((c) => c.month == month).firstOrNull;
          final accounts = thisMonth?.accountCount ?? me.summary.activeAccounts;
          me = me.copyWith(
            summary: MemberSummary(
              totalAccounts: me.summary.totalAccounts,
              activeAccounts: me.summary.activeAccounts,
              totalDeposited: me.summary.totalDeposited,
              currentBalance: me.summary.currentBalance,
              pendingVerification: pays.where((p) => p.status.isPending).fold(0, (t, p) => t + p.amount),
              paidThisMonth: thisMonth?.paidAmount ?? 0,
              nextDue: owed > 0 ? owed : accounts * s.contributionFor(addMonthsTo(month, 1)),
              arrearMonths: open.where((c) => c.month.compareTo(month) < 0).length,
              totalOutstanding: owed,
              lateFee: open.fold(0, (t, c) => t + c.lateFee),
            ),
          );
        } catch (e) {
          debugPrint('Dues summary unavailable: $e');
        }
        // Members who sign in with their own e-mail must verify it first.
        final user = _auth.currentUser;
        final loginEmail = user?.email ?? '';
        final ownEmail = loginEmail.isNotEmpty && !loginEmail.endsWith('@members.somiti.app');
        var verified = _verifiedThisSession || (user?.emailVerified ?? true);
        if (ownEmail && !verified && user != null) {
          // The cached login (especially in the browser) can still say
          // "unverified" after the member verified; ask Firebase before
          // showing the verification screen.
          try {
            await user.reload();
            final fresh = _auth.currentUser;
            verified = fresh?.emailVerified ?? false;
            if (!verified) {
              final token = await fresh?.getIdTokenResult(true);
              verified = token?.claims?['email_verified'] == true;
            }
            if (verified) _verifiedThisSession = true;
          } catch (e) {
            debugPrint('Could not refresh e-mail verification: $e');
          }
        }
        _currentMember = me.copyWith(
          needsEmailVerification: ownEmail && !verified,
          // Member-code logins must add a working e-mail first.
          needsEmail: user != null && !ownEmail,
        );
        return _currentMember!;
      });

  @override
  Future<void> sendEmailVerification() => _run(() async {
        final user = _auth.currentUser;
        if (user == null) throw const AppException(ErrorCodes.authSessionExpired, 'Please log in again');
        await _auth.setLanguageCode('bn');
        await user.sendEmailVerification();
      });

  @override
  Future<bool> checkEmailVerified() => _run(() async {
        final user = _auth.currentUser;
        if (user == null) return false;
        await user.reload();
        var verified = _auth.currentUser?.emailVerified ?? false;
        if (!verified) {
          // Force a fresh token: the web SDK may still hold the old state.
          await _auth.currentUser?.getIdToken(true);
          await _auth.currentUser?.reload();
          verified = _auth.currentUser?.emailVerified ?? false;
        }
        if (verified) {
          _verifiedThisSession = true;
          if (_currentMember != null) {
            _currentMember = _currentMember!.copyWith(needsEmailVerification: false);
          }
        }
        return verified;
      });

  @override
  Future<PublicSettings> publicSettings() => _run(() async => (await _settings()).toPublic());

  @override
  Future<Me> updateProfile({String? email, String? address}) => _run(() async {
        final m = await _requireMember();
        final e = email?.trim();
        if (e != null && e.isNotEmpty && !_emailPattern.hasMatch(e)) {
          throw const AppException(ErrorCodes.validationError, 'Invalid email');
        }
        if (m.emailLogin && email != null && (e == null || e.isEmpty)) {
          throw const AppException(ErrorCodes.validationError, 'You log in with this e-mail; it cannot be removed');
        }
        // A new address becomes the login only after the member confirms it
        // from the verification e-mail Firebase sends there.
        final user = _auth.currentUser;
        final newEmail = e?.toLowerCase();
        if (newEmail != null && newEmail.isNotEmpty && user != null && user.email?.toLowerCase() != newEmail) {
          await _auth.setLanguageCode('bn');
          try {
            await user.verifyBeforeUpdateEmail(newEmail);
          } on fb.FirebaseAuthException catch (err) {
            final retry = _lastPassword;
            if (err.code == 'email-already-in-use') {
              throw const AppException(ErrorCodes.emailInUse, 'E-mail already used by another login');
            } else if (err.code == 'requires-recent-login' && retry != null && user.email != null) {
              await user.reauthenticateWithCredential(
                  fb.EmailAuthProvider.credential(email: user.email!, password: retry));
              await user.verifyBeforeUpdateEmail(newEmail);
            } else {
              rethrow;
            }
          }
          await _notify(m.id, 'EMAIL_VERIFY', 'ইমেইল যাচাই করুন',
              '$newEmail-এ একটি যাচাই-লিংক পাঠানো হয়েছে। লিংকে ক্লিক করার পর থেকে এই ইমেইল দিয়ে লগইন করবেন এবং পাসওয়ার্ড ভুলে গেলে রিসেট-লিংক পাবেন।');
        }
        await _db.collection('members').doc(m.id).update({
          if (email != null) 'email': (e == null || e.isEmpty) ? null : e,
          if (address != null) 'address': address.trim().isEmpty ? null : address.trim(),
        });
        return me();
      });

  @override
  Future<Me> uploadProfilePhoto(String filePath) => _run(() async {
        final m = await _requireMember();
        final url = await _uploadOrBase64(filePath, 'profiles/${m.id}.jpg');
        if (url == null) throw const AppException(ErrorCodes.validationError, 'Could not read the image');
        await _db.collection('members').doc(m.id).update({'photoUrl': url});
        return me();
      });

  @override
  Future<Me> saveNominee(Nominee nominee) => _run(() async {
        final m = await _requireMember();
        await _db.collection('members').doc(m.id).update({'nominee': nominee.toJson()});
        return me();
      });

  // ---------------------------------------------------------------------------
  // Accounts & contributions
  // ---------------------------------------------------------------------------

  Future<List<Account>> _accountsOf(Me m) async {
    // Security rules let a member list accounts only by their own memberId.
    final snap = await _db.collection('accounts').where('memberId', isEqualTo: m.id).get();
    return snap.docs.map((d) {
      final data = d.data();
      data['id'] = d.id;
      return Account.fromJson(data);
    }).toList();
  }

  /// Members cannot create accounts; `firebase/tools/migrate.js` creates the
  /// missing primary account for members imported without one.
  @override
  Future<List<Account>> myAccounts() => _run(() async => _accountsOf(await _requireMember()));

  @override
  Future<ContributionCycle?> currentContribution() => _run(() async {
        final m = await _requireMember();
        final month = _thisMonth();
        final cycles = (await _memberCycles(m.id)).where((c) => c.month.compareTo(month) <= 0).toList();
        // The oldest unpaid month comes first; otherwise this month.
        return cycles.where((c) => !c.status.isSettled).firstOrNull ??
            cycles.where((c) => c.month == month).firstOrNull;
      });

  @override
  Future<Paged<ContributionCycle>> contributionHistory({String? cursor}) => _run(() async {
        final m = await _requireMember();
        final cycles = await _memberCycles(m.id);
        return Paged(cycles.reversed.toList(), null);
      });

  // ---------------------------------------------------------------------------
  // Monthly dues — cycles/{memberId}_{YYYY-MM}
  // ---------------------------------------------------------------------------
  //
  // One document per member per month. With no server on the free plan, staff
  // devices write them: whenever someone on the committee opens the admin
  // panel or the dues report, or verifies a payment, missing months and late
  // fees that fell due are saved. Until then members see the same figures
  // computed on their own phone.

  CollectionReference<Map<String, dynamic>> get _cycles => _db.collection('cycles');
  static String _cycleIdFor(String memberId, String month) => '${memberId}_$month';
  DateTime? _duesJobRanAt;

  /// First month a member owes: their start month, else the later of the
  /// month they joined and settings `duesStartMonth`.
  static String _firstDueMonth(Map<String, dynamic> member, _SystemSettings s) {
    final start = member['startMonth'] as String?;
    if (start != null && RegExp(r'^\d{4}-\d{2}$').hasMatch(start)) return start;
    final joined = DateTime.tryParse(member['joinedAt'] as String? ?? '');
    final joinedMonth = cycleMonthOf(joined ?? DateTime.now());
    final floor = s.duesStartMonth;
    return floor != null && floor.compareTo(joinedMonth) > 0 ? floor : joinedMonth;
  }

  /// 23:59 Asia/Dhaka on the due day of [month], as a UTC instant.
  static DateTime _dueDateOf(String month, int dueDay) {
    final p = month.split('-');
    final y = int.parse(p[0]), m = int.parse(p[1]);
    final last = DateTime.utc(y, m + 1, 0).day;
    return DateTime.utc(y, m, min(dueDay, last), 23, 59).subtract(dhakaOffset);
  }

  /// A month's obligation, priced by the rule in force for that month (old
  /// months never change when the rule changes). Null without active accounts.
  static Map<String, dynamic>? _newCycle(
      String memberId, Map<String, dynamic> member, String month, _SystemSettings s, List<Account> accounts) {
    final active = accounts.where((a) => a.status == AccountStatus.active).toList();
    if (active.isEmpty) return null;
    final perAccount = s.contributionFor(month);
    final noLateBefore = member['noLateFeeBefore'] as String?;
    return {
      'id': _cycleIdFor(memberId, month),
      'memberId': memberId,
      'memberNumber': member['memberNumber'],
      'memberName': member['name'],
      'month': month,
      'perAccount': perAccount,
      'lines': [
        for (final a in active) {'accountId': a.id, 'accountNumber': a.accountNumber, 'amount': perAccount},
      ],
      'base': perAccount * active.length,
      'paid': 0,
      'paidByAccount': <String, dynamic>{},
      'lateFee': 0,
      'lateFeeAmount': s.lateFee,
      'graceDays': s.graceDays,
      'dueDate': _dueDateOf(month, s.dueDay).toIso8601String(),
      'noLateFee': noLateBefore != null && month.compareTo(noLateBefore) < 0,
      'waivedLateFee': 0,
      'waiverStatus': 'NONE',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  static DateTime _deadlineOf(Map<String, dynamic> c) =>
      DateTime.parse(c['dueDate'] as String).add(Duration(days: (c['graceDays'] as num?)?.toInt() ?? 0));

  /// Late fee on [c] now — saved, or due but not saved yet. A month paid, or
  /// submitted in full before the deadline, is never penalised.
  static int _lateFeeOf(Map<String, dynamic> c, List<PaymentSubmission> pays, DateTime now) {
    final stored = _money(c['lateFee']);
    if (stored > 0 || _money(c['waivedLateFee']) > 0 || c['noLateFee'] == true) return stored;
    // The late fee is per account: two accounts pay it twice.
    final fee = _money(c['lateFeeAmount']) * max<int>(1, (c['lines'] as List? ?? const []).length);
    final base = _money(c['base']);
    if (fee == 0 || _money(c['paid']) >= base) return 0;
    final deadline = _deadlineOf(c);
    if (!now.isAfter(deadline)) return 0;
    final inTime = pays
        .where((p) =>
            p.cycleId == c['id'] &&
            p.status != SubmissionStatus.rejected &&
            p.status != SubmissionStatus.failed &&
            !p.submittedAt.isAfter(deadline))
        .fold(0, (t, p) => t + p.amount);
    return inTime >= base ? 0 : fee;
  }

  static ContributionCycle _cycleModel(Map<String, dynamic> c, _SystemSettings s, List<PaymentSubmission> pays) {
    final now = DateTime.now();
    final base = _money(c['base']);
    final paid = _money(c['paid']);
    final lateFee = _lateFeeOf(c, pays, now);
    final outstanding = max(0, base + lateFee - paid);
    final graceUntil = _deadlineOf(c);
    final lines = [
      for (final l in (c['lines'] as List? ?? const []).cast<Map>())
        CycleLine(l['accountId'] as String, l['accountNumber'] as String, _money(l['amount'])),
    ];
    final status = paid >= base + lateFee
        ? CycleStatus.paid
        : pays.any((p) => p.cycleId == c['id'] && p.status.isPending)
            ? CycleStatus.paymentSubmitted
            : paid > 0
                ? CycleStatus.partiallyPaid
                : now.isAfter(graceUntil)
                    ? CycleStatus.overdue
                    : CycleStatus.unpaid;
    return ContributionCycle(
      id: c['id'] as String,
      month: c['month'] as String,
      accountCount: lines.length,
      contributionPerAccount: _money(c['perAccount']),
      baseDue: base,
      lateFee: lateFee,
      paidAmount: paid,
      outstanding: outstanding,
      dueDate: DateTime.parse(c['dueDate'] as String),
      graceUntil: graceUntil,
      status: status,
      lines: lines,
      quotes: status.isSettled
          ? const []
          : [
              for (final pm in s.paymentMethods.where((p) => p.enabled))
                ChargeQuote(
                  method: pm.method,
                  charge: pm.charge.compute(outstanding, lines.length),
                  total: outstanding + pm.charge.compute(outstanding, lines.length),
                  chargeRuleLabel: pm.charge.label,
                ),
            ],
      waivedLateFee: _money(c['waivedLateFee']),
      waiverReason: c['waiverReason'] as String?,
      waiverStatus: WaiverStatus.from(c['waiverStatus'] as String?),
      waiverRequestReason: c['waiverRequestReason'] as String?,
    );
  }

  Future<List<Account>> _accountsOfMemberId(String memberId) async {
    final snap = await _db.collection('accounts').where('memberId', isEqualTo: memberId).get();
    return snap.docs.map((d) => Account.fromJson({...d.data(), 'id': d.id})).toList();
  }

  Future<List<PaymentSubmission>> _paymentsOf(String memberId) async {
    final snap = await _db.collection('payments').where('memberId', isEqualTo: memberId).get();
    return snap.docs.map((d) => PaymentSubmission.fromJson({...d.data(), 'id': d.id})).toList();
  }

  /// Every month a member owes, from their first due month to now: saved
  /// documents plus months not saved yet (marked `_new`), oldest first.
  Future<List<Map<String, dynamic>>> _memberCycleMaps(
      String memberId, Map<String, dynamic> member, _SystemSettings s) async {
    final snap = await _cycles.where('memberId', isEqualTo: memberId).get();
    final byMonth = <String, Map<String, dynamic>>{
      for (final d in snap.docs) d.data()['month'] as String: {...d.data(), 'id': d.id},
    };
    if ((member['status'] ?? MemberStatus.active.wire) == MemberStatus.active.wire) {
      final accounts = await _accountsOfMemberId(memberId);
      final current = _thisMonth();
      var m = _firstDueMonth(member, s);
      for (var i = 0; i < 120 && m.compareTo(current) <= 0; i++, m = addMonthsTo(m, 1)) {
        if (byMonth.containsKey(m)) continue;
        final c = _newCycle(memberId, member, m, s, accounts);
        if (c != null) byMonth[m] = {...c, '_new': true};
      }
    }
    return byMonth.values.toList()..sort((a, b) => (a['month'] as String).compareTo(b['month'] as String));
  }

  /// The signed-in member's months as the app shows them.
  Future<List<ContributionCycle>> _memberCycles(String memberId) async {
    final member = (await _db.collection('members').doc(memberId).get()).data() ?? const <String, dynamic>{};
    final s = await _settings();
    final pays = await _paymentsOf(memberId);
    return [for (final c in await _memberCycleMaps(memberId, member, s)) _cycleModel(c, s, pays)];
  }

  /// Staff only: saves months not written yet and late fees that fell due.
  Future<void> _persistCycles(List<Map<String, dynamic>> maps, List<PaymentSubmission> pays) async {
    final now = DateTime.now();
    final current = _thisMonth();
    final batch = _db.batch();
    final newCurrent = <Map<String, dynamic>>[];
    var writes = 0;
    for (final c in maps) {
      final fee = _lateFeeOf(c, pays, now);
      if (c['_new'] == true) {
        batch.set(_cycles.doc(c['id'] as String), {...Map.of(c)..remove('_new'), 'lateFee': fee});
        if (c['month'] == current) newCurrent.add(c);
        writes++;
      } else if (fee != _money(c['lateFee'])) {
        batch.update(_cycles.doc(c['id'] as String), {'lateFee': fee});
        writes++;
      }
    }
    if (writes == 0) return;
    await batch.commit();
    for (final c in newCurrent) {
      await _notify(c['memberId'] as String, 'DUE_GENERATED', 'মাসিক জমা তৈরি হয়েছে',
          '${c['month']} মাসের জমা ৳${_money(c['base']) ~/ 100}। শেষ তারিখ ${toDhaka(DateTime.parse(c['dueDate'] as String)).day} তারিখ।');
    }
  }

  /// Staff only: brings every active member's months up to date. Runs at
  /// most every 10 minutes per device unless [force]d.
  Future<void> _runDuesJob({bool force = false}) async {
    final last = _duesJobRanAt;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(minutes: 10)) return;
    final s = await _settings();
    final members = await _uniqueMembers();
    final allPays = (await _db.collection('payments').get())
        .docs
        .map((d) => PaymentSubmission.fromJson({...d.data(), 'id': d.id}))
        .toList();
    for (final m in members.where((m) => (m['status'] ?? MemberStatus.active.wire) == MemberStatus.active.wire)) {
      final id = m['id'] as String;
      await _persistCycles(await _memberCycleMaps(id, m, s), allPays.where((p) => p.memberId == id).toList());
    }
    _duesJobRanAt = DateTime.now();
  }

  // ---------------------------------------------------------------------------
  // Payments
  // ---------------------------------------------------------------------------

  @override
  Future<PaymentSubmission> submitPayment(SubmitPaymentRequest request) => _run(() async {
        final m = await _requireMember();
        final settings = await _settings();
        final cfg = settings.method(request.method);
        if (cfg == null || !cfg.enabled) {
          throw const AppException(ErrorCodes.paymentMethodDisabled, 'Payment method is not available');
        }
        final txId = request.transactionId?.trim().toUpperCase();
        final hasTx = txId != null && txId.isNotEmpty;
        if (cfg.requiresTransactionId && !hasTx) {
          throw const AppException(ErrorCodes.validationError, 'Transaction ID is required');
        }
        if (hasTx && !RegExp(r'^[A-Z0-9\-]{6,30}$').hasMatch(txId)) {
          throw const AppException(ErrorCodes.validationError, 'Invalid transaction ID format');
        }
        if (cfg.proofRequired && request.proofFilePath == null) {
          throw const AppException(ErrorCodes.validationError, 'Payment proof is required');
        }
        if (request.amount <= 0) {
          throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
        }

        final cycle = await currentContribution();
        if (cycle == null || cycle.status.isSettled) {
          throw const AppException(ErrorCodes.paymentAlreadyVerified, 'Nothing is due this month');
        }
        final quote = cycle.quoteFor(request.method)!;
        if (!settings.allowPartialPayment && request.amount < quote.total) {
          throw AppException(ErrorCodes.paymentAmountMismatch, 'Amount does not match the payable total',
              {'expected': quote.total, 'submitted': request.amount});
        }

        // The idempotency key is the document ID, so a retried request finds
        // the payment it already created instead of making a second one.
        final payRef = _db.collection('payments').doc(request.idempotencyKey);
        final existing = await payRef.get();
        if (existing.exists && existing.data() != null) {
          final data = existing.data()!..['id'] = existing.id;
          return PaymentSubmission.fromJson(data);
        }

        final proofUrl = await _uploadOrBase64(request.proofFilePath, 'proofs/${payRef.id}.jpg');
        final now = DateTime.now();
        final data = <String, dynamic>{
          'id': payRef.id,
          'reference': 'PAY-${cycle.month.replaceAll('-', '')}-${payRef.id.substring(0, 6).toUpperCase()}',
          'cycleId': cycle.id,
          'cycleMonth': cycle.month,
          'method': request.method.wire,
          'amount': request.amount,
          'expectedAmount': quote.total,
          'charge': quote.charge,
          'transactionId': hasTx ? txId : null,
          'paymentDate': request.paymentDate.toUtc().toIso8601String(),
          'note': request.note,
          'proofUrl': proofUrl,
          'status': SubmissionStatus.pendingVerification.wire,
          'submittedAt': now.toUtc().toIso8601String(),
          'memberId': m.id,
          'memberNumber': m.memberNumber,
          'memberName': m.name,
          'memberPhotoUrl': m.photoUrl,
        };

        // provider + transaction ID is unique: `transactionIds/{METHOD}_{TXID}`
        // is created in the same transaction as the payment, so two
        // concurrent submissions of the same ID cannot both succeed.
        await _db.runTransaction((tx) async {
          if (hasTx) {
            final keyRef = _db.collection('transactionIds').doc('${request.method.wire}_$txId');
            final used = await tx.get(keyRef);
            if (used.exists) {
              throw const AppException(
                  ErrorCodes.paymentDuplicateTransaction, 'This transaction has already been submitted/processed.');
            }
            tx.set(keyRef, {'paymentId': payRef.id, 'memberId': m.id, 'at': now.toUtc().toIso8601String()});
          }
          tx.set(payRef, data);
        });
        await _notify(m.id, 'PAYMENT_SUBMITTED', 'পেমেন্ট জমা হয়েছে', '${data['reference']} যাচাইয়ের অপেক্ষায় আছে।');
        _push({'event': 'PAYMENT_SUBMITTED', 'id': payRef.id});
        return PaymentSubmission.fromJson(data);
      });

  @override
  Future<Paged<PaymentSubmission>> myPayments({String? cursor}) => _run(() async {
        final m = await _requireMember();
        final snap = await _db.collection('payments').where('memberId', isEqualTo: m.id).get();
        final items = snap.docs.map((d) {
          final data = d.data()..['id'] = d.id;
          return PaymentSubmission.fromJson(data);
        }).toList()
          ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
        return Paged(items, null);
      });

  @override
  Future<PaymentSubmission> payment(String id) => _run(() async {
        final m = await _requireMember();
        final snap = await _db.collection('payments').doc(id).get();
        final data = snap.data();
        if (!snap.exists || data == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
        if (data['memberId'] != m.id && !can(m.roles, Permission.viewAdmin)) {
          throw const AppException(ErrorCodes.permissionDenied, 'Permission denied');
        }
        return PaymentSubmission.fromJson(data..['id'] = snap.id);
      });

  // ---------------------------------------------------------------------------
  // Ledger, DPS, society, notifications
  // ---------------------------------------------------------------------------

  @override
  Future<Paged<LedgerEntry>> myLedger(LedgerFilter f, {String? cursor}) => _run(() async {
        final m = await _requireMember();
        final snap = await _db.collection('ledger').where('memberId', isEqualTo: m.id).get();
        final rows = <LedgerEntry>[];
        for (final d in snap.docs) {
          final e = _ledgerEntryFrom(d.id, d.data());
          if (e == null) continue;
          if (f.accountId != null && e.accountId != f.accountId) continue;
          if (f.type != null && e.type != f.type) continue;
          if (f.method != null && e.paymentMethod != f.method) continue;
          if (f.month != null && cycleMonthOf(e.date) != f.month) continue;
          if (f.from != null && e.date.isBefore(f.from!)) continue;
          if (f.to != null && e.date.isAfter(f.to!)) continue;
          rows.add(e);
        }
        rows.sort((a, b) => b.date.compareTo(a.date));
        return Paged(rows, null);
      });

  /// Reads both current ledger documents and the older `DEPOSIT` shape.
  static LedgerEntry? _ledgerEntryFrom(String id, Map<String, dynamic> d) {
    try {
      if (d['transactionRef'] != null) return LedgerEntry.fromJson({...d, 'id': id});
      return LedgerEntry(
        id: id,
        transactionRef: d['submissionId'] as String? ?? id,
        referenceId: d['submissionId'] as String?,
        date: DateTime.tryParse(d['at'] as String? ?? '') ?? DateTime.now(),
        description: d['description'] as String? ?? 'Deposit',
        accountId: d['accountId'] as String? ?? '',
        accountNumber: d['accountNumber'] as String? ?? '-',
        type: LedgerEntryType.contribution,
        side: LedgerSide.credit,
        amount: _money(d['amount']),
        balanceAfter: _money(d['balanceAfter']),
      );
    } catch (e) {
      debugPrint('Skipping malformed ledger entry $id: $e');
      return null;
    }
  }

  @override
  Future<DpsOverview> dps() => _run(() async {
        await _requireMember();
        final settings = await _settings();
        if (!settings.visibility.totalDps) {
          return const DpsOverview(visible: false, totalPrincipal: 0, totalProfit: 0, schemes: []);
        }
        final snap = await _db.collection('dpsAccounts').get();
        final schemes = <DpsScheme>[];
        for (final d in snap.docs) {
          try {
            schemes.add(d.data().containsKey('startMonth')
                ? _schemeFrom(d.id, d.data())
                : DpsScheme.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed DPS account ${d.id}: $e');
          }
        }
        return DpsOverview(
          visible: true,
          totalPrincipal: schemes.fold(0, (s, x) => s + x.principal),
          totalProfit: schemes.fold(0, (s, x) => s + x.profit),
          schemes: schemes,
        );
      });

  /// Society totals members may read (they cannot read other members'
  /// documents). Refreshed whenever staff open the dashboard, and deposits are
  /// incremented in the same transaction that verifies a payment.
  DocumentReference<Map<String, dynamic>> get _statsRef => _db.collection('stats').doc('society');

  @override
  Future<SocietyOverview> societyOverview() => _run(() async {
        await _requireMember();
        final v = (await _settings()).visibility;
        if (!v.totalSavings && !v.totalDps && !v.totalMemberDeposits && !v.totalMembers) {
          return SocietyOverview(asOf: DateTime.now());
        }
        final stats = (await _statsRef.get()).data() ?? const <String, dynamic>{};
        final deposits = _money(stats['totalMemberDeposits']);
        final dps = _money(stats['totalDps']);
        // The savings balance comes from approved society transactions once
        // the accountant records them; before that, deposits minus DPS.
        final savings = stats.containsKey('savingsBalance') ? _money(stats['savingsBalance']) : deposits - dps;
        return SocietyOverview(
          asOf: DateTime.tryParse(stats['asOf'] as String? ?? '') ?? DateTime.now(),
          totalSavings: v.totalSavings ? savings : null,
          totalDps: v.totalDps ? dps : null,
          totalMemberDeposits: v.totalMemberDeposits ? deposits : null,
          totalMembers: v.totalMembers ? (stats['totalMembers'] as num?)?.toInt() ?? 0 : null,
        );
      });

  /// Member documents, de-duplicated (each member is stored under both its
  /// ID and its member number).
  Future<List<Map<String, dynamic>>> _uniqueMembers() async {
    final snap = await _db.collection('members').get();
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final key = d['memberNumber'] as String? ?? doc.id;
      if (seen.add(key)) out.add(d..['id'] = (d['id'] as String?) ?? doc.id);
    }
    return out;
  }

  @override
  Future<List<AppNotification>> notifications() => _run(() async {
        final m = await _requireMember();
        final snap = await _db.collection('notifications').where('memberId', isEqualTo: m.id).get();
        final items = <AppNotification>[];
        for (final d in snap.docs) {
          try {
            items.add(AppNotification.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed notification ${d.id}: $e');
          }
        }
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return items;
      });

  @override
  Future<void> markNotificationRead(String id) =>
      _run(() => _db.collection('notifications').doc(id).update({'read': true}));

  @override
  Future<void> savePushToken(String token, String platform) => _run(() async {
        final m = await _requireMember();
        final uid = _auth.currentUser?.uid;
        if (uid == null) return;
        await _db.collection('pushTokens').doc(token).set({
          'memberId': m.id,
          'uid': uid,
          'platform': platform,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        });
      });

  @override
  Future<void> removePushToken(String token) => _run(() async {
        if (_auth.currentUser == null) return;
        await _db.collection('pushTokens').doc(token).delete();
      });

  // ---------------------------------------------------------------------------
  // Admin
  // ---------------------------------------------------------------------------

  @override
  Future<AdminDashboard> adminDashboard() => _run(() async {
        await _require(Permission.viewAdmin);
        final members = await _uniqueMembers();
        final pendingApps =
            await _db.collection('applications').where('status', isEqualTo: ApplicationStatus.pending.wire).get();
        final pendingPays = await _db
            .collection('payments')
            .where('status', isEqualTo: SubmissionStatus.pendingVerification.wire)
            .get();

        // Opening the dashboard is what writes new months on the free plan.
        await _runDuesJob();
        final month = _thisMonth();
        final settings = await _settings();
        final allPays = (await _db.collection('payments').get())
            .docs
            .map((d) => PaymentSubmission.fromJson({...d.data(), 'id': d.id}))
            .toList();
        final cycleDocs = (await _cycles.get()).docs;
        final cycles = cycleDocs.map((d) => _cycleModel({...d.data(), 'id': d.id}, settings, allPays)).toList();
        final memberOf = {for (final d in cycleDocs) d.id: d.data()['memberId'] as String};
        final thisMonth = cycles.where((c) => c.month == month).toList();

        final activeMembers = members.where((d) => d['status'] == MemberStatus.active.wire).length;
        final activeAccounts = thisMonth.fold(0, (t, c) => t + c.accountCount);
        final paidThisMonth = thisMonth.fold(0, (t, c) => t + c.paidAmount);
        final outstanding = thisMonth.fold(0, (t, c) => t + c.outstanding);
        final late = cycles.where((c) => c.lateFee > 0 && !c.status.isSettled).map((c) => memberOf[c.id]).toSet().length;

        final dps = await _db.collection('dpsAccounts').get();
        await _statsRef.set({
          'totalMemberDeposits': members.fold(0, (s, d) => s + _money((d['summary'] as Map?)?['totalDeposited'])),
          'totalMembers': activeMembers,
          'totalDps': dps.docs.fold(0, (s, d) => s + _money(d.data()['principal'])),
          'asOf': DateTime.now().toUtc().toIso8601String(),
        });

        return AdminDashboard(
          month: month,
          totalMembers: members.length,
          activeMembers: activeMembers,
          activeAccounts: activeAccounts,
          expectedThisMonth: thisMonth.fold(0, (t, c) => t + c.baseDue + c.lateFee),
          collectedThisMonth: paidThisMonth,
          outstandingThisMonth: outstanding,
          pendingPayments: pendingPays.docs.length,
          pendingAmount: pendingPays.docs.fold(0, (s, d) => s + _money(d.data()['amount'])),
          lateMembers: late,
          pendingApplications: pendingApps.docs.length,
        );
      });

  @override
  Future<Paged<PaymentReview>> paymentQueue({SubmissionStatus? status, String? cursor}) => _run(() async {
        await _require(Permission.viewAdmin);
        final snap = await _db
            .collection('payments')
            .where('status', isEqualTo: (status ?? SubmissionStatus.pendingVerification).wire)
            .get();
        final items = snap.docs.map((doc) => PaymentReview.fromJson({...doc.data(), 'id': doc.id})).toList()
          ..sort((a, b) => b.payment.submittedAt.compareTo(a.payment.submittedAt));
        return Paged(items, null);
      });

  @override
  Future<PaymentReview> paymentReview(String submissionId) => _run(() async {
        await _require(Permission.viewAdmin);
        final snap = await _db.collection('payments').doc(submissionId).get();
        if (!snap.exists || snap.data() == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
        return PaymentReview.fromJson({...snap.data()!, 'id': snap.id});
      });

  /// Verifies a payment in one Firestore transaction. The money (net of the
  /// payment charge, which is society income) settles the month it was paid
  /// for first, then any other unpaid months, oldest first: each account's
  /// share is credited to that account and written to the ledger; whatever
  /// covers a late fee is society income. Payment, months, accounts, member
  /// totals and ledger all change together or not at all. Verifying twice is
  /// refused.
  @override
  Future<void> verifyPayment(String submissionId, {String? note}) => _run(() async {
        final actor = await _require(Permission.verifyPayments);
        final payRef = _db.collection('payments').doc(submissionId);
        final pre = await payRef.get();
        if (!pre.exists) throw const AppException(ErrorCodes.notFound, 'Payment not found');
        final memberId = pre.data()?['memberId'] as String? ?? '';
        if (memberId.isEmpty) throw const AppException(ErrorCodes.validationError, 'Payment has no member');

        final settings = await _settings();
        final memberRef = _db.collection('members').doc(memberId);
        final memberSnap = await memberRef.get();
        if (!memberSnap.exists) throw const AppException(ErrorCodes.notFound, 'Member not found');

        // Make sure every month this member owes is saved, then pick the
        // months this payment can settle.
        final pays = await _paymentsOf(memberId);
        final maps = await _memberCycleMaps(memberId, memberSnap.data()!, settings);
        await _persistCycles(maps, pays);
        final targetId = pre.data()?['cycleId'] as String?;
        final open = [for (final c in maps) _cycleModel(c, settings, pays)].where((c) => !c.status.isSettled).toList();
        final order = [
          ...open.where((c) => c.id == targetId),
          ...open.where((c) => c.id != targetId),
        ].map((c) => c.id).toList();
        final accountIds = {
          for (final c in open)
            for (final l in c.lines) l.accountId,
        }.toList();

        final now = DateTime.now().toUtc().toIso8601String();
        var reference = submissionId;
        var savings = 0;
        var lateFeeIncome = 0;

        await _db.runTransaction((t) async {
          // Firestore needs every read before the first write.
          final pay = await t.get(payRef);
          final member = await t.get(memberRef);
          final cycleSnaps = [for (final id in order) await t.get(_cycles.doc(id))];
          final accountSnaps = {
            for (final id in accountIds) id: await t.get(_db.collection('accounts').doc(id)),
          };

          final p = pay.data() ?? const <String, dynamic>{};
          if (p['status'] == SubmissionStatus.verified.wire) {
            throw const AppException(ErrorCodes.paymentAlreadyVerified, 'Payment already verified');
          }
          if (p['status'] == SubmissionStatus.rejected.wire) {
            throw const AppException(ErrorCodes.validationError, 'A rejected payment cannot be verified');
          }
          reference = p['reference'] as String? ?? submissionId;
          savings = 0;
          lateFeeIncome = 0;
          final amount = _money(p['amount']);
          final method = PaymentMethod.from(p['method']);
          final clock = DateTime.now();

          final cycles = [
            for (final s in cycleSnaps)
              if (s.exists) {...s.data()!, 'id': s.id},
          ];
          final owed = cycles.fold(
              0, (total, c) => total + max(0, _money(c['base']) + _lateFeeOf(c, pays, clock) - _money(c['paid'])));
          // The charge is recalculated from the president's settings rather
          // than trusted from the member's submission.
          final chargeBase = owed > 0 ? min(amount, owed) : amount;
          final lineCount = cycles.isEmpty ? 1 : max(1, (cycles.first['lines'] as List).length);
          final charge =
              max(_money(p['charge']), settings.method(method)?.charge.compute(chargeBase, lineCount) ?? 0)
                  .clamp(0, amount);
          var credit = amount - charge;

          final balances = <String, int>{
            for (final e in accountSnaps.entries)
              if (e.value.exists) e.key: _money(e.value.data()!['currentBalance']),
          };
          final contributed = <String, int>{
            for (final e in accountSnaps.entries)
              if (e.value.exists) e.key: _money(e.value.data()!['totalContributed']),
          };
          final touched = <String>{};
          final ledger = <Map<String, dynamic>>[];

          for (final c in cycles) {
            if (credit <= 0) break;
            final fee = _lateFeeOf(c, pays, clock);
            final byAccount = Map<String, dynamic>.from(c['paidByAccount'] as Map? ?? const {});
            var paid = _money(c['paid']);
            for (final l in (c['lines'] as List).cast<Map>()) {
              if (credit <= 0) break;
              final acc = l['accountId'] as String;
              final remaining = _money(l['amount']) - _money(byAccount[acc]);
              if (remaining <= 0) continue;
              final give = min(credit, remaining);
              credit -= give;
              paid += give;
              savings += give;
              byAccount[acc] = _money(byAccount[acc]) + give;
              balances[acc] = (balances[acc] ?? 0) + give;
              contributed[acc] = (contributed[acc] ?? 0) + give;
              touched.add(acc);
              ledger.add({
                'accountId': acc,
                'accountNumber': l['accountNumber'],
                'amount': give,
                'balanceAfter': balances[acc],
                'cycleMonth': c['month'],
              });
            }
            // What is left of this month after the accounts is the late fee.
            final feeDue = max(0, _money(c['base']) + fee - paid);
            if (credit > 0 && feeDue > 0) {
              final give = min(credit, feeDue);
              credit -= give;
              paid += give;
              lateFeeIncome += give;
            }
            t.update(_cycles.doc(c['id'] as String), {'paid': paid, 'paidByAccount': byAccount, 'lateFee': fee});
          }

          t.update(payRef, {
            'status': SubmissionStatus.verified.wire,
            'reviewerNote': note,
            'reviewedByName': actor.name,
            'reviewedAt': now,
            'charge': charge,
            'credited': savings,
            'lateFeePaid': lateFeeIncome,
            if (credit > 0) 'unallocated': credit, // paid more than was owed
          });
          for (final acc in touched) {
            if (!accountSnaps[acc]!.exists) continue;
            t.update(_db.collection('accounts').doc(acc), {
              'currentBalance': balances[acc],
              'totalContributed': contributed[acc],
              'lastPaymentAt': now,
            });
          }
          for (final e in ledger) {
            final ref = _db.collection('ledger').doc();
            t.set(ref, {
              ...e,
              'memberId': memberId,
              'transactionRef': 'TXN-${ref.id.substring(0, 8).toUpperCase()}',
              'referenceId': reference,
              'submissionId': submissionId,
              'date': now,
              'description': 'Monthly Contribution ${e['cycleMonth']}',
              'type': LedgerEntryType.contribution.wire,
              'side': LedgerSide.credit.wire,
              'paymentMethod': p['method'],
              'createdBy': memberId,
              'verifiedBy': actor.id,
            });
          }
          final summary = Map<String, dynamic>.from(member.data()?['summary'] as Map? ?? const {});
          summary['currentBalance'] = _money(summary['currentBalance']) + savings;
          summary['totalDeposited'] = _money(summary['totalDeposited']) + savings;
          t.update(memberRef, {'summary': summary});
          t.set(_statsRef, {'totalMemberDeposits': FieldValue.increment(savings)}, SetOptions(merge: true));
        });

        await _audit(actor, 'PAYMENT_VERIFIED', 'payments', submissionId,
            '$reference: savings $savings, late fee $lateFeeIncome');
        await _notify(memberId, 'PAYMENT_VERIFIED', 'পেমেন্ট যাচাই সম্পন্ন',
            '$reference যাচাই করা হয়েছে এবং আপনার হিসাবে জমা হয়েছে।');
      });

  @override
  Future<void> rejectPayment(String submissionId, String reason) => _run(() async {
        final actor = await _require(Permission.verifyPayments);
        final payRef = _db.collection('payments').doc(submissionId);
        final snap = await payRef.get();
        final p = snap.data();
        if (!snap.exists || p == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
        if (p['status'] == SubmissionStatus.verified.wire) {
          throw const AppException(ErrorCodes.paymentAlreadyVerified, 'A verified payment cannot be rejected');
        }
        final batch = _db.batch()
          ..update(payRef, {
            'status': SubmissionStatus.rejected.wire,
            'reviewerNote': reason,
            'reviewedByName': actor.name,
            'reviewedAt': DateTime.now().toUtc().toIso8601String(),
          });
        // A rejected transaction ID may be resubmitted after correction.
        final tx = p['transactionId'] as String?;
        if (tx != null && tx.isNotEmpty) batch.delete(_db.collection('transactionIds').doc('${p['method']}_$tx'));
        await batch.commit();
        await _audit(actor, 'PAYMENT_REJECTED', 'payments', submissionId, reason);
        await _notify(p['memberId'] as String? ?? '', 'PAYMENT_REJECTED', 'পেমেন্ট প্রত্যাখ্যাত',
            '${p['reference'] ?? submissionId}: $reason');
      });

  @override
  Future<void> requestClarification(String submissionId, String message) => _run(() async {
        final actor = await _require(Permission.verifyPayments);
        final payRef = _db.collection('payments').doc(submissionId);
        final p = (await payRef.get()).data();
        if (p == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
        await payRef.update({
          'status': SubmissionStatus.clarificationRequested.wire,
          'reviewerNote': message,
          'reviewedByName': actor.name,
        });
        await _audit(actor, 'PAYMENT_CLARIFICATION', 'payments', submissionId, message);
        await _notify(p['memberId'] as String? ?? '', 'PAYMENT_CLARIFICATION', 'পেমেন্ট সম্পর্কে প্রশ্ন', message);
      });

  /// One month across all members (staff), after bringing the months up to date.
  Future<List<MemberDue>> _monthDues(String month) async {
    await _runDuesJob();
    final s = await _settings();
    final cycles = await _cycles.where('month', isEqualTo: month).get();
    final pays = (await _db.collection('payments').where('cycleMonth', isEqualTo: month).get())
        .docs
        .map((d) => PaymentSubmission.fromJson({...d.data(), 'id': d.id}))
        .toList();
    final photos = {for (final m in await _uniqueMembers()) m['id'] as String: m['photoUrl'] as String?};
    return [
      for (final d in cycles.docs)
        () {
          final c = {...d.data(), 'id': d.id};
          return MemberDue(
            cycle: _cycleModel(c, s, pays),
            memberId: c['memberId'] as String,
            memberName: c['memberName'] as String? ?? '-',
            memberNumber: c['memberNumber'] as String? ?? '-',
            memberPhotoUrl: photos[c['memberId']],
          );
        }(),
    ];
  }

  @override
  Future<DuesSummary> duesSummary(String month) => _run(() async {
        await _require(Permission.viewAdmin);
        final rows = (await _monthDues(month)).map((d) => d.cycle).toList();
        return DuesSummary(
          month: month,
          members: rows.length,
          expected: rows.fold(0, (t, c) => t + c.baseDue + c.lateFee),
          collected: rows.fold(0, (t, c) => t + c.paidAmount),
          outstanding: rows.fold(0, (t, c) => t + c.outstanding),
          paidCount: rows.where((c) => c.status.isSettled).length,
          lateCount: rows.where((c) => c.lateFee > 0).length,
          lateFees: rows.fold(0, (t, c) => t + c.lateFee),
          waivedFees: rows.fold(0, (t, c) => t + c.waivedLateFee),
        );
      });

  @override
  Future<Paged<MemberDue>> memberDues(String month, {DueFilter filter = DueFilter.all, String? cursor}) =>
      _run(() async {
        await _require(Permission.viewAdmin);
        int rank(ContributionCycle c) => c.lateFee > 0 && !c.status.isSettled ? 0 : (c.status.isSettled ? 2 : 1);
        final rows = (await _monthDues(month)).where((d) {
          final c = d.cycle;
          return switch (filter) {
            DueFilter.all => true,
            DueFilter.unpaid => !c.status.isSettled,
            DueFilter.late => c.lateFee > 0 || c.waivedLateFee > 0,
            DueFilter.paid => c.status.isSettled,
          };
        }).toList()
          ..sort((a, b) {
            final r = rank(a.cycle).compareTo(rank(b.cycle));
            return r != 0 ? r : a.memberName.compareTo(b.memberName);
          });
        return Paged(rows, null);
      });

  /// A saved month and the payments that bear on its late fee.
  Future<(Map<String, dynamic>, List<PaymentSubmission>)> _savedCycle(String cycleId) async {
    final snap = await _cycles.doc(cycleId).get();
    if (!snap.exists || snap.data() == null) {
      throw const AppException(ErrorCodes.validationError, 'This month has not been recorded yet; try again later');
    }
    final c = {...snap.data()!, 'id': snap.id};
    return (c, await _paymentsOf(c['memberId'] as String));
  }

  @override
  Future<void> requestLateFeeWaiver(String cycleId, String reason) => _run(() async {
        final m = await _requireMember();
        final why = reason.trim();
        if (why.isEmpty) throw const AppException(ErrorCodes.validationError, 'Reason is required');
        // Members read their months by query (a direct read of a month that
        // does not exist yet is refused by the security rules).
        final mine = await _cycles.where('memberId', isEqualTo: m.id).get();
        final doc = mine.docs.where((d) => d.id == cycleId).firstOrNull;
        if (doc == null) {
          throw const AppException(ErrorCodes.validationError, 'This month has not been recorded yet; try again later');
        }
        final fee = _lateFeeOf({...doc.data(), 'id': doc.id}, await _paymentsOf(m.id), DateTime.now());
        if (fee == 0) throw const AppException(ErrorCodes.lateFeeNotWaivable, 'There is no late fee on this month');
        await doc.reference.update({
          'waiverStatus': 'PENDING',
          'waiverRequestReason': why,
          'waiverRequestedAt': DateTime.now().toUtc().toIso8601String(),
        });
        _push({'event': 'WAIVER_REQUESTED', 'id': cycleId});
      });

  @override
  Future<void> waiveLateFee(String cycleId, String reason) => _run(() async {
        final actor = await _require(Permission.waiveLateFee);
        final why = reason.trim();
        if (why.isEmpty) throw const AppException(ErrorCodes.validationError, 'Reason is required');
        final (c, pays) = await _savedCycle(cycleId);
        final fee = _lateFeeOf(c, pays, DateTime.now());
        if (fee == 0) throw const AppException(ErrorCodes.lateFeeNotWaivable, 'There is no late fee on this month');
        if (_money(c['paid']) > _money(c['base'])) {
          throw const AppException(ErrorCodes.lateFeeNotWaivable, 'The late fee has already been collected');
        }
        await _cycles.doc(cycleId).update({
          'lateFee': 0,
          'waivedLateFee': fee,
          'waiverReason': why,
          'waiverStatus': 'APPROVED',
          'waivedByName': actor.name,
          'waivedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'LATE_FEE_WAIVED', 'cycles', cycleId, '${c['memberNumber']} ${c['month']}: $fee waived — $why');
        await _notify(c['memberId'] as String, 'LATE_FEE_WAIVED', 'বিলম্ব ফি মওকুফ',
            '${c['month']} মাসের ৳${fee ~/ 100} বিলম্ব ফি মওকুফ করা হয়েছে।');
      });

  @override
  Future<void> rejectLateFeeWaiver(String cycleId, String reason) => _run(() async {
        final actor = await _require(Permission.waiveLateFee);
        final why = reason.trim();
        if (why.isEmpty) throw const AppException(ErrorCodes.validationError, 'Reason is required');
        final (c, _) = await _savedCycle(cycleId);
        await _cycles.doc(cycleId).update({'waiverStatus': 'REJECTED', 'waiverRejectReason': why});
        await _audit(actor, 'WAIVER_REJECTED', 'cycles', cycleId, '${c['memberNumber']} ${c['month']}: $why');
        await _notify(c['memberId'] as String, 'WAIVER_REJECTED', 'মওকুফ আবেদন প্রত্যাখ্যাত',
            '${c['month']} মাসের বিলম্ব ফি মওকুফের আবেদন প্রত্যাখ্যাত হয়েছে। কারণ: $why');
      });

  @override
  Future<void> updateOrgInfo(OrgInfo org, {String? logoFilePath, bool removeLogo = false}) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        if (org.name.trim().isEmpty) throw const AppException(ErrorCodes.validationError, 'Enter the society name');
        final current = (await _settingsForUpdate())['org'] as Map?;
        var logo = removeLogo ? null : current?['logoUrl'] as String?;
        if (logoFilePath != null) {
          final bytes = await XFile(logoFilePath).readAsBytes();
          // Read with the settings on every app start, so keep it small.
          if (bytes.length > 200 * 1024) {
            throw const AppException(ErrorCodes.validationError, 'Logo must be 200 KB or smaller');
          }
          logo = 'data:image/jpeg;base64,${base64Encode(bytes)}';
        }
        String? clean(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
        await _settingsRef.set({
          'org': {
            'name': org.name.trim(),
            'nameBn': clean(org.nameBn),
            'phone': clean(org.phone),
            'address': clean(org.address),
            'registrationNumber': clean(org.registrationNumber),
            'logoUrl': logo,
          },
        }, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'ORG_INFO_UPDATED', 'settings', 'org',
            '${org.name}${logoFilePath != null ? ', new logo' : (removeLogo ? ', logo removed' : '')}');
      });

  @override
  Future<Paged<MemberRow>> members({String? query, MemberStatus? status, String? cursor}) => _run(() async {
        await _require(Permission.viewAdmin);
        final list = <MemberRow>[];
        for (final d in await _uniqueMembers()) {
          try {
            list.add(MemberRow.fromJson(d));
          } catch (err) {
            debugPrint('MemberRow parse error: $err');
          }
        }
        var filtered = list;
        final q = query?.trim().toLowerCase();
        if (q != null && q.isNotEmpty) {
          filtered = filtered
              .where((m) => m.name.toLowerCase().contains(q) || m.memberNumber.toLowerCase().contains(q) || m.phone.contains(q))
              .toList();
        }
        if (status != null) filtered = filtered.where((m) => m.status == status).toList();
        return Paged(filtered, null);
      });

  @override
  Future<MemberDetail> memberDetail(String memberId) => _run(() async {
        await _require(Permission.viewAdmin);
        DocumentSnapshot<Map<String, dynamic>> snap = await _db.collection('members').doc(memberId).get();
        if (!snap.exists) {
          final q = await _db.collection('members').where('memberNumber', isEqualTo: memberId).limit(1).get();
          if (q.docs.isNotEmpty) snap = q.docs.first;
        }
        if (!snap.exists || snap.data() == null) throw const AppException(ErrorCodes.notFound, 'Member not found');
        final profile = _meFrom(snap);
        final s = await _settings();
        final pays = await _paymentsOf(profile.id);
        final cycles = [for (final c in await _memberCycleMaps(profile.id, snap.data()!, s)) _cycleModel(c, s, pays)];
        return MemberDetail(
          profile: profile,
          accounts: await _accountsOf(profile),
          recentCycles: cycles.reversed.take(6).toList(),
        );
      });

  @override
  Future<void> setMemberStatus(String memberId, MemberStatus status, String reason) => _run(() async {
        final actor = await _require(Permission.manageMembers);
        await _db.collection('members').doc(memberId).update({'status': status.wire});
        await _audit(actor, 'MEMBER_STATUS_CHANGED', 'members', memberId, '${status.wire}: $reason');
      });

  @override
  Future<void> setMemberRoles(String memberId, List<UserRole> roles) => _run(() async {
        final actor = await _require(Permission.manageRoles);
        final wires = {...roles.map((r) => r.wire), UserRole.member.wire}.toList();
        final member = await _db.collection('members').doc(memberId).get();
        final uid = member.data()?['authUid'] as String?;
        if (uid == null || uid.isEmpty) {
          throw const AppException(ErrorCodes.validationError, 'This member has no login yet');
        }
        // Security rules read roles from users/{uid}; the member document keeps
        // a copy for display.
        await (_db.batch()
              ..update(member.reference, {'roles': wires})
              ..update(_db.collection('users').doc(uid), {'roles': wires}))
            .commit();
        await _audit(actor, 'MEMBER_ROLES_CHANGED', 'members', memberId, wires.join(', '));
      });

  // ---------------------------------------------------------------------------
  // Settings management (president)
  // ---------------------------------------------------------------------------

  @override
  Future<ContributionSettings> contributionSettings() => _run(() async {
        await _require(Permission.viewAdmin);
        // Read the raw document so the president can fill in a society that
        // has not been configured yet.
        final data = await _settingsForUpdate();
        final rules = _SystemSettings.parseRules(data['contributionRules'])
          ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
        final current = _SystemSettings.ruleFor(rules, _thisMonth());
        return ContributionSettings(
          currentAmount: current ?? 0,
          rules: rules,
          dueDay: (data['dueDay'] as num?)?.toInt() ?? 10,
          lateFee: _money(data['lateFee']),
          graceDays: (data['graceDays'] as num?)?.toInt() ?? 0,
          allowPartial: data['allowPartialPayment'] as bool? ?? false,
        );
      });

  @override
  Future<void> updateContributionSettings(ContributionSettingsUpdate update) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        if (update.dueDay < 1 || update.dueDay > 28) {
          throw const AppException(ErrorCodes.validationError, 'Due day must be between 1 and 28');
        }
        if (update.lateFee < 0 || update.graceDays < 0) {
          throw const AppException(ErrorCodes.validationError, 'Late fee and grace days cannot be negative');
        }
        final data = await _settingsForUpdate();
        final rules = [
          for (final r in data['contributionRules'] as List? ?? const []) Map<String, dynamic>.from(r as Map),
        ];
        if (update.newAmount != null && update.effectiveFrom != null) {
          if (update.newAmount! <= 0) {
            throw const AppException(ErrorCodes.validationError, 'Contribution must be greater than zero');
          }
          // History is never rewritten: a month that already started keeps
          // its rule, except when the society has no rule at all yet.
          if (rules.isNotEmpty && update.effectiveFrom!.compareTo(_thisMonth()) <= 0) {
            throw const AppException(ErrorCodes.validationError, 'A new amount can only start from a future month');
          }
          rules
            ..removeWhere((r) => r['effectiveFrom'] == update.effectiveFrom)
            ..add({'effectiveFrom': update.effectiveFrom, 'amount': update.newAmount});
        }
        await _settingsRef.set({
          'contributionRules': rules,
          'dueDay': update.dueDay,
          'lateFee': update.lateFee,
          'graceDays': update.graceDays,
          'allowPartialPayment': update.allowPartial,
        }, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'CONTRIBUTION_SETTINGS_UPDATED', 'settings', 'system',
            'amount ${update.newAmount ?? '-'} from ${update.effectiveFrom ?? '-'}; due day ${update.dueDay}; '
                'late fee ${update.lateFee}; grace ${update.graceDays}; partial ${update.allowPartial}');
      });

  @override
  Future<void> updatePaymentMethod(PaymentMethodUpdate update) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        final number = update.accountNumber?.trim();
        if (update.method.isMobileWallet) {
          if (update.enabled && (number == null || !RegExp(r'^01[3-9]\d{8,9}$').hasMatch(number))) {
            throw const AppException(ErrorCodes.validationError, 'Enter a valid wallet number (01XXXXXXXXX)');
          }
        } else if (update.method == PaymentMethod.bankTransfer && update.enabled && (number == null || number.isEmpty)) {
          throw const AppException(ErrorCodes.validationError, 'Enter the bank account number');
        }
        final charge = update.charge;
        if (charge != null &&
            (charge.fixed < 0 || charge.bps < 0 || charge.bps > 10000 || charge.min < 0 ||
                (charge.max != null && charge.max! < charge.min))) {
          throw const AppException(ErrorCodes.validationError, 'Invalid charge rule');
        }

        final data = await _settingsForUpdate();
        final methods = [
          for (final m in data['paymentMethods'] as List? ?? const []) Map<String, dynamic>.from(m as Map),
        ];
        final idx = methods.indexWhere((m) => m['method'] == update.method.wire);
        final previous = idx >= 0 ? methods[idx] : const <String, dynamic>{};
        final (bn, en) = _instructions(update.method, number, update.walletType);
        final item = <String, dynamic>{
          'method': update.method.wire,
          'enabled': update.enabled,
          'accountNumber': number,
          'accountName': update.accountName,
          'walletType': update.walletType?.wire,
          'proofRequired': update.proofRequired,
          'requiresTransactionId': update.method != PaymentMethod.cash,
          'instructionsBn': bn,
          'instructionsEn': en,
          'charge': charge?.toJson() ?? previous['charge'] ?? PaymentCharge.none.toJson(),
        };
        if (idx >= 0) {
          methods[idx] = item;
        } else {
          methods.add(item);
        }
        await _settingsRef.set({'paymentMethods': methods}, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'PAYMENT_METHOD_UPDATED', 'settings', update.method.wire,
            '${update.method.wire}: ${update.enabled ? 'enabled' : 'disabled'}, number ${number ?? '-'}, '
                'charge ${PaymentCharge.fromJson((item['charge'] as Map).cast<String, dynamic>()).label ?? '0'}');
      });

  @override
  Future<void> updateVisibility(MemberVisibility visibility) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        await _settingsRef.set({'visibility': visibility.toJson()}, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'VISIBILITY_UPDATED', 'settings', 'visibility', visibility.toJson().toString());
      });

  @override
  Future<Paged<AuditLogEntry>> auditLog({String? cursor}) => _run(() async {
        await _require(Permission.viewAudit);
        final snap = await _db.collection('auditLogs').orderBy('at', descending: true).limit(200).get();
        final rows = snap.docs.map((d) {
          final j = d.data();
          return AuditLogEntry(
            id: d.id,
            at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
            actorName: j['actorName'] as String? ?? '-',
            actorRole: UserRole.from(j['actorRole']),
            action: j['action'] as String? ?? '-',
            entity: j['entity'] as String? ?? '-',
            entityId: (j['entityId'] ?? j['memberId'] ?? '-').toString(),
            summary: (j['summary'] ?? j['reason'] ?? '').toString(),
          );
        }).toList();
        return Paged(rows, null);
      });

  // ---------------------------------------------------------------------------
  // Notices (secretary / president)
  // ---------------------------------------------------------------------------

  @override
  Future<int> sendNotice(NoticeRequest request) => _run(() async {
        final actor = await _require(Permission.sendNotices);
        final title = request.title.trim();
        final body = request.body.trim();
        if (title.isEmpty || body.isEmpty) {
          throw const AppException(ErrorCodes.validationError, 'Title and message are required');
        }
        final members = await _uniqueMembers();
        final wanted = request.memberIds?.toSet();
        final targets = [
          for (final m in members)
            if (wanted == null ? m['status'] == MemberStatus.active.wire : wanted.contains(m['id'])) m,
        ];
        if (targets.isEmpty) throw const AppException(ErrorCodes.validationError, 'No member selected');

        final noticeRef = _db.collection('notices').doc();
        final ids = <String>[];
        // A batch holds 500 writes; the society has about 50 members.
        final batch = _db.batch();
        for (final m in targets) {
          final ref = _db.collection('notifications').doc();
          ids.add(ref.id);
          batch.set(ref, {..._notificationDoc(m['id'] as String, 'NOTICE', title, body, null), 'noticeId': noticeRef.id});
        }
        batch.set(noticeRef, {
          'title': title,
          'body': body,
          'audience': wanted == null ? 'ALL' : 'MEMBERS',
          'memberIds': [for (final m in targets) m['id']],
          'recipientCount': targets.length,
          'recipientNames': wanted == null ? const <String>[] : [for (final m in targets.take(20)) m['name'] ?? ''],
          'sentById': actor.id,
          'sentByName': actor.name,
          'sentAt': DateTime.now().toUtc().toIso8601String(),
        });
        await batch.commit();
        await _audit(actor, 'NOTICE_SENT', 'notices', noticeRef.id, '$title → ${targets.length}');
        for (var i = 0; i < ids.length; i += 100) {
          _push({'notificationIds': ids.sublist(i, min(i + 100, ids.length))});
        }
        return targets.length;
      });

  @override
  Future<List<SentNotice>> sentNotices() => _run(() async {
        await _require(Permission.sendNotices);
        final snap = await _db.collection('notices').orderBy('sentAt', descending: true).limit(50).get();
        return [for (final d in snap.docs) SentNotice.fromJson({...d.data(), 'id': d.id})];
      });

  @override
  Future<void> updateReminderSettings(ReminderSettings settings) => _run(() async {
        final actor = await _require(Permission.sendNotices);
        await _settingsRef.set({'reminders': settings.toJson()}, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'REMINDERS_UPDATED', 'settings', 'reminders', settings.toJson().toString());
      });

  // ---------------------------------------------------------------------------
  // Password reset (secretary / president)
  // ---------------------------------------------------------------------------

  /// Firebase only lets a server change another user's password, so on the
  /// free plan a reset gives the member a *new* login with a temporary
  /// password and unlinks the old one (its `users/{uid}` link is deleted, so
  /// the old password no longer opens anything). The member code stays the same.
  @override
  Future<String> resetMemberPassword(String memberId) => _run(() async {
        final actor = await _require(Permission.resetPasswords);
        if (memberId == actor.id) {
          throw const AppException(ErrorCodes.validationError, 'Use "Change password" for your own account');
        }
        final memberRef = _db.collection('members').doc(memberId);
        final snap = await memberRef.get();
        final data = snap.data();
        if (!snap.exists || data == null) throw const AppException(ErrorCodes.notFound, 'Member not found');
        final target = _meFrom(snap);
        if (!canResetPasswordOf(actor.roles, target.roles)) {
          throw const AppException(
              ErrorCodes.permissionDenied, 'Only the president can reset the password of a president or secretary');
        }

        final temp = _temporaryPassword();
        final email = '${target.memberNumber.toLowerCase()}.r${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
            '@members.somiti.app';
        final uid = await _createLogin(email, temp);
        // Same roles as the member document (security rules check this).
        final roles = {...(data['roles'] as List? ?? const []).cast<String>(), UserRole.member.wire}.toList();
        final oldUid = data['authUid'] as String?;

        final batch = _db.batch()
          ..update(memberRef, {'authUid': uid, 'mustChangePassword': true, 'emailLogin': false})
          ..set(_db.collection('users').doc(uid),
              {'memberId': target.id, 'memberNumber': target.memberNumber, 'roles': roles})
          ..set(_db.collection('loginLookup').doc(target.memberNumber),
              {'memberNumber': target.memberNumber, 'email': email});
        if (oldUid != null && oldUid.isNotEmpty && oldUid != uid) {
          batch.delete(_db.collection('users').doc(oldUid));
        }
        await batch.commit();
        await _audit(actor, 'PASSWORD_RESET', 'members', memberId, '${target.memberNumber}: temporary password issued');
        return temp;
      });

  // ---------------------------------------------------------------------------
  // Society savings account & DPS
  // ---------------------------------------------------------------------------

  DocumentReference<Map<String, dynamic>> get _savingsRef => _db.collection('societyAccounts').doc('savings');
  DocumentReference<Map<String, dynamic>> get _dpsRef => _db.collection('dpsAccounts').doc('main');
  CollectionReference<Map<String, dynamic>> get _societyTx => _db.collection('societyTransactions');

  /// Roles that must approve a society transaction, from
  /// `settings/system.approvals.societyTransactions` (president + secretary
  /// unless changed).
  static List<String>? _approverWires(Map<String, dynamic> settings) {
    final raw = (settings['approvals'] as Map?)?['societyTransactions'] as List?;
    return raw?.cast<String>();
  }

  @override
  Future<SocietyFunds> societyFunds() => _run(() async {
        await _require(Permission.viewAdmin);
        final savings = await _savingsRef.get();
        final dps = await _dpsRef.get();
        final settings = await _settingsForUpdate();
        final txSnap = await _societyTx.get();
        final txs = <SocietyTransaction>[];
        for (final d in txSnap.docs) {
          try {
            txs.add(SocietyTransaction.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed society transaction ${d.id}: $e');
          }
        }
        txs.sort((a, b) {
          final byMonth = b.month.compareTo(a.month);
          return byMonth != 0 ? byMonth : b.createdAt.compareTo(a.createdAt);
        });
        final invSnap = await _investments.get();
        final invs = <Investment>[];
        for (final d in invSnap.docs) {
          try {
            invs.add(Investment.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed investment ${d.id}: $e');
          }
        }
        final adjSnap = await _investmentAdjustments.get();
        final adjs = <InvestmentAdjustment>[];
        for (final d in adjSnap.docs) {
          try {
            adjs.add(InvestmentAdjustment.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed adjustment ${d.id}: $e');
          }
        }
        final expSnap = await _expenses.get();
        final expenses = <SocietyExpense>[];
        for (final d in expSnap.docs) {
          try {
            expenses.add(SocietyExpense.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed expense ${d.id}: $e');
          }
        }
        expenses.sort((a, b) => b.date.compareTo(a.date));
        return SocietyFunds(
          expenses: expenses,
          savings: savings.exists ? SavingsAccountConfig.fromJson(savings.data()!) : null,
          dps: dps.exists && dps.data()!.containsKey('startMonth') ? DpsConfig.fromJson(dps.data()!) : null,
          requiredApprovals: (_approverWires(settings) ?? const ['PRESIDENT', 'SECRETARY']).map(UserRole.from).toList(),
          transactions: txs,
          investments: invs,
          investmentAdjustments: adjs,
        );
      });

  /// Payments verified in [month] (Asia/Dhaka), net of the payment charge,
  /// and the savings deposits already recorded against that month.
  @override
  Future<MonthCollection> monthlyCollection(String month) => _run(() async {
        await _require(Permission.viewAdmin);
        final verified =
            await _db.collection('payments').where('status', isEqualTo: SubmissionStatus.verified.wire).get();
        final rows = <CollectedPayment>[];
        for (final d in verified.docs) {
          final p = d.data();
          final at = DateTime.tryParse(p['reviewedAt'] as String? ?? '');
          if (at == null || cycleMonthOf(at) != month) continue;
          rows.add(CollectedPayment(
            memberName: p['memberName'] as String? ?? '-',
            memberNumber: p['memberNumber'] as String? ?? '-',
            reference: p['reference'] as String? ?? d.id,
            method: PaymentMethod.from(p['method']),
            amount: max(0, _money(p['amount']) - _money(p['charge'])),
            lateFee: _money(p['lateFeePaid']),
            verifiedAt: at,
          ));
        }
        rows.sort((a, b) => a.verifiedAt.compareTo(b.verifiedAt));
        final deposits = await _societyTx
            .where('type', isEqualTo: SocietyTxType.savingsDeposit.wire)
            .where('month', isEqualTo: month)
            .get();
        final deposited = deposits.docs
            .where((d) => d.data()['status'] != SocietyTxStatus.rejected.wire)
            .fold(0, (t, d) => t + _money(d.data()['amount']));
        return MonthCollection(month: month, payments: rows, deposited: deposited);
      });

  @override
  Future<void> recordSocietyTransaction(SocietyTransactionRequest r) => _run(() async {
        final actor = await _require(Permission.recordSocietyTransactions);
        if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
        // The savings deposit is exactly what was collected from members that
        // month and not deposited yet — the accountant cannot choose it.
        if (r.type == SocietyTxType.savingsDeposit) {
          final remaining = (await monthlyCollection(r.month)).remaining;
          if (remaining <= 0) {
            throw const AppException(ErrorCodes.validationError, 'Everything collected this month is already deposited');
          }
          if (r.amount != remaining) {
            throw AppException(ErrorCodes.paymentAmountMismatch, 'Deposit must equal the money collected this month',
                {'expected': remaining});
          }
        }
        if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(r.month)) {
          throw const AppException(ErrorCodes.validationError, 'Choose a month');
        }
        final approvers = _approverWires(await _settingsForUpdate());
        if (approvers == null || approvers.isEmpty) {
          throw const AppException(ErrorCodes.settingsNotConfigured, 'settings/system.approvals.societyTransactions');
        }
        if (r.type == SocietyTxType.dpsInstallment || r.type == SocietyTxType.dpsProfit) {
          if (!(await _dpsRef.get()).exists) {
            throw const AppException(ErrorCodes.settingsNotConfigured, 'DPS (Admin → Settings → Savings & DPS)');
          }
        }
        if (r.type == SocietyTxType.dpsInstallment) {
          final same = await _societyTx
              .where('type', isEqualTo: SocietyTxType.dpsInstallment.wire)
              .where('month', isEqualTo: r.month)
              .get();
          if (same.docs.any((d) => d.data()['status'] != SocietyTxStatus.rejected.wire)) {
            throw const AppException(ErrorCodes.validationError, 'The DPS installment for this month is already recorded');
          }
        }

        final ref = _societyTx.doc();
        final proofUrl = await _uploadOrBase64(r.proofFilePath, 'society/${ref.id}.jpg');
        final now = DateTime.now().toUtc().toIso8601String();
        await ref.set({
          'id': ref.id,
          'type': r.type.wire,
          'month': r.month,
          'amount': r.amount,
          'date': r.date.toUtc().toIso8601String(),
          'reference': r.reference?.trim().isEmpty ?? true ? null : r.reference!.trim(),
          'note': r.note?.trim().isEmpty ?? true ? null : r.note!.trim(),
          'proofUrl': proofUrl,
          'status': SocietyTxStatus.pending.wire,
          'createdById': actor.id,
          'createdByName': actor.name,
          'createdAt': now,
          'requiredApprovals': approvers,
          'approvals': <String, dynamic>{},
        });
        await _audit(actor, 'SOCIETY_TX_RECORDED', 'societyTransactions', ref.id,
            '${r.type.wire} ${r.month}: ${r.amount} (awaiting ${approvers.join(' + ')})');

        // Let every approver know.
        final staff = await _db.collection('users').where('roles', arrayContainsAny: approvers).get();
        for (final u in staff.docs) {
          final mid = u.data()['memberId'] as String?;
          if (mid == null || mid == actor.id) continue;
          await _notify(mid, 'SOCIETY_TX_PENDING', 'অনুমোদন প্রয়োজন',
              '${actor.name} ${r.month} মাসের একটি লেনদেন (৳${r.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
        }
      });

  @override
  Future<void> approveSocietyTransaction(String id) => _run(() async {
        final actor = await _require(Permission.approveSocietyTransactions);
        final ref = _societyTx.doc(id);
        final now = DateTime.now().toUtc().toIso8601String();
        late SocietyTransaction tx;
        var completed = false;

        await _db.runTransaction((t) async {
          final snap = await t.get(ref);
          if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Transaction not found');
          tx = SocietyTransaction.fromJson({...snap.data()!, 'id': id});
          if (tx.status != SocietyTxStatus.pending) {
            throw const AppException(ErrorCodes.validationError, 'This transaction is no longer awaiting approval');
          }
          // One approval from any listed role, never the person who recorded it.
          if (tx.createdById == actor.id) {
            throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
          }
          final role = tx.missingApprovals.where(actor.roles.contains).firstOrNull;
          if (role == null) {
            throw const AppException(ErrorCodes.permissionDenied, 'You have already approved, or are not an approver');
          }
          completed = true;
          t.update(ref, {
            'approvals.${role.wire}': {'byId': actor.id, 'byName': actor.name, 'at': now},
            'status': completed ? SocietyTxStatus.approved.wire : SocietyTxStatus.pending.wire,
            if (completed) 'approvedAt': now,
          });
          if (!completed) return;

          // Fully approved: update the totals members can see.
          final isDps = tx.type == SocietyTxType.dpsInstallment;
          t.set(
              _statsRef,
              {
                'savingsBalance': FieldValue.increment(tx.type.savingsSign * tx.amount),
                if (isDps) 'totalDps': FieldValue.increment(tx.amount),
              },
              SetOptions(merge: true));
          if (isDps) {
            t.set(
                _dpsRef,
                {
                  'paidMonths': FieldValue.arrayUnion([tx.month]),
                  'principal': FieldValue.increment(tx.amount),
                  'updatedAt': now,
                },
                SetOptions(merge: true));
          } else if (tx.type == SocietyTxType.dpsProfit) {
            t.set(_dpsRef, {'profit': FieldValue.increment(tx.amount), 'updatedAt': now}, SetOptions(merge: true));
          }
        });

        await _audit(actor, completed ? 'SOCIETY_TX_APPROVED' : 'SOCIETY_TX_SIGNED', 'societyTransactions', id,
            '${tx.type.wire} ${tx.month}: ${tx.amount}${completed ? ' — fully approved' : ''}');
        if (completed) {
          await _notify(tx.createdById, 'SOCIETY_TX_APPROVED', 'লেনদেন অনুমোদিত',
              '${tx.month} মাসের লেনদেন (৳${tx.amount ~/ 100}) অনুমোদন করেছেন ${actor.name}।');
        }
      });

  @override
  Future<void> rejectSocietyTransaction(String id, String reason) => _run(() async {
        final actor = await _require(Permission.approveSocietyTransactions);
        final ref = _societyTx.doc(id);
        final snap = await ref.get();
        if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Transaction not found');
        final tx = SocietyTransaction.fromJson({...snap.data()!, 'id': id});
        if (tx.status != SocietyTxStatus.pending) {
          throw const AppException(ErrorCodes.validationError, 'This transaction is no longer awaiting approval');
        }
        if (!tx.requiredApprovals.any(actor.roles.contains)) {
          throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
        }
        await ref.update({
          'status': SocietyTxStatus.rejected.wire,
          'rejectReason': reason,
          'rejectedById': actor.id,
          'rejectedByName': actor.name,
          'rejectedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'SOCIETY_TX_REJECTED', 'societyTransactions', id, '${tx.type.wire} ${tx.month}: $reason');
        await _notify(tx.createdById, 'SOCIETY_TX_REJECTED', 'লেনদেন প্রত্যাখ্যাত',
            '${tx.month} মাসের লেনদেন (৳${tx.amount ~/ 100}) প্রত্যাখ্যাত: $reason');
      });

  @override
  Future<void> updateSavingsAccount(SavingsAccountConfig c) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        if (c.bankName.trim().isEmpty || c.accountNumber.trim().isEmpty) {
          throw const AppException(ErrorCodes.validationError, 'Enter the bank name and account number');
        }
        final old = await _savingsRef.get();
        final oldOpening = _money(old.data()?['openingBalance']);
        await _savingsRef.set({...c.toJson(), 'updatedAt': DateTime.now().toUtc().toIso8601String()});
        if (c.openingBalance != oldOpening) {
          await _statsRef.set({'savingsBalance': FieldValue.increment(c.openingBalance - oldOpening)},
              SetOptions(merge: true));
        }
        await _audit(actor, 'SAVINGS_ACCOUNT_UPDATED', 'societyAccounts', 'savings',
            '${c.bankName} ${c.accountNumber}, opening ${c.openingBalance}');
      });

  @override
  Future<void> updateDpsConfig(DpsConfig c) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        if (c.monthlyInstallment <= 0 || c.durationMonths <= 0 || c.durationMonths > 240) {
          throw const AppException(ErrorCodes.validationError, 'Enter the installment and duration');
        }
        if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(c.startMonth) || c.profitRateBps < 0 || c.profitRateBps > 10000) {
          throw const AppException(ErrorCodes.validationError, 'Invalid start month or profit rate');
        }
        await _dpsRef.set({
          ...c.toJson(),
          'status': 'ACTIVE',
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        }, SetOptions(merge: true));
        await _audit(actor, 'DPS_CONFIG_UPDATED', 'dpsAccounts', 'main',
            '${c.name}: ${c.monthlyInstallment}/month × ${c.durationMonths} from ${c.startMonth}, ${c.profitRateBps} bps');
      });

  @override
  Future<void> updateTransactionApprovers(List<UserRole> roles) => _run(() async {
        final actor = await _require(Permission.manageSettings);
        final wires = {for (final r in roles) if (r != UserRole.member) r.wire}.toList();
        if (wires.isEmpty) throw const AppException(ErrorCodes.validationError, 'Choose at least one approver');
        await _settingsRef.set({
          'approvals': {'societyTransactions': wires},
        }, SetOptions(merge: true));
        _invalidateSettings();
        await _audit(actor, 'APPROVERS_UPDATED', 'settings', 'approvals', wires.join(' + '));
      });

  // ---------------------------------------------------------------------------
  // Investments from total savings
  // ---------------------------------------------------------------------------

  CollectionReference<Map<String, dynamic>> get _investments => _db.collection('investments');
  CollectionReference<Map<String, dynamic>> get _investmentAdjustments => _db.collection('investmentAdjustments');

  @override
  Future<List<Investment>> investments() => _run(() async {
        await _require(Permission.viewAdmin);
        final snap = await _investments.orderBy('createdAt', descending: true).limit(200).get();
        final out = <Investment>[];
        for (final d in snap.docs) {
          try {
            out.add(Investment.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed investment ${d.id}: $e');
          }
        }
        return out;
      });

  @override
  Future<void> recordInvestment(InvestmentRequest request) => _run(() async {
        final actor = await _require(Permission.recordInvestments);
        if (request.name.trim().isEmpty) {
          throw const AppException(ErrorCodes.validationError, 'Give the investment a name');
        }
        if (request.principalAmount <= 0) {
          throw const AppException(ErrorCodes.validationError, 'Principal must be greater than zero');
        }
        if (!request.maturityDate.isAfter(request.startDate)) {
          throw const AppException(ErrorCodes.validationError, 'Maturity date must be after the start date');
        }
        if (request.expectedRateBps != null &&
            (request.expectedRateBps! < 0 || request.expectedRateBps! > 10000)) {
          throw const AppException(ErrorCodes.validationError, 'Profit rate must be between 0% and 100%');
        }
        // The president or the secretary: one approval is enough.
        final approvers = [for (final r in investmentApprovers) r.wire];

        final ref = _investments.doc();
        final proofUrl = await _uploadOrBase64(request.proofFilePath, 'investments/${ref.id}.jpg');
        final now = DateTime.now().toUtc().toIso8601String();
        await ref.set({
          'id': ref.id,
          'name': request.name.trim(),
          'type': request.type.wire,
          'provider': request.provider.trim(),
          'accountNumber': request.accountNumber.trim(),
          'principalAmount': request.principalAmount,
          'startDate': request.startDate.toUtc().toIso8601String(),
          'maturityDate': request.maturityDate.toUtc().toIso8601String(),
          if (request.expectedRateBps != null) 'expectedRateBps': request.expectedRateBps,
          if (request.expectedMaturityAmount != null)
            'expectedMaturityAmount': request.expectedMaturityAmount,
          'reference': request.reference?.trim().isEmpty ?? true ? null : request.reference!.trim(),
          'note': request.note?.trim().isEmpty ?? true ? null : request.note!.trim(),
          'proofUrl': proofUrl,
          'status': InvestmentStatus.pending.wire,
          'createdById': actor.id,
          'createdByName': actor.name,
          'createdAt': now,
          'requiredApprovals': approvers,
          'approvals': <String, dynamic>{},
        });
        await _audit(actor, 'INVESTMENT_RECORDED', 'investments', ref.id,
            '${request.name}: ৳${request.principalAmount ~/ 100} (awaiting ${approvers.join(' or ')})');

        final staff = await _db.collection('users').where('roles', arrayContainsAny: approvers).get();
        for (final u in staff.docs) {
          final mid = u.data()['memberId'] as String?;
          if (mid == null || mid == actor.id) continue;
          await _notify(mid, 'INVESTMENT_PENDING', 'অনুমোদন প্রয়োজন',
              '${actor.name} একটি বিনিয়োগ (৳${request.principalAmount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
        }
      });

  @override
  Future<void> approveInvestment(String id) => _run(() async {
        final actor = await _require(Permission.approveInvestments);
        final ref = _investments.doc(id);
        final now = DateTime.now().toUtc().toIso8601String();
        late Investment tx;

        // One approval, from the president or the secretary, activates it.
        await _db.runTransaction((t) async {
          final snap = await t.get(ref);
          if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Investment not found');
          tx = Investment.fromJson({...snap.data()!, 'id': id});
          if (tx.status != InvestmentStatus.pending) {
            throw const AppException(ErrorCodes.validationError, 'This investment is not awaiting approval');
          }
          if (tx.createdById == actor.id) {
            throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own request');
          }
          final role = tx.missingApprovals.where(actor.roles.contains).firstOrNull;
          if (role == null) {
            throw const AppException(ErrorCodes.permissionDenied, 'Only the president or the secretary can approve');
          }
          t.update(ref, {
            'approvals.${role.wire}': {'byId': actor.id, 'byName': actor.name, 'at': now},
            'status': InvestmentStatus.active.wire,
          });
          t.set(_statsRef, {
            'savingsBalance': FieldValue.increment(-tx.principalAmount),
            'totalInvestments': FieldValue.increment(tx.principalAmount),
          }, SetOptions(merge: true));
        });

        await _audit(actor, 'INVESTMENT_APPROVED', 'investments', id, tx.name);
        await _notify(tx.createdById, 'INVESTMENT_APPROVED', 'বিনিয়োগ অনুমোদিত',
            '${tx.name} (৳${tx.principalAmount ~/ 100}) অনুমোদন করেছেন ${actor.name}।');
      });

  @override
  Future<void> rejectInvestment(String id, String reason) => _run(() async {
        final actor = await _require(Permission.approveInvestments);
        final ref = _investments.doc(id);
        final snap = await ref.get();
        if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Investment not found');
        final tx = Investment.fromJson({...snap.data()!, 'id': id});
        if (tx.status != InvestmentStatus.pending) {
          throw const AppException(ErrorCodes.validationError, 'This investment is not awaiting approval');
        }
        if (!tx.requiredApprovals.any(actor.roles.contains)) {
          throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
        }
        await ref.update({
          'status': InvestmentStatus.rejected.wire,
          'rejectReason': reason.trim(),
          'rejectedById': actor.id,
          'rejectedByName': actor.name,
          'rejectedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'INVESTMENT_REJECTED', 'investments', id, '${tx.name}: $reason');
        await _notify(tx.createdById, 'INVESTMENT_REJECTED', 'বিনিয়োগ প্রত্যাখ্যাত',
            '${tx.name} (৳${tx.principalAmount ~/ 100}) প্রত্যাখ্যাত: $reason');
      });

  @override
  Future<List<InvestmentAdjustment>> investmentAdjustments(String investmentId) => _run(() async {
        await _require(Permission.viewAdmin);
        final snap = await _investmentAdjustments
            .where('investmentId', isEqualTo: investmentId)
            .orderBy('createdAt', descending: true)
            .limit(200)
            .get();
        final out = <InvestmentAdjustment>[];
        for (final d in snap.docs) {
          try {
            out.add(InvestmentAdjustment.fromJson({...d.data(), 'id': d.id}));
          } catch (e) {
            debugPrint('Skipping malformed investment adjustment ${d.id}: $e');
          }
        }
        return out;
      });

  @override
  /// The accountant, the president or the secretary records what an approved
  /// investment returns. Each entry waits for one approval (president or
  /// secretary, not the person who recorded it) before it counts. A final
  /// settlement closes the investment when it is approved.
  Future<void> recordInvestmentAdjustment(InvestmentAdjustmentRequest request) => _run(() async {
        final actor = await _require(Permission.recordInvestmentEntries);
        final invest = await _investments.doc(request.investmentId).get();
        if (!invest.exists) throw const AppException(ErrorCodes.notFound, 'Investment not found');
        final inv = Investment.fromJson({...invest.data()!, 'id': invest.id});
        if (inv.status != InvestmentStatus.active) {
          throw const AppException(ErrorCodes.validationError, 'Entries can only be added to an active investment');
        }
        if (request.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
        if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(request.month)) {
          throw const AppException(ErrorCodes.validationError, 'Choose a month');
        }
        final approvers = [for (final r in investmentApprovers) r.wire];

        final ref = _investmentAdjustments.doc();
        final proofUrl = await _uploadOrBase64(request.proofFilePath, 'investments/${ref.id}.jpg');
        final now = DateTime.now().toUtc().toIso8601String();
        await ref.set({
          'id': ref.id,
          'investmentId': request.investmentId,
          'type': request.type.wire,
          'amount': request.amount,
          'month': request.month,
          'date': request.date.toUtc().toIso8601String(),
          'reference': request.reference?.trim().isEmpty ?? true ? null : request.reference!.trim(),
          'note': request.note?.trim().isEmpty ?? true ? null : request.note!.trim(),
          'proofUrl': proofUrl,
          'status': InvestmentAdjustmentStatus.pending.wire,
          'createdById': actor.id,
          'createdByName': actor.name,
          'createdAt': now,
          'requiredApprovals': approvers,
          'approvals': <String, dynamic>{},
        });
        await _audit(actor, 'INVESTMENT_ADJUSTMENT_RECORDED', 'investmentAdjustments', ref.id,
            '${inv.name}: ${request.type.wire} ${request.month} ৳${request.amount ~/ 100} (awaiting ${approvers.join(' or ')})');

        final leaders = await _db.collection('users').where('roles', arrayContainsAny: approvers).get();
        for (final u in leaders.docs) {
          final mid = u.data()['memberId'] as String?;
          if (mid == null || mid == actor.id) continue;
          await _notify(mid, 'INVESTMENT_ADJUSTMENT_PENDING', 'অনুমোদন প্রয়োজন',
              '${actor.name} ${inv.name}-এ একটি এন্ট্রি (৳${request.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
        }
      });

  @override
  Future<void> approveInvestmentAdjustment(String id) => _run(() async {
        final actor = await _require(Permission.approveInvestments);
        final ref = _investmentAdjustments.doc(id);
        final now = DateTime.now().toUtc().toIso8601String();
        late InvestmentAdjustment tx;
        late String invName;

        await _db.runTransaction((t) async {
          final snap = await t.get(ref);
          if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Adjustment not found');
          tx = InvestmentAdjustment.fromJson({...snap.data()!, 'id': id});
          if (tx.status != InvestmentAdjustmentStatus.pending) {
            throw const AppException(ErrorCodes.validationError, 'This entry is no longer awaiting approval');
          }
          if (tx.createdById == actor.id) {
            throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
          }
          final role = tx.missingApprovals.where(actor.roles.contains).firstOrNull;
          if (role == null) {
            throw const AppException(ErrorCodes.permissionDenied, 'Only the president or the secretary can approve');
          }
          final invRef = _investments.doc(tx.investmentId);
          final invSnap = await t.get(invRef);
          if (!invSnap.exists) throw const AppException(ErrorCodes.notFound, 'Investment not found');
          final inv = Investment.fromJson({...invSnap.data()!, 'id': invSnap.id});
          invName = inv.name;
          if (inv.status != InvestmentStatus.active) {
            throw const AppException(ErrorCodes.validationError, 'This investment is already closed');
          }

          t.update(ref, {
            'approvals.${role.wire}': {'byId': actor.id, 'byName': actor.name, 'at': now},
            'status': InvestmentAdjustmentStatus.approved.wire,
          });
          final stats = <String, dynamic>{'updatedAt': now};
          if (tx.type.savingsSign != 0) {
            stats['savingsBalance'] = FieldValue.increment(tx.type.savingsSign * tx.amount);
          }
          if (tx.type == InvestmentAdjustmentType.profitBenefit ||
              tx.type == InvestmentAdjustmentType.profitReinvested) {
            stats['totalInvestmentProfits'] = FieldValue.increment(tx.amount);
          }
          if (tx.type == InvestmentAdjustmentType.maturitySettlement) {
            // The final settlement closes the investment.
            t.update(invRef, {'status': InvestmentStatus.matured.wire, 'closedByAdjustmentId': id, 'closedAt': now});
            stats['totalInvestments'] = FieldValue.increment(-inv.principalAmount);
          }
          t.set(_statsRef, stats, SetOptions(merge: true));
        });

        final closes = tx.type == InvestmentAdjustmentType.maturitySettlement;
        await _audit(actor, closes ? 'INVESTMENT_CLOSED' : 'INVESTMENT_ADJUSTMENT_APPROVED', 'investmentAdjustments', id,
            '$invName: ${tx.type.wire} ${tx.month} ৳${tx.amount ~/ 100}');
        await _notify(tx.createdById, 'INVESTMENT_ADJUSTMENT_APPROVED',
            closes ? 'চূড়ান্ত নিষ্পত্তি অনুমোদিত, বিনিয়োগ বন্ধ' : 'বিনিয়োগের এন্ট্রি অনুমোদিত',
            '$invName: ৳${tx.amount ~/ 100} অনুমোদন করেছেন ${actor.name}।');
      });

  @override
  Future<void> rejectInvestmentAdjustment(String id, String reason) => _run(() async {
        final actor = await _require(Permission.approveInvestments);
        final ref = _investmentAdjustments.doc(id);
        final snap = await ref.get();
        if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Adjustment not found');
        final tx = InvestmentAdjustment.fromJson({...snap.data()!, 'id': id});
        if (tx.status != InvestmentAdjustmentStatus.pending) {
          throw const AppException(ErrorCodes.validationError, 'This adjustment is no longer awaiting approval');
        }
        if (!tx.requiredApprovals.any(actor.roles.contains)) {
          throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
        }
        await ref.update({
          'status': InvestmentAdjustmentStatus.rejected.wire,
          'rejectReason': reason.trim(),
          'rejectedById': actor.id,
          'rejectedByName': actor.name,
          'rejectedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'INVESTMENT_ADJUSTMENT_REJECTED', 'investmentAdjustments', id, '${tx.type.wire}: $reason');
        await _notify(tx.createdById, 'INVESTMENT_ADJUSTMENT_REJECTED', 'পরিবর্তন প্রত্যাখ্যাত',
            '${tx.type.wire} ${tx.month} প্রত্যাখ্যাত: $reason');
      });

  // ---------------------------------------------------------------------------
  // Society expenses — expenses/{id}
  // ---------------------------------------------------------------------------

  CollectionReference<Map<String, dynamic>> get _expenses => _db.collection('expenses');

  @override
  Future<void> recordExpense(SocietyExpenseRequest r) => _run(() async {
        final actor = await _require(Permission.recordExpenses);
        if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
        if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(r.month)) {
          throw const AppException(ErrorCodes.validationError, 'Choose a month');
        }
        final approvers = [for (final x in investmentApprovers) x.wire];
        final ref = _expenses.doc();
        final proofUrl = await _uploadOrBase64(r.proofFilePath, 'expenses/${ref.id}.jpg');
        final now = DateTime.now().toUtc().toIso8601String();
        String? clean(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
        await ref.set({
          'id': ref.id,
          'head': r.head.wire,
          'amount': r.amount,
          'month': r.month,
          'date': r.date.toUtc().toIso8601String(),
          'description': clean(r.description),
          'reference': clean(r.reference),
          'proofUrl': proofUrl,
          'status': SocietyTxStatus.pending.wire,
          'createdById': actor.id,
          'createdByName': actor.name,
          'createdAt': now,
          'requiredApprovals': approvers,
          'approvals': <String, dynamic>{},
        });
        await _audit(actor, 'EXPENSE_RECORDED', 'expenses', ref.id,
            '${r.head.wire} ${r.month}: ৳${r.amount ~/ 100} (awaiting ${approvers.join(' or ')})');
        final leaders = await _db.collection('users').where('roles', arrayContainsAny: approvers).get();
        for (final u in leaders.docs) {
          final mid = u.data()['memberId'] as String?;
          if (mid == null || mid == actor.id) continue;
          await _notify(mid, 'EXPENSE_PENDING', 'খরচ অনুমোদন প্রয়োজন',
              '${actor.name} একটি খরচ (৳${r.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
        }
      });

  @override
  Future<void> approveExpense(String id) => _run(() async {
        final actor = await _require(Permission.approveExpenses);
        final ref = _expenses.doc(id);
        final now = DateTime.now().toUtc().toIso8601String();
        late SocietyExpense e;
        await _db.runTransaction((t) async {
          final snap = await t.get(ref);
          if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Expense not found');
          e = SocietyExpense.fromJson({...snap.data()!, 'id': id});
          if (e.status != SocietyTxStatus.pending) {
            throw const AppException(ErrorCodes.validationError, 'This expense is no longer awaiting approval');
          }
          if (e.createdById == actor.id) {
            throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
          }
          final role = e.missingApprovals.where(actor.roles.contains).firstOrNull;
          if (role == null) {
            throw const AppException(ErrorCodes.permissionDenied, 'Only the president or the secretary can approve');
          }
          t.update(ref, {
            'approvals.${role.wire}': {'byId': actor.id, 'byName': actor.name, 'at': now},
            'status': SocietyTxStatus.approved.wire,
          });
          t.set(_statsRef, {'savingsBalance': FieldValue.increment(-e.amount), 'totalExpenses': FieldValue.increment(e.amount)},
              SetOptions(merge: true));
        });
        await _audit(actor, 'EXPENSE_APPROVED', 'expenses', id, '${e.head.wire} ${e.month}: ৳${e.amount ~/ 100}');
        await _notify(e.createdById, 'EXPENSE_APPROVED', 'খরচ অনুমোদিত', '৳${e.amount ~/ 100} অনুমোদন করেছেন ${actor.name}।');
      });

  @override
  Future<void> rejectExpense(String id, String reason) => _run(() async {
        final actor = await _require(Permission.approveExpenses);
        final ref = _expenses.doc(id);
        final snap = await ref.get();
        if (!snap.exists) throw const AppException(ErrorCodes.notFound, 'Expense not found');
        final e = SocietyExpense.fromJson({...snap.data()!, 'id': id});
        if (e.status != SocietyTxStatus.pending) {
          throw const AppException(ErrorCodes.validationError, 'This expense is no longer awaiting approval');
        }
        await ref.update({
          'status': SocietyTxStatus.rejected.wire,
          'rejectReason': reason.trim(),
          'rejectedById': actor.id,
          'rejectedByName': actor.name,
          'rejectedAt': DateTime.now().toUtc().toIso8601String(),
        });
        await _audit(actor, 'EXPENSE_REJECTED', 'expenses', id, '${e.head.wire}: $reason');
        await _notify(e.createdById, 'EXPENSE_REJECTED', 'খরচ প্রত্যাখ্যাত', '৳${e.amount ~/ 100}: $reason');
      });

  static DpsScheme _schemeFrom(String id, Map<String, dynamic> d) {
    final c = DpsConfig.fromJson(d);
    final paid = (d['paidMonths'] as List? ?? const []).cast<String>().toList()..sort();
    DateTime monthStart(String ym) {
      final p = ym.split('-');
      return DateTime.utc(int.parse(p[0]), int.parse(p[1]));
    }

    final n = c.accountNumber;
    return DpsScheme(
      id: id,
      name: c.name,
      provider: c.bankName,
      referenceMasked: n.length <= 4 ? n : '••••${n.substring(n.length - 4)}',
      installmentAmount: c.monthlyInstallment,
      frequency: 'MONTHLY',
      startDate: monthStart(c.startMonth),
      maturityDate: monthStart(c.maturityMonth),
      expectedRateBps: c.profitRateBps,
      status: d['status'] as String? ?? 'ACTIVE',
      principal: _money(d['principal']),
      profit: _money(d['profit']),
      expectedMaturityAmount: c.estimatedMaturityAmount,
      installmentsPaid: paid.length,
      totalInstallments: c.durationMonths,
      months: c.months,
      paidMonths: paid,
    );
  }

  /// Payment steps shown to members, generated from the configured number and
  /// wallet type so the president never edits free text.
  static (List<String>, List<String>) _instructions(PaymentMethod method, String? number, WalletType? walletType) {
    final n = number ?? '';
    switch (method) {
      case PaymentMethod.cash:
        return (
          ['অ্যাকাউন্ট্যান্টের কাছে নগদ টাকা জমা দিন', 'রসিদ নম্বর থাকলে লিখুন'],
          ['Hand the cash to the Accountant', 'Enter the receipt number if you have one'],
        );
      case PaymentMethod.bankTransfer:
        return (
          ['সমিতির ব্যাংক হিসাব $n-এ টাকা জমা/ট্রান্সফার করুন', 'ব্যাংকের রেফারেন্স নম্বর লিখুন', 'জমার রসিদের ছবি সংযুক্ত করুন'],
          ['Deposit or transfer to the society bank account $n', 'Enter the bank reference number', 'Attach a photo of the deposit slip'],
        );
      case PaymentMethod.bkash || PaymentMethod.nagad || PaymentMethod.rocket:
        final (nameBn, nameEn) = switch (method) {
          PaymentMethod.bkash => ('বিকাশ', 'bKash'),
          PaymentMethod.nagad => ('নগদ', 'Nagad'),
          _ => ('রকেট', 'Rocket'),
        };
        final dialBn = method == PaymentMethod.rocket ? ' (অথবা *322# ডায়াল করুন)' : '';
        final dialEn = method == PaymentMethod.rocket ? ' (or dial *322#)' : '';
        if (walletType == WalletType.merchant) {
          return (
            [
              '$nameBn অ্যাপ খুলুন$dialBn',
              '"পেমেন্ট" নির্বাচন করে মার্চেন্ট নম্বর $n দিন',
              'মোট পরিশোধযোগ্য টাকা লিখুন ও পিন দিয়ে নিশ্চিত করুন',
              'মেসেজে পাওয়া ট্রানজেকশন আইডি (TrxID) নিচে লিখে জমা দিন',
            ],
            [
              'Open the $nameEn app$dialEn',
              'Choose "Payment" and enter merchant number $n',
              'Enter the total payable amount and confirm with your PIN',
              'Enter the Transaction ID (TrxID) from the SMS below and submit',
            ],
          );
        }
        return (
          [
            'যেকোনো $nameBn এজেন্টের কাছে গিয়ে পার্সোনাল নম্বর $n-এ "ক্যাশ ইন" করুন',
            'অথবা নিজের $nameBn অ্যাপ থেকে এই নম্বরে "সেন্ড মানি" করুন$dialBn',
            'মোট পরিশোধযোগ্য টাকাই পাঠান',
            'মেসেজে পাওয়া ট্রানজেকশন আইডি (TrxID) নিচে লিখে জমা দিন',
          ],
          [
            'At any $nameEn agent, "Cash In" to personal number $n',
            'Or "Send Money" to this number from your own $nameEn app$dialEn',
            'Send exactly the total payable amount',
            'Enter the Transaction ID (TrxID) from the SMS below and submit',
          ],
        );
    }
  }
}

/// Validated view of `settings/system`. Missing required fields raise
/// [ErrorCodes.settingsNotConfigured] naming the field, instead of silently
/// using a built-in value.
class _SystemSettings {
  final OrgInfo org;
  final List<ContributionRuleVersion> rules;
  final int dueDay;
  final int lateFee;
  final int graceDays;
  final bool allowPartialPayment;
  final List<PaymentMethodConfig> paymentMethods;
  final MemberVisibility visibility;

  /// No dues are generated for months before this (YYYY-MM), so members
  /// who joined before the app started are not charged arrears.
  final String? duesStartMonth;

  final ReminderSettings reminders;

  /// URL of the push sender (apps/push on Vercel); no push without it.
  final String? pushEndpoint;

  const _SystemSettings({
    required this.org,
    required this.rules,
    required this.dueDay,
    required this.lateFee,
    required this.graceDays,
    required this.allowPartialPayment,
    required this.paymentMethods,
    required this.visibility,
    this.duesStartMonth,
    this.reminders = const ReminderSettings(),
    this.pushEndpoint,
  });

  static Never _missing(String field) => throw AppException(ErrorCodes.settingsNotConfigured, 'settings/system.$field');

  static T _req<T>(Map<String, dynamic> d, String field) {
    final v = d[field];
    if (v is! T) _missing(field);
    return v;
  }

  static List<ContributionRuleVersion> parseRules(Object? raw) => [
        for (final r in raw as List? ?? const [])
          ContributionRuleVersion.fromJson(Map<String, dynamic>.from(r as Map)),
      ];

  static int? ruleFor(List<ContributionRuleVersion> rules, String month) {
    ContributionRuleVersion? match;
    for (final r in rules) {
      if (r.effectiveFrom.compareTo(month) <= 0 &&
          (match == null || r.effectiveFrom.compareTo(match.effectiveFrom) > 0)) {
        match = r;
      }
    }
    return match?.amount;
  }

  factory _SystemSettings.parse(Map<String, dynamic> d) {
    final org = _req<Map>(d, 'org').cast<String, dynamic>();
    if (org['name'] is! String || (org['name'] as String).trim().isEmpty) _missing('org.name');
    final rules = parseRules(_req<List>(d, 'contributionRules'));
    if (rules.isEmpty) _missing('contributionRules');
    final methods = [
      for (final m in _req<List>(d, 'paymentMethods')) PaymentMethodConfig.fromJson(Map<String, dynamic>.from(m as Map)),
    ];
    return _SystemSettings(
      org: OrgInfo.fromJson(org),
      rules: rules,
      dueDay: _req<num>(d, 'dueDay').toInt(),
      lateFee: _req<num>(d, 'lateFee').toInt(),
      graceDays: _req<num>(d, 'graceDays').toInt(),
      allowPartialPayment: _req<bool>(d, 'allowPartialPayment'),
      paymentMethods: methods,
      visibility: d['visibility'] is Map
          ? MemberVisibility.fromJson((d['visibility'] as Map).cast<String, dynamic>())
          : const MemberVisibility(),
      duesStartMonth: d['duesStartMonth'] as String?,
      reminders: d['reminders'] is Map
          ? ReminderSettings.fromJson((d['reminders'] as Map).cast<String, dynamic>())
          : const ReminderSettings(),
      pushEndpoint: switch (d['pushEndpoint']) {
        final String url when url.startsWith('https://') => url,
        _ => null,
      },
    );
  }

  /// Contribution in force for [month]; never the latest rule by default.
  int contributionFor(String month) => ruleFor(rules, month) ?? _missing('contributionRules (none for $month)');

  PaymentMethodConfig? method(PaymentMethod m) => paymentMethods.where((c) => c.method == m).firstOrNull;

  PublicSettings toPublic() => PublicSettings(
        org: org,
        paymentMethods: paymentMethods,
        allowPartialPayment: allowPartialPayment,
        dueDay: dueDay,
        lateFee: lateFee,
        graceDays: graceDays,
        visibility: visibility,
        reminders: reminders,
      );
}
