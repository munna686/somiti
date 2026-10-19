import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.myAccounts)),
      body: AsyncView<List<Account>>(
        value: ref.watch(accountsProvider),
        onRetry: () => ref.invalidate(accountsProvider),
        builder: (accounts) => RefreshIndicator(
          onRefresh: () => ref.refresh(accountsProvider.future),
          child: accounts.isEmpty
              ? ListView(children: [EmptyView(icon: Icons.account_balance_wallet_outlined, message: s.nothingHere)])
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: accounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) => _AccountCard(account: accounts[i]),
                ),
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  final Account account;
  const _AccountCard({required this.account});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final a = account;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/accounts/${a.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.label ?? a.accountNumber,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text(a.accountNumber, style: theme.textTheme.bodySmall),
                ]),
              ),
              StatusChip(label: s.accountStatus(a.status), color: AppColors.account(a.status)),
            ]),
            const Divider(height: 24),
            MoneyRow(s.monthly, a.monthlyContribution),
            MoneyRow(s.balance, a.currentBalance, emphasize: true),
          ]),
        ),
      ),
    );
  }
}

class AccountDetailScreen extends ConsumerWidget {
  final String accountId;
  const AccountDetailScreen({super.key, required this.accountId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.accountDetails)),
      body: AsyncView<List<Account>>(
        value: ref.watch(accountsProvider),
        onRetry: () => ref.invalidate(accountsProvider),
        builder: (accounts) {
          final matches = accounts.where((a) => a.id == accountId);
          if (matches.isEmpty) return EmptyView(icon: Icons.search_off, message: s.error(const AppException(ErrorCodes.notFound, '')));
          final a = matches.first;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: Text(a.label ?? a.accountNumber,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    StatusChip(label: s.accountStatus(a.status), color: AppColors.account(a.status)),
                  ]),
                  const Divider(height: 24),
                  InfoRow(s.accountNumber, a.accountNumber, trailing: CopyButton(a.accountNumber)),
                  InfoRow(s.openedOn, formatDate(a.openedAt, s.locale)),
                  MoneyRow(s.monthly, a.monthlyContribution),
                  MoneyRow(s.totalContributed, a.totalContributed),
                  if (a.lastPaymentAt != null) InfoRow(s.lastPayment, formatDate(a.lastPaymentAt!, s.locale)),
                  if (a.nextDueDate != null) InfoRow(s.nextDueDate, formatDate(a.nextDueDate!, s.locale)),
                  const Divider(height: 24),
                  MoneyRow(s.currentBalance, a.currentBalance, emphasize: true),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => context.go('/ledger?accountId=${a.id}'),
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(s.viewLedger),
            ),
          ]);
        },
      ),
    );
  }
}
