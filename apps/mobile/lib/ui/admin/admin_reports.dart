import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/dps_months.dart';
import 'admin_expenses.dart' show expenseIcon;
import 'admin_funds.dart' show DpsSummary;

/// Read-only financial report: how the savings balance adds up, DPS,
/// investments and expenses by head. No entries are made here.
class AdminReportsScreen extends ConsumerStatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  ConsumerState<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends ConsumerState<AdminReportsScreen> {
  /// Year filter for expenses; null means every year.
  int? _year;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final funds = ref.watch(societyFundsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.financeReport)),
      body: AsyncView<SocietyFunds>(
        value: funds,
        onRetry: () => ref.invalidate(societyFundsProvider),
        builder: (f) => RefreshIndicator(
          onRefresh: () => ref.refresh(societyFundsProvider.future),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
                _savings(context, f),
                if (f.dps != null) _dps(context, f),
                _investments(context, f),
                _expenses(context, f),
                const SizedBox(height: 12),
                Text(s.waitingApprovalNote,
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _savings(BuildContext context, SocietyFunds f) {
    final s = S.of(context);
    final b = f.savingsBreakdown;
    final negative = b.balance < 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(s.savingsHowCalculated),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            _Line(s.openingBalanceLine, b.opening, sign: 0),
            _Line(s.depositsLine, b.deposits, sign: 1),
            _Line(s.dpsLine, b.dpsInstallments, sign: -1),
            if (b.bankCharges > 0) _Line(s.bankChargesLine, b.bankCharges, sign: -1),
            if (b.investedOut > 0) _Line(s.investedLine, b.investedOut, sign: -1),
            if (b.investmentReturns > 0) _Line(s.investmentReturnsLine, b.investmentReturns, sign: 1),
            if (b.investmentExtraCosts > 0) _Line(s.investmentCostsLine, b.investmentExtraCosts, sign: -1),
            if (b.expenses > 0) _Line(s.expensesLine, b.expenses, sign: -1),
            const Divider(height: 20),
            Row(children: [
              Expanded(
                child: Text(s.balanceNow,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Text(
                '${negative ? '−' : ''}${formatBdt(b.balance.abs(), decimals: false)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: negative ? AppColors.danger : AppColors.success,
                ),
              ),
            ]),
          ]),
        ),
      ),
      if (negative)
        Card(
          color: AppColors.warning.withValues(alpha: 0.1),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.help_outline, color: AppColors.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.negativeBalanceTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(s.negativeBalanceBody(formatBdt(b.dpsInstallments, decimals: false))),
                ]),
              ),
            ]),
          ),
        ),
    ]);
  }

  Widget _dps(BuildContext context, SocietyFunds f) {
    final s = S.of(context);
    final dps = f.dps!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(s.dpsReport),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MoneyRow(s.dpsPaidSoFar, f.dpsPrincipal, emphasize: true),
            InfoRow(s.dpsMonths, '${f.dpsPaidMonths.length} / ${dps.durationMonths}'),
            if (f.dpsProfit > 0) MoneyRow(s.societyTxType(SocietyTxType.dpsProfit), f.dpsProfit),
            const Divider(height: 24),
            DpsSummary(dps: dps),
            const Divider(height: 24),
            DpsMonthsGrid(months: dps.months, paid: f.dpsPaidMonths, pending: f.dpsPendingMonths),
          ]),
        ),
      ),
    ]);
  }

  Widget _investments(BuildContext context, SocietyFunds f) {
    final s = S.of(context);
    final started = f.investments
        .where((i) => i.status != InvestmentStatus.pending && i.status != InvestmentStatus.rejected)
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(s.investmentsReport),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MoneyRow(s.runningNow, f.totalInvestmentsPrincipal, emphasize: true),
            MoneyRow(s.totalInvestmentProfits, f.totalInvestmentProfits),
            if (started.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(s.noInvestments, style: Theme.of(context).textTheme.bodySmall),
              )
            else ...[
              const Divider(height: 24),
              for (final inv in started) _InvestmentLine(inv: inv, adjustments: f.investmentAdjustments),
            ],
          ]),
        ),
      ),
    ]);
  }

  Widget _expenses(BuildContext context, SocietyFunds f) {
    final s = S.of(context);
    final all = f.approvedExpenses.toList();
    final years = {for (final e in all) e.date.year}.toList()..sort((a, b) => b.compareTo(a));
    final shown = _year == null ? all : all.where((e) => e.date.year == _year).toList();
    final byHead = <ExpenseHead, int>{};
    for (final e in shown) {
      byHead[e.head] = (byHead[e.head] ?? 0) + e.amount;
    }
    final heads = byHead.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = shown.fold<int>(0, (sum, e) => sum + e.amount);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(s.expensesByHead),
      if (years.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(spacing: 8, children: [
            ChoiceChip(label: Text(s.allYears), selected: _year == null, onSelected: (_) => setState(() => _year = null)),
            for (final y in years)
              ChoiceChip(
                label: Text('$y'),
                selected: _year == y,
                onSelected: (_) => setState(() => _year = y),
              ),
          ]),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            if (heads.isEmpty)
              Text(s.noExpenses, style: Theme.of(context).textTheme.bodySmall)
            else
              for (final h in heads)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Icon(expenseIcon(h.key), size: 20, color: AppColors.neutral),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.expenseHead(h.key))),
                    Text(formatBdt(h.value, decimals: false), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
            const Divider(height: 20),
            MoneyRow(s.totalExpenses, total, emphasize: true),
          ]),
        ),
      ),
    ]);
  }
}

/// One line of the savings sum: "+ ৳1,000", "− ৳12,000" or a plain start figure.
class _Line extends StatelessWidget {
  final String label;
  final int paisa;
  final int sign;
  const _Line(this.label, this.paisa, {required this.sign});

  @override
  Widget build(BuildContext context) {
    final color = sign > 0 ? AppColors.success : (sign < 0 ? AppColors.danger : null);
    final prefix = sign > 0 ? '+ ' : (sign < 0 ? '− ' : '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(child: Text(label)),
        Text('$prefix${formatBdt(paisa, decimals: false)}',
            style: TextStyle(fontWeight: FontWeight.w600, color: color)),
      ]),
    );
  }
}

class _InvestmentLine extends StatelessWidget {
  final Investment inv;
  final List<InvestmentAdjustment> adjustments;
  const _InvestmentLine({required this.inv, required this.adjustments});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final result = inv.result(adjustments);
    final String trailing;
    final Color color;
    if (result == null) {
      trailing = formatBdt(inv.totalInvested(adjustments), decimals: false);
      color = AppColors.info;
    } else {
      trailing = '${result >= 0 ? s.finalProfit : s.finalLoss} ${formatBdt(result.abs(), decimals: false)}';
      color = result >= 0 ? AppColors.success : AppColors.danger;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(inv.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${s.investmentType(inv.type)} · ${s.investmentStatus(inv.status)}',
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        Text(trailing, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}
