import 'package:flutter/material.dart';

import '../../data/clubs_service.dart';
import '../../data/demo.dart';
import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/post_card.dart';
import '../../widgets/ui.dart';
import '../meetups/create_meetup_screen.dart';
import '../meetups/meetups_screen.dart' show meetupTile;
import '../posts/create_post_screen.dart';
import '../posts/post_detail_screen.dart';
import '../profile/other_profile_screen.dart';
import 'club_chat_screen.dart';

/// Club logo: initials on orange (square with rounded corners or round).
class ClubLogo extends StatelessWidget {
  const ClubLogo({
    super.key,
    required this.initials,
    this.size = 48,
    this.color = AppColors.accent,
    this.round = false,
  });

  final String initials;
  final double size;
  final Color color;
  final bool round;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : BorderRadius.circular(size * .29),
      ),
      child: Text(
        initials,
        style: titleStyle(
          context,
          size * .34,
        ).copyWith(color: AppColors.background),
      ),
    );
  }
}

/// 4i · Club: cabecera, Muro / Quedadas / Miembros (con solicitudes).
class ClubScreen extends StatefulWidget {
  const ClubScreen({super.key, required this.clubId, this.initial});

  final String clubId;
  final Club? initial;

  @override
  State<ClubScreen> createState() => _ClubScreenState();
}

/// Una lista de una pestaña del club, cargada por páginas.
class _TabData<T> {
  final List<T> items = [];
  String? cursor;
  bool loaded = false;
  bool loading = false;
  String? error;
}

class _ClubScreenState extends State<ClubScreen> {
  late Club? _club = widget.initial;
  String? _error;
  bool _busy = false;
  int _tab = 0;
  final _posts = _TabData<DemoPost>();
  final _meetups = _TabData<DemoMeetup>();
  final _members = _TabData<ClubMember>();
  final _requests = _TabData<ClubMember>();

  bool get _canSeeContent =>
      _club != null && (!_club!.isPrivate || _club!.isMember);

  @override
  void initState() {
    super.initState();
    Session.me().ignore();
    contentChanged.addListener(_reloadAll);
    _load();
  }

  @override
  void dispose() {
    contentChanged.removeListener(_reloadAll);
    super.dispose();
  }

  void _reloadAll() {
    if (!mounted) return;
    for (final t in [_posts, _meetups, _members, _requests]) {
      t.loaded = false;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final club = await ClubsApi.get(widget.clubId);
      if (!mounted) return;
      setState(() => _club = club);
      _loadTab();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = errorText(e, 'No se ha podido cargar el club.'),
        );
      }
    }
  }

  void _loadTab({bool more = false}) {
    if (!_canSeeContent) return;
    final id = widget.clubId;
    switch (_tab) {
      case 0:
        _fetch(_posts, (c) => ClubsApi.posts(id, cursor: c), more: more);
      case 1:
        _fetch(_meetups, (c) => ClubsApi.meetups(id, cursor: c), more: more);
      default:
        _fetch(_members, (c) => ClubsApi.members(id, cursor: c), more: more);
        if (_club!.canManage) {
          _fetch(
            _requests,
            (c) => ClubsApi.members(id, cursor: c, status: 'pending'),
            more: false,
          );
        }
    }
  }

  Future<void> _fetch<T>(
    _TabData<T> t,
    Future<Paged<T>> Function(String? cursor) load, {
    bool more = false,
  }) async {
    if (t.loading || (!more && t.loaded) || (more && t.cursor == null)) return;
    setState(() {
      t.loading = true;
      t.error = null;
    });
    try {
      final page = await load(more ? t.cursor : null);
      if (!mounted) return;
      setState(() {
        if (!more) t.items.clear();
        t.items.addAll(page.items);
        t.cursor = page.nextCursor;
        t.loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => t.error = errorText(e));
    } finally {
      if (mounted) setState(() => t.loading = false);
    }
  }

  Future<void> _join() async {
    final club = _club!;
    setState(() => _busy = true);
    try {
      final status = await ClubsApi.join(club.id);
      if (!mounted) return;
      showSnack(
        context,
        status == 'active'
            ? '¡Bienvenido a ${club.name}!'
            : 'Solicitud enviada. Te avisaremos cuando te acepten.',
      );
      contentChanged.value++;
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    final club = _club!;
    final pending = club.status == 'pending';
    final invited = club.status == 'invited';
    final ok = await confirmAction(
      context,
      title: pending
          ? 'Cancelar solicitud'
          : invited
          ? 'Rechazar invitación'
          : 'Salir del club',
      message: pending || invited
          ? '¿Seguro?'
          : 'Dejarás de ver el chat del club y sus quedadas para miembros.',
      confirm: pending
          ? 'Cancelar solicitud'
          : invited
          ? 'Rechazar'
          : 'Salir',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ClubsApi.leave(club.id);
      if (!mounted) return;
      showSnack(context, pending || invited ? 'Hecho' : 'Has salido del club');
      contentChanged.value++;
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answerRequest(ClubMember m, bool accept) async {
    try {
      if (accept) {
        await ClubsApi.accept(widget.clubId, m.id);
      } else {
        await ClubsApi.removeMember(widget.clubId, m.id);
      }
      if (!mounted) return;
      showSnack(
        context,
        accept ? '${m.name} ya es miembro' : 'Solicitud rechazada',
      );
      contentChanged.value++;
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _more() async {
    final club = _club;
    if (club == null) return;
    final canLeave = club.status != null && !club.isPresident;
    final choice = await showRSheet<String>(
      context,
      title: 'Opciones',
      heightFactor: .3,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          if (canLeave)
            ListTile(
              leading: const Icon(Icons.logout, color: RColors.danger),
              title: Text(
                club.isMember ? 'Salir del club' : 'Cancelar solicitud',
                style: const TextStyle(color: RColors.danger),
              ),
              onTap: () => Navigator.of(ctx).pop('leave'),
            ),
          if (club.isPresident)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Eres el presidente'),
              subtitle: Text(
                'Para salir, pasa antes la presidencia a otro miembro.',
              ),
            ),
          if (!canLeave && !club.isPresident)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('No eres miembro de este club'),
            ),
        ],
      ),
    );
    if (choice == 'leave') await _leave();
  }

  @override
  Widget build(BuildContext context) {
    final club = _club;
    return Scaffold(
      appBar: RHeader(
        title: club?.name ?? 'Club',
        actions: [
          if (club != null)
            IconButton(
              tooltip: 'Más opciones',
              onPressed: _more,
              icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          if (club == null) {
            return _error == null
                ? const StatusView.loading()
                : Center(
                    child: StatusView.error(message: _error!, onAction: _load),
                  );
          }
          return RefreshIndicator(
            color: AppColors.accent,
            onRefresh: () async => _reloadAll(),
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 400) _loadTab(more: true);
                return false;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Container(
                    height: 70,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFF3A2414),
                          Color(0xFF2A2017),
                          AppColors.surface,
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -32),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: ClubLogo(
                                initials: club.initials,
                                size: 72,
                              ),
                            ),
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(0, -22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${club.isPrivate ? 'Privado' : 'Público'} · '
                                '${club.memberCount == 1 ? '1 miembro' : '${club.memberCount} miembros'}',
                                style: bodyStyle(
                                  context,
                                  13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (club.description != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  club.description!,
                                  style: bodyStyle(context, 14.5, height: 1.45),
                                ),
                              ],
                              const SizedBox(height: 12),
                              _actions(context, club, c.maxWidth),
                              const SizedBox(height: 14),
                              if (_canSeeContent) ...[
                                UnderlineTabs(
                                  labels: const [
                                    'Muro',
                                    'Quedadas',
                                    'Miembros',
                                  ],
                                  index: _tab,
                                  onChanged: (i) {
                                    setState(() => _tab = i);
                                    _loadTab();
                                  },
                                ),
                                const SizedBox(height: 14),
                                ...switch (_tab) {
                                  0 => _wall(context, club),
                                  1 => _meetupsTab(context, club),
                                  _ => _membersTab(context, club),
                                },
                              ] else
                                const StatusView(
                                  icon: Icons.lock_outline,
                                  title: 'Este club es privado',
                                  text:
                                      'Solo sus miembros ven el muro, las quedadas y quién está dentro.',
                                ),
                            ],
                          ),
                        ),
                      ],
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

  Widget _actions(BuildContext context, Club club, double width) {
    if (club.isMember) {
      final unread = club.chatUnread ?? 0;
      return Row(
        children: [
          Expanded(
            child: PrimaryButton(
              label: width < 400
                  ? (unread > 0 ? 'Chat · $unread' : 'Chat')
                  : (unread > 0 ? 'Chat del club · $unread' : 'Chat del club'),
              icon: Icons.chat_bubble_outline,
              height: 46,
              onPressed: () => push(context, ClubChatScreen(club: club)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SecondaryButton(
              label: switch (club.role) {
                'president' => '✓ Presidente',
                'admin' => '✓ Eres admin',
                _ => '✓ Miembro',
              },
              height: 46,
              borderColor: AppColors.borderStrong,
              foreground: AppColors.textSecondary,
              onPressed: _more,
            ),
          ),
        ],
      );
    }
    if (club.status == 'pending') {
      return SecondaryButton(
        label: 'Solicitud enviada · cancelar',
        height: 46,
        borderColor: AppColors.borderStrong,
        foreground: AppColors.textSecondary,
        onPressed: _busy ? null : _leave,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimaryButton(
          label: club.status == 'invited'
              ? 'Aceptar invitación'
              : club.isPrivate
              ? 'Pedir entrar'
              : 'Unirme al club',
          height: 46,
          loading: _busy,
          onPressed: _join,
        ),
        if (club.status == 'invited')
          TextButton(
            onPressed: _busy ? null : _leave,
            child: const Text('Rechazar invitación'),
          ),
        const SizedBox(height: 8),
        const InfoNote(
          icon: Icons.info_outline,
          text: 'Solo puedes estar en un club a la vez.',
        ),
      ],
    );
  }

  List<Widget> _tabState<T>(_TabData<T> t, Widget empty) => [
    if (t.loading && t.items.isEmpty)
      const StatusView.loading()
    else if (t.error != null && t.items.isEmpty)
      StatusView.error(
        message: t.error!,
        onAction: () {
          t.loaded = false;
          _loadTab();
        },
      )
    else if (t.loaded && t.items.isEmpty)
      empty,
  ];

  List<Widget> _wall(BuildContext context, Club club) => [
    if (club.isMember) ...[
      RCard(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        onTap: () => push(
          context,
          CreatePostScreen(clubId: club.id, clubName: club.name),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Escribe algo para el club…',
                style: bodyStyle(context, 14, color: AppColors.textMuted),
              ),
            ),
            const Icon(Icons.photo_outlined, size: 18, color: AppColors.accent),
            const SizedBox(width: 10),
          ],
        ),
      ),
      const SizedBox(height: 10),
    ],
    ..._tabState(
      _posts,
      const StatusView(
        icon: Icons.dynamic_feed_outlined,
        title: 'El muro está vacío',
        text: 'Las publicaciones de los miembros en el club saldrán aquí.',
      ),
    ),
    for (final p in _posts.items)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PostCard(
          key: ValueKey('club-post-${p.id}'),
          post: p,
          onOpen: () =>
              push(context, PostDetailScreen(postId: p.id, initial: p)),
          onMore: () =>
              push(context, PostDetailScreen(postId: p.id, initial: p)),
          onLike: p.id == null ? null : (like) => PostsApi.like(p.id!, like),
        ),
      ),
    if (_posts.loading && _posts.items.isNotEmpty) const StatusView.loading(),
  ];

  List<Widget> _meetupsTab(BuildContext context, Club club) => [
    if (club.isMember) ...[
      SecondaryButton(
        label: '+ Crear quedada del club',
        onPressed: () => push(context, CreateMeetupScreen(clubId: club.id)),
      ),
      const SizedBox(height: 12),
    ],
    ..._tabState(
      _meetups,
      const StatusView(
        icon: Icons.event_busy_outlined,
        title: 'Sin quedadas próximas',
      ),
    ),
    for (final m in _meetups.items) meetupTile(context, m),
  ];

  List<Widget> _membersTab(BuildContext context, Club club) => [
    if (club.canManage && _requests.items.isNotEmpty) ...[
      SectionLabel('Solicitudes · ${_requests.items.length}'),
      const SizedBox(height: 6),
      for (final r in _requests.items)
        _personRow(
          context,
          r,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 36,
                child: FilledButton(
                  onPressed: () => _answerRequest(r, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Aceptar'),
                ),
              ),
              IconButton(
                tooltip: 'Rechazar',
                onPressed: () => _answerRequest(r, false),
                icon: const Icon(Icons.close, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
    ],
    SectionLabel('Miembros · ${club.memberCount}'),
    const SizedBox(height: 6),
    ..._tabState(
      _members,
      const StatusView(
        icon: Icons.group_outlined,
        title: 'Aún no hay miembros',
      ),
    ),
    for (final m in _members.items) _personRow(context, m),
  ];

  Widget _personRow(BuildContext context, ClubMember m, {Widget? trailing}) {
    final me = m.id == Session.cached?.id;
    return InkWell(
      onTap: me ? null : () => push(context, OtherProfileScreen(userId: m.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Avatar(name: m.name, image: m.avatarUrl, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                me ? 'Tú (${m.username})' : m.name,
                style: bodyStyle(context, 15, weight: FontWeight.w500),
              ),
            ),
            if (m.roleLabel != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: RColors.accentSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  m.roleLabel!,
                  style: bodyStyle(
                    context,
                    10.5,
                    color: RColors.accentLight,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
