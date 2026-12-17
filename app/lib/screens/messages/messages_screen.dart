import 'package:flutter/material.dart';

import '../../data/clubs_service.dart';
import '../../data/feed_service.dart';
import '../../data/messages_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../posts/shared_post_preview.dart';
import '../clubs/club_chat_screen.dart';
import '../clubs/club_screen.dart' show ClubLogo;
import '../search/search_users_screen.dart';
import 'conversation_screen.dart';

/// 7 · Mensajes: chat del club fijo arriba y conversaciones privadas.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  String _q = '';
  final _list = GlobalKey<PagedListState<Conversation>>();
  late final Future<List<Club>> _myClubs = ClubsApi.mine().catchError(
    (_) => <Club>[],
  );

  String _when(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (days == 0) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    if (days == 1) return 'Ayer';
    if (days < 7) return weekdaysShort[t.weekday - 1];
    return '${t.day} ${monthsShort[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    return Scaffold(
      appBar: RHeader(
        title: 'Mensajes',
        actions: [
          IconButton(
            tooltip: 'Nuevo mensaje',
            onPressed: () => push(context, const SearchUsersScreen()),
            icon: const Icon(Icons.edit_square, color: AppColors.textPrimary),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return PagedList<Conversation>(
            key: _list,
            load: (cursor) => MessagesApi.list(cursor: cursor),
            padding: EdgeInsets.fromLTRB(side, 12, side, 24),
            errorText: 'No se han podido cargar los mensajes.',
            header: [
              TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: rInput(
                  context,
                  'Buscar',
                  prefixIcon: const Icon(
                    Icons.search,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FutureBuilder<List<Club>>(
                future: _myClubs,
                builder: (context, snap) {
                  final club = snap.data?.where((c) => c.isMember).firstOrNull;
                  if (club == null) return const SizedBox.shrink();
                  return Column(
                    children: [
                      _row(
                        context,
                        leading: ClubLogo(
                          initials: club.initials,
                          size: 52,
                          round: true,
                        ),
                        name: club.name,
                        preview: 'Chat del club',
                        time: '',
                        unread: club.chatUnread ?? 0,
                        onTap: () => push(context, ClubChatScreen(club: club)),
                      ),
                      const Divider(color: AppColors.border),
                    ],
                  );
                },
              ),
            ],
            empty: const StatusView(
              icon: Icons.chat_bubble_outline,
              title: 'Sin conversaciones',
              text:
                  'Abre el perfil de un motero y pulsa «Mensaje» para escribirle.',
            ),
            itemBuilder: (context, ch) {
              final u = ch.other;
              if (q.isNotEmpty &&
                  !'${u.name} ${u.username}'.toLowerCase().contains(q)) {
                return const SizedBox.shrink();
              }
              return _row(
                context,
                leading: Avatar(name: u.name, image: u.avatarUrl, size: 52),
                name: u.name,
                preview: sharedPostId(ch.preview) != null
                    ? '📷 Publicación'
                    : ch.preview ?? '',
                time: _when(ch.lastAt),
                unread: ch.unread ? 1 : 0,
                dotOnly: true,
                onTap: () => push(
                  context,
                  ConversationScreen(conversation: ch),
                ).then((_) => _list.currentState?.refresh()),
              );
            },
          );
        },
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required Widget leading,
    required String name,
    required String preview,
    required String time,
    required int unread,
    required VoidCallback onTap,
    bool dotOnly = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: bodyStyle(
                            context,
                            15,
                            weight: unread > 0
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        time,
                        style: bodyStyle(
                          context,
                          12,
                          color: unread > 0
                              ? AppColors.accent
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: bodyStyle(
                            context,
                            13.5,
                            color: unread > 0
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                            weight: unread > 0
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          constraints: const BoxConstraints(minWidth: 22),
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            dotOnly ? '' : '$unread',
                            style: bodyStyle(
                              context,
                              12,
                              color: Colors.white,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
