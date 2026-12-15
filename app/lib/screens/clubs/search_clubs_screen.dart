import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/clubs_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import 'club_screen.dart';
import 'create_club_screen.dart';

/// 4j · Buscar clubes por nombre.
class SearchClubsScreen extends StatefulWidget {
  const SearchClubsScreen({super.key});

  @override
  State<SearchClubsScreen> createState() => _SearchClubsScreenState();
}

class _SearchClubsScreenState extends State<SearchClubsScreen> {
  String _q = '';
  int _f = 0; // 0 todos, 1 públicos, 2 privados
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: RHeader(
        title: 'Buscar clubes',
        actions: [
          TextButton(
            onPressed: () => push(context, const CreateClubScreen()),
            child: const Text('+ Crear'),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          final header = [
            TextField(
              autofocus: true,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () {
                  if (mounted) setState(() => _q = v.trim());
                });
              },
              decoration: rInput(
                context,
                'Nombre del club',
                prefixIcon: const Icon(
                  Icons.search,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, l) in const [
                  'Todos',
                  'Públicos',
                  'Privados',
                ].indexed)
                  RChip(
                    label: l,
                    selected: _f == i,
                    onTap: () => setState(() => _f = i),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ];
          if (_q.isEmpty) {
            return ListView(
              padding: EdgeInsets.fromLTRB(side, 14, side, 24),
              children: [
                ...header,
                StatusView(
                  icon: Icons.groups_outlined,
                  title: 'Busca un club por su nombre',
                  text: '¿No hay ninguno de tu zona? Crea el tuyo.',
                  action: 'Crear club',
                  onAction: () => push(context, const CreateClubScreen()),
                ),
              ],
            );
          }
          return PagedList<Club>(
            key: ValueKey('clubs-$_q-$_f'),
            padding: EdgeInsets.fromLTRB(side, 14, side, 24),
            header: header,
            load: (cursor) async {
              final page = await ClubsApi.search(_q, cursor: cursor);
              return page.items.isEmpty || _f == 0
                  ? page
                  : (page
                      ..items.retainWhere(
                        (c) => _f == 1 ? !c.isPrivate : c.isPrivate,
                      ));
            },
            itemBuilder: (context, club) => _clubRow(context, club),
            empty: StatusView(
              icon: Icons.search_off,
              title: 'Ningún club coincide con «$_q»',
              action: 'Crear club',
              onAction: () => push(context, const CreateClubScreen()),
            ),
          );
        },
      ),
    );
  }

  Widget _clubRow(BuildContext context, Club club) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: RCard(
      onTap: () => push(context, ClubScreen(clubId: club.id, initial: club)),
      child: Row(
        children: [
          ClubLogo(initials: club.initials, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        club.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle(
                          context,
                          15.5,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (club.isPrivate) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.lock_outline,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ],
                ),
                Text(
                  [
                    if (club.isMember)
                      'Tu club'
                    else if (club.status == 'pending')
                      'Solicitud enviada',
                    club.memberCount == 1
                        ? '1 miembro'
                        : '${club.memberCount} miembros',
                  ].join(' · '),
                  style: bodyStyle(
                    context,
                    12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (club.description != null)
                  Text(
                    club.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(context, 13),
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
