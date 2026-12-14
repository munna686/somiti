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
import '../widgets/images.dart';
import 'admin_common.dart';

/// Which entry screen [AdminFundsScreen] shows.
enum FundsSection { bankAndDps, investments }

/// Entry screens for society money: bank deposits and DPS, or investments.
/// Only entries and approvals live here; the figures are on the report.
class AdminFundsScreen extends ConsumerWidget {
  final FundsSection section;
  const AdminFundsScreen({super.key, this.section = FundsSection.bankAndDps});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final canRecord = useCan(ref, Permission.recordSocietyTransactions);
    final canInvest = useCan(ref, Permission.recordInvestments);
    final canEnter = useCan(ref, Permission.recordInvestmentEntries);
    final funds = ref.watch(societyFundsProvider);
    final isBank = section == FundsSection.bankAndDps;
    // Entries go only to running investments; with none, only the accountant's
    // request is left, so others get no button (the hint explains why).
    final hasActive = funds.valueOrNull?.investments.any((i) => i.status == InvestmentStatus.active) ?? false;
    final showFab = isBank ? canRecord : (canInvest || (canEnter && hasActive));

    return Scaffold(
      appBar: AppBar(title: Text(isBank ? s.bankAndDps : s.investments)),
      floatingActionButton: showFab && funds.hasValue
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(s.newEntry),
              onPressed: () => isBank
                  ? showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => _EntryForm(funds: funds.value!),
                    )
                  : _showInvestmentChooser(context, funds.value!, canInvest: canInvest, canEnter: canEnter),
            )
          : null,
      body: AsyncView<SocietyFunds>(
        value: funds,
        onRetry: () => ref.invalidate(societyFundsProvider),
        builder: (f) => RefreshIndicator(
          onRefresh: () => ref.refresh(societyFundsProvider.future),
          child: isBank ? _SavingsDpsTab(funds: f) : _InvestmentsTab(funds: f),
        ),
      ),
    );
  }

  void _showInvestmentChooser(BuildContext context, SocietyFunds funds,
      {required bool canInvest, required bool canEnter}) {
    final s = S.of(context);
    final hasActive = funds.investments.any((i) => i.status == InvestmentStatus.active);
    // Only one choice: open it straight away.
    if (canInvest != (canEnter && hasActive)) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => canInvest ? _InvestmentEntryForm(funds: funds) : _AdjustmentEntryForm(funds: funds),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.newEntry, style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (canInvest)
                ListTile(
                  leading: const Icon(Icons.business_center_outlined, color: AppColors.info),
                  title: Text(s.newInvestment),
                  subtitle: Text(s.investmentRequestHint),
                  onTap: () {
                    Navigator.pop(ctx);
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => _InvestmentEntryForm(funds: funds),
                    );
                  },
                ),
              if (canEnter && hasActive)
                ListTile(
                  leading: const Icon(Icons.trending_up, color: AppColors.success),
                  title: Text(s.newAdjustment),
                  subtitle: Text(s.adjustments),
                  onTap: () {
                    Navigator.pop(ctx);
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => _AdjustmentEntryForm(funds: funds),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small note at the top of an entry screen pointing to the report.
class ReportHint extends StatelessWidget {
  final String text;
  const ReportHint(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.info.withValues(alpha: 0.07),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline, size: 20, color: AppColors.info),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bank deposits & DPS: entries only
// ---------------------------------------------------------------------------

class _SavingsDpsTab extends StatelessWidget {
  final SocietyFunds funds;
  const _SavingsDpsTab({required this.funds});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final f = funds;
    final done = f.transactions.where((t) => t.status != SocietyTxStatus.pending).toList();
    return Center(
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
          ReportHint(s.seeReport),
          SectionHeader(s.pendingApprovals),
          if (f.pending.isEmpty)
            Card(child: ListTile(leading: const Icon(Icons.done_all), title: Text(s.noPendingApprovals)))
          else
            for (final t in f.pending) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TxCard(tx: t)),
          SectionHeader(s.approvedHistory),
          if (done.isEmpty)
            EmptyView(icon: Icons.receipt_long_outlined, message: s.noSocietyTransactions)
          else
            Card(child: Column(children: [for (final t in done) _TxRow(tx: t)])),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Investments: requests, entries and each investment's own account
// ---------------------------------------------------------------------------

class _InvestmentsTab extends ConsumerWidget {
  final SocietyFunds funds;
  const _InvestmentsTab({required this.funds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final f = funds;
    final pendingTotal = f.pendingInvestments.length + f.pendingAdjustments.length;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
          ReportHint('${s.onlyAccountantRequests}\n${s.seeReport}'),
          SectionHeader(s.pendingApprovals),
          if (pendingTotal == 0)
            Card(child: ListTile(leading: const Icon(Icons.done_all), title: Text(s.noPendingApprovals)))
          else ...[
            for (final inv in f.pendingInvestments)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _InvestmentPendingCard(inv: inv)),
            for (final adj in f.pendingAdjustments)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _AdjustmentPendingCard(adj: adj, funds: f)),
          ],
          SectionHeader(s.investments),
          if (f.investments.where((i) => i.status != InvestmentStatus.pending).isEmpty)
            EmptyView(icon: Icons.business_center_outlined, message: s.noInvestments)
          else
            for (final inv in f.investments.where((i) => i.status != InvestmentStatus.pending))
              Padding(padding: const EdgeInsets.only(bottom: 12), child: _InvestmentCard(investment: inv, funds: f)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Investment Card & Pending Cards
// ---------------------------------------------------------------------------

class _InvestmentPendingCard extends ConsumerWidget {
  final Investment inv;
  const _InvestmentPendingCard({required this.inv});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final myRoles = me?.roles ?? const <UserRole>[];
    final canSign = me != null && inv.canBeApprovedBy(me.id, myRoles);
    final canReject = inv.requiredApprovals.any(myRoles.contains);
    final repo = ref.read(repositoryProvider);

    return Card(
      color: AppColors.warning.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(inv.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(formatBdt(inv.principalAmount),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          InfoRow(s.entryType, '${s.investmentType(inv.type)} · ${inv.provider}'),
          if (inv.accountNumber.isNotEmpty) InfoRow(s.investmentAccountNumber, inv.accountNumber),
          InfoRow(s.dpsDuration, '${formatDate(inv.startDate, s.locale)} – ${formatDate(inv.maturityDate, s.locale)}'),
          if (inv.expectedRateBps != null) InfoRow(s.expectedProfitRate, bpsToPercent(inv.expectedRateBps!)),
          if (inv.reference != null) InfoRow(s.bankReference, inv.reference!),
          if (inv.note != null) InfoRow(s.note, inv.note!),
          InfoRow(s.recordedBy, '${inv.createdByName} · ${formatDateTime(inv.createdAt, s.locale)}'),
          if (inv.proofUrl != null) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: inv.proofUrl!, height: 160)),
          ],
          const Divider(height: 20),
          Text(s.approvals, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.radio_button_unchecked, size: 18, color: AppColors.neutral),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.waitingFor(inv.requiredApprovals.map(s.role).join(s.bn ? ' বা ' : ' or '))),
            ),
          ]),
          if (me != null && inv.createdById == me.id) ...[
            const SizedBox(height: 6),
            Text(s.ownEntryNeedsOther, style: Theme.of(context).textTheme.bodySmall),
          ],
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
                      await runAdminAction(context, ref, () => repo.rejectInvestment(inv.id, why),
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
                      if (!await confirmDialog(context, '${inv.name} (৳${inv.principalAmount ~/ 100}) অনুমোদন করবেন?')) {
                        return;
                      }
                      if (!context.mounted) {
                        return;
                      }
                      await runAdminAction(context, ref, () => repo.approveInvestment(inv.id),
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

class _AdjustmentPendingCard extends ConsumerWidget {
  final InvestmentAdjustment adj;
  final SocietyFunds funds;
  const _AdjustmentPendingCard({required this.adj, required this.funds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final myRoles = me?.roles ?? const <UserRole>[];
    // The person who recorded an entry cannot approve it.
    final canSign = me != null && adj.canBeApprovedBy(me.id, myRoles);
    final canReject = adj.requiredApprovals.any(myRoles.contains);
    final repo = ref.read(repositoryProvider);
    final inv = funds.investments.where((i) => i.id == adj.investmentId).firstOrNull;

    return Card(
      color: AppColors.warning.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(s.investmentAdjustmentType(adj.type),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(formatBdt(adj.amount),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          if (inv != null) InfoRow(s.investments, inv.name),
          InfoRow(s.forTheMonth, formatCycleMonth(adj.month, s.locale)),
          InfoRow(s.depositDate, formatDate(adj.date, s.locale)),
          if (adj.reference != null) InfoRow(s.bankReference, adj.reference!),
          if (adj.note != null) InfoRow(s.note, adj.note!),
          InfoRow(s.recordedBy, '${adj.createdByName} · ${formatDateTime(adj.createdAt, s.locale)}'),
          if (adj.proofUrl != null) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: adj.proofUrl!, height: 160)),
          ],
          const Divider(height: 20),
          Text(s.approvals, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.radio_button_unchecked, size: 18, color: AppColors.neutral),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.waitingFor(adj.requiredApprovals.map(s.role).join(s.bn ? ' বা ' : ' or '))),
            ),
          ]),
          if (adj.type == InvestmentAdjustmentType.maturitySettlement) ...[
            const SizedBox(height: 6),
            Text(s.settlementClosesOnApproval, style: const TextStyle(color: AppColors.warning)),
          ],
          if (me != null && adj.createdById == me.id) ...[
            const SizedBox(height: 6),
            Text(s.ownEntryNeedsOther, style: Theme.of(context).textTheme.bodySmall),
          ],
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
                      await runAdminAction(context, ref, () => repo.rejectInvestmentAdjustment(adj.id, why),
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
                      if (!await confirmDialog(
                          context, '${s.investmentAdjustmentType(adj.type)} (৳${adj.amount ~/ 100}) অনুমোদন করবেন?')) {
                        return;
                      }
                      if (!context.mounted) {
                        return;
                      }
                      await runAdminAction(context, ref, () => repo.approveInvestmentAdjustment(adj.id),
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

class _InvestmentCard extends ConsumerWidget {
  final Investment investment;
  final SocietyFunds funds;
  const _InvestmentCard({required this.investment, required this.funds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final inv = investment;
    final canRecord = useCan(ref, Permission.recordInvestmentEntries);
    final adjs = funds.investmentAdjustments.where((a) => a.investmentId == inv.id).toList();
    final netValue = inv.currentValue(funds.investmentAdjustments);
    final profit = inv.totalProfit(funds.investmentAdjustments);
    final invested = inv.totalInvested(funds.investmentAdjustments);
    final returned = inv.totalReturned(funds.investmentAdjustments);
    final result = inv.result(funds.investmentAdjustments);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(inv.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('${inv.provider}${inv.accountNumber.isNotEmpty ? ' · ${inv.accountNumber}' : ''}',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            StatusChip(
              label: s.investmentStatus(inv.status),
              color: switch (inv.status) {
                InvestmentStatus.active => AppColors.success,
                InvestmentStatus.pending => AppColors.warning,
                InvestmentStatus.matured => AppColors.info,
                _ => AppColors.neutral,
              },
            ),
          ]),
          const Divider(height: 20),
          MoneyRow(s.principalAmount, inv.principalAmount),
          if (invested != inv.principalAmount) MoneyRow(s.totalInvested, invested),
          if (returned > 0) MoneyRow(s.totalReturned, returned),
          if (result != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Text(result >= 0 ? s.finalProfit : s.finalLoss,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(formatBdt(result.abs()),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: result >= 0 ? AppColors.success : AppColors.danger)),
              ]),
            )
          else ...[
            MoneyRow(s.currentValuation, netValue, emphasize: true),
            if (profit > 0) MoneyRow(s.profitEarned, profit),
          ],
          InfoRow(s.dpsDuration, '${formatDate(inv.startDate, s.locale)} – ${formatDate(inv.maturityDate, s.locale)}'),
          if (inv.expectedRateBps != null) InfoRow(s.expectedProfitRate, bpsToPercent(inv.expectedRateBps!)),
          if (inv.expectedMaturityAmount != null)
            MoneyRow(s.expectedMaturityAmount, inv.expectedMaturityAmount!),
          if (inv.reference != null) InfoRow(s.bankReference, inv.reference!),
          if (inv.note != null) InfoRow(s.note, inv.note!),
          if (inv.proofUrl != null) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: inv.proofUrl!, height: 140)),
          ],
          if (canRecord && inv.isApproved) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_circle_outline),
              label: Text(s.newAdjustment),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _AdjustmentEntryForm(funds: funds, preselectedInvestmentId: inv.id),
              ),
            ),
          ],
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.history),
            title: Text('${s.adjustments} (${adjs.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            children: [
              if (adjs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(s.noAdjustments, style: Theme.of(context).textTheme.bodySmall),
                )
              else
                for (final a in adjs) _AdjustmentHistoryTile(adj: a),
            ],
          ),
        ]),
      ),
    );
  }
}

class _AdjustmentHistoryTile extends StatelessWidget {
  final InvestmentAdjustment adj;
  const _AdjustmentHistoryTile({required this.adj});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final approved = adj.isApproved;
    final isProfit = adj.type == InvestmentAdjustmentType.profitBenefit ||
        adj.type == InvestmentAdjustmentType.profitReinvested;
    final color = !approved ? AppColors.neutral : (isProfit ? AppColors.success : AppColors.danger);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(s.investmentAdjustmentType(adj.type),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          Text(
            '${isProfit ? '+' : '−'}${formatBdt(adj.amount, decimals: false)}',
            style: TextStyle(fontWeight: FontWeight.w700, color: color),
          ),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Text('${formatCycleMonth(adj.month, s.locale)} · ${formatDate(adj.date, s.locale)}',
              style: Theme.of(context).textTheme.bodySmall),
          const Spacer(),
          StatusChip(
            label: s.investmentAdjustmentStatus(adj.status),
            color: approved ? AppColors.success : (adj.status == InvestmentAdjustmentStatus.pending ? AppColors.warning : AppColors.danger),
          ),
        ]),
        if (adj.reference != null || adj.note != null) ...[
          const SizedBox(height: 4),
          Text([adj.reference, adj.note].where((x) => x != null).join(' · '),
              style: Theme.of(context).textTheme.bodySmall),
        ],
        if (adj.proofUrl != null) ...[
          const SizedBox(height: 6),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: ZoomableImage(src: adj.proofUrl!, height: 100)),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Forms: Investment & Adjustment
// ---------------------------------------------------------------------------

class _InvestmentEntryForm extends ConsumerStatefulWidget {
  final SocietyFunds funds;
  const _InvestmentEntryForm({required this.funds});

  @override
  ConsumerState<_InvestmentEntryForm> createState() => _InvestmentEntryFormState();
}

class _InvestmentEntryFormState extends ConsumerState<_InvestmentEntryForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _provider = TextEditingController();
  final _accountNumber = TextEditingController();
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _expectedMaturity = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
  InvestmentType _type = InvestmentType.fixedDeposit;
  DateTime _startDate = DateTime.now();
  late DateTime _maturityDate = DateTime.now().add(const Duration(days: 365));
  XFile? _proof;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _provider.dispose();
    _accountNumber.dispose();
    _amount.dispose();
    _rate.dispose();
    _expectedMaturity.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _maturityDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
          if (_maturityDate.isBefore(_startDate)) _maturityDate = _startDate.add(const Duration(days: 365));
        } else {
          _maturityDate = picked;
        }
      });
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final s = S.of(context);
    setState(() => _busy = true);
    final parsedAmount = parseBdtToPaisa(_amount.text)!;
    final parsedRate = double.tryParse(_rate.text);
    final rateBps = parsedRate != null ? (parsedRate * 100).round() : null;
    final expectedMaturity = parseBdtToPaisa(_expectedMaturity.text);

    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).recordInvestment(InvestmentRequest(
            name: _name.text,
            type: _type,
            provider: _provider.text,
            accountNumber: _accountNumber.text,
            principalAmount: parsedAmount,
            startDate: DateTime.utc(_startDate.year, _startDate.month, _startDate.day, 6),
            maturityDate: DateTime.utc(_maturityDate.year, _maturityDate.month, _maturityDate.day, 6),
            expectedRateBps: rateBps,
            expectedMaturityAmount: expectedMaturity,
            reference: _reference.text,
            note: _note.text,
            proofFilePath: _proof?.path,
          )),
      success: s.investmentRequested(investmentApprovers.map(s.role).join(s.bn ? ' বা ' : ' or ')),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.newInvestment,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: InputDecoration(labelText: s.investmentName),
              validator: (v) => v == null || v.trim().isEmpty ? s.investmentName : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<InvestmentType>(
              isExpanded: true,
              initialValue: _type,
              decoration: InputDecoration(labelText: s.entryType),
              items: [
                for (final t in InvestmentType.values)
                  DropdownMenuItem(value: t, child: Text(s.investmentType(t), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _provider,
              decoration: InputDecoration(labelText: s.investmentProvider),
              validator: (v) => v == null || v.trim().isEmpty ? s.investmentProvider : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _accountNumber,
              decoration: InputDecoration(labelText: s.investmentAccountNumber),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: s.principalAmount, prefixText: '৳ '),
              validator: (v) {
                final p = parseBdtToPaisa(v ?? '');
                return p == null || p <= 0 ? s.amountInvalid : null;
              },
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: InkWell(
                  onTap: () => _pickDate(true),
                  child: InputDecorator(
                    decoration: InputDecoration(labelText: s.startDate, prefixIcon: const Icon(Icons.event)),
                    child: Text(formatDate(_startDate, s.locale)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _pickDate(false),
                  child: InputDecorator(
                    decoration: InputDecoration(labelText: s.maturityDate, prefixIcon: const Icon(Icons.event)),
                    child: Text(formatDate(_maturityDate, s.locale)),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: s.expectedProfitRate, suffixText: '%'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _expectedMaturity,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: s.expectedMaturityAmount, prefixText: '৳ '),
                ),
              ),
            ]),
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
              onPressed: _busy ? null : _submit,
              icon: const Icon(Icons.send),
              label: Text(s.submitForApproval),
            ),
          ]),
        ),
      ),
    );
  }
}

class _AdjustmentEntryForm extends ConsumerStatefulWidget {
  final SocietyFunds funds;
  final String? preselectedInvestmentId;
  const _AdjustmentEntryForm({required this.funds, this.preselectedInvestmentId});

  @override
  ConsumerState<_AdjustmentEntryForm> createState() => _AdjustmentEntryFormState();
}

class _AdjustmentEntryFormState extends ConsumerState<_AdjustmentEntryForm> {
  final _form = GlobalKey<FormState>();
  // Entries go only to approved, still-running investments.
  late final List<Investment> _active =
      widget.funds.investments.where((i) => i.status == InvestmentStatus.active).toList();
  late String _investmentId = widget.preselectedInvestmentId ?? _active.first.id;
  InvestmentAdjustmentType _type = InvestmentAdjustmentType.profitBenefit;
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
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

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final s = S.of(context);
    setState(() => _busy = true);
    final parsedAmount = parseBdtToPaisa(_amount.text)!;

    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).recordInvestmentAdjustment(InvestmentAdjustmentRequest(
            investmentId: _investmentId,
            type: _type,
            amount: parsedAmount,
            month: _month,
            date: DateTime.utc(_date.year, _date.month, _date.day, 6),
            reference: _reference.text,
            note: _note.text,
            proofFilePath: _proof?.path,
          )),
      success: s.investmentEntrySubmitted(investmentApprovers.map(s.role).join(s.bn ? ' বা ' : ' or ')),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final invs = _active;
    final months = monthsBack(DateTime.now(), 12, forward: 1);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.newAdjustment,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _investmentId,
              decoration: InputDecoration(labelText: s.selectInvestment),
              items: [
                for (final inv in invs)
                  DropdownMenuItem(value: inv.id, child: Text(inv.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _investmentId = v ?? _investmentId),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<InvestmentAdjustmentType>(
              isExpanded: true,
              initialValue: _type,
              decoration: InputDecoration(labelText: s.adjustmentType),
              items: [
                for (final t in InvestmentAdjustmentType.values)
                  DropdownMenuItem(value: t, child: Text(s.investmentAdjustmentType(t), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            if (_type == InvestmentAdjustmentType.maturitySettlement) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lock_outline, size: 18, color: AppColors.warning),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.finalSettlementWarning)),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: s.amount, prefixText: '৳ '),
              validator: (v) {
                final p = parseBdtToPaisa(v ?? '');
                return p == null || p <= 0 ? s.amountInvalid : null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _month,
              decoration: InputDecoration(labelText: s.forTheMonth),
              items: [
                for (final m in months)
                  DropdownMenuItem(value: m, child: Text(formatCycleMonth(m, s.locale), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _month = v ?? _month),
            ),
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
              onPressed: _busy ? null : _submit,
              icon: const Icon(Icons.send),
              label: Text(s.submitForApproval),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Existing Society Transactions Helpers
// ---------------------------------------------------------------------------

class DpsSummary extends StatelessWidget {
  final DpsConfig dps;
  const DpsSummary({super.key, required this.dps});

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

class _TxCard extends ConsumerWidget {
  final SocietyTransaction tx;
  const _TxCard({required this.tx});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final myRoles = me?.roles ?? const <UserRole>[];
    final canSign = me != null && tx.canBeApprovedBy(me.id, myRoles);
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
          Row(children: [
            const Icon(Icons.radio_button_unchecked, size: 18, color: AppColors.neutral),
            const SizedBox(width: 8),
            Expanded(child: Text(s.waitingFor(tx.requiredApprovals.map(s.role).join(s.bn ? ' বা ' : ' or ')))),
          ]),
          if (me != null && tx.createdById == me.id) ...[
            const SizedBox(height: 6),
            Text(s.ownEntryNeedsOther, style: Theme.of(context).textTheme.bodySmall),
          ],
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
              isExpanded: true,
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
