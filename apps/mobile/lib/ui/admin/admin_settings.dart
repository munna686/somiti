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
import '../widgets/app_logo.dart';
import 'admin_common.dart';

class AdminSettingsScreen extends ConsumerWidget {
  const AdminSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.settings),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: s.orgTab),
              Tab(text: s.paymentMethods),
              Tab(text: s.contributionRules),
              Tab(text: s.societyFunds),
              Tab(text: s.visibilityTab),
            ],
          ),
        ),
        body: const TabBarView(children: [_OrgTab(), _PaymentMethodsTab(), _ContributionTab(), _FundsSettingsTab(), _VisibilityTab()]),
      ),
    );
  }
}

class _ReadOnlyNote extends StatelessWidget {
  const _ReadOnlyNote();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          const Icon(Icons.lock_outline, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(S.of(context).presidentOnly, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Payment methods
// ---------------------------------------------------------------------------

class _PaymentMethodsTab extends ConsumerWidget {
  const _PaymentMethodsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = useCan(ref, Permission.manageSettings);
    return AsyncView<PublicSettings>(
      value: ref.watch(settingsProvider),
      onRetry: () => ref.invalidate(settingsProvider),
      builder: (settings) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!canEdit) const _ReadOnlyNote(),
            for (final m in settings.paymentMethods)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: _MethodCard(config: m, canEdit: canEdit)),
          ]),
        ),
      ),
    );
  }
}

PaymentMethodUpdate _updateFrom(PaymentMethodConfig c, {bool? enabled}) => PaymentMethodUpdate(
      method: c.method,
      enabled: enabled ?? c.enabled,
      accountNumber: c.accountNumber,
      accountName: c.accountName,
      walletType: c.walletType ?? (c.method.isMobileWallet ? WalletType.personal : null),
      proofRequired: c.proofRequired,
      charge: c.charge,
    );

class _MethodCard extends ConsumerWidget {
  final PaymentMethodConfig config;
  final bool canEdit;
  const _MethodCard({required this.config, required this.canEdit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = config;
    final color = AppColors.method(c.method);
    final subtitle = [
      if (c.accountNumber != null) c.accountNumber!,
      if (c.walletType != null) s.walletType(c.walletType!),
      if (c.proofRequired) s.proofRequired,
      '${s.paymentCharge}: ${c.charge.label ?? s.noCharge}',
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.12), child: Icon(methodIcon(c.method), color: color)),
          title: Text(s.method(c.method), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: subtitle.isEmpty ? null : Text(subtitle),
          trailing: Switch(
            value: c.enabled,
            onChanged: !canEdit
                ? null
                : (v) => runAdminAction(
                      context,
                      ref,
                      () => ref.read(repositoryProvider).updatePaymentMethod(_updateFrom(c, enabled: v)),
                      success: '${s.method(c.method)}: ${v ? s.enabled : s.disabled}',
                    ),
          ),
        ),
        ExpansionTile(
          title: Text(s.whatMembersSee, style: Theme.of(context).textTheme.bodyMedium),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, line) in c.instructions(s.bn).indexed)
              Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${i + 1}. $line')),
            if (canEdit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(s.edit),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (_) => _MethodEditor(config: c),
                  ),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}

class _MethodEditor extends ConsumerStatefulWidget {
  final PaymentMethodConfig config;
  const _MethodEditor({required this.config});

  @override
  ConsumerState<_MethodEditor> createState() => _MethodEditorState();
}

class _MethodEditorState extends ConsumerState<_MethodEditor> {
  final _form = GlobalKey<FormState>();
  late final _number = TextEditingController(text: widget.config.accountNumber ?? '');
  late final _name = TextEditingController(text: widget.config.accountName ?? '');
  late WalletType? _type = widget.config.walletType ?? (widget.config.method.isMobileWallet ? WalletType.personal : null);
  late bool _enabled = widget.config.enabled;
  late bool _proof = widget.config.proofRequired;
  late final _bps = TextEditingController(text: _pct(widget.config.charge.bps));
  late final _fixed = TextEditingController(text: _tk(widget.config.charge.fixed));
  late final _perAccount = TextEditingController(text: _tk(widget.config.charge.perAccount));
  late final _min = TextEditingController(text: _tk(widget.config.charge.min));
  late final _max = TextEditingController(text: widget.config.charge.max == null ? '' : _tk(widget.config.charge.max!));

  static String _tk(int paisa) => paisa == 0 ? '0' : paisaToInput(paisa);
  // Basis points read and write like paisa: 185 bps <-> "1.85".
  static String _pct(int bps) => bps == 0 ? '0' : paisaToInput(bps);

  /// Null when any field is invalid (the form validators report which).
  PaymentCharge? _charge() {
    final bps = parseBdtToPaisa(_bps.text);
    final fixed = parseBdtToPaisa(_fixed.text);
    final perAccount = parseBdtToPaisa(_perAccount.text);
    final min = parseBdtToPaisa(_min.text);
    final maxText = _max.text.trim();
    final max = maxText.isEmpty ? null : parseBdtToPaisa(maxText);
    if (bps == null || fixed == null || perAccount == null || min == null || (maxText.isNotEmpty && max == null)) {
      return null;
    }
    return PaymentCharge(bps: bps, fixed: fixed, perAccount: perAccount, min: min, max: max);
  }
  bool _busy = false;

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    for (final c in [_bps, _fixed, _perAccount, _min, _max]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final s = S.of(context);
    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).updatePaymentMethod(PaymentMethodUpdate(
            method: widget.config.method,
            enabled: _enabled,
            accountNumber: _number.text.trim().isEmpty ? null : _number.text.trim(),
            accountName: _name.text.trim(),
            walletType: _type,
            proofRequired: _proof,
            charge: _charge(),
          )),
      success: s.saved,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final m = widget.config.method;
    final wallet = m.isMobileWallet;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.method(m), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_enabled ? s.enabled : s.disabled),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            if (m != PaymentMethod.cash) ...[
              TextFormField(
                controller: _number,
                keyboardType: wallet ? TextInputType.phone : TextInputType.text,
                inputFormatters: wallet ? [FilteringTextInputFormatter.digitsOnly] : null,
                decoration: InputDecoration(labelText: wallet ? s.walletNumber : s.accountNumber, hintText: wallet ? '01XXXXXXXXX' : null),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (!_enabled && t.isEmpty) return null;
                  if (t.isEmpty) return s.fieldRequired;
                  if (wallet && !RegExp(r'^01[3-9]\d{8,9}$').hasMatch(t)) return s.invalidPhone;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _name, decoration: InputDecoration(labelText: s.accountName)),
            ],
            if (wallet) ...[
              const SizedBox(height: 16),
              Text(s.numberType, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              SegmentedButton<WalletType>(
                segments: [
                  for (final t in WalletType.values) ButtonSegment(value: t, label: Text(s.walletType(t))),
                ],
                selected: {_type ?? WalletType.personal},
                onSelectionChanged: (v) => setState(() => _type = v.first),
              ),
              const SizedBox(height: 6),
              Text(_type == WalletType.merchant ? s.merchantHint : s.personalHint,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.proofRequired),
              value: _proof,
              onChanged: (v) => setState(() => _proof = v),
            ),
            const SizedBox(height: 8),
            _ChargeFields(
              bps: _bps,
              fixed: _fixed,
              perAccount: _perAccount,
              min: _min,
              max: _max,
              preview: _charge(),
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _save, child: Text(s.save)),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Contribution rules
// ---------------------------------------------------------------------------

class _ContributionTab extends ConsumerWidget {
  const _ContributionTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final canEdit = useCan(ref, Permission.manageSettings);
    final month = cycleMonthOf(ref.watch(nowProvider));
    return AsyncView<ContributionSettings>(
      value: ref.watch(contributionSettingsProvider),
      onRetry: () => ref.invalidate(contributionSettingsProvider),
      builder: (c) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!canEdit) const _ReadOnlyNote(),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  MoneyRow(s.currentAmount, c.currentAmount, emphasize: true),
                  InfoRow(s.dueDay, s.dueDayValue(c.dueDay)),
                  MoneyRow(s.lateFeeAmount, c.lateFee),
                  InfoRow(s.graceDays, '${c.graceDays}'),
                  InfoRow(s.allowPartial, c.allowPartial ? s.yes : s.no),
                  if (canEdit)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(s.edit),
                        onPressed: () => _openEditor(context, c, month, changeAmount: false),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            if (canEdit)
              OutlinedButton.icon(
                icon: const Icon(Icons.price_change_outlined),
                label: Text(s.changeAmount),
                onPressed: () => _openEditor(context, c, month, changeAmount: true),
              ),
            SectionHeader(s.ruleHistory),
            Card(
              child: Column(children: [
                for (final r in c.rules)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      r.effectiveFrom.compareTo(month) > 0 ? Icons.schedule : Icons.check_circle_outline,
                      color: r.effectiveFrom.compareTo(month) > 0 ? AppColors.info : AppColors.success,
                    ),
                    title: Text('${s.effectiveFrom}: ${formatCycleMonth(r.effectiveFrom, s.locale)}'),
                    trailing: Text(formatBdt(r.amount, decimals: false), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  void _openEditor(BuildContext context, ContributionSettings c, String month, {required bool changeAmount}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RulesEditor(current: c, month: month, changeAmount: changeAmount),
    );
  }
}

class _RulesEditor extends ConsumerStatefulWidget {
  final ContributionSettings current;
  final String month;
  final bool changeAmount;
  const _RulesEditor({required this.current, required this.month, required this.changeAmount});

  @override
  ConsumerState<_RulesEditor> createState() => _RulesEditorState();
}

class _RulesEditorState extends ConsumerState<_RulesEditor> {
  final _form = GlobalKey<FormState>();
  late int _dueDay = widget.current.dueDay;
  late int _graceDays = widget.current.graceDays;
  late bool _partial = widget.current.allowPartial;
  late final _lateFee = TextEditingController(text: paisaToInput(widget.current.lateFee));
  final _amount = TextEditingController();
  late String _from = _futureMonths.first;
  bool _busy = false;

  List<String> get _futureMonths {
    final p = widget.month.split('-');
    return [
      for (var i = 1; i <= 12; i++)
        () {
          final d = DateTime.utc(int.parse(p[0]), int.parse(p[1]) + i);
          return '${d.year}-${d.month.toString().padLeft(2, '0')}';
        }(),
    ];
  }

  @override
  void dispose() {
    _lateFee.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final s = S.of(context);
    final ok = await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).updateContributionSettings(ContributionSettingsUpdate(
            newAmount: widget.changeAmount ? parseBdtToPaisa(_amount.text) : null,
            effectiveFrom: widget.changeAmount ? _from : null,
            dueDay: _dueDay,
            lateFee: parseBdtToPaisa(_lateFee.text) ?? 0,
            graceDays: _graceDays,
            allowPartial: _partial,
          )),
      success: s.saved,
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
            Text(widget.changeAmount ? s.changeAmount : s.contributionRules,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            if (widget.changeAmount) ...[
              MoneyRow(s.currentAmount, widget.current.currentAmount),
              const SizedBox(height: 8),
              TextFormField(
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: s.newAmount, prefixText: '৳ '),
                validator: (v) {
                  final p = parseBdtToPaisa(v ?? '');
                  return p == null || p <= 0 ? s.amountInvalid : null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _from,
                decoration: InputDecoration(labelText: s.effectiveFrom),
                items: [
                  for (final m in _futureMonths) DropdownMenuItem(value: m, child: Text(formatCycleMonth(m, s.locale))),
                ],
                onChanged: (v) => setState(() => _from = v!),
              ),
              const SizedBox(height: 8),
              Text(s.amountChangeNote, style: Theme.of(context).textTheme.bodySmall),
            ] else ...[
              DropdownButtonFormField<int>(
                initialValue: _dueDay,
                decoration: InputDecoration(labelText: s.dueDay),
                items: [for (var d = 1; d <= 28; d++) DropdownMenuItem(value: d, child: Text(s.dueDayValue(d)))],
                onChanged: (v) => setState(() => _dueDay = v!),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _lateFee,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: s.lateFeeAmount, prefixText: '৳ '),
                validator: (v) => parseBdtToPaisa(v ?? '') == null ? s.amountInvalid : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _graceDays,
                decoration: InputDecoration(labelText: s.graceDays),
                items: [for (var d = 0; d <= 15; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                onChanged: (v) => setState(() => _graceDays = v!),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.allowPartial),
                value: _partial,
                onChanged: (v) => setState(() => _partial = v),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(s.save)),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Payment charge fields
// ---------------------------------------------------------------------------

class _ChargeFields extends StatelessWidget {
  final TextEditingController bps;
  final TextEditingController fixed;
  final TextEditingController perAccount;
  final TextEditingController min;
  final TextEditingController max;
  final PaymentCharge? preview;
  final VoidCallback onChanged;

  const _ChargeFields({
    required this.bps,
    required this.fixed,
    required this.perAccount,
    required this.min,
    required this.max,
    required this.preview,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String? validate(String? v, {bool optional = false}) {
      final t = (v ?? '').trim();
      if (optional && t.isEmpty) return null;
      return parseBdtToPaisa(t) == null ? s.chargeInvalid : null;
    }

    Widget field(TextEditingController c, String label, {bool optional = false}) => TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(labelText: label, isDense: true),
          validator: (v) => validate(v, optional: optional),
          onChanged: (_) => onChanged(),
        );

    // Example on a ৳2,000 due for 2 accounts, so the president sees the effect.
    const exampleBase = 200000;
    final example = preview?.compute(exampleBase, 2);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.chargeSection, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: field(bps, s.chargePercent)),
        const SizedBox(width: 12),
        Expanded(child: field(fixed, s.chargeFixed)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: field(min, s.chargeMin)),
        const SizedBox(width: 12),
        Expanded(child: field(max, s.chargeMax, optional: true)),
      ]),
      const SizedBox(height: 12),
      field(perAccount, s.chargePerAccount),
      if (example != null) ...[
        const SizedBox(height: 6),
        Text(s.chargeExample(formatBdt(exampleBase, decimals: false), formatBdt(example)),
            style: Theme.of(context).textTheme.bodySmall),
      ],
    ]);
  }
}

// ---------------------------------------------------------------------------
// Member visibility
// ---------------------------------------------------------------------------

class _VisibilityTab extends ConsumerWidget {
  const _VisibilityTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final canEdit = useCan(ref, Permission.manageSettings);
    return AsyncView<PublicSettings>(
      value: ref.watch(settingsProvider),
      onRetry: () => ref.invalidate(settingsProvider),
      builder: (settings) {
        final v = settings.visibility;
        Future<void> save(MemberVisibility next) => runAdminAction(
              context,
              ref,
              () => ref.read(repositoryProvider).updateVisibility(next),
              success: s.saved,
            );
        Widget toggle(String label, bool value, MemberVisibility Function(bool) next) => SwitchListTile(
              title: Text(label),
              value: value,
              onChanged: canEdit ? (on) => save(next(on)) : null,
            );

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (!canEdit) const _ReadOnlyNote(),
              Text(s.visibilityHelp, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              Card(
                child: Column(children: [
                  toggle(s.showTotalSavings, v.totalSavings, (on) => MemberVisibility(
                        totalSavings: on, totalDps: v.totalDps,
                        totalMemberDeposits: v.totalMemberDeposits, totalMembers: v.totalMembers)),
                  toggle(s.showTotalDps, v.totalDps, (on) => MemberVisibility(
                        totalSavings: v.totalSavings, totalDps: on,
                        totalMemberDeposits: v.totalMemberDeposits, totalMembers: v.totalMembers)),
                  toggle(s.showTotalDeposits, v.totalMemberDeposits, (on) => MemberVisibility(
                        totalSavings: v.totalSavings, totalDps: v.totalDps,
                        totalMemberDeposits: on, totalMembers: v.totalMembers)),
                  toggle(s.showTotalMembers, v.totalMembers, (on) => MemberVisibility(
                        totalSavings: v.totalSavings, totalDps: v.totalDps,
                        totalMemberDeposits: v.totalMemberDeposits, totalMembers: on)),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Savings account, DPS and approvers
// ---------------------------------------------------------------------------

class _FundsSettingsTab extends ConsumerWidget {
  const _FundsSettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = useCan(ref, Permission.manageSettings);
    return AsyncView<SocietyFunds>(
      value: ref.watch(societyFundsProvider),
      onRetry: () => ref.invalidate(societyFundsProvider),
      builder: (f) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!canEdit) const _ReadOnlyNote(),
            _ApproversCard(current: f.requiredApprovals, canEdit: canEdit),
            const SizedBox(height: 12),
            _SavingsAccountForm(current: f.savings, canEdit: canEdit),
            const SizedBox(height: 12),
            _DpsConfigForm(current: f.dps, canEdit: canEdit),
          ]),
        ),
      ),
    );
  }
}

class _ApproversCard extends ConsumerStatefulWidget {
  final List<UserRole> current;
  final bool canEdit;
  const _ApproversCard({required this.current, required this.canEdit});

  @override
  ConsumerState<_ApproversCard> createState() => _ApproversCardState();
}

class _ApproversCardState extends ConsumerState<_ApproversCard> {
  late final _selected = {...widget.current};

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final changed = _selected.length != widget.current.length || !_selected.containsAll(widget.current);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.approversSetting, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(s.approversHelp, style: Theme.of(context).textTheme.bodySmall),
          for (final r in [UserRole.president, UserRole.secretary, UserRole.accountant])
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.role(r)),
              value: _selected.contains(r),
              onChanged: widget.canEdit
                  ? (on) => setState(() => on == true ? _selected.add(r) : _selected.remove(r))
                  : null,
            ),
          if (widget.canEdit)
            FilledButton(
              onPressed: changed && _selected.isNotEmpty
                  ? () => runAdminAction(
                        context,
                        ref,
                        () => ref.read(repositoryProvider).updateTransactionApprovers(_selected.toList()),
                        success: s.saved,
                      )
                  : null,
              child: Text(s.save),
            ),
        ]),
      ),
    );
  }
}

/// Text field for an amount in taka, stored as paisa.
String? _validTaka(S s, String? v, {bool allowZero = false}) {
  final p = parseBdtToPaisa(v ?? '');
  if (p == null || (!allowZero && p <= 0)) return s.amountInvalid;
  return null;
}

class _SavingsAccountForm extends ConsumerStatefulWidget {
  final SavingsAccountConfig? current;
  final bool canEdit;
  const _SavingsAccountForm({required this.current, required this.canEdit});

  @override
  ConsumerState<_SavingsAccountForm> createState() => _SavingsAccountFormState();
}

class _SavingsAccountFormState extends ConsumerState<_SavingsAccountForm> {
  final _form = GlobalKey<FormState>();
  late final _bank = TextEditingController(text: widget.current?.bankName ?? '');
  late final _branch = TextEditingController(text: widget.current?.branch ?? '');
  late final _name = TextEditingController(text: widget.current?.accountName ?? '');
  late final _number = TextEditingController(text: widget.current?.accountNumber ?? '');
  late final _opening = TextEditingController(text: paisaToInput(widget.current?.openingBalance ?? 0));

  @override
  void dispose() {
    for (final c in [_bank, _branch, _name, _number, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String? required(String? v) => (v ?? '').trim().isEmpty ? s.fieldRequired : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.savingsAccount, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextFormField(controller: _bank, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.bankName), validator: required),
            const SizedBox(height: 12),
            TextFormField(controller: _branch, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.branch)),
            const SizedBox(height: 12),
            TextFormField(controller: _name, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.accountName), validator: required),
            const SizedBox(height: 12),
            TextFormField(controller: _number, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.accountNumber), validator: required),
            const SizedBox(height: 12),
            TextFormField(
              controller: _opening,
              enabled: widget.canEdit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: s.openingBalance, prefixText: '৳ '),
              validator: (v) => _validTaka(s, v, allowZero: true),
            ),
            if (widget.canEdit) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  runAdminAction(
                    context,
                    ref,
                    () => ref.read(repositoryProvider).updateSavingsAccount(SavingsAccountConfig(
                          bankName: _bank.text.trim(),
                          branch: _branch.text.trim().isEmpty ? null : _branch.text.trim(),
                          accountName: _name.text.trim(),
                          accountNumber: _number.text.trim(),
                          openingBalance: parseBdtToPaisa(_opening.text)!,
                        )),
                    success: s.saved,
                  );
                },
                child: Text(s.save),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _DpsConfigForm extends ConsumerStatefulWidget {
  final DpsConfig? current;
  final bool canEdit;
  const _DpsConfigForm({required this.current, required this.canEdit});

  @override
  ConsumerState<_DpsConfigForm> createState() => _DpsConfigFormState();
}

class _DpsConfigFormState extends ConsumerState<_DpsConfigForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.current?.name ?? 'DPS');
  late final _bank = TextEditingController(text: widget.current?.bankName ?? '');
  late final _number = TextEditingController(text: widget.current?.accountNumber ?? '');
  late final _installment =
      TextEditingController(text: widget.current == null ? '' : paisaToInput(widget.current!.monthlyInstallment));
  late final _duration = TextEditingController(text: widget.current?.durationMonths.toString() ?? '');
  // Basis points read and write like paisa: 850 bps <-> "8.50".
  late final _rate = TextEditingController(text: widget.current == null ? '' : paisaToInput(widget.current!.profitRateBps));
  late String _start = widget.current?.startMonth ?? cycleMonthOf(DateTime.now());

  @override
  void dispose() {
    for (final c in [_name, _bank, _number, _installment, _duration, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  DpsConfig? _preview() {
    final installment = parseBdtToPaisa(_installment.text);
    final duration = int.tryParse(_duration.text.trim());
    final rate = parseBdtToPaisa(_rate.text);
    if (installment == null || duration == null || duration <= 0 || rate == null) return null;
    return DpsConfig(
      name: _name.text.trim(),
      bankName: _bank.text.trim(),
      accountNumber: _number.text.trim(),
      monthlyInstallment: installment,
      startMonth: _start,
      durationMonths: duration,
      profitRateBps: rate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String? required(String? v) => (v ?? '').trim().isEmpty ? s.fieldRequired : null;
    final preview = _preview();
    final months = monthsBack(DateTime.now(), 36, forward: 12)..sort((a, b) => b.compareTo(a));
    if (!months.contains(_start)) months.insert(0, _start);
    final numberInput = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          onChanged: () => setState(() {}),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.dps, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextFormField(controller: _name, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.dpsName), validator: required),
            const SizedBox(height: 12),
            TextFormField(controller: _bank, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.bankName), validator: required),
            const SizedBox(height: 12),
            TextFormField(controller: _number, enabled: widget.canEdit, decoration: InputDecoration(labelText: s.dpsAccountNumber), validator: required),
            const SizedBox(height: 12),
            TextFormField(
              controller: _installment,
              enabled: widget.canEdit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numberInput,
              decoration: InputDecoration(labelText: s.dpsMonthly, prefixText: '৳ '),
              validator: (v) => _validTaka(s, v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _start,
              decoration: InputDecoration(labelText: s.dpsStartMonth),
              items: [for (final m in months) DropdownMenuItem(value: m, child: Text(formatCycleMonth(m, s.locale)))],
              onChanged: widget.canEdit ? (v) => setState(() => _start = v ?? _start) : null,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _duration,
                  enabled: widget.canEdit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(labelText: s.dpsDurationMonths),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return n == null || n <= 0 || n > 240 ? s.fieldRequired : null;
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _rate,
                  enabled: widget.canEdit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numberInput,
                  decoration: InputDecoration(labelText: s.profitRate, suffixText: '%'),
                  validator: (v) => _validTaka(s, v, allowZero: true),
                ),
              ),
            ]),
            if (preview != null) ...[
              const SizedBox(height: 12),
              InfoRow(s.dpsDuration,
                  '${formatCycleMonth(preview.startMonth, s.locale)} – ${formatCycleMonth(preview.lastMonth, s.locale)}'),
              MoneyRow(s.dpsPrincipal, preview.totalPrincipal),
              MoneyRow('${s.estimatedProfit} (${s.estimatedNote})', preview.estimatedProfit),
              MoneyRow(s.expectedMaturity, preview.estimatedMaturityAmount, emphasize: true),
            ],
            if (widget.canEdit) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  final c = _preview();
                  if (c == null) return;
                  runAdminAction(context, ref, () => ref.read(repositoryProvider).updateDpsConfig(c), success: s.saved);
                },
                child: Text(s.save),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Society (organisation) info and logo
// ---------------------------------------------------------------------------

class _OrgTab extends ConsumerWidget {
  const _OrgTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = useCan(ref, Permission.manageSettings);
    return AsyncView<PublicSettings>(
      value: ref.watch(settingsProvider),
      onRetry: () => ref.invalidate(settingsProvider),
      builder: (settings) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!canEdit) const _ReadOnlyNote(),
            _OrgForm(org: settings.org, canEdit: canEdit),
          ]),
        ),
      ),
    );
  }
}

class _OrgForm extends ConsumerStatefulWidget {
  final OrgInfo org;
  final bool canEdit;
  const _OrgForm({required this.org, required this.canEdit});

  @override
  ConsumerState<_OrgForm> createState() => _OrgFormState();
}

class _OrgFormState extends ConsumerState<_OrgForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.org.name);
  late final _nameBn = TextEditingController(text: widget.org.nameBn ?? '');
  late final _phone = TextEditingController(text: widget.org.phone ?? '');
  late final _address = TextEditingController(text: widget.org.address ?? '');
  late final _reg = TextEditingController(text: widget.org.registrationNumber ?? '');
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _nameBn, _phone, _address, _reg]) {
      c.dispose();
    }
    super.dispose();
  }

  OrgInfo get _value => OrgInfo(
        name: _name.text.trim(),
        nameBn: _nameBn.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        registrationNumber: _reg.text.trim(),
      );

  Future<void> _save({String? logoPath, bool removeLogo = false}) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final s = S.of(context);
    await runAdminAction(
      context,
      ref,
      () => ref.read(repositoryProvider).updateOrgInfo(_value, logoFilePath: logoPath, removeLogo: removeLogo),
      success: s.saved,
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Widget field(TextEditingController c, String label, {bool required = false, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
            controller: c,
            enabled: widget.canEdit,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
            validator: required ? (v) => (v ?? '').trim().isEmpty ? s.fieldRequired : null : null,
          ),
        );

    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const AppLogo(size: 72, borderRadius: 16, showShadow: false),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.logo, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text(s.logoHint, style: Theme.of(context).textTheme.bodySmall),
                  if (widget.canEdit)
                    Wrap(spacing: 8, children: [
                      TextButton.icon(
                        icon: const Icon(Icons.image_outlined),
                        label: Text(s.changeLogo),
                        onPressed: _busy
                            ? null
                            : () async {
                                final file = await ImagePicker()
                                    .pickImage(source: ImageSource.gallery, maxWidth: 400, maxHeight: 400, imageQuality: 80);
                                if (file != null) await _save(logoPath: file.path);
                              },
                      ),
                      if (widget.org.logoUrl != null)
                        TextButton(
                          onPressed: _busy ? null : () => _save(removeLogo: true),
                          child: Text(s.removeLogo),
                        ),
                    ]),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              field(_nameBn, s.orgNameBn),
              field(_name, s.orgName, required: true),
              field(_phone, s.orgPhone),
              field(_address, s.address, lines: 2),
              field(_reg, s.registrationNo),
              if (widget.canEdit) FilledButton(onPressed: _busy ? null : () => _save(), child: Text(s.save)),
            ]),
          ),
        ),
      ]),
    );
  }
}
