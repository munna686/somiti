import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../services/statement_export.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/paged_list.dart';

class LedgerScreen extends ConsumerStatefulWidget {
  /// Pre-selects an account, e.g. when opened from account details.
  final String? accountId;
  const LedgerScreen({super.key, this.accountId});

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  late LedgerFilter _filter = LedgerFilter(accountId: widget.accountId);
  bool _exporting = false;

  @override
  void didUpdateWidget(covariant LedgerScreen old) {
    super.didUpdateWidget(old);
    if (old.accountId != widget.accountId) _filter = LedgerFilter(accountId: widget.accountId);
  }

  void _set(LedgerFilter f) => setState(() => _filter = f);

  LedgerFilter _copy({
    Object? accountId = _keep,
    Object? type = _keep,
    Object? method = _keep,
    Object? month = _keep,
  }) =>
      LedgerFilter(
        accountId: identical(accountId, _keep) ? _filter.accountId : accountId as String?,
        type: identical(type, _keep) ? _filter.type : type as LedgerEntryType?,
        method: identical(method, _keep) ? _filter.method : method as PaymentMethod?,
        month: identical(month, _keep) ? _filter.month : month as String?,
        from: _filter.from,
        to: _filter.to,
      );

  Future<void> _export(bool pdf) async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    messenger.showSnackBar(SnackBar(content: Text(s.preparingStatement)));
    try {
      final repo = ref.read(repositoryProvider);
      final me = await ref.read(meProvider.future);
      final settings = await ref.read(settingsProvider.future);
      final rows = <LedgerEntry>[];
      String? cursor;
      // Fetch the filtered ledger page by page (bounded).
      for (var i = 0; i < 200; i++) {
        final page = await repo.myLedger(_filter, cursor: cursor);
        rows.addAll(page.items);
        if (!page.hasMore) break;
        cursor = page.nextCursor;
      }
      if (pdf) {
        await StatementExporter.sharePdf(me, settings.org, rows, filterDescription: _describeFilter());
      } else {
        await StatementExporter.shareCsv(me, rows);
      }
      messenger.hideCurrentSnackBar();
    } catch (e) {
      messenger.hideCurrentSnackBar();
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String? _describeFilter() {
    if (_filter.isEmpty) return null;
    final accounts = ref.read(accountsProvider).valueOrNull ?? const <Account>[];
    final acc = accounts.where((a) => a.id == _filter.accountId).map((a) => a.accountNumber).firstOrNull;
    return [
      if (acc != null) 'Account $acc',
      if (_filter.type != null) _filter.type!.wire,
      if (_filter.method != null) _filter.method!.wire,
      if (_filter.month != null) _filter.month!,
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    final revision = ref.watch(financialRevisionProvider);
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <Account>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(s.ledger),
        actions: [
          PopupMenuButton<bool>(
            enabled: !_exporting,
            tooltip: s.download,
            icon: const Icon(Icons.download_outlined),
            onSelected: _export,
            itemBuilder: (_) => [
              PopupMenuItem(value: true, child: ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(s.pdfStatement))),
              PopupMenuItem(value: false, child: ListTile(leading: const Icon(Icons.table_chart_outlined), title: Text(s.csvStatement))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        _BalanceHeader(accountId: _filter.accountId, accounts: accounts),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              _FilterMenu<String>(
                label: s.account,
                value: _filter.accountId,
                options: [for (final a in accounts) (a.id, a.accountNumber)],
                onSelected: (v) => _set(_copy(accountId: v)),
              ),
              _FilterMenu<LedgerEntryType>(
                label: s.type,
                value: _filter.type,
                options: [for (final t in LedgerEntryType.values) (t, s.ledgerType(t))],
                onSelected: (v) => _set(_copy(type: v)),
              ),
              _FilterMenu<PaymentMethod>(
                label: s.paymentMethod,
                value: _filter.method,
                options: [for (final m in PaymentMethod.values) (m, s.method(m))],
                onSelected: (v) => _set(_copy(method: v)),
              ),
              _FilterMenu<String>(
                label: s.month,
                value: _filter.month,
                options: [for (final m in _recentMonths(24)) (m, formatCycleMonth(m, s.locale))],
                onSelected: (v) => _set(_copy(month: v)),
              ),
              if (!_filter.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ActionChip(
                    avatar: const Icon(Icons.clear, size: 16),
                    label: Text(s.clearFilters),
                    onPressed: () => _set(const LedgerFilter()),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: PagedList<LedgerEntry>(
            reloadToken: (_filter, revision),
            fetch: (cursor) => repo.myLedger(_filter, cursor: cursor),
            empty: EmptyView(icon: Icons.receipt_long_outlined, message: s.noLedger),
            separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
            itemBuilder: (context, e) => _LedgerRow(entry: e),
          ),
        ),
      ]),
    );
  }

  static List<String> _recentMonths(int n) {
    final now = toDhaka(DateTime.now());
    return [
      for (var i = 0; i < n; i++)
        () {
          final d = DateTime.utc(now.year, now.month - i);
          return '${d.year}-${d.month.toString().padLeft(2, '0')}';
        }(),
    ];
  }
}

const _keep = Object();

class _BalanceHeader extends ConsumerWidget {
  final String? accountId;
  final List<Account> accounts;
  const _BalanceHeader({required this.accountId, required this.accounts});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final selected = accounts.where((a) => a.id == accountId).firstOrNull;
    final balance = selected?.currentBalance ?? me?.summary.currentBalance;
    final deposited = selected?.totalContributed ?? me?.summary.totalDeposited;
    if (balance == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(children: [
        Expanded(
          child: StatCard(
            title: selected == null ? s.currentBalance : '${s.balance} · ${selected.accountNumber}',
            value: formatBdt(balance),
            icon: Icons.account_balance,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: StatCard(
            title: s.totalDeposited,
            value: formatBdt(deposited ?? 0),
            icon: Icons.savings_outlined,
            color: AppColors.success,
          ),
        ),
      ]),
    );
  }
}

class _FilterMenu<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<(T, String)> options;
  final ValueChanged<T?> onSelected;

  const _FilterMenu({required this.label, required this.value, required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final current = options.where((o) => o.$1 == value).map((o) => o.$2).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PopupMenuButton<int>(
        // -1 = all; otherwise index into options.
        onSelected: (i) => onSelected(i < 0 ? null : options[i].$1),
        itemBuilder: (_) => [
          PopupMenuItem(value: -1, child: Text(s.all)),
          for (var i = 0; i < options.length; i++) PopupMenuItem(value: i, child: Text(options[i].$2)),
        ],
        child: Chip(
          avatar: Icon(Icons.filter_list, size: 16, color: value != null ? Theme.of(context).colorScheme.primary : null),
          label: Text(current == null ? label : '$label: $current'),
          backgroundColor: value != null ? Theme.of(context).colorScheme.primaryContainer : null,
        ),
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  final LedgerEntry entry;
  const _LedgerRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final e = entry;
    final credit = e.side == LedgerSide.credit;
    final color = credit ? AppColors.success : AppColors.danger;
    return ListTile(
      leading: SizedBox(
        width: 44,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(toDhaka(e.date).day.toString().padLeft(2, '0'),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          Text(formatDate(e.date, s.locale).split(' ').skip(1).join(' '),
              style: theme.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.clip),
        ]),
      ),
      title: Text(s.ledgerType(e.type)),
      subtitle: Text([
        e.accountNumber,
        if (e.cycleMonth != null) formatCycleMonth(e.cycleMonth!, s.locale),
        if (e.paymentMethod != null) s.method(e.paymentMethod!),
      ].join(' · ')),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('${credit ? '+' : '−'} ${formatBdt(e.amount)}', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        Text('${s.balance}: ${formatBdt(e.balanceAfter, decimals: false)}', style: theme.textTheme.bodySmall),
      ]),
    );
  }
}
