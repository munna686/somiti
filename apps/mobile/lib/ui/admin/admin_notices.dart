import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';
import '../widgets/images.dart';
import 'admin_common.dart';

final _allMembersProvider = FutureProvider.autoDispose<List<MemberRow>>((ref) async {
  final page = await ref.watch(repositoryProvider).members();
  return [...page.items]..sort((a, b) => a.memberNumber.compareTo(b.memberNumber));
});

/// Notices to every member or to chosen members (pushed to their phones),
/// the phone reminder settings, and the notices already sent.
class AdminNoticesScreen extends ConsumerWidget {
  const AdminNoticesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.notices)),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(sentNoticesProvider),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const _ComposeCard(),
          const SizedBox(height: 12),
          const _ReminderCard(),
          SectionHeader(s.sentNotices),
          AsyncView<List<SentNotice>>(
            value: ref.watch(sentNoticesProvider),
            onRetry: () => ref.invalidate(sentNoticesProvider),
            builder: (items) => items.isEmpty
                ? EmptyView(icon: Icons.campaign_outlined, message: s.noSentNotices)
                : Card(
                    child: Column(children: [
                      for (final (i, n) in items.indexed) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.campaign_outlined)),
                          title: Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const SizedBox(height: 2),
                            Text(n.body),
                            const SizedBox(height: 4),
                            Text(
                              [
                                s.noticeAudience(n.toAll, n.recipientCount),
                                if (!n.toAll && n.recipientNames.isNotEmpty) n.recipientNames.join(', '),
                                s.sentBy(n.sentByName),
                                formatDateTime(n.sentAt, s.locale),
                              ].join(' · '),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ]),
                          isThreeLine: true,
                        ),
                      ],
                    ]),
                  ),
          ),
        ]),
      ),
    );
  }
}

class _ComposeCard extends ConsumerStatefulWidget {
  const _ComposeCard();

  @override
  ConsumerState<_ComposeCard> createState() => _ComposeCardState();
}

class _ComposeCardState extends ConsumerState<_ComposeCard> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _toAll = true;
  List<MemberRow> _chosen = const [];
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickMembers() async {
    final picked = await showDialog<List<MemberRow>>(
      context: context,
      builder: (_) => _MemberPicker(initial: {for (final m in _chosen) m.id}),
    );
    if (picked != null) setState(() => _chosen = picked);
  }

  Future<void> _send() async {
    final s = S.of(context);
    if (!_form.currentState!.validate()) return;
    if (!_toAll && _chosen.isEmpty) {
      await _pickMembers();
      if (_chosen.isEmpty || !mounted) return;
    }
    final to = _toAll ? s.noticeToAll : (_chosen.length == 1 ? _chosen.first.name : s.chosenMembers(_chosen.length));
    if (!await confirmDialog(context, s.sendNoticeConfirm(to)) || !mounted) return;
    setState(() => _busy = true);
    var sent = 0;
    final ok = await runAdminAction(context, ref, () async {
      sent = await ref.read(repositoryProvider).sendNotice(NoticeRequest(
            title: _title.text,
            body: _body.text,
            memberIds: _toAll ? null : [for (final m in _chosen) m.id],
          ));
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.noticeSent(sent))));
      _title.clear();
      _body.clear();
      setState(() => _chosen = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.newNotice, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, icon: const Icon(Icons.groups_outlined), label: Text(s.noticeToAll)),
                ButtonSegment(value: false, icon: const Icon(Icons.person_outline), label: Text(s.noticeToSelected)),
              ],
              selected: {_toAll},
              onSelectionChanged: (v) => setState(() => _toAll = v.first),
            ),
            if (!_toAll) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickMembers,
                icon: const Icon(Icons.checklist),
                label: Text(_chosen.isEmpty ? s.chooseMembers : s.chosenMembers(_chosen.length)),
              ),
              if (_chosen.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in _chosen)
                    InputChip(
                      label: Text(m.name),
                      onDeleted: () => setState(() => _chosen = [..._chosen]..remove(m)),
                    ),
                ]),
              ],
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _title,
              maxLength: 80,
              decoration: InputDecoration(labelText: s.noticeTitle),
              validator: (v) => (v ?? '').trim().isEmpty ? s.noticeTitle : null,
            ),
            const SizedBox(height: 4),
            TextFormField(
              controller: _body,
              minLines: 3,
              maxLines: 8,
              maxLength: 1000,
              decoration: InputDecoration(labelText: s.noticeBody, alignLabelWithHint: true),
              validator: (v) => (v ?? '').trim().isEmpty ? s.noticeBody : null,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send),
              label: Text(s.sendNotice),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MemberPicker extends ConsumerStatefulWidget {
  final Set<String> initial;
  const _MemberPicker({required this.initial});

  @override
  ConsumerState<_MemberPicker> createState() => _MemberPickerState();
}

class _MemberPickerState extends ConsumerState<_MemberPicker> {
  late final Set<String> _ids = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final members = ref.watch(_allMembersProvider);
    final all = members.valueOrNull ?? const <MemberRow>[];
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? all
        : all
            .where((m) => m.name.toLowerCase().contains(q) || m.memberNumber.toLowerCase().contains(q) || m.phone.contains(q))
            .toList();
    return AlertDialog(
      title: Text(s.chooseMembers),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.searchMembers),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: AsyncView<List<MemberRow>>(
              value: members,
              onRetry: () => ref.invalidate(_allMembersProvider),
              builder: (_) => ListView(children: [
                for (final m in shown)
                  CheckboxListTile(
                    value: _ids.contains(m.id),
                    onChanged: (v) => setState(() => v == true ? _ids.add(m.id) : _ids.remove(m.id)),
                    secondary: MemberAvatar(name: m.name, photoUrl: m.photoUrl),
                    title: Text(m.name),
                    subtitle: Text('${m.memberNumber} · ${s.memberStatus(m.status)}'),
                  ),
              ]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(context, [for (final m in all) if (_ids.contains(m.id)) m]),
          child: Text('${s.done} (${_ids.length})'),
        ),
      ],
    );
  }
}

class _ReminderCard extends ConsumerStatefulWidget {
  const _ReminderCard();

  @override
  ConsumerState<_ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends ConsumerState<_ReminderCard> {
  ReminderSettings? _edit;
  bool _busy = false;

  Future<void> _save(ReminderSettings r) async {
    final s = S.of(context);
    setState(() => _busy = true);
    final ok = await runAdminAction(context, ref, () => ref.read(repositoryProvider).updateReminderSettings(r),
        success: s.saved);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _edit = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final settings = ref.watch(settingsProvider).valueOrNull;
    if (settings == null) return const SizedBox.shrink();
    final r = _edit ?? settings.reminders;
    void set(ReminderSettings v) => setState(() => _edit = v);
    ReminderSettings copy({bool? enabled, int? startDay, int? hour, int? lateEveryDays}) => ReminderSettings(
          enabled: enabled ?? r.enabled,
          startDay: startDay ?? r.startDay,
          hour: hour ?? r.hour,
          lateEveryDays: lateEveryDays ?? r.lateEveryDays,
        );
    final deadline = settings.dueDay + settings.graceDays;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.reminderSettings, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(s.reminderSettingsHint, style: Theme.of(context).textTheme.bodySmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.remindersOn),
            subtitle: r.enabled ? Text(s.reminderSummary(r.startDay, deadline, r.hour)) : null,
            value: r.enabled,
            onChanged: (v) => set(copy(enabled: v)),
          ),
          if (r.enabled) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: r.startDay,
              decoration: InputDecoration(labelText: s.reminderStartDay),
              items: [for (var d = 1; d <= 28; d++) DropdownMenuItem(value: d, child: Text('$d'))],
              onChanged: (v) => set(copy(startDay: v)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: r.hour,
              decoration: InputDecoration(labelText: s.reminderHour),
              items: [for (var h = 0; h <= 23; h++) DropdownMenuItem(value: h, child: Text('$h:00'))],
              onChanged: (v) => set(copy(hour: v)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: r.lateEveryDays,
              decoration: InputDecoration(labelText: s.reminderLateEvery),
              items: [
                for (final d in ({0, 1, 2, 3, 5, 7, r.lateEveryDays}.toList()..sort()))
                  DropdownMenuItem(value: d, child: Text('$d')),
              ],
              onChanged: (v) => set(copy(lateEveryDays: v)),
            ),
          ],
          if (_edit != null) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : () => _save(r), child: Text(s.save)),
          ],
        ]),
      ),
    );
  }
}
