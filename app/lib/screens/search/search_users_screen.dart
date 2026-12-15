import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../profile/other_profile_screen.dart';

/// 6d · Buscar moteros (lupa del Inicio), por nombre o usuario.
class SearchUsersScreen extends StatefulWidget {
  const SearchUsersScreen({super.key, this.initialQuery = ''});

  final String initialQuery;

  /// Moteros abiertos desde la búsqueda en esta sesión (los más recientes
  /// primero).
  static final List<UserSummary> recent = [];

  @override
  State<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends State<SearchUsersScreen> {
  late final _c = TextEditingController(text: widget.initialQuery);
  late String _q = _clean(widget.initialQuery);
  Timer? _debounce;

  static String _clean(String s) => s.trim().replaceAll('@', '');

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _changed(String v) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _q = _clean(v));
    });
  }

  void _open(UserSummary u) {
    final r = SearchUsersScreen.recent;
    r.removeWhere((x) => x.id == u.id);
    r.insert(0, u);
    if (r.length > 10) r.removeLast();
    push(context, OtherProfileScreen(userId: u.id, isPrivate: u.isPrivate));
  }

  @override
  Widget build(BuildContext context) {
    final typing = _c.text.trim().isNotEmpty;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final side = sidePadding(c.maxWidth, base: 16);
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side - 8, 10, side, 6),
                  child: Row(
                    children: [
                      const RBackButton(),
                      const SizedBox(width: 4),
                      Expanded(
                        child: TextField(
                          controller: _c,
                          autofocus: widget.initialQuery.isEmpty,
                          onChanged: _changed,
                          textInputAction: TextInputAction.search,
                          decoration: rInput(
                            context,
                            'Buscar por nombre o usuario',
                            prefixIcon: const Icon(
                              Icons.search,
                              color: AppColors.textMuted,
                            ),
                            suffix: !typing
                                ? null
                                : IconButton(
                                    tooltip: 'Borrar',
                                    onPressed: () {
                                      _c.clear();
                                      _changed('');
                                    },
                                    icon: const Icon(
                                      Icons.close,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _q.isEmpty
                      ? _recent(context, side)
                      : PagedList<UserSummary>(
                          key: ValueKey('users-$_q'),
                          load: (cursor) => UsersApi.search(_q, cursor: cursor),
                          padding: EdgeInsets.fromLTRB(side, 6, side, 24),
                          errorText: 'No se ha podido buscar.',
                          itemBuilder: (context, u) => _row(context, u),
                          empty: const StatusView(
                            icon: Icons.person_search_outlined,
                            title: 'Nadie con ese nombre',
                            text: 'Prueba con su usuario sin la @.',
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _recent(BuildContext context, double side) {
    final list = SearchUsersScreen.recent;
    if (list.isEmpty) {
      return const StatusView(
        icon: Icons.search,
        title: 'Busca moteros',
        text: 'Escribe su nombre o su usuario para encontrarlos.',
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 6, side, 24),
      children: [
        SectionLabel(
          'Recientes',
          trailing: TextButton(
            onPressed: () => setState(list.clear),
            child: const Text('Borrar'),
          ),
        ),
        for (final u in list) _row(context, u),
      ],
    );
  }

  Widget _row(BuildContext context, UserSummary u) => InkWell(
    onTap: () => _open(u),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Avatar(name: u.name, image: u.avatarUrl, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        u.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle(context, 15, weight: FontWeight.w600),
                      ),
                    ),
                    if (u.isPrivate) ...[
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.lock_outline,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ],
                ),
                Text(
                  '@${u.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(
                    context,
                    12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textMuted),
        ],
      ),
    ),
  );
}
