import 'package:flutter/material.dart';

import '../../data/media_route.dart';

import '../../data/achievements.dart';
import '../../data/demo.dart';
import '../../data/garage_service.dart';
import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../data/session.dart';
import '../../data/users_service.dart';
import '../../widgets/post_card.dart';
import '../../theme/app_theme.dart';
import '../../widgets/profile_parts.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import '../settings/follow_requests_screen.dart';
import '../settings/settings_screen.dart';
import 'edit_bike_screen.dart';
import 'edit_profile_screen.dart';
import '../posts/post_detail_screen.dart';

/// 5 · Mi perfil: cabecera, km/seguidores, etiquetas, Mi garaje,
/// y pestañas Publicaciones | Logros.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with ReloadOnShow<ProfileScreen> {
  late int _tab = widget.initialTab;
  UserProfile? _p;
  String? _error;
  final List<DemoPost> _posts = [];
  String? _cursor;
  bool _loadingPosts = false;
  List<Motorcycle>? _bikes;
  String? _garageError;
  List<AchievementGroup>? _achievements;
  String? _achievementsError;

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

  /// Al volver a «Perfil» se pide otra vez (sin vaciar la pantalla).
  @override
  void onShown() => _load();

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final p = await UsersApi.me();
      if (!mounted) return;
      setState(() {
        _p = p;
        _cursor = null;
      });
      _loadAchievements();
      await Future.wait([_loadGarage(), _morePosts(first: true)]);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = errorText(e, 'No se ha podido cargar tu perfil.'),
        );
      }
    }
  }

  Future<void> _loadGarage() async {
    final p = _p;
    if (p == null) return;
    setState(() => _garageError = null);
    try {
      final bikes = await GarageApi.list(p.id);
      if (mounted) setState(() => _bikes = bikes);
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              _garageError = errorText(e, 'No se ha podido cargar tu garaje.'),
        );
      }
    }
  }

  Future<void> _loadAchievements() async {
    final p = _p;
    if (p == null) return;
    setState(() => _achievementsError = null);
    try {
      final groups = await AchievementsApi.forUser(
        p.id,
        km: p.km,
        followers: p.followers,
      );
      if (mounted) setState(() => _achievements = groups);
    } catch (e) {
      if (mounted) {
        setState(
          () => _achievementsError = errorText(
            e,
            'No se han podido cargar tus logros.',
          ),
        );
      }
    }
  }

  /// Abre la ficha de una moto (o una nueva) y recarga el garaje si cambió.
  Future<void> _openBike([Motorcycle? bike]) async {
    final changed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => EditBikeScreen(bike: bike)));
    if (changed == true && mounted) _loadGarage();
  }

  Future<void> _morePosts({bool first = false}) async {
    final p = _p;
    if (p == null || _loadingPosts || (!first && _cursor == null)) return;
    setState(() => _loadingPosts = true);
    try {
      final page = await PostsApi.byUser(p.id, cursor: first ? null : _cursor);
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

  Future<void> _edit() async {
    final p = _p;
    if (p == null) return;
    final changed = await Navigator.of(context).push<UserProfile>(
      MaterialPageRoute(builder: (_) => EditProfileScreen(profile: p)),
    );
    if (changed != null && mounted) {
      setState(() => _p = changed);
      Session.set(
        Me(
          id: changed.id,
          username: changed.username,
          name: changed.name,
          avatarUrl: changed.avatarUrl,
          isAdmin: Session.cached?.isAdmin ?? false,
        ),
      );
    }
  }

  String _garageSummary() {
    final bikes = _bikes;
    if (bikes == null || bikes.isEmpty) return '';
    final km = bikes.fold(0, (n, b) => n + b.odometerKm);
    return '${bikes.length} ${bikes.length == 1 ? 'moto' : 'motos'} · ${thousands(km)} km';
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          if (p == null) {
            return _error == null
                ? const StatusView.loading()
                : Center(
                    child: StatusView.error(message: _error!, onAction: _load),
                  );
          }
          final place = [
            p.location,
            p.province,
          ].whereType<String>().where((s) => s.isNotEmpty).toSet().join(', ');
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (_tab == 0 && n.metrics.extentAfter < 400) _morePosts();
              return false;
            },
            child: RefreshIndicator(
              color: AppColors.accent,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 12, side - 8, 0),
                    child: Row(
                      children: [
                        Avatar(
                          name: p.name,
                          image: p.avatarUrl,
                          size: 80,
                          ring: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: titleStyle(context, 22)),
                              Text(
                                [
                                  '@${p.username}',
                                  if (place.isNotEmpty) place,
                                ].join(' · '),
                                style: bodyStyle(
                                  context,
                                  13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    p.isPrivate
                                        ? Icons.lock_outline
                                        : Icons.public,
                                    size: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    p.isPrivate
                                        ? 'Cuenta privada'
                                        : 'Cuenta pública',
                                    style: bodyStyle(
                                      context,
                                      12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ajustes',
                          onPressed: () =>
                              push(context, const SettingsScreen()),
                          icon: const Icon(
                            Icons.menu,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (p.bio != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            p.bio!,
                            style: bodyStyle(context, 14.5, height: 1.4),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            ProfileStat(thousands(p.km), 'km totales'),
                            ProfileStat(
                              thousands(p.followers),
                              'seguidores',
                              onTap: p.isPrivate
                                  ? () => push(
                                      context,
                                      const FollowRequestsScreen(),
                                    )
                                  : null,
                            ),
                            ProfileStat(thousands(p.following), 'seguidos'),
                          ],
                        ),
                        if (p.tags.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [for (final t in p.tags) TagPill(t)],
                          ),
                        ],
                        const SizedBox(height: 14),
                        SecondaryButton(
                          label: 'Editar perfil',
                          height: 44,
                          borderColor: AppColors.borderStrong,
                          onPressed: _edit,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Text(
                                'Mi garaje',
                                style: titleStyle(context, 19),
                              ),
                            ),
                            Text(
                              _garageSummary(),
                              style: bodyStyle(
                                context,
                                12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 264,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: side),
                      children: [
                        if (_bikes == null)
                          SizedBox(
                            width: (c.maxWidth * .78)
                                .clamp(240.0, 300.0)
                                .toDouble(),
                            child: _garageError == null
                                ? const StatusView.loading()
                                : StatusView.error(
                                    message: _garageError!,
                                    onAction: _loadGarage,
                                  ),
                          ),
                        for (final b in _bikes ?? const <Motorcycle>[]) ...[
                          _BikeCard(
                            bike: b,
                            onTap: () => _openBike(b),
                            width: (c.maxWidth * .78)
                                .clamp(240.0, 300.0)
                                .toDouble(),
                          ),
                          const SizedBox(width: 12),
                        ],
                        _AddBikeCard(onTap: _openBike),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 18, side, 0),
                    child: UnderlineTabs(
                      labels: ['Publicaciones · ${p.posts}', 'Logros'],
                      index: _tab,
                      onChanged: (i) => setState(() => _tab = i),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_tab == 0)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_posts.isEmpty && _loadingPosts)
                            const StatusView.loading()
                          else if (_posts.isEmpty)
                            const StatusView(
                              icon: Icons.photo_library_outlined,
                              title: 'Aún no has publicado nada',
                              text: 'Tus publicaciones aparecerán aquí.',
                            ),
                          for (final post in _posts)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: PostCard(
                                key: ValueKey('my-post-${post.id}'),
                                post: post,
                                onOpen: () => push(
                                  context,
                                  PostDetailScreen(
                                    postId: post.id,
                                    initial: post,
                                  ),
                                ),
                                onMore: () => push(
                                  context,
                                  PostDetailScreen(
                                    postId: post.id,
                                    initial: post,
                                  ),
                                ),
                                onLike: post.id == null
                                    ? null
                                    : (like) => PostsApi.like(post.id!, like),
                              ),
                            ),
                          if (_posts.isNotEmpty && _loadingPosts)
                            const StatusView.loading(),
                        ],
                      ),
                    )
                  else
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 4, side, 0),
                      child: _achievements != null
                          ? AchievementList(groups: _achievements!)
                          : _achievementsError == null
                          ? const StatusView.loading()
                          : StatusView.error(
                              message: _achievementsError!,
                              onAction: _loadAchievements,
                            ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BikeCard extends StatelessWidget {
  const _BikeCard({
    required this.bike,
    required this.width,
    required this.onTap,
  });
  final Motorcycle bike;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: RCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 140,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bike.photoUrl != null)
                    Image(
                      image: MediaImage.sized(
                        bike.photoUrl!,
                        cacheWidth: screenCacheWidth(context),
                      ),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Container(color: RColors.sheet),
                    )
                  else
                    Container(
                      color: RColors.sheet,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.add_a_photo_outlined,
                            color: AppColors.textSecondary,
                            size: 28,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Añadir foto de la moto',
                            style: bodyStyle(
                              context,
                              13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (bike.isMain)
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Principal',
                          style: bodyStyle(
                            context,
                            11.5,
                            color: Colors.white,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bike.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle(context, 17),
                  ),
                  if (bike.kind.isNotEmpty)
                    Text(
                      bike.kind,
                      style: bodyStyle(
                        context,
                        12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ch in bike.chips)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            ch,
                            style: bodyStyle(
                              context,
                              11.5,
                              weight: FontWeight.w500,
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

class _AddBikeCard extends StatelessWidget {
  const _AddBikeCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 150,
    child: Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.borderStrong, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                color: RColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.add, color: AppColors.accent),
            ),
            const SizedBox(height: 8),
            Text(
              'Añadir moto',
              style: bodyStyle(context, 14, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}
