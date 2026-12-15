import 'package:flutter/material.dart';

import '../../data/demo.dart';
import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/post_card.dart';
import '../../widgets/profile_parts.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/ui.dart';
import '../messages/conversation_screen.dart';
import '../posts/post_detail_screen.dart';

/// 5d · Perfil de otro motero, y 5h · perfil privado (si no le sigues).
class OtherProfileScreen extends StatefulWidget {
  const OtherProfileScreen({super.key, this.isPrivate = false, this.userId});

  final bool isPrivate;

  /// Id del usuario en la API.
  final String? userId;

  @override
  State<OtherProfileScreen> createState() => _OtherProfileScreenState();
}

class _OtherProfileScreenState extends State<OtherProfileScreen> {
  UserProfile? _p;
  String? _error;
  bool _busy = false;

  /// Estado de seguimiento tras pulsar el botón (null = el del perfil).
  String? _follow;
  final List<DemoPost> _posts = [];
  String? _cursor;
  bool _loadingPosts = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.userId;
    if (id == null) {
      setState(() => _error = 'Este perfil no está disponible.');
      return;
    }
    setState(() => _error = null);
    try {
      final p = await UsersApi.get(id);
      if (!mounted) return;
      setState(() {
        _p = p;
        _follow = null;
        _posts.clear();
        _cursor = null;
      });
      if (p.canSeeContent) _morePosts(first: true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = errorText(e, 'No se ha podido cargar el perfil.'),
        );
      }
    }
  }

  Future<void> _morePosts({bool first = false}) async {
    if (_loadingPosts || (!first && _cursor == null)) return;
    setState(() => _loadingPosts = true);
    try {
      final page = await PostsApi.byUser(
        widget.userId!,
        cursor: first ? null : _cursor,
      );
      if (!mounted) return;
      setState(() {
        if (first) _posts.clear();
        _posts.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingPosts = false);
    }
  }

  Future<void> _toggleFollow() async {
    final p = _p!;
    final state = _follow ?? p.followState;
    if (state != 'none') {
      final ok = await confirmAction(
        context,
        title: state == 'pending' ? 'Cancelar solicitud' : 'Dejar de seguir',
        message: state == 'pending'
            ? '¿Cancelar tu solicitud para seguir a ${p.name}?'
            : '¿Dejar de seguir a ${p.name}?',
        confirm: state == 'pending' ? 'Cancelar solicitud' : 'Dejar de seguir',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      if (state == 'none') {
        final s = await UsersApi.follow(p.id);
        if (!mounted) return;
        setState(() => _follow = s);
        if (s == 'pending') {
          showSnack(context, 'Solicitud enviada a ${p.name}');
        } else {
          contentChanged.value++;
        }
      } else {
        await UsersApi.unfollow(p.id);
        if (!mounted) return;
        setState(() => _follow = 'none');
        contentChanged.value++;
      }
      if (state == 'accepted' && p.isPrivate) await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: RHeader(
        title: p?.username ?? 'Perfil',
        actions: [
          if (p != null && !p.isMe)
            IconButton(
              tooltip: 'Más opciones',
              onPressed: () => showReportMenu(
                context,
                what: 'perfil',
                user: p.username,
                firstName: p.name.split(' ').first,
                shareText: () =>
                    'Sigue a ${p.name} (@${p.username}) en MotoVerse, la red social motera 🏍️',
              ),
              icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          if (p == null) {
            return _error == null
                ? const StatusView.loading()
                : Center(
                    child: StatusView.error(message: _error!, onAction: _load),
                  );
          }
          final state = _follow ?? p.followState;
          final followers =
              p.followers +
              (state == 'accepted' ? 1 : 0) -
              (p.followState == 'accepted' ? 1 : 0);
          final place = [
            p.location,
            p.province,
          ].whereType<String>().where((s) => s.isNotEmpty).toSet().join(', ');
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 400) _morePosts();
              return false;
            },
            child: RefreshIndicator(
              color: AppColors.accent,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(side, 16, side, 24),
                children: [
                  Row(
                    children: [
                      Avatar(name: p.name, image: p.avatarUrl, size: 80),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    p.name,
                                    style: titleStyle(context, 22),
                                  ),
                                ),
                                if (p.isPrivate) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.lock_outline,
                                    size: 16,
                                    color: AppColors.textSecondary,
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              [
                                if (place.isNotEmpty) place,
                                if (p.followsMe) 'Te sigue',
                              ].join(' · '),
                              style: bodyStyle(
                                context,
                                13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (p.bio != null && p.canSeeContent) ...[
                    const SizedBox(height: 10),
                    Text(p.bio!, style: bodyStyle(context, 14.5, height: 1.4)),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      ProfileStat(
                        p.canSeeContent ? thousands(p.km) : '—',
                        'km',
                      ),
                      ProfileStat('$followers', 'seguidores'),
                      ProfileStat('${p.following}', 'seguidos'),
                    ],
                  ),
                  if (p.tags.isNotEmpty && p.canSeeContent) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final t in p.tags) TagPill(t)],
                    ),
                  ],
                  if (!p.isMe) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(child: _followButton(p, state)),
                        if (p.canSeeContent || state == 'accepted') ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: SecondaryButton(
                              label: 'Mensaje',
                              height: 46,
                              borderColor: AppColors.borderStrong,
                              onPressed: () => push(
                                context,
                                ConversationScreen(
                                  user: UserSummary(
                                    id: p.id,
                                    username: p.username,
                                    name: p.name,
                                    isPrivate: p.isPrivate,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  if (!p.canSeeContent)
                    _privateBlock(context, p, state)
                  else ...[
                    SectionLabel('Publicaciones · ${p.posts}'),
                    const SizedBox(height: 8),
                    if (_posts.isEmpty && _loadingPosts)
                      const StatusView.loading()
                    else if (_posts.isEmpty)
                      const StatusView(
                        icon: Icons.photo_library_outlined,
                        title: 'Aún no ha publicado nada',
                      ),
                    for (final post in _posts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: PostCard(
                          key: ValueKey('profile-post-${post.id}'),
                          post: post,
                          onOpen: () => push(
                            context,
                            PostDetailScreen(postId: post.id, initial: post),
                          ),
                          onMore: () => push(
                            context,
                            PostDetailScreen(postId: post.id, initial: post),
                          ),
                          onLike: post.id == null
                              ? null
                              : (like) => PostsApi.like(post.id!, like),
                        ),
                      ),
                    if (_posts.isNotEmpty && _loadingPosts)
                      const StatusView.loading(),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _privateBlock(BuildContext context, UserProfile p, String state) {
    final first = p.name.split(' ').first;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.borderStrong, width: 2),
            ),
            child: const Icon(
              Icons.lock_outline,
              size: 32,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Text('Esta cuenta es privada', style: titleStyle(context, 18)),
          const SizedBox(height: 4),
          Text(
            state == 'pending'
                ? 'Te avisaremos cuando $first acepte tu solicitud.'
                : 'Sigue a $first para ver sus publicaciones, rutas, garaje y logros.',
            textAlign: TextAlign.center,
            style: bodyStyle(context, 14, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _followButton(UserProfile p, String state) {
    final label = switch (state) {
      'accepted' => 'Siguiendo',
      'pending' => 'Solicitado',
      _ =>
        p.isPrivate
            ? 'Solicitar seguir'
            : (p.followsMe ? 'Seguir también' : 'Seguir'),
    };
    if (state != 'none') {
      return SecondaryButton(
        label: label,
        height: 46,
        borderColor: AppColors.borderStrong,
        foreground: AppColors.textSecondary,
        onPressed: _busy ? null : _toggleFollow,
      );
    }
    return PrimaryButton(
      label: label,
      height: 46,
      loading: _busy,
      onPressed: _toggleFollow,
    );
  }
}
