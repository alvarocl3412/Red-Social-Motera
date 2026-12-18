import 'package:flutter/material.dart';

import '../../data/feed_service.dart';
import '../../data/notifications_service.dart';
import '../../data/posts_service.dart' show Paged;
import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../clubs/club_screen.dart';
import '../meetups/meetup_detail_screen.dart';
import '../messages/messages_screen.dart';
import '../posts/post_detail_screen.dart';
import '../profile/achievement_unlocked_screen.dart';
import '../profile/other_profile_screen.dart';
import '../settings/follow_requests_screen.dart';

/// 6 · Notificaciones (campana del Inicio).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Future<List<FollowRequest>> _requests = UsersApi.followRequests()
      .then((p) => p.items)
      .catchError((_) => <FollowRequest>[]);

  /// Lo que no estaba leído al abrir: se resalta aunque ya se haya marcado.
  final _fresh = <String>{};
  bool _marked = false;

  /// Borradas en esta pantalla: dejan de pintarse al momento.
  final _removed = <String>{};

  Future<void> _remove(AppNotification n) async {
    setState(() => _removed.add(n.id));
    try {
      await NotificationsApi.delete(n.id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _removed.remove(n.id));
      showSnack(context, errorText(e, 'No se ha podido eliminar.'));
    }
  }

  Future<void> _options(AppNotification n) async {
    final remove = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
          title: const Text(
            'Eliminar notificación',
            style: TextStyle(color: Colors.redAccent),
          ),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (remove == true && mounted) _remove(n);
  }

  Future<Paged<AppNotification>> _load(String? cursor) async {
    final p = await NotificationsApi.list(cursor: cursor);
    _fresh.addAll([
      for (final n in p.items)
        if (!n.read) n.id,
    ]);
    if (!_marked && _fresh.isNotEmpty) {
      _marked = true;
      NotificationsApi.markAllRead()
          .then((_) => Unread.refresh())
          .catchError((_) {});
    }
    return p;
  }

  Widget? _target(AppNotification n) {
    final id = n.targetId;
    if (n.type == 'achievement') {
      return AchievementUnlockedScreen(achievementId: id);
    }
    if (n.type == 'follow_request') return const FollowRequestsScreen();
    if (id == null) {
      final a = n.actor;
      return a == null ? null : OtherProfileScreen(userId: a.id);
    }
    return switch (n.targetType) {
      'post' => PostDetailScreen(postId: id),
      'meetup' => MeetupDetailScreen(meetupId: id),
      'club' => ClubScreen(clubId: id),
      'user' => OtherProfileScreen(userId: id),
      'conversation' => const MessagesScreen(),
      _ => n.actor == null ? null : OtherProfileScreen(userId: n.actor!.id),
    };
  }

  static IconData _icon(String type) => switch (type) {
    'like' => Icons.two_wheeler,
    'comment' => Icons.chat_bubble,
    'follow' || 'follow_request' => Icons.person_add,
    'follow_accepted' => Icons.check,
    'meetup_update' => Icons.priority_high,
    'meetup_cancelled' => Icons.event_busy,
    'message' || 'club_message' => Icons.mail,
    'achievement' => Icons.star,
    _ => Icons.notifications,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const RHeader(title: 'Notificaciones'),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return PagedList<AppNotification>(
            load: _load,
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
            errorText: 'No se han podido cargar las notificaciones.',
            header: [_requestsCard(context, side)],
            empty: const StatusView(
              icon: Icons.notifications_none,
              title: 'Sin notificaciones',
              text:
                  'Aquí verás quién te sigue, los me gusta, los comentarios y los cambios de tus quedadas.',
            ),
            itemBuilder: (context, n) => _row(context, n, side),
          );
        },
      ),
    );
  }

  Widget _requestsCard(BuildContext context, double side) =>
      FutureBuilder<List<FollowRequest>>(
        future: _requests,
        builder: (context, snap) {
          final list = snap.data ?? const [];
          if (list.isEmpty) return const SizedBox.shrink();
          final first = list.first.user.username;
          final more = list.length > 1
              ? '$first y ${list.length - 1} más quieren seguirte'
              : '$first quiere seguirte';
          return Padding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 10),
            child: RCard(
              onTap: () => push(context, const FollowRequestsScreen()),
              child: Row(
                children: [
                  const Icon(Icons.person_add_alt, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Solicitudes de seguimiento',
                          style: bodyStyle(
                            context,
                            14.5,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          more,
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
                  Container(
                    constraints: const BoxConstraints(minWidth: 24),
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      list.length >= 20 ? '20+' : '${list.length}',
                      style: bodyStyle(
                        context,
                        12,
                        color: Colors.white,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
            ),
          );
        },
      );

  Widget _row(BuildContext context, AppNotification n, double side) {
    if (_removed.contains(n.id)) return const SizedBox.shrink();
    // Deslizar hacia la izquierda la quita; mantener pulsado da «Eliminar».
    return Dismissible(
      key: ValueKey('notif-${n.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red.shade700,
        alignment: Alignment.centerRight,
        padding: EdgeInsets.symmetric(horizontal: side + 4),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Eliminar',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(width: 8),
            Icon(Icons.delete_outline, color: Colors.white),
          ],
        ),
      ),
      onDismissed: (_) => _remove(n),
      child: _content(context, n, side),
    );
  }

  Widget _content(BuildContext context, AppNotification n, double side) {
    final target = _target(n);
    final who = n.actor?.username;
    return Material(
      color: _fresh.contains(n.id)
          ? const Color(0xFF14171C)
          : Colors.transparent,
      child: InkWell(
        onTap: target == null ? null : () => push(context, target),
        onLongPress: () => _options(n),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side, vertical: 10),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Avatar(
                    name: n.actor?.name ?? '★',
                    image: n.actor?.avatarUrl,
                    size: 44,
                  ),
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.background,
                          width: 2,
                        ),
                      ),
                      child: Icon(_icon(n.type), size: 11, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (who != null)
                        TextSpan(
                          text: '$who ',
                          style: bodyStyle(
                            context,
                            14,
                            weight: FontWeight.w700,
                          ),
                        ),
                      TextSpan(text: n.text),
                      TextSpan(
                        text: '  ${timeAgo(n.at)}',
                        style: bodyStyle(
                          context,
                          12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  style: bodyStyle(context, 14, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
