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
import 'admin_funds.dart' show ReportHint;

/// Society expenses (entertainment, donations, books, annual charges...).
/// Any committee member records one; the president or the secretary approves
/// it, and never the person who recorded it.
class AdminExpensesScreen extends ConsumerWidget {
  const AdminExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final canRecord = useCan(ref, Permission.recordExpenses);
    final funds = ref.watch(societyFundsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.expenses)),
      floatingActionButton: canRecord && funds.hasValue
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(s.newExpense),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => const _ExpenseForm(),
              ),
            )
          : null,
      body: AsyncView<SocietyFunds>(
        value: funds,
        onRetry: () => ref.invalidate(societyFundsProvider),
        builder: (f) {
          final done = f.expenses.where((e) => e.status != SocietyTxStatus.pending).toList()
            ..sort((a, b) => b.date.compareTo(a.date));
          return RefreshIndicator(
            onRefresh: () => ref.refresh(societyFundsProvider.future),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
                  ReportHint('${s.expensesHint}\n${s.seeReport}'),
                  SectionHeader(s.pendingApprovals),
                  if (f.pendingExpenses.isEmpty)
                    Card(child: ListTile(leading: const Icon(Icons.done_all), title: Text(s.noPendingApprovals)))
                  else
                    for (final e in f.pendingExpenses)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: _ExpensePendingCard(expense: e)),
                  SectionHeader(s.approvedHistory),
                  if (done.isEmpty)
                    EmptyView(icon: Icons.receipt_long_outlined, message: s.noExpenses)
                  else
                    Card(child: Column(children: [for (final e in done) _ExpenseRow(expense: e)])),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

IconData expenseIcon(ExpenseHead h) => switch (h) {
      ExpenseHead.entertainment || ExpenseHead.refreshment => Icons.local_cafe_outlined,
      ExpenseHead.donation || ExpenseHead.memberWelfare => Icons.volunteer_activism_outlined,
      ExpenseHead.newBook || ExpenseHead.stationery => Icons.menu_book_outlined,
      ExpenseHead.printing => Icons.print_outlined,
      ExpenseHead.annualCharge || ExpenseHead.registrationFee || ExpenseHead.auditFee => Icons.account_balance_outlined,
      ExpenseHead.meeting => Icons.groups_outlined,
      ExpenseHead.transport => Icons.directions_bus_outlined,
      ExpenseHead.communication => Icons.phone_android_outlined,
      ExpenseHead.gift || ExpenseHead.honorarium => Icons.card_giftcard_outlined,
      ExpenseHead.repair => Icons.build_outlined,
      ExpenseHead.other => Icons.receipt_long_outlined,
    };

class _ExpensePendingCard extends ConsumerWidget {
  final SocietyExpense expense;
  const _ExpensePendingCard({required this.expense});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final e = expense;
    final me = ref.watch(meProvider).valueOrNull;
    final myRoles = me?.roles ?? const <UserRole>[];
    final canSign = me != null && e.canBeApprovedBy(me.id, myRoles);
    final canReject = e.requiredApprovals.any(myRoles.contains);
    final repo = ref.read(repositoryProvider);

    return Card(
      color: AppColors.warning.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(expenseIcon(e.head), color: AppColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.expenseHead(e.head),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(formatBdt(e.amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          if (e.description != null) InfoRow(s.note, e.description!),
          InfoRow(s.expenseDate, formatDate(e.date, s.locale)),
          if (e.reference != null) InfoRow(s.receiptOrVoucher, e.reference!),
          InfoRow(s.recordedBy, '${e.createdByName} · ${formatDateTime(e.createdAt, s.locale)}'),
          if (e.proofUrl != null) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: e.proofUrl!, height: 160)),
          ],
          const Divider(height: 20),
          Row(children: [
            const Icon(Icons.radio_button_unchecked, size: 18, color: AppColors.neutral),
            const SizedBox(width: 8),
            Expanded(child: Text(s.waitingFor(e.requiredApprovals.map(s.role).join(s.bn ? ' বা ' : ' or ')))),
          ]),
          if (me != null && e.createdById == me.id) ...[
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
                      await runAdminAction(context, ref, () => repo.rejectExpense(e.id, why), success: s.rejectedOk);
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
                          context, '${s.expenseHead(e.head)} (${formatBdt(e.amount, decimals: false)}) — ${s.approve}?')) {
                        return;
                      }
                      if (!context.mounted) return;
                      await runAdminAction(context, ref, () => repo.approveExpense(e.id), success: s.approvedOk);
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

class _ExpenseRow extends StatelessWidget {
  final SocietyExpense expense;
  const _ExpenseRow({required this.expense});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final e = expense;
    final approved = e.isApproved;
    final color = approved ? AppColors.danger : AppColors.neutral;
    return ExpansionTile(
      leading: Icon(expenseIcon(e.head), color: color),
      title: Text(s.expenseHead(e.head)),
      subtitle: Text([formatDate(e.date, s.locale), if (e.description != null) e.description!].join(' · '),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('−${formatBdt(e.amount, decimals: false)}',
            style: TextStyle(
                fontWeight: FontWeight.w700, color: color, decoration: approved ? null : TextDecoration.lineThrough)),
        StatusChip(label: s.societyTxStatus(e.status), color: approved ? AppColors.success : AppColors.danger),
      ]),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        if (e.description != null) InfoRow(s.note, e.description!),
        if (e.reference != null) InfoRow(s.receiptOrVoucher, e.reference!),
        InfoRow(s.recordedBy, '${e.createdByName} · ${formatDateTime(e.createdAt, s.locale)}'),
        for (final a in e.approvals.values)
          InfoRow(s.role(a.role), '${s.approvedBy(a.byName)} · ${formatDateTime(a.at, s.locale)}'),
        if (e.rejectReason != null) InfoRow(s.reject, '${e.rejectedByName ?? ''}: ${e.rejectReason}'),
        if (e.proofUrl != null) ...[
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(10), child: ZoomableImage(src: e.proofUrl!, height: 160)),
        ],
      ],
    );
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm();

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  final _form = GlobalKey<FormState>();
  ExpenseHead? _head;
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _reference = TextEditingController();
  DateTime _date = DateTime.now();
  XFile? _proof;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _reference.dispose();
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
    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).recordExpense(SocietyExpenseRequest(
            head: _head!,
            amount: parseBdtToPaisa(_amount.text)!,
            month: cycleMonthOf(_date),
            date: DateTime.utc(_date.year, _date.month, _date.day, 6),
            description: _description.text.trim().isEmpty ? null : _description.text.trim(),
            reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
            proofFilePath: _proof?.path,
          )),
      success: s.expenseSubmitted(investmentApprovers.map(s.role).join(s.bn ? ' বা ' : ' or ')),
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
            Text(s.newExpense, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<ExpenseHead>(
              initialValue: _head,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.expenseHeadLabel),
              items: [
                for (final h in ExpenseHead.values)
                  DropdownMenuItem(
                    value: h,
                    child: Row(children: [
                      Icon(expenseIcon(h), size: 20),
                      const SizedBox(width: 10),
                      Flexible(child: Text(s.expenseHead(h), overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
              ],
              validator: (v) => v == null ? s.expenseHeadLabel : null,
              onChanged: (v) => setState(() => _head = v),
            ),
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
            TextFormField(
              controller: _description,
              decoration: InputDecoration(labelText: s.expenseDescription),
              maxLines: 2,
              validator: (v) => _head == ExpenseHead.other && (v ?? '').trim().isEmpty ? s.expenseDescription : null,
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: InputDecoration(labelText: s.expenseDate, prefixIcon: const Icon(Icons.event)),
                child: Text(formatDate(_date, s.locale)),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _reference, decoration: InputDecoration(labelText: s.receiptOrVoucher)),
            const SizedBox(height: 12),
            if (_proof == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(s.receiptPhoto),
                onPressed: () async {
                  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 70);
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
