import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/images.dart';
import '../widgets/paged_list.dart';
import 'admin_common.dart';

class AdminMembersScreen extends ConsumerStatefulWidget {
  const AdminMembersScreen({super.key});

  @override
  ConsumerState<AdminMembersScreen> createState() => _AdminMembersScreenState();
}

class _AdminMembersScreenState extends ConsumerState<AdminMembersScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  MemberStatus? _status;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.members)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: TextField(
            controller: _search,
            onChanged: _onQuery,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: s.searchMembers,
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      }),
            ),
          ),
        ),
        ChoiceChips<MemberStatus?>(
          value: _status,
          onSelected: (v) => setState(() => _status = v),
          options: [
            (null, s.all),
            (MemberStatus.active, s.memberStatus(MemberStatus.active)),
            (MemberStatus.inactive, s.memberStatus(MemberStatus.inactive)),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: PagedList<MemberRow>(
            reloadToken: (_query, _status, ref.watch(adminRevisionProvider)),
            fetch: (cursor) => repo.members(query: _query, status: _status, cursor: cursor),
            empty: EmptyView(icon: Icons.person_search, message: s.nothingHere),
            padding: const EdgeInsets.all(12),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, m) => _MemberTile(member: m),
          ),
        ),
      ]),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final MemberRow member;
  const _MemberTile({required this.member});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final m = member;
    final staffRoles = m.roles.where((r) => r != UserRole.member);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: MemberAvatar(name: m.name, photoUrl: m.photoUrl),
        title: Row(children: [
          Flexible(child: Text(m.name, overflow: TextOverflow.ellipsis)),
          for (final r in staffRoles) ...[
            const SizedBox(width: 6),
            StatusChip(label: s.role(r), color: AppColors.info),
          ],
        ]),
        subtitle: Text('${m.memberNumber} · ${m.phone}\n${s.accountsCount(m.activeAccounts)}'
            '${m.currentMonthStatus != null ? ' · ${s.cycleStatus(m.currentMonthStatus!)}' : ''}'),
        isThreeLine: true,
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatBdt(m.currentBalance, decimals: false), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          StatusChip(
            label: s.memberStatus(m.status),
            color: m.status == MemberStatus.active ? AppColors.success : AppColors.neutral,
          ),
        ]),
        onTap: () => context.go('/admin/members/${m.id}'),
      ),
    );
  }
}

class AdminMemberDetailScreen extends ConsumerWidget {
  final String memberId;
  const AdminMemberDetailScreen({super.key, required this.memberId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final myId = ref.watch(meProvider).valueOrNull?.memberId;
    return Scaffold(
      appBar: AppBar(title: Text(s.memberDetails)),
      body: AsyncView<MemberDetail>(
        value: ref.watch(memberDetailProvider(memberId)),
        onRetry: () => ref.invalidate(memberDetailProvider(memberId)),
        builder: (d) {
          final p = d.profile;
          final canManage = useCan(ref, Permission.manageMembers) && myId != p.memberId;
          final active = p.status == MemberStatus.active;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      MemberAvatar(name: p.name, photoUrl: p.photoUrl, radius: 34),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name,
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                          Text(p.memberNumber),
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            StatusChip(
                                label: s.memberStatus(p.status),
                                color: active ? AppColors.success : AppColors.neutral),
                            for (final r in p.roles.where((r) => r != UserRole.member))
                              StatusChip(label: s.role(r), color: AppColors.info),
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
                    child: Column(children: [
                      InfoRow(s.phone, p.phone, trailing: CopyButton(p.phone)),
                      if (p.email != null) InfoRow(s.email, p.email!),
                      if (p.address != null) InfoRow(s.address, p.address!),
                      if (p.nid != null) InfoRow(s.nid, p.nid!),
                      InfoRow(s.memberSince, formatDate(p.joinedAt, s.locale)),
                      const Divider(height: 20),
                      MoneyRow(s.totalDeposited, p.summary.totalDeposited),
                      MoneyRow(s.currentBalance, p.summary.currentBalance, emphasize: true),
                      if (p.summary.arrearMonths > 0)
                        InfoRow(s.outstanding,
                            s.arrearsShort(p.summary.arrearMonths, formatBdt(p.summary.totalOutstanding, decimals: false))),
                    ]),
                  ),
                ),
                SectionHeader(s.nominee),
                NomineeCard(nominee: p.nominee),
                SectionHeader(s.accounts),
                Card(
                  child: Column(children: [
                    for (final a in d.accounts)
                      ListTile(
                        title: Text(a.label ?? a.accountNumber),
                        subtitle: Text('${a.accountNumber} · ${s.openedOn}: ${formatDate(a.openedAt, s.locale)}'),
                        trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(formatBdt(a.currentBalance, decimals: false),
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              StatusChip(label: s.accountStatus(a.status), color: AppColors.account(a.status)),
                            ]),
                      ),
                  ]),
                ),
                SectionHeader(s.recentMonths),
                Card(
                  child: Column(children: [
                    for (final c in d.recentCycles)
                      ListTile(
                        dense: true,
                        title: Text(formatCycleMonth(c.month, s.locale)),
                        subtitle: c.lateFee > 0 || c.waivedLateFee > 0
                            ? Text(c.lateFee > 0
                                ? '${s.lateFee}: ${formatBdt(c.lateFee, decimals: false)}'
                                : '${s.lateFeeWaived}: ${formatBdt(c.waivedLateFee, decimals: false)}')
                            : null,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(formatBdt(c.status.isSettled ? c.paidAmount : c.outstanding, decimals: false)),
                          const SizedBox(width: 8),
                          StatusChip(label: s.cycleStatus(c.status), color: AppColors.cycle(c.status)),
                        ]),
                      ),
                  ]),
                ),
                if (canManage) ...[
                  const SizedBox(height: 20),
                  if (useCan(ref, Permission.manageRoles)) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.admin_panel_settings_outlined),
                      label: Text(s.t('পদবী/দায়িত্ব পরিবর্তন', 'Change Staff Roles')),
                      onPressed: () async {
                        final selected = await showDialog<List<UserRole>>(
                          context: context,
                          builder: (c) => _RoleSelectionDialog(initialRoles: p.roles),
                        );
                        if (selected == null || !context.mounted) return;
                        await runAdminAction(
                          context,
                          ref,
                          () => ref.read(repositoryProvider).setMemberRoles(p.memberId, selected),
                          success: s.t('পদবী/দায়িত্ব আপডেট করা হয়েছে', 'Staff roles updated successfully'),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (canResetPasswordOf(ref.watch(meProvider).valueOrNull?.roles ?? const [], p.roles) &&
                      p.emailLogin &&
                      p.email != null) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.forward_to_inbox),
                      label: Text(s.emailResetLink),
                      onPressed: () async {
                        if (!await confirmDialog(context, s.emailResetLinkConfirm(p.name, p.email!)) ||
                            !context.mounted) {
                          return;
                        }
                        await runAdminAction(
                          context,
                          ref,
                          () => ref.read(repositoryProvider).sendPasswordResetEmail(p.email!),
                          success: s.resetLinkSent(p.email!),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (canResetPasswordOf(ref.watch(meProvider).valueOrNull?.roles ?? const [], p.roles)) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.lock_reset),
                      label: Text(s.resetMemberPassword),
                      onPressed: () async {
                        if (!await confirmDialog(context, s.resetPasswordConfirm(p.name)) || !context.mounted) return;
                        String? temp;
                        final ok = await runAdminAction(context, ref, () async {
                          temp = await ref.read(repositoryProvider).resetMemberPassword(p.memberId);
                        });
                        if (!ok || temp == null || !context.mounted) return;
                        await showDialog<void>(
                          context: context,
                          builder: (c) => AlertDialog(
                            icon: const Icon(Icons.lock_reset, size: 40),
                            title: Text(s.newTemporaryPassword),
                            content: Column(mainAxisSize: MainAxisSize.min, children: [
                              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                SelectableText(temp!,
                                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 2)),
                                CopyButton(temp!),
                              ]),
                              const SizedBox(height: 12),
                              Text(s.temporaryPasswordHint(p.memberNumber), textAlign: TextAlign.center),
                            ]),
                            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.ok))],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: active ? AppColors.danger : AppColors.success),
                    icon: Icon(active ? Icons.person_off_outlined : Icons.person_outline),
                    label: Text(active ? s.deactivate : s.activate),
                    onPressed: () async {
                      final why = await askText(
                        context,
                        title: active ? s.deactivate : s.activate,
                        label: s.reason,
                        message: active ? s.deactivateConfirm(p.name) : s.activateConfirm(p.name),
                        destructive: active,
                      );
                      if (why == null || !context.mounted) return;
                      await runAdminAction(
                        context,
                        ref,
                        () => ref.read(repositoryProvider).setMemberStatus(
                            p.memberId, active ? MemberStatus.inactive : MemberStatus.active, why),
                        success: s.statusUpdated,
                      );
                    },
                  ),
                ],
                const SizedBox(height: 24),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _RoleSelectionDialog extends StatefulWidget {
  final List<UserRole> initialRoles;
  const _RoleSelectionDialog({required this.initialRoles});

  @override
  State<_RoleSelectionDialog> createState() => _RoleSelectionDialogState();
}

class _RoleSelectionDialogState extends State<_RoleSelectionDialog> {
  late Set<UserRole> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set.from(widget.initialRoles);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    const availableStaffRoles = [
      UserRole.accountant,
      UserRole.secretary,
      UserRole.president,
      UserRole.admin,
    ];

    return AlertDialog(
      title: Text(s.t('পদবী/দায়িত্ব নির্বাচন করুন', 'Select Staff Roles')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in availableStaffRoles)
            CheckboxListTile(
              title: Text(s.role(r)),
              value: _selected.contains(r),
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selected.add(r);
                  } else {
                    _selected.remove(r);
                  }
                });
              },
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected.toList()),
          child: Text(s.save),
        ),
      ],
    );
  }
}

class NomineeCard extends StatelessWidget {
  final Nominee? nominee;
  final VoidCallback? onEdit;
  const NomineeCard({super.key, required this.nominee, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final n = nominee;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: n == null
            ? Row(children: [
                Expanded(child: Text(s.noNominee)),
                if (onEdit != null) TextButton.icon(onPressed: onEdit, icon: const Icon(Icons.add), label: Text(s.addNominee)),
              ])
            : Column(children: [
                InfoRow(s.fullName, n.name, emphasize: true),
                InfoRow(s.relation, n.relation),
                if (n.phone != null) InfoRow(s.phone, n.phone!),
                if (n.nid != null) InfoRow(s.nid, n.nid!),
                if (n.address != null) InfoRow(s.address, n.address!),
                if (onEdit != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(onPressed: onEdit, icon: const Icon(Icons.edit_outlined), label: Text(s.edit)),
                  ),
              ]),
      ),
    );
  }
}
