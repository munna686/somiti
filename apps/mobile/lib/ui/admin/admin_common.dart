import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../core/permissions.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';

/// Asks for a line of text (a reason, a message). Returns null if cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? message,
  String? initial,
  bool required = true,
  String? confirmLabel,
  bool destructive = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (c) => _AskTextDialog(
      title: title,
      label: label,
      message: message,
      initial: initial,
      required: required,
      confirmLabel: confirmLabel,
      destructive: destructive,
    ),
  );
}

class _AskTextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String? message;
  final String? initial;
  final bool required;
  final String? confirmLabel;
  final bool destructive;

  const _AskTextDialog({
    required this.title,
    required this.label,
    this.message,
    this.initial,
    this.required = true,
    this.confirmLabel,
    this.destructive = false,
  });

  @override
  State<_AskTextDialog> createState() => _AskTextDialogState();
}

class _AskTextDialogState extends State<_AskTextDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial ?? '');
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message != null) ...[Text(widget.message!), const SizedBox(height: 12)],
            TextFormField(
              controller: _controller,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              maxLength: 200,
              decoration: InputDecoration(labelText: widget.label),
              validator: (v) => widget.required && (v == null || v.trim().isEmpty) ? s.reasonRequired : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, 40),
            backgroundColor: widget.destructive ? Theme.of(context).colorScheme.error : null,
          ),
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              FocusScope.of(context).unfocus();
              Navigator.pop(context, _controller.text.trim());
            }
          },
          child: Text(widget.confirmLabel ?? s.confirm),
        ),
      ],
    );
  }
}

/// Runs a staff action, refreshes admin and member data, and reports the
/// outcome. Returns true on success.
Future<bool> runAdminAction(BuildContext context, WidgetRef ref, Future<void> Function() action,
    {String? success}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    refreshAdminData(ref);
    if (success != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// True when the signed-in user's roles allow [p].
bool useCan(WidgetRef ref, Permission p) {
  final me = ref.watch(meProvider).valueOrNull;
  return me != null && can(me.roles, p);
}

/// 2–4 equal columns depending on width.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  const ResponsiveGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 900 ? 4 : (c.maxWidth > 600 ? 3 : 2);
      final w = (c.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final w0 in children) SizedBox(width: w, child: w0)]);
    });
  }
}

/// Makes any card tappable without changing its look.
class Tappable extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const Tappable({super.key, required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) =>
      InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: child);
}

/// Months from [now] back [count] months, newest first (YYYY-MM).
List<String> monthsBack(DateTime now, int count, {int forward = 0}) {
  final d = now.toUtc().add(const Duration(hours: 6));
  return [
    for (var i = -forward; i < count; i++)
      () {
        final m = DateTime.utc(d.year, d.month - i);
        return '${m.year}-${m.month.toString().padLeft(2, '0')}';
      }(),
  ];
}

/// Horizontal row of single-select chips.
class ChoiceChips<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onSelected;
  const ChoiceChips({super.key, required this.options, required this.value, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final (v, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(label), selected: v == value, onSelected: (_) => onSelected(v)),
            ),
        ],
      ),
    );
  }
}
