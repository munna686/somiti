import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../widgets/app_logo.dart';
import '../widgets/common.dart';

class LanguageToggle extends ConsumerWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bn = ref.watch(localeProvider).languageCode == 'bn';
    return TextButton.icon(
      icon: const Icon(Icons.translate, size: 18),
      label: Text(bn ? 'English' : 'বাংলা'),
      onPressed: () => ref.read(localeProvider.notifier).set(Locale(bn ? 'en' : 'bn')),
    );
  }
}

class _AuthScaffold extends ConsumerWidget {
  final String title;
  final List<Widget> children;
  final bool showBack;
  const _AuthScaffold({required this.title, required this.children, this.showBack = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final org = ref.watch(settingsProvider).valueOrNull?.org;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: showBack,
        actions: const [ThemeToggle(), LanguageToggle()],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: AppLogo(size: 76, borderRadius: 18)),
                const SizedBox(height: 16),
                Text(org?.displayName(S.of(context).bn) ?? S.of(context).appName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                const SizedBox(height: 28),
                ...children,
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _memberCode = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _memberCode.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).login(_memberCode.text.trim(), _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AuthScaffold(
      title: s.login,
      children: [
        Form(
          key: _form,
          child: Column(children: [
            TextFormField(
              controller: _memberCode,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofillHints: const [AutofillHints.username, AutofillHints.email],
              decoration: InputDecoration(
                labelText: s.loginIdentifier,
                hintText: s.loginIdentifierHint,
                prefixIcon: const Icon(Icons.badge_outlined),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? s.memberCodeRequired : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: s.password,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => (v == null || v.isEmpty) ? s.passwordRequired : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ]),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(s.error(_error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Text(s.login),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: () => context.push('/forgot'), child: Text(s.forgotPassword)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => context.push('/apply'),
          icon: const Icon(Icons.person_add_alt),
          label: Text(s.applyForMembership),
        ),
        if (AppConfig.useMock) ...[
          const SizedBox(height: 16),
          Text(s.demoHint, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _memberCode = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _memberCode.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    final s = S.of(context);
    final email = _memberCode.text.trim();
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).sendPasswordResetEmail(email);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.mark_email_read_outlined, size: 44),
          title: Text(s.resetLinkSentTitle),
          content: Text(s.resetLinkSent(email), textAlign: TextAlign.center),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.ok))],
        ),
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AuthScaffold(
      title: s.resetPassword,
      showBack: true,
      children: [
        Text(s.forgotPasswordHelp, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: TextFormField(
            controller: _memberCode,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: s.loginIdentifier,
              hintText: s.loginIdentifierHint,
              prefixIcon: const Icon(Icons.alternate_email),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? s.emailRequired : null,
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _busy ? null : _send, child: Text(s.sendResetLink)),
      ],
    );
  }
}

class ResetPasswordScreen extends ConsumerStatefulWidget {
  final String phone;
  const ResetPasswordScreen({super.key, required this.phone});

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _otp.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).resetPassword(widget.phone, _otp.text.trim(), _password.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).passwordResetDone)));
      context.go('/login');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return _AuthScaffold(
      title: s.resetPassword,
      showBack: true,
      children: [
        Text(widget.phone, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: Column(children: [
            TextFormField(
              controller: _otp,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              decoration: InputDecoration(labelText: s.otp, prefixIcon: const Icon(Icons.sms_outlined)),
              validator: (v) => (v == null || v.trim().length < 4) ? s.otpRequired : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(labelText: s.newPassword, prefixIcon: const Icon(Icons.lock_outline)),
              validator: (v) => (v == null || v.length < 6) ? s.passwordTooShort : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _confirm,
              obscureText: true,
              decoration: InputDecoration(labelText: s.confirmPassword, prefixIcon: const Icon(Icons.lock_outline)),
              validator: (v) => v != _password.text ? s.passwordsDontMatch : null,
            ),
          ]),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _busy ? null : _reset, child: Text(s.resetPassword)),
      ],
    );
  }
}

class ChangePasswordScreen extends ConsumerStatefulWidget {
  final bool isForced;
  const ChangePasswordScreen({super.key, this.isForced = false});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController(text: '123456');
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!widget.isForced) {
      _current.clear();
    }
  }

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = S.of(context);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final me = ref.read(meProvider).valueOrNull;
      final forced = widget.isForced || (me?.mustChangePassword ?? false);
      final currentPass = forced
          ? (_current.text.trim().isEmpty ? '123456' : _current.text.trim())
          : _current.text.trim();

      await ref.read(repositoryProvider).changePassword(currentPass, _password.text.trim());
      ref.invalidate(meProvider);
      await ref.read(meProvider.future);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.passwordChangedSuccess),
          backgroundColor: AppColors.success,
        ),
      );
      if (forced || !context.canPop()) {
        context.go('/home');
      } else {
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
    final theme = Theme.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final forced = widget.isForced || (me?.mustChangePassword ?? false);

    return PopScope(
      canPop: !forced,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.changePassword),
          automaticallyImplyLeading: !forced,
          actions: const [ThemeToggle(), LanguageToggle()],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (forced) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.shield_outlined, color: AppColors.warning, size: 28),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.forcePasswordChangeTitle,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    s.forcePasswordChangeHint,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ] else ...[
                      const Center(child: AppLogo(size: 64, borderRadius: 16)),
                      const SizedBox(height: 16),
                    ],
                    Form(
                      key: _form,
                      child: Column(
                        children: [
                          if (!forced) ...[
                            TextFormField(
                              controller: _current,
                              obscureText: _obscureCurrent,
                              decoration: InputDecoration(
                                labelText: s.currentPassword,
                                prefixIcon: const Icon(Icons.lock_open_outlined),
                                suffixIcon: IconButton(
                                  icon: Icon(_obscureCurrent
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined),
                                  onPressed: () =>
                                      setState(() => _obscureCurrent = !_obscureCurrent),
                                ),
                              ),
                              validator: (v) =>
                                  (v == null || v.trim().isEmpty) ? s.currentPasswordRequired : null,
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _password,
                            obscureText: _obscureNew,
                            decoration: InputDecoration(
                              labelText: s.newPassword,
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(_obscureNew
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined),
                                onPressed: () =>
                                    setState(() => _obscureNew = !_obscureNew),
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.length < 6) return s.passwordTooShort;
                              if (v == '123456') return s.passwordCannotBeDefault;
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _confirm,
                            obscureText: _obscureConfirm,
                            decoration: InputDecoration(
                              labelText: s.confirmPassword,
                              prefixIcon: const Icon(Icons.check_circle_outline),
                              suffixIcon: IconButton(
                                icon: Icon(_obscureConfirm
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined),
                                onPressed: () =>
                                    setState(() => _obscureConfirm = !_obscureConfirm),
                              ),
                            ),
                            validator: (v) =>
                                v != _password.text ? s.passwordsDontMatch : null,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(s.save),
                    ),
                    if (forced) ...[
                      const SizedBox(height: 12),
                      TextButton.icon(
                        icon: const Icon(Icons.logout, size: 18),
                        label: Text(s.logout),
                        onPressed: () => ref.read(authProvider.notifier).logout(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown after login to members who sign in with the member code only: they
/// must add a working e-mail. Firebase sends a link there; once clicked, the
/// e-mail becomes their login and they sign in again with it.
class AddEmailScreen extends ConsumerStatefulWidget {
  const AddEmailScreen({super.key});

  @override
  ConsumerState<AddEmailScreen> createState() => _AddEmailScreenState();
}

class _AddEmailScreenState extends ConsumerState<AddEmailScreen> {
  static final _pattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  final _email = TextEditingController();
  bool _busy = false;
  String? _sentTo;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(meProvider).valueOrNull?.email?.trim() ?? '';
    if (_pattern.hasMatch(saved) && !saved.toLowerCase().endsWith('somiti.app')) _email.text = saved;
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final s = S.of(context);
    final email = _email.text.trim().toLowerCase();
    if (!_pattern.hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.invalidEmail)));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).updateProfile(email: email);
      if (mounted) setState(() => _sentTo = email);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final sentTo = _sentTo;
    return _AuthScaffold(
      title: s.addEmailTitle,
      children: [
        Icon(sentTo == null ? Icons.alternate_email : Icons.mark_email_unread_outlined,
            size: 56, color: AppColors.brand),
        const SizedBox(height: 16),
        if (sentTo == null) ...[
          Text(s.addEmailBody, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: InputDecoration(labelText: s.email, prefixIcon: const Icon(Icons.email_outlined)),
            onSubmitted: (_) => _send(),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.send_outlined),
            label: Text(s.sendVerificationLink),
          ),
        ] else ...[
          Text(s.addEmailSent(sentTo), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => ref.read(authProvider.notifier).logout(),
            icon: const Icon(Icons.login),
            label: Text(s.verifiedLoginAgain),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.refresh),
            label: Text(s.resendVerification),
          ),
          TextButton(
            onPressed: () => setState(() => _sentTo = null),
            child: Text(s.changeEmail),
          ),
        ],
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => ref.read(authProvider.notifier).logout(),
          child: Text(s.logout),
        ),
      ],
    );
  }
}

/// Shown after login until a member who signs in with their own e-mail has
/// verified it. Sends the verification mail once on arrival.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _busy = false;
  DateTime? _sentAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _send(quiet: true));
  }

  Future<void> _send({bool quiet = false}) async {
    final last = _sentAt;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 60)) return;
    try {
      await ref.read(repositoryProvider).sendEmailVerification();
      _sentAt = DateTime.now();
      if (!quiet && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).verificationSent)));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    try {
      final ok = await ref.read(repositoryProvider).checkEmailVerified();
      if (!mounted) return;
      if (ok) {
        ref.invalidate(meProvider); // the router then moves on
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).notVerifiedYet)));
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
    final email = ref.watch(meProvider).valueOrNull?.email ?? '';
    return _AuthScaffold(
      title: s.verifyEmailTitle,
      children: [
        const Icon(Icons.mark_email_unread_outlined, size: 56, color: AppColors.brand),
        const SizedBox(height: 16),
        Text(s.verifyEmailBody(email), textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : _check,
          icon: const Icon(Icons.verified_outlined),
          label: Text(s.iHaveVerified),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _send(),
          icon: const Icon(Icons.send_outlined),
          label: Text(s.resendVerification),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => ref.read(authProvider.notifier).logout(),
          child: Text(s.logout),
        ),
      ],
    );
  }
}
