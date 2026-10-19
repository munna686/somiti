import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/config.dart';
import '../../core/dates.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../admin/admin_common.dart';
import '../widgets/common.dart';
import '../widgets/images.dart';
import '../widgets/paged_list.dart';

// ---------------------------------------------------------------------------
// Monthly payment: breakdown + method selection
// ---------------------------------------------------------------------------

class MonthlyPaymentScreen extends ConsumerWidget {
  const MonthlyPaymentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final cycle = ref.watch(currentCycleProvider);
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.monthlyPayment)),
      body: AsyncView<PublicSettings>(
        value: settings,
        onRetry: () => ref.invalidate(settingsProvider),
        builder: (settings) => AsyncView<ContributionCycle?>(
          value: cycle,
          onRetry: () => ref.invalidate(currentCycleProvider),
          builder: (c) {
            if (c == null) return EmptyView(icon: Icons.event_available, message: s.noActiveAccounts);
            return RefreshIndicator(
              onRefresh: () => ref.refresh(currentCycleProvider.future),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _DeadlineBanner(cycle: c, settings: settings),
                CycleBreakdownCard(cycle: c),
                if (c.status == CycleStatus.paymentSubmitted) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    child: ListTile(
                      leading: const Icon(Icons.hourglass_top, color: AppColors.warning),
                      title: Text(s.submissionPendingBanner),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.go('/payments'),
                    ),
                  ),
                ],
                if (c.status.isSettled)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: EmptyView(icon: Icons.verified, message: s.monthSettled),
                  )
                else ...[
                  SectionHeader(s.chooseMethod),
                  for (final cfg in settings.paymentMethods.where((m) => m.enabled))
                    if (c.quoteFor(cfg.method) case final quote?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _MethodTile(quote: quote),
                      ),
                ],
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// Tells the member when the month is due and what happens if they are late.
class _DeadlineBanner extends ConsumerWidget {
  final ContributionCycle cycle;
  final PublicSettings settings;
  const _DeadlineBanner({required this.cycle, required this.settings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = cycle;
    if (c.status.isSettled) return const SizedBox.shrink();
    final arrears = ref.watch(meProvider).valueOrNull?.summary.arrearMonths ?? 0;
    final late = c.lateFee > 0 || c.status == CycleStatus.overdue;
    final color = late ? AppColors.danger : AppColors.info;
    final lines = [
      if (arrears > 1) s.arrearsNotice(arrears),
      if (late)
        s.lateNotice(formatDate(c.graceUntil ?? c.dueDate, s.locale), formatBdt(c.lateFee, decimals: false))
      else if (settings.lateFee > 0)
        s.dueNotice(formatDate(c.graceUntil ?? c.dueDate, s.locale), formatBdt(settings.lateFee, decimals: false)),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: color.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(late ? Icons.warning_amber_rounded : Icons.event_outlined, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(l)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class CycleBreakdownCard extends ConsumerWidget {
  final ContributionCycle cycle;
  const CycleBreakdownCard({super.key, required this.cycle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = cycle;
    final canRequestWaiver = c.lateFee > 0 && c.waiverStatus != WaiverStatus.pending && c.waivedLateFee == 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(formatCycleMonth(c.month, s.locale),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            StatusChip(label: s.cycleStatus(c.status), color: AppColors.cycle(c.status)),
          ]),
          const Divider(height: 24),
          InfoRow(s.activeAccounts, '${c.accountCount}'),
          MoneyRow(s.perAccount, c.contributionPerAccount),
          for (final line in c.lines) MoneyRow('  • ${line.accountNumber}', line.amount),
          const Divider(height: 20),
          MoneyRow(s.subtotal, c.baseDue),
          if (c.lateFee > 0) MoneyRow(s.lateFee, c.lateFee),
          if (c.waivedLateFee > 0)
            InfoRow(s.lateFeeWaived, formatBdt(c.waivedLateFee),
                trailing: c.waiverReason == null
                    ? null
                    : Tooltip(message: c.waiverReason!, child: const Icon(Icons.info_outline, size: 16))),
          if (c.paidAmount > 0) MoneyRow(s.alreadyPaid, c.paidAmount, negative: true),
          MoneyRow(s.outstanding, c.outstanding, emphasize: true),
          const SizedBox(height: 8),
          InfoRow(s.dueDate, formatDate(c.dueDate, s.locale)),
          if (c.graceUntil != null && c.graceUntil != c.dueDate)
            InfoRow(s.graceUntil, formatDate(c.graceUntil!, s.locale)),
          if (c.waiverStatus == WaiverStatus.pending) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(children: [
                const Icon(Icons.hourglass_top, color: AppColors.info, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.t('বিলম্ব ফি মওকুফের আবেদন জমা আছে (যাচাইয়ের অপেক্ষায়)',
                        'Late fee waiver application pending review'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ]),
            ),
          ] else if (canRequestWaiver) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.money_off),
              label: Text(s.t('বিলম্ব ফি মওকুফের আবেদন করুন', 'Apply for Late Fee Waiver')),
              onPressed: () async {
                final reason = await askText(
                  context,
                  title: s.t('বিলম্ব ফি মওকুফের আবেদন', 'Late Fee Waiver Application'),
                  label: s.t('বিলম্বের কারণ লিখুন', 'Reason for delay'),
                );
                if (reason == null || !context.mounted) return;
                await Future<void>.delayed(const Duration(milliseconds: 300));
                if (!context.mounted) return;
                await runAdminAction(
                  context,
                  ref,
                  () => ref.read(repositoryProvider).requestLateFeeWaiver(c.id, reason),
                  success: s.t('বিলম্ব ফি মওকুফের আবেদন জমা হয়েছে', 'Waiver application submitted'),
                );
              },
            ),
          ],
        ]),
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  final ChargeQuote quote;
  const _MethodTile({required this.quote});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = AppColors.method(quote.method);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/pay/submit/${quote.method.wire}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(methodIcon(quote.method), color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.payWith(s.method(quote.method)), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  '${s.paymentCharge}: ${formatBdt(quote.charge)}'
                  '${quote.chargeRuleLabel != null && quote.charge > 0 ? ' (${quote.chargeRuleLabel})' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(s.totalPayable, style: Theme.of(context).textTheme.labelSmall),
              Text(formatBdt(quote.total), style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Submit transaction
// ---------------------------------------------------------------------------

class SubmitPaymentScreen extends ConsumerWidget {
  final PaymentMethod method;
  const SubmitPaymentScreen({super.key, required this.method});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('${s.method(method)} · ${s.submitTransaction}')),
      body: AsyncView<PublicSettings>(
        value: ref.watch(settingsProvider),
        onRetry: () => ref.invalidate(settingsProvider),
        builder: (settings) => AsyncView<ContributionCycle?>(
          value: ref.watch(currentCycleProvider),
          onRetry: () => ref.invalidate(currentCycleProvider),
          builder: (cycle) {
            final cfg = settings.method(method);
            final quote = cycle?.quoteFor(method);
            if (cycle == null || cfg == null || !cfg.enabled || quote == null) {
              return EmptyView(icon: Icons.block, message: cycle == null ? s.noActiveAccounts : s.methodUnavailable);
            }
            return _SubmitForm(
              cycle: cycle,
              config: cfg,
              quote: quote,
              allowPartial: settings.allowPartialPayment,
            );
          },
        ),
      ),
    );
  }
}

class _SubmitForm extends ConsumerStatefulWidget {
  final ContributionCycle cycle;
  final PaymentMethodConfig config;
  final ChargeQuote quote;
  final bool allowPartial;

  const _SubmitForm({required this.cycle, required this.config, required this.quote, required this.allowPartial});

  @override
  ConsumerState<_SubmitForm> createState() => _SubmitFormState();
}

class _SubmitFormState extends ConsumerState<_SubmitForm> {
  static final _txPattern = RegExp(r'^[A-Za-z0-9\-]{6,30}$');

  final _form = GlobalKey<FormState>();
  late final TextEditingController _txId = TextEditingController();
  late final TextEditingController _amount = TextEditingController(text: paisaToInput(widget.quote.total));
  final _note = TextEditingController();
  late DateTime _paymentDate = _todayDhaka();
  XFile? _proof;
  String? _proofError;
  String? _txServerError;
  bool _busy = false;

  /// Reused across retries after network errors so a timed-out request cannot
  /// double-submit; replaced only after a definite server rejection.
  String _idempotencyKey = _newIdempotencyKey();

  static String _newIdempotencyKey() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// Calendar date in Dhaka, stored as 12:00 Dhaka (06:00 UTC).
  static DateTime _todayDhaka() {
    final d = toDhaka(DateTime.now());
    return DateTime.utc(d.year, d.month, d.day, 6);
  }

  @override
  void dispose() {
    _txId.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = _todayDhaka();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_paymentDate.year, _paymentDate.month, _paymentDate.day),
      firstDate: DateTime(today.year, today.month, today.day).subtract(const Duration(days: 90)),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (picked != null) setState(() => _paymentDate = DateTime.utc(picked.year, picked.month, picked.day, 6));
  }

  Future<void> _pickProof() async {
    final s = S.of(context);
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 70);
    if (file == null) return;
    final ext = file.name.split('.').last.toLowerCase();
    final size = await file.length();
    setState(() {
      if (!AppConfig.allowedProofExtensions.contains(ext)) {
        _proofError = s.screenshotBadType;
      } else if (size > AppConfig.maxProofBytes) {
        _proofError = s.screenshotTooLarge;
      } else {
        _proof = file;
        _proofError = null;
      }
    });
  }

  Future<void> _submit() async {
    final s = S.of(context);
    setState(() => _txServerError = null);
    final valid = _form.currentState!.validate();
    if (widget.config.proofRequired && _proof == null) {
      setState(() => _proofError = s.screenshotRequired);
      return;
    }
    if (!valid) return;

    final amount = parseBdtToPaisa(_amount.text)!;
    final ok = await confirmDialog(context, s.confirmSubmit(formatBdt(amount), s.method(widget.config.method)));
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      final tx = _txId.text.trim();
      final sub = await ref.read(repositoryProvider).submitPayment(SubmitPaymentRequest(
            cycleId: widget.cycle.id,
            method: widget.config.method,
            transactionId: tx.isEmpty ? null : tx.toUpperCase(),
            amount: amount,
            paymentDate: _paymentDate,
            proofFilePath: _proof?.path,
            note: _note.text.trim(),
            idempotencyKey: _idempotencyKey,
          ));
      refreshFinancialData(ref);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: AppColors.success, size: 48),
          title: Text(s.submittedTitle),
          content: Text('${sub.reference}\n\n${s.submittedBody}', textAlign: TextAlign.center),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.ok))],
        ),
      );
      if (mounted) context.go('/payments/${sub.id}');
    } on AppException catch (e) {
      if (e.code != ErrorCodes.network) _idempotencyKey = _newIdempotencyKey();
      if (!mounted) return;
      if (e.code == ErrorCodes.paymentDuplicateTransaction) {
        setState(() => _txServerError = s.error(e));
      } else {
        showError(context, e);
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
    final cfg = widget.config;
    final quote = widget.quote;
    final color = AppColors.method(cfg.method);
    final entered = parseBdtToPaisa(_amount.text);

    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        // Where and how much to pay
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(methodIcon(cfg.method), color: color),
                const SizedBox(width: 8),
                Text(s.method(cfg.method), style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 16)),
                const Spacer(),
                if (cfg.walletType != null) StatusChip(label: s.walletType(cfg.walletType!), color: color),
              ]),
              const Divider(height: 24),
              if (cfg.accountNumber != null)
                InfoRow(s.sendTo, cfg.accountNumber!, emphasize: true, trailing: CopyButton(cfg.accountNumber!)),
              if (cfg.accountName != null) InfoRow('', cfg.accountName!),
              MoneyRow(s.outstanding, widget.cycle.outstanding),
              MoneyRow(s.paymentCharge, quote.charge),
              InfoRow(s.amountToSend, formatBdt(quote.total),
                  emphasize: true, trailing: CopyButton(paisaToInput(quote.total))),
            ]),
          ),
        ),
        if (cfg.instructions(s.bn).isNotEmpty) ...[
          SectionHeader(s.howToPay),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                for (final (i, step) in cfg.instructions(s.bn).indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: color,
                        child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(step)),
                    ]),
                  ),
              ]),
            ),
          ),
        ],
        SectionHeader(s.submitTransaction),
        TextFormField(
          controller: _txId,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]'))],
          decoration: InputDecoration(
            labelText: cfg.requiresTransactionId ? s.transactionId : s.receiptNumber,
            hintText: s.transactionIdHint,
            prefixIcon: const Icon(Icons.tag),
            errorText: _txServerError,
            errorMaxLines: 2,
          ),
          validator: (v) {
            final t = (v ?? '').trim();
            if (t.isEmpty) return cfg.requiresTransactionId ? s.transactionIdRequired : null;
            return _txPattern.hasMatch(t) ? null : s.transactionIdInvalid;
          },
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _amount,
          readOnly: !widget.allowPartial,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(
            labelText: s.amount,
            prefixText: '৳ ',
            prefixIcon: const Icon(Icons.payments_outlined),
            helperText: entered != null && entered != quote.total ? s.amountDiffers(formatBdt(quote.total)) : null,
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
          validator: (v) {
            final p = parseBdtToPaisa(v ?? '');
            if (p == null || p <= 0) return s.amountInvalid;
            if (!widget.allowPartial && p != quote.total) return s.amountMustMatch;
            return null;
          },
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: _pickDate,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(labelText: s.paymentDate, prefixIcon: const Icon(Icons.event)),
            child: Text(formatDate(_paymentDate, s.locale)),
          ),
        ),
        const SizedBox(height: 16),
        _ProofPicker(
          file: _proof,
          error: _proofError,
          required: cfg.proofRequired,
          onPick: _pickProof,
          onRemove: () => setState(() => _proof = null),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _note,
          maxLength: 200,
          maxLines: 2,
          decoration: InputDecoration(labelText: s.note, prefixIcon: const Icon(Icons.notes)),
        ),
        const SizedBox(height: 8),
        Text(s.submitNotice, style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.send),
          label: Text(s.submit),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _ProofPicker extends StatelessWidget {
  final XFile? file;
  final String? error;
  final bool required;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  const _ProofPicker({
    required this.file,
    required this.error,
    required this.required,
    required this.onPick,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (file == null)
        OutlinedButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(required ? s.screenshot : s.screenshotOptional),
        )
      else
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Image(image: imageFrom(file!.path), height: 180, width: double.infinity, fit: BoxFit.cover),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton.icon(onPressed: onPick, icon: const Icon(Icons.swap_horiz), label: Text(s.chooseImage)),
              TextButton.icon(onPressed: onRemove, icon: const Icon(Icons.delete_outline), label: Text(s.removeImage)),
            ]),
          ]),
        ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 12),
          child: Text(error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
        ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Payment history & detail
// ---------------------------------------------------------------------------

class PaymentHistoryScreen extends ConsumerWidget {
  const PaymentHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.paymentHistory)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/pay'),
        icon: const Icon(Icons.add),
        label: Text(s.payNow),
      ),
      body: PagedList<PaymentSubmission>(
        reloadToken: ref.watch(financialRevisionProvider),
        fetch: (cursor) => repo.myPayments(cursor: cursor),
        empty: EmptyView(icon: Icons.receipt_outlined, message: s.noPayments),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, p) => _PaymentTile(payment: p),
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  final PaymentSubmission payment;
  const _PaymentTile({required this.payment});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = payment;
    final color = AppColors.method(p.method);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(methodIcon(p.method), color: color),
        ),
        title: Text('${s.method(p.method)} · ${formatCycleMonth(p.cycleMonth, s.locale)}'),
        subtitle: Text([
          if (p.transactionId != null) p.transactionId!,
          formatDate(p.submittedAt, s.locale),
        ].join(' · ')),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatBdt(p.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          StatusChip(label: s.submissionStatus(p.status), color: AppColors.submission(p.status)),
        ]),
        onTap: () => context.go('/payments/${p.id}'),
      ),
    );
  }
}

final _paymentProvider = FutureProvider.autoDispose.family<PaymentSubmission, String>((ref, id) {
  ref.watch(financialRevisionProvider);
  return ref.watch(repositoryProvider).payment(id);
});

class PaymentDetailScreen extends ConsumerWidget {
  final String paymentId;
  const PaymentDetailScreen({super.key, required this.paymentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.paymentDetails)),
      body: AsyncView<PaymentSubmission>(
        value: ref.watch(_paymentProvider(paymentId)),
        onRetry: () => ref.invalidate(_paymentProvider(paymentId)),
        builder: (p) => ListView(padding: const EdgeInsets.all(16), children: [
          _StatusBanner(payment: p),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                InfoRow(s.reference, p.reference, trailing: CopyButton(p.reference)),
                InfoRow(s.forMonth, formatCycleMonth(p.cycleMonth, s.locale)),
                InfoRow(s.paymentMethod, s.method(p.method)),
                if (p.transactionId != null)
                  InfoRow(s.transactionId, p.transactionId!, trailing: CopyButton(p.transactionId!)),
                const Divider(height: 20),
                MoneyRow(s.submittedAmount, p.amount, emphasize: true),
                MoneyRow(s.expectedAmount, p.expectedAmount),
                const Divider(height: 20),
                InfoRow(s.paymentDate, formatDate(p.paymentDate, s.locale)),
                InfoRow(s.submittedAt, formatDateTime(p.submittedAt, s.locale)),
                if (p.reviewedAt != null) InfoRow(s.reviewedAt, formatDateTime(p.reviewedAt!, s.locale)),
                if (p.note != null && p.note!.isNotEmpty) InfoRow(s.note, p.note!),
              ]),
            ),
          ),
          if (p.proofUrl != null) ...[
            SectionHeader(s.screenshot),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ZoomableImage(src: p.proofUrl!),
            ),
          ],
        ]),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final PaymentSubmission payment;
  const _StatusBanner({required this.payment});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = AppColors.submission(payment.status);
    final icon = switch (payment.status) {
      SubmissionStatus.verified => Icons.verified,
      SubmissionStatus.rejected => Icons.cancel_outlined,
      SubmissionStatus.failed => Icons.error_outline,
      SubmissionStatus.clarificationRequested => Icons.help_outline,
      _ => Icons.hourglass_top,
    };
    return Card(
      color: color.withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.submissionStatus(payment.status),
                  style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 16)),
              if (payment.status.isPending) ...[
                const SizedBox(height: 4),
                Text(s.submitNotice),
              ],
              if (payment.reviewerNote != null) ...[
                const SizedBox(height: 4),
                Text('${s.reviewerNote}: ${payment.reviewerNote}'),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Contribution history
// ---------------------------------------------------------------------------

class ContributionHistoryScreen extends ConsumerWidget {
  const ContributionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.contributionHistory)),
      body: PagedList<ContributionCycle>(
        reloadToken: ref.watch(financialRevisionProvider),
        fetch: (cursor) => repo.contributionHistory(cursor: cursor),
        empty: EmptyView(icon: Icons.history, message: s.nothingHere),
        padding: const EdgeInsets.all(16),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, c) => Card(
          child: ListTile(
            title: Text(formatCycleMonth(c.month, s.locale), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${s.accountsCount(c.accountCount)} × ${formatBdt(c.contributionPerAccount, decimals: false)}'
                ' · ${s.paid}: ${formatBdt(c.paidAmount, decimals: false)}'),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(formatBdt(c.baseDue + c.lateFee, decimals: false), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              StatusChip(label: s.cycleStatus(c.status), color: AppColors.cycle(c.status)),
            ]),
          ),
        ),
      ),
    );
  }
}
