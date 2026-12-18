import 'package:flutter/material.dart';

import '../../data/media_actions.dart';
import '../../data/api_client.dart';
import '../../data/feed_service.dart';
import '../../data/meetup_calendar.dart';
import '../../data/notifications_service.dart';
import '../../data/demo.dart';
import '../../data/location_service.dart';
import '../../data/posts_service.dart';
import '../../data/session.dart';
import '../../data/stories_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/own_content_menu.dart';
import '../../widgets/meetup_card.dart';
import '../../widgets/post_card.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import '../meetups/create_meetup_screen.dart';
import '../meetups/meetup_detail_screen.dart';
import '../messages/messages_screen.dart';
import '../notifications/notifications_screen.dart';
import '../posts/create_post_screen.dart';
import '../posts/post_detail_screen.dart';
import '../profile/other_profile_screen.dart';
import '../search/search_users_screen.dart';
import '../stories/create_story_screen.dart';
import '../stories/story_screen.dart';
import '../../widgets/report_sheet.dart';

/// 2 · Inicio: historias, publicaciones (primero las de quien sigues) y
/// quedadas públicas a menos de 50 km de la ubicación del móvil.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  /// De dónde salen los datos. Los tests los sustituyen.
  static FeedLoader loader = loadFeed;
  static LocationProvider location = quickLocation;
  static Future<void> Function(String postId, bool like) likePost = setPostLike;
  static Future<CalendarResult> Function(String meetupId, bool going)
  joinMeetup = setMeetupGoing;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> with ReloadOnShow<FeedScreen> {
  final _scroll = ScrollController();

  /// Publicaciones del feed (y quedadas que llegasen en páginas siguientes).
  final List<FeedEntry> _items = [];

  /// Quedadas cercanas: se enseñan arriba, antes de las publicaciones.
  final List<FeedMeetup> _meetups = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  LatLng? _near;
  LocationProblem? _locationProblem;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    contentChanged.addListener(_refreshSilently);
    Session.me().ignore();
    Unread.refresh();
    _refresh();
  }

  void _refreshSilently() {
    if (mounted) _refresh();
  }

  /// Al volver a «Inicio» se pide otra vez (sin vaciar la lista).
  @override
  void onShown() => _refresh();

  @override
  void dispose() {
    contentChanged.removeListener(_refreshSilently);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 600) _loadMore();
  }

  /// Primera página: pide la ubicación (para las quedadas a 50 km) y el feed.
  Future<void> _refresh() async {
    Unread.refresh();
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    final loc = await FeedScreen.location();
    _near = loc.position;
    try {
      final page = await FeedScreen.loader(near: _near);
      if (!mounted) return;
      setState(() {
        _locationProblem = loc.problem;
        _meetups
          ..clear()
          ..addAll(page.items.whereType<FeedMeetup>());
        _items
          ..clear()
          ..addAll(page.items.where((e) => e is! FeedMeetup));
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _locationProblem = loc.problem;
        _loading = false;
        _error = e is ApiException
            ? e.message
            : 'No se ha podido cargar el inicio.';
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final page = await FeedScreen.loader(cursor: cursor, near: _near);
      if (!mounted) return;
      setState(() {
        _meetups.addAll(page.items.whereType<FeedMeetup>());
        _items.addAll(page.items.where((e) => e is! FeedMeetup));
        _cursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(context, 'No se han podido cargar más publicaciones.');
    }
  }

  Future<void> _postMenu(DemoPost post) async {
    final mine = post.authorId != null && post.authorId == Session.cached?.id;
    if (!mine) {
      await showReportMenu(
        context,
        user: '@${post.username}',
        firstName: post.author,
        shareText: () =>
            postShareText(post.author, post.username, post.text, id: post.id),
      );
      return;
    }
    await showOwnContentMenu(
      context,
      what: 'publicación',
      media: [for (final u in post.photos) MediaItem(u)],
      shareText: ownPostShareText(post.text, post.id),
      onDelete: () => _deletePost(post),
    );
  }

  Future<void> _deletePost(DemoPost post) async {
    final ok = await confirmAction(
      context,
      title: 'Borrar publicación',
      message: 'Se borrarán también sus comentarios y «me gusta».',
      confirm: 'Borrar',
    );
    if (!ok || !mounted) return;
    try {
      await PostsApi.delete(post.id!);
      if (!mounted) return;
      showSnack(context, 'Publicación borrada');
      contentChanged.value++;
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _openPost(DemoPost post) async {
    await push(context, PostDetailScreen(postId: post.id, initial: post));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const _FeedHeader(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                // Phone-width column on tablets.
                final side = c.maxWidth > 600 ? (c.maxWidth - 560) / 2 : 12.0;
                // Las publicaciones van a todo el ancho (como en Instagram);
                // el resto lleva margen a los lados.
                _side = c.maxWidth > 600 ? 0 : side;
                final edge = c.maxWidth > 600 ? side : 0.0;
                return RefreshIndicator(
                  color: AppColors.accent,
                  onRefresh: _refresh,
                  child: ListView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(edge, 4, edge, 16),
                    children: [
                      _pad(const _StoriesRow()),
                      if (_locationProblem != null && !_loading) ...[
                        const SizedBox(height: 10),
                        _pad(
                          _LocationNotice(
                            problem: _locationProblem!,
                            onRetry: _refresh,
                          ),
                        ),
                      ],
                      for (final w in _body(context))
                        w is PostCard ? w : _pad(w),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  double _side = 12;

  Widget _pad(Widget w) => Padding(
    padding: EdgeInsets.symmetric(horizontal: _side),
    child: w,
  );

  Widget _meetupCard(FeedMeetup item) => MeetupCard(
    key: ValueKey('meetup-${item.meetup.id}'),
    meetup: item.meetup,
    showBadge: true,
    initiallyJoined: item.going,
    onJoin: (g) async {
      final r = await FeedScreen.joinMeetup(item.meetup.id, g);
      if (mounted) showCalendarSnack(context, r);
    },
    onOpen: () => push(
      context,
      MeetupDetailScreen(meetupId: item.meetup.id, initial: item.meetup),
    ),
  );

  List<Widget> _body(BuildContext context) {
    if (_loading) {
      return const [
        SizedBox(height: 80),
        Center(child: CircularProgressIndicator(color: AppColors.accent)),
      ];
    }
    if (_error != null && _items.isEmpty && _meetups.isEmpty) {
      return [
        const SizedBox(height: 40),
        _Message(
          icon: Icons.cloud_off_outlined,
          title: 'No se ha podido cargar el inicio',
          text: _error!,
          action: 'Reintentar',
          onAction: _refresh,
        ),
      ];
    }
    if (_items.isEmpty && _meetups.isEmpty) {
      return [
        const SizedBox(height: 40),
        _Message(
          icon: Icons.two_wheeler,
          title: 'Aún no hay nada por aquí',
          text: _near == null
              ? 'Cuando sigas a otros moteros verás aquí sus publicaciones.'
              : 'Cuando sigas a otros moteros verás aquí sus publicaciones. '
                    'Tampoco hay quedadas a menos de 50 km de ti.',
          action: 'Buscar moteros',
          onAction: () => push(context, const SearchUsersScreen()),
        ),
      ];
    }
    return [
      if (_meetups.isNotEmpty) ...[
        const SizedBox(height: 16),
        _SectionTitle('Quedadas cerca de ti'),
        for (final item in _meetups) ...[
          const SizedBox(height: 12),
          _meetupCard(item),
        ],
        const SizedBox(height: 22),
        _SectionTitle('Publicaciones'),
        if (_items.isEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Cuando sigas a otros moteros verás aquí sus publicaciones.',
            style: bodyStyle(context, 13.5, color: AppColors.textSecondary),
          ),
        ],
      ],
      for (final item in _items) ...[
        SizedBox(height: item is FeedPost ? 10 : 14),
        switch (item) {
          FeedPost(:final post) => PostCard(
            key: ValueKey('post-${post.id}'),
            post: post,
            onOpen: () => _openPost(post),
            onAuthor: post.authorId == null
                ? null
                : () =>
                      push(context, OtherProfileScreen(userId: post.authorId)),
            onMore: () => _postMenu(post),
            onLike: post.id == null
                ? null
                : (like) => FeedScreen.likePost(post.id!, like),
          ),
          FeedMeetup() => _meetupCard(item),
        },
      ],
      const SizedBox(height: 16),
      if (_loadingMore)
        const Center(child: CircularProgressIndicator(color: AppColors.accent))
      else if (_cursor == null)
        Center(
          child: Text(
            'Ya lo has visto todo',
            style: bodyStyle(context, 13, color: AppColors.textMuted),
          ),
        ),
    ];
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: titleStyle(context, 18));
}

/// Aviso cuando no hay ubicación: sin ella no salen las quedadas cercanas.
class _LocationNotice extends StatelessWidget {
  const _LocationNotice({required this.problem, required this.onRetry});

  final LocationProblem problem;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final text = switch (problem) {
      LocationProblem.serviceOff =>
        'Activa la ubicación para ver quedadas a menos de 50 km.',
      LocationProblem.denied || LocationProblem.deniedForever =>
        'Da permiso de ubicación para ver quedadas a menos de 50 km.',
      LocationProblem.unavailable =>
        'No hemos podido saber dónde estás: no salen las quedadas cercanas.',
    };
    return RCard(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          const Icon(
            Icons.location_off_outlined,
            color: AppColors.accent,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: bodyStyle(context, 13, color: AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () async {
              if (problem == LocationProblem.denied ||
                  problem == LocationProblem.unavailable) {
                await onRetry();
              } else {
                await openLocationSettings(problem);
              }
            },
            style: TextButton.styleFrom(foregroundColor: AppColors.accent),
            child: Text(
              problem == LocationProblem.denied ||
                      problem == LocationProblem.unavailable
                  ? 'Reintentar'
                  : 'Ajustes',
            ),
          ),
        ],
      ),
    );
  }
}

/// Mensaje centrado para los estados vacío y de error.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.text,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Icon(icon, size: 48, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: bodyStyle(context, 17, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: bodyStyle(
              context,
              14,
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.accent,
              side: const BorderSide(color: AppColors.accent),
            ),
            child: Text(action),
          ),
        ],
      ),
    );
  }
}

class _FeedHeader extends StatelessWidget {
  const _FeedHeader();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          const SizedBox(width: 16),
          Expanded(child: Text('MotoVerse', style: titleStyle(context, 26))),
          _HeaderIcon(
            icon: Icons.search,
            label: 'Buscar moteros',
            onTap: () => push(context, const SearchUsersScreen()),
          ),
          _HeaderIcon(
            icon: Icons.add_box_outlined,
            label: 'Crear',
            onTap: () => showCreateSheet(context),
          ),
          ValueListenableBuilder(
            valueListenable: Unread.counts,
            builder: (context, n, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _HeaderIcon(
                  icon: Icons.notifications_none,
                  label: n.notifications > 0
                      ? 'Notificaciones, ${n.notifications} sin leer'
                      : 'Notificaciones',
                  dot: n.notifications > 0,
                  onTap: () => push(
                    context,
                    const NotificationsScreen(),
                  ).then((_) => Unread.refresh()),
                ),
                _HeaderIcon(
                  icon: Icons.chat_bubble_outline,
                  label: n.conversations > 0
                      ? 'Mensajes, ${n.conversations} sin leer'
                      : 'Mensajes',
                  badge: n.conversations > 0 ? n.conversations : null,
                  onTap: () => push(
                    context,
                    const MessagesScreen(),
                  ).then((_) => Unread.refresh()),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    this.dot = false,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool dot;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: dot || badge != null,
        smallSize: 9,
        backgroundColor: AppColors.accent,
        label: badge == null ? null : Text('$badge'),
        textColor: Colors.white,
        child: Icon(icon, color: AppColors.textPrimary, size: 24),
      ),
    );
  }
}

class _StoriesRow extends StatefulWidget {
  const _StoriesRow();

  @override
  State<_StoriesRow> createState() => _StoriesRowState();
}

class _StoriesRowState extends State<_StoriesRow>
    with ReloadOnShow<_StoriesRow> {
  List<StoryGroup> _groups = const [];

  @override
  void initState() {
    super.initState();
    contentChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    contentChanged.removeListener(_load);
    super.dispose();
  }

  @override
  void onShown() => _load();

  Future<void> _load() async {
    // «Tu historia» usa mi perfil: si aún no estaba cargado (recién entrado
    // con otra cuenta), se repinta cuando llega.
    if (Session.cached == null) {
      Session.me().then((_) {
        if (mounted) setState(() {});
      }, onError: (_) {});
    }
    try {
      final g = await StoriesApi.feed();
      if (mounted) setState(() => _groups = g);
    } catch (_) {
      // Sin historias si falla: el resto del inicio sigue funcionando.
    }
  }

  Future<void> _create() async {
    await push(context, const CreateStoryScreen());
    _load();
  }

  Future<void> _open(List<StoryGroup> groups, int index) async {
    await push(context, StoryScreen(groups: groups, startGroup: index));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final meId = Session.cached?.id;
    final mine = _groups.where((g) => g.user.id == meId).firstOrNull;
    // Primero las que no he visto.
    final others = _groups.where((g) => g.user.id != meId).toList()
      ..sort((a, b) => (a.allSeen ? 1 : 0).compareTo(b.allSeen ? 1 : 0));
    return SizedBox(
      height: 86,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        children: [
          _StoryBubble(
            name: 'Tu historia',
            avatarName: Session.cached?.name ?? 'Yo',
            image: Session.cached?.avatarUrl,
            own: true,
            hasStory: mine != null,
            onTap: mine == null ? _create : () => _open([mine], 0),
            onAdd: _create,
          ),
          for (var i = 0; i < others.length; i++)
            _StoryBubble(
              name: others[i].user.name.split(' ').first,
              avatarName: others[i].user.name,
              image: others[i].user.avatarUrl,
              hasStory: true,
              seen: others[i].allSeen,
              onTap: () => _open(others, i),
            ),
        ],
      ),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({
    required this.name,
    required this.avatarName,
    required this.onTap,
    this.onAdd,
    this.image,
    this.own = false,
    this.hasStory = false,
    this.seen = false,
  });

  final String name;
  final String avatarName;
  final String? image;
  final VoidCallback onTap;
  final VoidCallback? onAdd;
  final bool own;
  final bool hasStory;
  final bool seen;

  @override
  Widget build(BuildContext context) {
    final ringColor = !hasStory
        ? Colors.transparent
        : seen
        ? AppColors.borderStrong
        : AppColors.accent;
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 64,
          child: Column(
            children: [
              SizedBox(
                width: 60,
                height: 60,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ringColor,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.background,
                        ),
                        child: Avatar(name: avatarName, image: image, size: 51),
                      ),
                    ),
                    if (own)
                      Positioned(
                        right: -4,
                        bottom: -4,
                        child: Semantics(
                          button: true,
                          label: 'Nueva historia',
                          child: GestureDetector(
                            onTap: onAdd,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.background,
                                  width: 3,
                                ),
                              ),
                              child: const Icon(
                                Icons.add,
                                size: 14,
                                color: AppColors.background,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bodyStyle(context, 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Crear" sheet: publicación, historia o quedada.
Future<void> showCreateSheet(BuildContext context) {
  Widget option(BuildContext ctx, IconData icon, String title, String text) =>
      ListTile(
        minTileHeight: 64,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: RColors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.accent),
        ),
        title: Text(title, style: bodyStyle(ctx, 16, weight: FontWeight.w600)),
        subtitle: Text(
          text,
          style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
        ),
        onTap: () {
          Navigator.of(ctx).pop();
          push(context, switch (title) {
            'Publicación' => const CreatePostScreen(),
            'Historia' => const CreateStoryScreen(),
            _ => const CreateMeetupScreen(),
          });
        },
      );
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: RColors.sheet,
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      side: BorderSide(color: AppColors.border),
    ),
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: RColors.disabled,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Text('Crear', style: titleStyle(ctx, 20)),
          ),
          option(
            ctx,
            Icons.photo_library_outlined,
            'Publicación',
            'Hasta 10 fotos con texto, moto y ruta',
          ),
          option(
            ctx,
            Icons.history_toggle_off,
            'Historia',
            'Foto o vídeo de 15 s que dura 24 horas',
          ),
          option(
            ctx,
            Icons.groups_outlined,
            'Quedada',
            'Fecha, hora y punto de salida',
          ),
        ],
      ),
    ),
  );
}
