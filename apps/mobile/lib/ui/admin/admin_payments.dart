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

/// Accountant's queue. `pendingVerification` stands for every waiting state.
class AdminPaymentsScreen extends ConsumerStatefulWidget {
  const AdminPaymentsScreen({super.key});

  @override
  ConsumerState<AdminPaymentsScreen> createState() => _AdminPaymentsScreenState();
}

class _AdminPaymentsScreenState extends ConsumerState<AdminPaymentsScreen> {
  SubmissionStatus? _filter = SubmissionStatus.pendingVerification;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.verify)),
      body: Column(children: [
        ChoiceChips<SubmissionStatus?>(
          value: _filter,
          onSelected: (v) => setState(() => _filter = v),
          options: [
            (SubmissionStatus.pendingVerification, s.pending),
            (SubmissionStatus.verified, s.submissionStatus(SubmissionStatus.verified)),
            (SubmissionStatus.rejected, s.submissionStatus(SubmissionStatus.rejected)),
            (null, s.all),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: PagedList<PaymentReview>(
            reloadToken: (_filter, ref.watch(adminRevisionProvider), ref.watch(financialRevisionProvider)),
            fetch: (cursor) => repo.paymentQueue(status: _filter, cursor: cursor),
            empty: EmptyView(icon: Icons.task_alt, message: s.noPendingPayments),
            padding: const EdgeInsets.all(12),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, r) => _ReviewTile(review: r),
          ),
        ),
      ]),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  final PaymentReview review;
  const _ReviewTile({required this.review});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = review.payment;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: MemberAvatar(name: review.memberName, photoUrl: review.memberPhotoUrl),
        title: Row(children: [
          Flexible(child: Text(review.memberName, overflow: TextOverflow.ellipsis)),
          if (review.possibleDuplicate) ...[
            const SizedBox(width: 6),
            const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 18),
          ],
        ]),
        subtitle: Text([
          '${s.method(p.method)}${p.transactionId != null ? ' · ${p.transactionId}' : ''}',
          '${formatCycleMonth(p.cycleMonth, s.locale)} · ${formatDateTime(p.submittedAt, s.locale)}',
        ].join('\n')),
        isThreeLine: true,
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatBdt(p.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          StatusChip(label: s.submissionStatus(p.status), color: AppColors.submission(p.status)),
        ]),
        onTap: () => context.go('/admin/payments/${p.id}'),
      ),
    );
  }
}

class AdminPaymentReviewScreen extends ConsumerWidget {
  final String submissionId;
  const AdminPaymentReviewScreen({super.key, required this.submissionId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.paymentDetails)),
      body: AsyncView<PaymentReview>(
        value: ref.watch(paymentReviewProvider(submissionId)),
        onRetry: () => ref.invalidate(paymentReviewProvider(submissionId)),
        builder: (r) {
          final p = r.payment;
          final diff = p.amount - p.expectedAmount;
          final canAct = p.status.isPending && useCan(ref, Permission.verifyPayments);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (r.possibleDuplicate)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      color: AppColors.danger.withValues(alpha: 0.08),
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                        title: Text(s.possibleDuplicate),
                      ),
                    ),
                  ),
                Card(
                  child: ListTile(
                    leading: MemberAvatar(name: r.memberName, photoUrl: r.memberPhotoUrl, radius: 24),
                    title: Text(r.memberName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${r.memberNumber} · ${r.accountNumbers.join(', ')}'),
                    trailing: StatusChip(label: s.submissionStatus(p.status), color: AppColors.submission(p.status)),
                    onTap: () => context.go('/admin/members/${r.memberId}'),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      MoneyRow(s.expectedAmount, p.expectedAmount),
                      MoneyRow(s.submittedAmount, p.amount, emphasize: true),
                      if (diff != 0)
                        InfoRow(s.difference, '${diff > 0 ? '+' : '−'} ${formatBdt(diff.abs())}',
                            trailing: const Icon(Icons.error_outline, size: 18, color: AppColors.warning)),
                      MoneyRow(s.outstandingNow, r.cycleOutstanding),
                      const Divider(height: 20),
                      InfoRow(s.forMonth, formatCycleMonth(p.cycleMonth, s.locale)),
                      InfoRow(s.paymentMethod, s.method(p.method)),
                      if (p.transactionId != null)
                        InfoRow(s.transactionId, p.transactionId!, trailing: CopyButton(p.transactionId!)),
                      InfoRow(s.reference, p.reference),
                      InfoRow(s.paymentDate, formatDate(p.paymentDate, s.locale)),
                      InfoRow(s.submittedAt, formatDateTime(p.submittedAt, s.locale)),
                      if (p.note != null && p.note!.isNotEmpty) InfoRow(s.note, p.note!),
                      if (p.reviewedByName != null) InfoRow(s.reviewedBy, p.reviewedByName!),
                      if (p.reviewedAt != null) InfoRow(s.reviewedAt, formatDateTime(p.reviewedAt!, s.locale)),
                      if (p.reviewerNote != null) InfoRow(s.reviewerNote, p.reviewerNote!),
                    ]),
                  ),
                ),
                if (p.proofUrl != null) ...[
                  SectionHeader(s.screenshot),
                  Card(clipBehavior: Clip.antiAlias, child: ZoomableImage(src: p.proofUrl!, height: 260)),
                ],
                if (canAct) ...[
                  const SizedBox(height: 20),
                  _ReviewActions(review: r),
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

class _ReviewActions extends ConsumerWidget {
  final PaymentReview review;
  const _ReviewActions({required this.review});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    final p = review.payment;

    Future<void> done(bool ok) async {
      if (ok && context.mounted && context.canPop()) context.pop();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: AppColors.success),
        icon: const Icon(Icons.verified),
        label: Text(s.verify),
        onPressed: () async {
          final ok = await confirmDialog(
              context, '${s.verifyConfirm(formatBdt(p.amount), review.memberName)}\n\n${s.verifyEffect}');
          if (!ok || !context.mounted) return;
          await done(await runAdminAction(context, ref, () => repo.verifyPayment(p.id), success: s.paymentVerified));
        },
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.help_outline),
            label: Text(s.requestClarification),
            onPressed: () async {
              final msg = await askText(context, title: s.requestClarification, label: s.message);
              if (msg == null || !context.mounted) return;
              await done(await runAdminAction(context, ref, () => repo.requestClarification(p.id, msg),
                  success: s.clarificationSent));
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            icon: const Icon(Icons.cancel_outlined),
            label: Text(s.reject),
            onPressed: () async {
              final why = await askText(context, title: s.reject, label: s.reason, destructive: true, confirmLabel: s.reject);
              if (why == null || !context.mounted) return;
              await done(await runAdminAction(context, ref, () => repo.rejectPayment(p.id, why),
                  success: s.paymentRejected));
            },
          ),
        ),
      ]),
    ]);
  }
}
