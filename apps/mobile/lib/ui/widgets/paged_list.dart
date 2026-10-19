import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/l10n.dart';
import '../../data/models.dart';
import 'common.dart';

/// Cursor-paginated list. Changing [reloadToken] discards loaded pages and
/// starts again from the first page (e.g. when filters change).
class PagedList<T> extends StatefulWidget {
  final Future<Paged<T>> Function(String? cursor) fetch;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget empty;
  final Object? reloadToken;
  final EdgeInsets padding;
  final Widget Function(BuildContext context, int index)? separatorBuilder;

  const PagedList({
    super.key,
    required this.fetch,
    required this.itemBuilder,
    required this.empty,
    this.reloadToken,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.separatorBuilder,
  });

  @override
  State<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<PagedList<T>> {
  final _items = <T>[];
  String? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant PagedList<T> old) {
    super.didUpdateWidget(old);
    if (old.reloadToken != widget.reloadToken) _reload();
  }

  Future<void> _reload() {
    _generation++;
    _items.clear();
    _cursor = null;
    _hasMore = true;
    _error = null;
    _loading = false;
    return _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    final gen = _generation;
    // May run from initState/didUpdateWidget, where the upcoming build picks
    // the change up anyway.
    _loading = true;
    _error = null;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) setState(() {});
    try {
      final page = await widget.fetch(_cursor);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted && gen == _generation) setState(() => _error = e);
    } finally {
      if (mounted && gen == _generation) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      if (_loading) return const LoadingView();
      if (_error != null) return ErrorView(error: _error!, onRetry: _reload);
      return RefreshIndicator(onRefresh: _reload, child: ListView(children: [widget.empty]));
    }

    final count = _items.length + 1;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: widget.padding,
        itemCount: count,
        separatorBuilder: (c, i) =>
            i < _items.length - 1 && widget.separatorBuilder != null ? widget.separatorBuilder!(c, i) : const SizedBox.shrink(),
        itemBuilder: (context, i) {
          if (i < _items.length) return widget.itemBuilder(context, _items[i]);
          return _footer(context);
        },
      ),
    );
  }

  Widget _footer(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(error: _error!, onRetry: _loadMore);
    if (!_hasMore) return const SizedBox(height: 24);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: OutlinedButton(onPressed: _loadMore, child: Text(S.of(context).loadMore)),
    );
  }
}
