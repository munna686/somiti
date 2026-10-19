import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/images.dart';
import '../widgets/paged_list.dart';
import 'admin_common.dart';
import 'admin_members.dart' show NomineeCard;

// ---------------------------------------------------------------------------
// Membership applications
// ---------------------------------------------------------------------------

class AdminApplicationsScreen extends ConsumerStatefulWidget {
  const AdminApplicationsScreen({super.key});

  @override
  ConsumerState<AdminApplicationsScreen> createState() => _AdminApplicationsScreenState();
}

class _AdminApplicationsScreenState extends ConsumerState<AdminApplicationsScreen> {
  ApplicationStatus? _status = ApplicationStatus.pending;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.applications)),
      body: Column(children: [
        ChoiceChips<ApplicationStatus?>(
          value: _status,
          onSelected: (v) => setState(() => _status = v),
          options: [
            for (final st in ApplicationStatus.values) (st, s.applicationStatus(st)),
            (null, s.all),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: PagedList<MembershipApplication>(
            reloadToken: (_status, ref.watch(adminRevisionProvider)),
            fetch: (cursor) => repo.applications(status: _status, cursor: cursor),
            empty: EmptyView(icon: Icons.inbox_outlined, message: s.noApplications),
            padding: const EdgeInsets.all(12),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, a) => Card(
              child: ListTile(
                leading: MemberAvatar(name: a.name, photoUrl: a.photoUrl),
                title: Text(a.name),
                subtitle: Text('${a.phone} · ${s.accountsCount(a.accounts)}\n${formatDate(a.submittedAt, s.locale)}'),
                isThreeLine: true,
                trailing: StatusChip(label: s.applicationStatus(a.status), color: _statusColor(a.status)),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _ApplicationSheet(app: a),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

Color _statusColor(ApplicationStatus st) => switch (st) {
      ApplicationStatus.pending => AppColors.warning,
      ApplicationStatus.approved => AppColors.success,
      ApplicationStatus.rejected => AppColors.danger,
    };

class _ApplicationSheet extends ConsumerWidget {
  final MembershipApplication app;
  const _ApplicationSheet({required this.app});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final a = app;
    final canReview = a.status == ApplicationStatus.pending && useCan(ref, Permission.reviewApplications);
    final repo = ref.read(repositoryProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => SafeArea(
        child: ListView(controller: controller, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Row(children: [
            MemberAvatar(name: a.name, photoUrl: a.photoUrl, radius: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(a.reference),
              ]),
            ),
            StatusChip(label: s.applicationStatus(a.status), color: _statusColor(a.status)),
          ]),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                InfoRow(s.phone, a.phone, trailing: CopyButton(a.phone)),
                if (a.email != null) InfoRow(s.email, a.email!),
                InfoRow(s.nid, a.nid),
                if (a.dateOfBirth != null) InfoRow(s.dateOfBirth, formatDate(a.dateOfBirth!, s.locale)),
                InfoRow(s.address, a.address),
                InfoRow(s.numberOfAccounts, '${a.accounts}'),
                InfoRow(s.submittedOn, formatDateTime(a.submittedAt, s.locale)),
                if (a.reviewedByName != null) InfoRow(s.reviewedBy, a.reviewedByName!),
                if (a.reviewNote != null) InfoRow(s.reason, a.reviewNote!),
                if (a.memberNumber != null) InfoRow(s.memberNumber, a.memberNumber!),
              ]),
            ),
          ),
          SectionHeader(s.nomineeInfo),
          NomineeCard(nominee: a.nominee),
          if (canReview) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.how_to_reg),
              label: Text(s.approve),
              onPressed: () async {
                final approveParams = await showDialog<ApproveApplicationParams>(
                  context: context,
                  builder: (c) => _ApproveApplicationDialog(name: a.name, accountsCount: a.accounts),
                );
                if (approveParams == null || !context.mounted) return;
                try {
                  final tempPassword = await repo.approveApplication(
                    a.id,
                    roles: approveParams.roles,
                    startMonth: approveParams.startMonth,
                    includeLateFee: approveParams.includeLateFee,
                  );
                  ref.read(adminRevisionProvider.notifier).state++;
                  final list = await repo.applications();
                  final updatedApp = list.items.firstWhere((x) => x.id == a.id, orElse: () => a);
                  final code = updatedApp.memberNumber ?? '';
                  final rolesText = approveParams.roles.where((r) => r != UserRole.member).map(s.role).join(', ');
                  final feeInfo = approveParams.includeLateFee
                      ? '\nবকেয়া বিলম্ব ফি: অন্তর্ভুক্ত (জরিমানা সহ)'
                      : '\nবিলম্ব ফি: মওকুফ (জরিমানা ছাড়া)';
                  if (!context.mounted) return;
                  await showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      icon: const Icon(Icons.check_circle, color: AppColors.success, size: 48),
                      title: Text(s.t('সদস্যপদ অনুমোদিত', 'Membership Approved')),
                      content: Text(
                        s.t('আবেদন অনুমোদন করা হয়েছে।\nনতুন সদস্য কোড: $code\nকার্যকর শুরুর মাস: ${_formatMonthLabelBn(approveParams.startMonth)}$feeInfo\nঅস্থায়ী পাসওয়ার্ড: ${tempPassword ?? '123456'}\n(সদস্যকে জানান — প্রথম লগইনে বদলাতে হবে)\nসদস্যের ইমেইল থাকলে তিনি ইমেইল দিয়ে লগইন করবেন; পাসওয়ার্ড সেটের লিংকও মেইলে গেছে।${rolesText.isNotEmpty ? '\nপদবী: $rolesText' : ''}',
                            'Application approved.\nNew Member Code: $code\nStart Month: ${approveParams.startMonth}\nTemporary password: ${tempPassword ?? '123456'}\n(Give it to the member — it must be changed at first login)\nIf they gave an e-mail, they log in with it; a set-password link was e-mailed too.${rolesText.isNotEmpty ? '\nRole: $rolesText' : ''}'),
                        textAlign: TextAlign.center,
                      ),
                      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(s.ok))],
                    ),
                  );
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.cancel_outlined),
              label: Text(s.reject),
              onPressed: () async {
                final why = await askText(context, title: s.reject, label: s.reason, destructive: true, confirmLabel: s.reject);
                if (why == null || !context.mounted) return;
                final ok = await runAdminAction(context, ref, () => repo.rejectApplication(a.id, why), success: s.saved);
                if (ok && context.mounted) Navigator.pop(context);
              },
            ),
          ],
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Audit log
// ---------------------------------------------------------------------------

class AdminAuditScreen extends ConsumerWidget {
  const AdminAuditScreen({super.key});

  static IconData _icon(String action) => switch (action) {
        'PAYMENT_VERIFIED' => Icons.verified_outlined,
        'PAYMENT_REJECTED' => Icons.cancel_outlined,
        'PAYMENT_CLARIFICATION_REQUESTED' => Icons.help_outline,
        'LATE_FEE_WAIVED' => Icons.money_off,
        'MEMBER_ACTIVATED' || 'MEMBER_DEACTIVATED' => Icons.manage_accounts_outlined,
        'APPLICATION_APPROVED' || 'APPLICATION_REJECTED' => Icons.person_add_alt,
        _ => Icons.tune,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.auditLog)),
      body: PagedList<AuditLogEntry>(
        reloadToken: ref.watch(adminRevisionProvider),
        fetch: (cursor) => repo.auditLog(cursor: cursor),
        empty: EmptyView(icon: Icons.history, message: s.nothingHere),
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, e) => ListTile(
          leading: CircleAvatar(child: Icon(_icon(e.action), size: 20)),
          title: Text(s.auditAction(e.action)),
          subtitle: Text('${e.summary}\n${e.actorName} (${s.role(e.actorRole)}) · ${formatDateTime(e.at, s.locale)}'),
          isThreeLine: true,
        ),
      ),
    );
  }
}

class ApproveApplicationParams {
  final List<UserRole> roles;
  final String startMonth;
  final bool includeLateFee;

  const ApproveApplicationParams({
    required this.roles,
    required this.startMonth,
    required this.includeLateFee,
  });
}

String _formatMonthLabelBn(String ym) {
  final parts = ym.split('-');
  if (parts.length < 2) return ym;
  final y = parts[0];
  final m = int.tryParse(parts[1]) ?? 1;
  const bnMonths = [
    'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
    'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'
  ];
  return '${bnMonths[(m - 1).clamp(0, 11)]} $y ($ym)';
}

class _ApproveApplicationDialog extends ConsumerStatefulWidget {
  final String name;
  final int accountsCount;
  const _ApproveApplicationDialog({required this.name, required this.accountsCount});

  @override
  ConsumerState<_ApproveApplicationDialog> createState() => _ApproveApplicationDialogState();
}

class _ApproveApplicationDialogState extends ConsumerState<_ApproveApplicationDialog> {
  final Set<UserRole> _selectedRoles = {UserRole.member};
  late String _currentMonth;
  late String _selectedMonth;
  bool _includeLateFee = false;
  late List<String> _monthOptions;

  @override
  void initState() {
    super.initState();
    final now = ref.read(nowProvider);
    _currentMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _selectedMonth = _currentMonth;

    final options = <String>[];
    // 1 next month
    final next = DateTime(now.year, now.month + 1, 1);
    options.add('${next.year}-${next.month.toString().padLeft(2, '0')}');
    // current month
    options.add(_currentMonth);
    // past 12 months
    for (int i = 1; i <= 12; i++) {
      final past = DateTime(now.year, now.month - i, 1);
      options.add('${past.year}-${past.month.toString().padLeft(2, '0')}');
    }
    _monthOptions = options;
  }

  int get _pastMonthsCount {
    try {
      final curParts = _currentMonth.split('-');
      final selParts = _selectedMonth.split('-');
      final cy = int.parse(curParts[0]), cm = int.parse(curParts[1]);
      final sy = int.parse(selParts[0]), sm = int.parse(selParts[1]);
      return ((cy - sy) * 12 + (cm - sm)).clamp(0, 120);
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    const availableStaffRoles = [
      UserRole.accountant,
      UserRole.secretary,
      UserRole.president,
    ];
    final pastCount = _pastMonthsCount;

    return AlertDialog(
      title: Text(s.t('${widget.name}-এর আবেদন অনুমোদন', 'Approve Application for ${widget.name}')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Roles
            Text(
              s.t('পদবী নির্ধারণ করুন:', 'Assign initial role:'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(s.role(UserRole.member)),
              value: true,
              onChanged: null,
            ),
            // Staff roles are granted only by the president.
            if (useCan(ref, Permission.manageRoles))
            for (final r in availableStaffRoles)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(s.role(r)),
                value: _selectedRoles.contains(r),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedRoles.add(r);
                    } else {
                      _selectedRoles.remove(r);
                    }
                  });
                },
              ),
            const Divider(height: 24),

            // 2. Start Month Selection
            Text(
              s.t('টাকা জমা শুরুর মাস:', 'Contribution Start Month:'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _selectedMonth,
              isExpanded: true,
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                prefixIcon: const Icon(Icons.calendar_month, size: 20),
              ),
              items: _monthOptions.map((m) {
                String suffix = '';
                if (m == _currentMonth) {
                  suffix = ' (বর্তমান মাস)';
                } else if (m.compareTo(_currentMonth) > 0) {
                  suffix = ' (আগামী মাস)';
                } else {
                  final diff = _monthDiff(m, _currentMonth);
                  suffix = ' ($diff মাস বকেয়া)';
                }
                return DropdownMenuItem<String>(
                  value: m,
                  child: Text(
                    '${_formatMonthLabelBn(m)}$suffix',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: m == _currentMonth ? FontWeight.bold : FontWeight.normal,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedMonth = val);
                }
              },
            ),

            // 3. Past month warning and fine selection card
            if (pastCount > 0) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'পূর্ববর্তী মাস ($pastCount মাস বকেয়া)',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'আগের মাসগুলোর বকেয়া কিস্তির সাথে বিলম্ব ফি / জরিমানা যোগ করবেন?',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _includeLateFee = false),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: !_includeLateFee ? AppColors.success : Colors.grey.shade400,
                            width: !_includeLateFee ? 1.8 : 1.0,
                          ),
                          color: !_includeLateFee ? AppColors.success.withValues(alpha: 0.08) : Colors.transparent,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              !_includeLateFee ? Icons.check_circle : Icons.radio_button_unchecked,
                              color: !_includeLateFee ? AppColors.success : Colors.grey,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('জরিমানা ছাড়া (মওকুফ)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                  Text('শুধুমাত্র মূল কিস্তি বকেয়া থাকবে, জরিমানা কাটা হবে না', style: TextStyle(fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _includeLateFee = true),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _includeLateFee ? AppColors.warning : Colors.grey.shade400,
                            width: _includeLateFee ? 1.8 : 1.0,
                          ),
                          color: _includeLateFee ? AppColors.warning.withValues(alpha: 0.08) : Colors.transparent,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _includeLateFee ? Icons.check_circle : Icons.radio_button_unchecked,
                              color: _includeLateFee ? AppColors.warning : Colors.grey,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('জরিমানা সহ অনুমোদন', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                  Text('বকেয়া মাসগুলোর জন্য নির্ধারিত বিলম্ব ফি যোগ হবে', style: TextStyle(fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () async {
            // If past month is selected, confirm with popup as requested
            bool lateFeeChoice = _includeLateFee;
            if (pastCount > 0) {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  icon: const Icon(Icons.help_outline, color: AppColors.warning, size: 44),
                  title: const Text('বকেয়া মাসের জরিমানা নির্ধারণ'),
                  content: Text(
                    'আপনি পূর্ববর্তী মাস (${_formatMonthLabelBn(_selectedMonth)}) নির্বাচন করেছেন '
                    '($pastCount মাস বকেয়া)।\n\n'
                    'আগের মাসগুলোর জরিমানা সহ অনুমোদন করবেন নাকি জরিমানা ছাড়া?'
                  ),
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('জরিমানা ছাড়া (মওকুফ)'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.warning),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('জরিমানা সহ অনুমোদন'),
                    ),
                  ],
                ),
              );
              if (confirmed == null) return;
              lateFeeChoice = confirmed;
            }

            if (!context.mounted) return;
            Navigator.pop(
              context,
              ApproveApplicationParams(
                roles: _selectedRoles.toList(),
                startMonth: _selectedMonth,
                includeLateFee: lateFeeChoice,
              ),
            );
          },
          child: Text(s.confirm),
        ),
      ],
    );
  }

  int _monthDiff(String start, String current) {
    try {
      final s = start.split('-');
      final c = current.split('-');
      final sy = int.parse(s[0]), sm = int.parse(s[1]);
      final cy = int.parse(c[0]), cm = int.parse(c[1]);
      return ((cy - sy) * 12 + (cm - sm)).clamp(0, 120);
    } catch (_) {
      return 0;
    }
  }
}
