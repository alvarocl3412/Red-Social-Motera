import 'package:flutter/material.dart';

import '../data/feed_service.dart';
import '../data/posts_service.dart' show Paged;
import '../theme/app_theme.dart';
import 'tab_shown.dart';
import 'ui.dart';

/// Lista que pide sus datos a la API por páginas: carga al abrir, al tirar
/// hacia abajo, al llegar al final y cuando cambia el contenido de la app.
class PagedList<T> extends StatefulWidget {
  const PagedList({
    super.key,
    required this.load,
    required this.itemBuilder,
    required this.empty,
    this.header = const [],
    this.padding = EdgeInsets.zero,
    this.errorText = 'No se ha podido cargar.',
  });

  final Future<Paged<T>> Function(String? cursor) load;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget empty;
  final List<Widget> header;
  final EdgeInsets padding;
  final String errorText;

  @override
  State<PagedList<T>> createState() => PagedListState<T>();
}

class PagedListState<T> extends State<PagedList<T>>
    with ReloadOnShow<PagedList<T>> {
  final _scroll = ScrollController();
  final List<T> _items = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 500) _more();
    });
    contentChanged.addListener(_onChanged);
    refresh();
  }

  @override
  void dispose() {
    contentChanged.removeListener(_onChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) refresh();
  }

  /// Si la lista está en una pestaña, se vuelve a pedir al entrar en ella.
  @override
  void onShown() => refresh();

  Future<void> refresh() async {
    final gen = ++_generation;
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final page = await widget.load(null);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = errorText(e, widget.errorText);
      });
    }
  }

  Future<void> _more() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || _loading) return;
    final gen = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.load(cursor);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: refresh,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: widget.padding,
        children: [
          ...widget.header,
          if (_loading)
            const StatusView.loading()
          else if (_error != null && _items.isEmpty)
            StatusView.error(message: _error!, onAction: refresh)
          else if (_items.isEmpty)
            widget.empty
          else ...[
            for (final item in _items) widget.itemBuilder(context, item),
            if (_loadingMore)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.accent),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
