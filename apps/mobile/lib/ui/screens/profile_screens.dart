import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/config.dart';
import '../../core/dates.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/phone.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../admin/admin_members.dart' show NomineeCard;
import '../widgets/common.dart';
import '../widgets/images.dart';

/// Picks a photo and checks type/size on the device; the server re-checks.
Future<XFile?> pickPhoto(BuildContext context) async {
  final s = S.of(context);
  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 75);
  if (file == null) return null;
  final ext = file.name.split('.').last.toLowerCase();
  if (!AppConfig.allowedProofExtensions.contains(ext)) {
    if (context.mounted) showError(context, AppException(ErrorCodes.validationError, s.screenshotBadType));
    return null;
  }
  if (await file.length() > AppConfig.maxProofBytes) {
    if (context.mounted) showError(context, AppException(ErrorCodes.validationError, s.screenshotTooLarge));
    return null;
  }
  return file;
}

// ---------------------------------------------------------------------------
// Profile
// ---------------------------------------------------------------------------

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _changePhoto(BuildContext context, WidgetRef ref) async {
    final file = await pickPhoto(context);
    if (file == null) return;
    try {
      await ref.read(repositoryProvider).uploadProfilePhoto(file.path);
      ref.invalidate(meProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _editContact(BuildContext context, WidgetRef ref, Me me) async {
    final s = S.of(context);
    final email = TextEditingController(text: me.email ?? '');
    final address = TextEditingController(text: me.address ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.editProfile),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: s.email)),
          const SizedBox(height: 12),
          TextField(controller: address, maxLines: 2, decoration: InputDecoration(labelText: s.address)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(s.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(s.save),
          ),
        ],
      ),
    );
    if (save == true) {
      try {
        await ref.read(repositoryProvider).updateProfile(email: email.text, address: address.text);
        ref.invalidate(meProvider);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }
    email.dispose();
    address.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.profile)),
      body: AsyncView<Me>(
        value: ref.watch(meProvider),
        onRetry: () => ref.invalidate(meProvider),
        builder: (me) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Center(
                child: Stack(children: [
                  MemberAvatar(name: me.name, photoUrl: me.photoUrl, radius: 52),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IconButton.filled(
                      tooltip: s.changePhoto,
                      icon: const Icon(Icons.photo_camera_outlined, size: 20),
                      onPressed: () => _changePhoto(context, ref),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              Text(me.name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(me.memberNumber, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
                for (final r in me.roles) StatusChip(label: s.role(r), color: AppColors.info),
              ]),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    InfoRow(s.phone, me.phone),
                    InfoRow(s.email, me.email ?? '—'),
                    InfoRow(s.address, me.address ?? '—'),
                    if (me.nid != null) InfoRow(s.nid, me.nid!),
                    InfoRow(s.memberSince, formatDate(me.joinedAt, s.locale)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.lock_outline, size: 18),
                          label: Text(s.changePassword),
                          onPressed: () => context.push('/change-password'),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(s.edit),
                          onPressed: () => _editContact(context, ref, me),
                        ),
                      ],
                    ),
                  ]),
                ),
              ),
              SectionHeader(s.nominee),
              NomineeCard(nominee: me.nominee, onEdit: () => context.push('/profile/nominee')),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Nominee form (shared by profile and the application form)
// ---------------------------------------------------------------------------

class NomineeFields extends StatefulWidget {
  final Nominee? initial;
  final ValueChanged<Nominee?> onChanged;
  const NomineeFields({super.key, this.initial, required this.onChanged});

  @override
  State<NomineeFields> createState() => _NomineeFieldsState();
}

class _NomineeFieldsState extends State<NomineeFields> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _phone = TextEditingController(text: widget.initial?.phone ?? '');
  late final _nid = TextEditingController(text: widget.initial?.nid ?? '');
  late String? _relation = widget.initial?.relation;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _nid.dispose();
    super.dispose();
  }

  void _emit() {
    final name = _name.text.trim();
    if (name.isEmpty || _relation == null) return widget.onChanged(null);
    widget.onChanged(Nominee(
      name: name,
      relation: _relation!,
      phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      nid: _nid.text.trim().isEmpty ? null : _nid.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final relations = [...s.relations, if (_relation != null && !s.relations.contains(_relation)) _relation!];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(
        controller: _name,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: s.fullName, prefixIcon: const Icon(Icons.person_outline)),
        validator: (v) => (v ?? '').trim().isEmpty ? s.nameRequired : null,
        onChanged: (_) => _emit(),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _relation,
        decoration: InputDecoration(labelText: s.relation, prefixIcon: const Icon(Icons.family_restroom)),
        items: [for (final r in relations) DropdownMenuItem(value: r, child: Text(r))],
        validator: (v) => v == null ? s.fieldRequired : null,
        onChanged: (v) {
          setState(() => _relation = v);
          _emit();
        },
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(
            labelText: '${s.phone} (${s.optional})', hintText: '01XXXXXXXXX', prefixIcon: const Icon(Icons.phone_outlined)),
        validator: (v) => (v ?? '').trim().isEmpty || normalizeBdPhone(v!) != null ? null : s.invalidPhone,
        onChanged: (_) => _emit(),
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _nid,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: '${s.nid} (${s.optional})', prefixIcon: const Icon(Icons.badge_outlined)),
        onChanged: (_) => _emit(),
      ),
    ]);
  }
}

class NomineeScreen extends ConsumerStatefulWidget {
  const NomineeScreen({super.key});

  @override
  ConsumerState<NomineeScreen> createState() => _NomineeScreenState();
}

class _NomineeScreenState extends ConsumerState<NomineeScreen> {
  final _form = GlobalKey<FormState>();
  Nominee? _value;
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _value == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).saveNominee(_value!);
      ref.invalidate(meProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).saved)));
        context.pop();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final current = ref.watch(meProvider).valueOrNull?.nominee;
    _value ??= current;
    return Scaffold(
      appBar: AppBar(title: Text(current == null ? s.addNominee : s.editNominee)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              NomineeFields(initial: current, onChanged: (n) => _value = n),
              const SizedBox(height: 24),
              FilledButton(onPressed: _busy ? null : _save, child: Text(s.save)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Membership application (public)
// ---------------------------------------------------------------------------

class ApplicationScreen extends ConsumerStatefulWidget {
  const ApplicationScreen({super.key});

  @override
  ConsumerState<ApplicationScreen> createState() => _ApplicationScreenState();
}

class _ApplicationScreenState extends ConsumerState<ApplicationScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _nid = TextEditingController();
  final _address = TextEditingController();
  DateTime? _dob;
  int _accounts = 1;
  Nominee? _nominee;
  XFile? _photo;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _nid, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 30),
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year - 18, now.month, now.day),
    );
    if (picked != null) setState(() => _dob = DateTime.utc(picked.year, picked.month, picked.day, 6));
  }

  Future<void> _submit() async {
    final s = S.of(context);
    if (!_form.currentState!.validate() || _nominee == null) return;
    setState(() => _busy = true);
    try {
      final app = await ref.read(repositoryProvider).submitApplication(ApplicationRequest(
            name: _name.text.trim(),
            phone: normalizeBdPhone(_phone.text)!,
            email: _email.text.trim().isEmpty ? null : _email.text.trim(),
            nid: _nid.text.trim(),
            dateOfBirth: _dob,
            address: _address.text.trim(),
            accounts: _accounts,
            nominee: _nominee!,
            photoPath: _photo?.path,
          ));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: AppColors.success, size: 48),
          content: Text(s.applicationSubmitted(app.reference), textAlign: TextAlign.center),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.ok))],
        ),
      );
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.applyForMembership)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Center(
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () async {
                    final f = await pickPhoto(context);
                    if (f != null) setState(() => _photo = f);
                  },
                  child: Column(children: [
                    MemberAvatar(name: _name.text.isEmpty ? '+' : _name.text, photoUrl: _photo?.path, radius: 44),
                    const SizedBox(height: 6),
                    Text(s.applicationPhoto, style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: s.fullName, prefixIcon: const Icon(Icons.person_outline)),
                validator: (v) => (v ?? '').trim().isEmpty ? s.nameRequired : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: s.phone, hintText: '01XXXXXXXXX', prefixIcon: const Icon(Icons.phone_outlined)),
                validator: (v) => normalizeBdPhone(v ?? '') == null ? s.invalidPhone : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: '${s.email} (${s.optional})', prefixIcon: const Icon(Icons.email_outlined)),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nid,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: s.nid, prefixIcon: const Icon(Icons.badge_outlined)),
                validator: (v) => (v ?? '').trim().length < 10 ? s.fieldRequired : null,
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _pickDob,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                      labelText: '${s.dateOfBirth} (${s.optional})', prefixIcon: const Icon(Icons.cake_outlined)),
                  child: Text(_dob == null ? '—' : formatDate(_dob!, s.locale)),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                maxLines: 2,
                decoration: InputDecoration(labelText: s.address, prefixIcon: const Icon(Icons.home_outlined)),
                validator: (v) => (v ?? '').trim().isEmpty ? s.fieldRequired : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _accounts,
                decoration: InputDecoration(labelText: s.numberOfAccounts, prefixIcon: const Icon(Icons.account_balance_wallet_outlined)),
                items: [for (var i = 1; i <= 5; i++) DropdownMenuItem(value: i, child: Text(s.accountsCount(i)))],
                onChanged: (v) => setState(() => _accounts = v!),
              ),
              SectionHeader(s.nomineeInfo),
              NomineeFields(onChanged: (n) => _nominee = n),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: const Icon(Icons.send),
                label: Text(s.submitApplication),
              ),
              const SizedBox(height: 24),
            ]),
          ),
        ),
      ),
    );
  }
}
