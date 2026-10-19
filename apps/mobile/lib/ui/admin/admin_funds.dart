import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/dps_months.dart';
import '../widgets/images.dart';
import 'admin_common.dart';

/// Society savings account and DPS: balances, the DPS month grid, entries
/// awaiting approval and the full transaction history.
class AdminFundsScreen extends ConsumerWidget {
  const AdminFundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final canRecord = useCan(ref, Permission.recordSocietyTransactions);
    final funds = ref.watch(societyFundsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.societyFunds)),
      floatingActionButton: canRecord && funds.hasValue
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(s.newEntry),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _EntryForm(funds: funds.value!),
              ),
            )
          : null,
      body: AsyncView<SocietyFunds>(
        value: funds,
        onRetry: () => ref.invalidate(societyFundsProvider),
        builder: (f) => RefreshIndicator(
          onRefresh: () => ref.refresh(societyFundsProvider.future),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
                if (f.savings == null || f.dps == null)
                  Card(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    child: ListTile(
                      leading: const Icon(Icons.info_outline, color: AppColors.warning),
                      title: Text(s.configureFirst),
                    ),
                  ),
                ResponsiveGrid(children: [
                  StatCard(title: s.savingsBalance, value: formatBdt(f.savingsBalance, decimals: false), icon: Icons.account_balance),
                  StatCard(
                      title: s.dpsPrincipal,
                      value: formatBdt(f.dpsPrincipal, decimals: false),
                      icon: Icons.trending_up,
                      color: AppColors.info),
                  if (f.dps != null)
                    StatCard(
                        title: s.dpsMonths,
                        value: '${f.dpsPaidMonths.length} / ${f.dps!.durationMonths}',
                        icon: Icons.event_available,
                        color: AppColors.success),
                  StatCard(
                      title: s.pendingApprovals,
                      value: '${f.pending.length}',
                      icon: Icons.hourglass_top,
                      color: AppColors.warning),
                ]),
                SectionHeader(s.pendingApprovals),
                if (f.pending.isEmpty)
                  Card(child: ListTile(leading: const Icon(Icons.done_all), title: Text(s.noPendingApprovals)))
                else
                  for (final t in f.pending) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TxCard(tx: t)),
                if (f.dps != null) ...[
                  SectionHeader(s.dpsMonths),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _DpsSummary(dps: f.dps!),
                        const Divider(height: 24),
                        DpsMonthsGrid(months: f.dps!.months, paid: f.dpsPaidMonths, pending: f.dpsPendingMonths),
                      ]),
                    ),
                  ),
                ],
                SectionHeader(s.allTransactions),
                if (f.transactions.isEmpty)
                  EmptyView(icon: Icons.receipt_long_outlined, message: s.noSocietyTransactions)
                else
                  Card(
                    child: Column(children: [
                      for (final t in f.transactions.where((t) => t.status != SocietyTxStatus.pending))
                        _TxRow(tx: t),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _DpsSummary extends StatelessWidget {
  final DpsConfig dps;
  const _DpsSummary({required this.dps});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(children: [
      InfoRow(s.dpsName, '${dps.name} · ${dps.bankName}'),
      MoneyRow(s.dpsMonthly, dps.monthlyInstallment),
      InfoRow(s.dpsDuration,
          '${s.monthsCount(dps.durationMonths)} (${formatCycleMonth(dps.startMonth, s.locale)} – ${formatCycleMonth(dps.lastMonth, s.locale)})'),
      InfoRow(s.expectedRate, bpsToPercent(dps.profitRateBps)),
      MoneyRow('${s.estimatedProfit} (${s.estimatedNote})', dps.estimatedProfit),
      MoneyRow(s.expectedMaturity, dps.estimatedMaturityAmount, emphasize: true),
    ]);
  }
}

/// A transaction awaiting approval, with approve/reject for the approvers.
class _TxCard extends ConsumerWidget {
  final SocietyTransaction tx;
  const _TxCard({required this.tx});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final myRoles = me?.roles ?? const <UserRole>[];
    final canSign = tx.missingApprovals.any(myRoles.contains);
    final canReject = tx.requiredApprovals.any(myRoles.contains);
    final repo = ref.read(repositoryProvider);
    final what = '${s.societyTxType(tx.type)} · ${formatCycleMonth(tx.month, s.locale)} · ${formatBdt(tx.amount)}';

    return Card(
      color: AppColors.warning.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(s.societyTxType(tx.type),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(formatBdt(tx.amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          _TxDetails(tx: tx),
          if (tx.type == SocietyTxType.savingsDeposit) ...[
            const SizedBox(height: 8),
            AsyncView<MonthCollection>(
              value: ref.watch(monthCollectionProvider(tx.month)),
              onRetry: () => ref.invalidate(monthCollectionProvider(tx.month)),
              builder: (c) => CollectionCard(collection: c),
            ),
          ],
          const Divider(height: 20),
          Text(s.approvals, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final r in tx.requiredApprovals)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Icon(tx.approvals.containsKey(r) ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 18, color: tx.approvals.containsKey(r) ? AppColors.success : AppColors.neutral),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tx.approvals.containsKey(r)
                      ? '${s.role(r)}: ${s.approvedBy(tx.approvals[r]!.byName)}'
                      : s.waitingFor(s.role(r))),
                ),
              ]),
            ),
          if (canSign || canReject) ...[
            const SizedBox(height: 12),
            Row(children: [
              if (canReject)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                    icon: const Icon(Icons.close),
                    label: Text(s.reject),
                    onPressed: () async {
                      final why = await askText(context,
                          title: s.reject, label: s.reason, destructive: true, confirmLabel: s.reject);
                      if (why == null || !context.mounted) return;
                      await runAdminAction(context, ref, () => repo.rejectSocietyTransaction(tx.id, why),
                          success: s.rejectedOk);
                    },
                  ),
                ),
              if (canReject && canSign) const SizedBox(width: 12),
              if (canSign)
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.verified),
                    label: Text(s.approve),
                    onPressed: () async {
                      if (!await confirmDialog(context, s.approveTxConfirm(what)) || !context.mounted) return;
                      await runAdminAction(context, ref, () => repo.approveSocietyTransaction(tx.id),
                          success: s.approvedOk);
                    },
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _TxDetails extends StatelessWidget {
  final SocietyTransaction tx;
  const _TxDetails({required this.tx});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InfoRow(s.forTheMonth, formatCycleMonth(tx.month, s.locale)),
      InfoRow(s.depositDate, formatDate(tx.date, s.locale)),
      if (tx.reference != null) InfoRow(s.bankReference, tx.reference!),
      if (tx.note != null) InfoRow(s.note, tx.note!),
      InfoRow(s.recordedBy, '${tx.createdByName} · ${formatDateTime(tx.createdAt, s.locale)}'),
      if (tx.proofUrl != null) ...[
        const SizedBox(height: 8),
        ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: tx.proofUrl!, height: 160)),
      ],
    ]);
  }
}

/// Approved or rejected transaction in the history list.
class _TxRow extends StatelessWidget {
  final SocietyTransaction tx;
  const _TxRow({required this.tx});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final approved = tx.status == SocietyTxStatus.approved;
    final sign = tx.type.savingsSign;
    final color = !approved ? AppColors.neutral : (sign > 0 ? AppColors.success : (sign < 0 ? AppColors.danger : AppColors.info));
    return ExpansionTile(
      leading: Icon(
        switch (tx.type) {
          SocietyTxType.savingsDeposit => Icons.savings_outlined,
          SocietyTxType.dpsInstallment => Icons.trending_up,
          SocietyTxType.dpsProfit => Icons.percent,
          SocietyTxType.bankCharge => Icons.money_off,
        },
        color: color,
      ),
      title: Text(s.societyTxType(tx.type)),
      subtitle: Text(formatCycleMonth(tx.month, s.locale)),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('${sign < 0 ? '−' : (sign > 0 ? '+' : '')}${formatBdt(tx.amount, decimals: false)}',
            style: TextStyle(fontWeight: FontWeight.w700, color: color, decoration: approved ? null : TextDecoration.lineThrough)),
        StatusChip(
            label: s.societyTxStatus(tx.status), color: approved ? AppColors.success : AppColors.danger),
      ]),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        _TxDetails(tx: tx),
        for (final a in tx.approvals.values)
          InfoRow(s.role(a.role), '${s.approvedBy(a.byName)} · ${formatDateTime(a.at, s.locale)}'),
        if (tx.rejectReason != null) InfoRow(s.reject, '${tx.rejectedByName ?? ''}: ${tx.rejectReason}'),
      ],
    );
  }
}

/// Accountant's form: what was deposited/transferred, for which month.
class _EntryForm extends ConsumerStatefulWidget {
  final SocietyFunds funds;
  const _EntryForm({required this.funds});

  @override
  ConsumerState<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends ConsumerState<_EntryForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
  SocietyTxType _type = SocietyTxType.savingsDeposit;
  late String _month = cycleMonthOf(DateTime.now());
  DateTime _date = DateTime.now();
  XFile? _proof;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setType(SocietyTxType t) {
    setState(() => _type = t);
    // DPS installments are a fixed amount; prefill it.
    final dps = widget.funds.dps;
    if (t == SocietyTxType.dpsInstallment && dps != null) {
      _amount.text = paisaToInput(dps.monthlyInstallment);
      final unpaid = dps.months.where((m) => !widget.funds.dpsPaidMonths.contains(m) && !widget.funds.dpsPendingMonths.contains(m));
      if (unpaid.isNotEmpty) setState(() => _month = unpaid.first);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: now.subtract(const Duration(days: 400)),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final s = S.of(context);
    setState(() => _busy = true);
    final who = widget.funds.requiredApprovals.map(s.role).join(s.bn ? ' ও ' : ' & ');
    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).recordSocietyTransaction(SocietyTransactionRequest(
            type: _type,
            month: _month,
            amount: parseBdtToPaisa(_amount.text)!,
            date: DateTime.utc(_date.year, _date.month, _date.day, 6),
            reference: _reference.text,
            note: _note.text,
            proofFilePath: _proof?.path,
          )),
      success: s.entrySubmitted(who),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final f = widget.funds;
    final months = <String>{
      ...monthsBack(DateTime.now(), 12, forward: 1),
      if (_type == SocietyTxType.dpsInstallment && f.dps != null) ...f.dps!.months,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    if (!months.contains(_month)) months.insert(0, _month);

    // A savings deposit is exactly what was collected that month: the amount
    // is filled in by the app and cannot be edited.
    final isDeposit = _type == SocietyTxType.savingsDeposit;
    final collection = isDeposit ? ref.watch(monthCollectionProvider(_month)) : null;
    final remaining = collection?.valueOrNull?.remaining;
    if (isDeposit && remaining != null) {
      final text = paisaToInput(max(0, remaining));
      if (_amount.text != text) WidgetsBinding.instance.addPostFrameCallback((_) => _amount.text = text);
    }
    final canSubmit = !isDeposit || (remaining != null && remaining > 0);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.newEntry, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text(s.entryType, style: Theme.of(context).textTheme.labelLarge),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final t in SocietyTxType.values)
                ChoiceChip(label: Text(s.societyTxType(t)), selected: _type == t, onSelected: (_) => _setType(t)),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(_month),
              initialValue: _month,
              decoration: InputDecoration(labelText: s.forTheMonth),
              items: [
                for (final m in months)
                  DropdownMenuItem(
                    value: m,
                    child: Text(_type == SocietyTxType.dpsInstallment && f.dpsPaidMonths.contains(m)
                        ? '${formatCycleMonth(m, s.locale)} ✓'
                        : formatCycleMonth(m, s.locale)),
                  ),
              ],
              onChanged: (v) => setState(() => _month = v ?? _month),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amount,
              readOnly: isDeposit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                labelText: s.amount,
                prefixText: '৳ ',
                suffixIcon: isDeposit ? const Icon(Icons.lock_outline, size: 18) : null,
                helperText: isDeposit ? s.depositLockedNote : null,
                helperMaxLines: 2,
              ),
              validator: (v) {
                final p = parseBdtToPaisa(v ?? '');
                return p == null || p <= 0 ? s.amountInvalid : null;
              },
            ),
            if (isDeposit) ...[
              const SizedBox(height: 8),
              AsyncView<MonthCollection>(
                value: collection!,
                onRetry: () => ref.invalidate(monthCollectionProvider(_month)),
                builder: (c) => CollectionCard(collection: c),
              ),
            ],
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: InputDecoration(labelText: s.depositDate, prefixIcon: const Icon(Icons.event)),
                child: Text(formatDate(_date, s.locale)),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _reference, decoration: InputDecoration(labelText: s.bankReference)),
            const SizedBox(height: 12),
            TextFormField(controller: _note, decoration: InputDecoration(labelText: s.note), maxLines: 2),
            const SizedBox(height: 12),
            if (_proof == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(s.bankSlip),
                onPressed: () async {
                  final file =
                      await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 70);
                  if (file != null) setState(() => _proof = file);
                },
              )
            else
              Row(children: [
                const Icon(Icons.image_outlined),
                const SizedBox(width: 8),
                Expanded(child: Text(_proof!.name, overflow: TextOverflow.ellipsis)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _proof = null)),
              ]),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy || !canSubmit ? null : _submit,
              icon: const Icon(Icons.send),
              label: Text(s.submitForApproval),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Who paid what in a month, the total collected, what is already in the
/// savings account, and what is left to deposit.
class CollectionCard extends StatelessWidget {
  final MonthCollection collection;
  const CollectionCard({super.key, required this.collection});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = collection;
    final small = Theme.of(context).textTheme.bodySmall;
    return Card(
      color: AppColors.info.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${s.collectionBreakdown} · ${formatCycleMonth(c.month, s.locale)}',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          if (c.payments.isEmpty) Text(s.noCollectionThisMonth, style: small),
          for (final p in c.payments)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${p.memberName} (${p.memberNumber})${p.lateFee > 0 ? ' · ${s.lateFee} ${formatBdt(p.lateFee, decimals: false)}' : ''}',
                    style: small,
                  ),
                ),
                Text(formatBdt(p.amount, decimals: false), style: small),
              ]),
            ),
          const Divider(height: 16),
          MoneyRow(s.monthCollected, c.collected),
          if (c.deposited > 0) MoneyRow(s.alreadyDeposited, c.deposited, negative: true),
          MoneyRow(s.toDeposit, max(0, c.remaining), emphasize: true),
          if (c.remaining <= 0 && c.payments.isNotEmpty) Text(s.nothingToDeposit, style: small),
        ]),
      ),
    );
  }
}
