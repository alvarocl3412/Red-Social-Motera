import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/clubs_service.dart';
import '../../data/demo.dart';
import '../../data/feed_service.dart';
import '../../data/location_service.dart';
import '../../data/meetups_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/meetup_card.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import '../clubs/club_chat_screen.dart';
import '../clubs/club_screen.dart';
import '../clubs/create_club_screen.dart';
import '../clubs/search_clubs_screen.dart';
import '../routes/routes_screen.dart' show SegmentedTabs;
import 'attendees_screen.dart';
import 'create_meetup_screen.dart';
import 'meetup_detail_screen.dart';
import 'meetups_map_view.dart';

/// 4 · Quedadas: Todas (por distancia) / Me apunté / Clubes.
class MeetupsScreen extends StatefulWidget {
  const MeetupsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  /// De dónde sale la ubicación. Los tests la sustituyen.
  static LocationProvider location = quickLocation;

  @override
  State<MeetupsScreen> createState() => _MeetupsScreenState();
}

class _MeetupsScreenState extends State<MeetupsScreen>
    with ReloadOnShow<MeetupsScreen>, TabSignals<MeetupsScreen> {
  late int _tab = widget.initialTab;

  @override
  int get tabCount => 3;

  @override
  int get currentTab => _tab;

  void _openTab(int i) {
    setState(() => _tab = i);
    signals[i].fire();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Quedadas',
                            style: titleStyle(context, 26),
                          ),
                        ),
                        SizedBox(
                          height: 40,
                          child: OutlinedButton(
                            onPressed: () =>
                                push(context, const CreateMeetupScreen()),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textPrimary,
                              side: const BorderSide(
                                color: AppColors.accent,
                                width: 1.5,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('+ Crear'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SegmentedTabs(
                      labels: const ['Todas', 'Me apunté', 'Clubes'],
                      index: _tab,
                      onChanged: _openTab,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: wrapTabs([
                    _AllTab(side: side),
                    _JoinedTab(side: side),
                    _ClubTab(side: side),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Tarjeta de quedada con sus acciones conectadas a la API.
Widget meetupTile(BuildContext context, DemoMeetup m) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: MeetupCard(
    key: ValueKey('meetup-${m.id}-${m.myResponse}-${m.going}'),
    meetup: m,
    initiallyJoined: m.myResponse == 'going',
    showDirections: true,
    onOpen: () => push(context, MeetupDetailScreen(meetupId: m.id, initial: m)),
    onAttendees: () => push(context, AttendeesScreen(meetup: m)),
    onJoin: (going) async {
      final (_, r) = await MeetupsApi.setAttendance(
        m.id,
        going ? 'going' : 'not_going',
      );
      if (context.mounted) showCalendarSnack(context, r);
    },
  ),
);

// ---------------------------------------------------------------------------
// Todas: cerca de mí, de la más cercana a la más lejana
// ---------------------------------------------------------------------------

class _AllTab extends StatefulWidget {
  const _AllTab({required this.side});
  final double side;

  @override
  State<_AllTab> createState() => _AllTabState();
}

class _AllTabState extends State<_AllTab> {
  static const _radii = [25.0, 50.0, 100.0, 200.0];
  double _radius = 50;
  String _text = '';
  Timer? _debounce;
  LocationResult? _loc;
  final _search = TextEditingController();

  /// Lista o mapa. Se recuerda mientras la app esté abierta.
  static bool _lastMap = false;
  bool _map = _lastMap;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    final loc = await MeetupsScreen.location();
    if (mounted) setState(() => _loc = loc);
  }

  @override
  Widget build(BuildContext context) {
    final loc = _loc;
    if (loc == null) return const StatusView.loading();
    final near = loc.position;
    final search = Padding(
      padding: EdgeInsets.fromLTRB(widget.side, 2, widget.side, 10),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 450), () {
                  if (mounted) setState(() => _text = v.trim());
                });
              },
              decoration: rInput(
                context,
                'Buscar quedadas por nombre',
                prefixIcon: const Icon(
                  Icons.search,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ViewToggle(
            map: _map,
            onChanged: (map) => setState(() => _map = _lastMap = map),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        search,
        Expanded(
          child: _map
              ? MeetupsMapView(
                  near: near,
                  radiusKm: _radius,
                  radii: _radii,
                  text: _text,
                  onRadius: (r) => setState(() => _radius = r),
                )
              : _list(context, loc),
        ),
      ],
    );
  }

  Widget _list(BuildContext context, LocationResult loc) {
    final near = loc.position;
    return PagedList<DemoMeetup>(
      key: ValueKey('all-$_radius-$_text-${near?.lat}'),
      padding: EdgeInsets.fromLTRB(widget.side, 0, widget.side, 24),
      load: (cursor) => MeetupsApi.search(
        near: near,
        radiusKm: _radius,
        text: _text,
        cursor: cursor,
      ),
      header: [
        if (near != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _radii)
                RChip(
                  label: '${r.round()} km',
                  selected: r == _radius,
                  onTap: () => setState(() => _radius = r),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'De más cercanas a más lejanas · a menos de ${_radius.round()} km de ti',
            style: bodyStyle(context, 13, color: AppColors.textSecondary),
          ),
        ] else
          RCard(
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
                    'Sin ubicación: te enseñamos las próximas quedadas por fecha.',
                    style: bodyStyle(
                      context,
                      13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    if (loc.problem == LocationProblem.deniedForever ||
                        loc.problem == LocationProblem.serviceOff) {
                      await openLocationSettings(loc.problem!);
                    }
                    await _locate();
                  },
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
      ],
      itemBuilder: meetupTile,
      empty: StatusView(
        icon: Icons.event_busy_outlined,
        title: _text.isNotEmpty
            ? 'Ninguna quedada coincide con «$_text»'
            : near == null
            ? 'No hay quedadas próximas'
            : 'No hay quedadas a menos de ${_radius.round()} km',
        text: '¡Crea tú la primera y avisa a tus amigos!',
        action: 'Crear quedada',
        onAction: () => push(context, const CreateMeetupScreen()),
      ),
    );
  }
}

/// Selector Lista / Mapa junto al buscador.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.map, required this.onChanged});

  final bool map;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(bool isMap, IconData icon, String tip) {
      final on = map == isMap;
      return Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          selected: on,
          label: tip,
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => onChanged(isMap),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 46,
              decoration: BoxDecoration(
                color: on ? AppColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 22,
                color: on ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 48,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(false, Icons.view_list_rounded, 'Ver en lista'),
          option(true, Icons.map_outlined, 'Ver en mapa'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Me apunté: próximas y pasadas
// ---------------------------------------------------------------------------

class _JoinedTab extends StatefulWidget {
  const _JoinedTab({required this.side});
  final double side;

  @override
  State<_JoinedTab> createState() => _JoinedTabState();
}

class _JoinedTabState extends State<_JoinedTab> {
  bool _past = false;

  @override
  Widget build(BuildContext context) {
    return PagedList<DemoMeetup>(
      key: ValueKey('mine-$_past'),
      padding: EdgeInsets.fromLTRB(widget.side, 2, widget.side, 24),
      load: (cursor) => MeetupsApi.mine(past: _past, cursor: cursor),
      header: [
        Wrap(
          spacing: 8,
          children: [
            RChip(
              label: 'Próximas',
              selected: !_past,
              onTap: () => setState(() => _past = false),
            ),
            RChip(
              label: 'Pasadas',
              selected: _past,
              onTap: () => setState(() => _past = true),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      itemBuilder: _past ? _pastTile : meetupTile,
      empty: StatusView(
        icon: Icons.event_available_outlined,
        title: _past
            ? 'Aún no has ido a ninguna quedada'
            : 'No te has apuntado a ninguna quedada',
        text: _past ? null : 'Busca una cerca de ti en «Todas».',
      ),
    );
  }

  Widget _pastTile(BuildContext context, DemoMeetup m) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: RCard(
      padding: const EdgeInsets.all(10),
      onTap: () =>
          push(context, MeetupDetailScreen(meetupId: m.id, initial: m)),
      child: Row(
        children: [
          DateBox(day: m.day, month: m.month),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.title,
                  style: bodyStyle(context, 15, weight: FontWeight.w600),
                ),
                Text(
                  m.cancelled
                      ? 'Cancelada · ${m.city}'
                      : '${m.city} · ${m.going} fueron',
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

// ---------------------------------------------------------------------------
// Clubes: mi club y sus próximas quedadas
// ---------------------------------------------------------------------------

class _ClubTab extends StatefulWidget {
  const _ClubTab({required this.side});
  final double side;

  @override
  State<_ClubTab> createState() => _ClubTabState();
}

class _ClubTabState extends State<_ClubTab> with ReloadOnShow<_ClubTab> {
  List<Club>? _clubs;
  String? _error;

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
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final clubs = await ClubsApi.mine();
      if (mounted) setState(() => _clubs = clubs);
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, 'No se ha podido cargar.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.side;
    if (_error != null && _clubs == null) {
      return StatusView.error(message: _error!, onAction: _load);
    }
    final clubs = _clubs;
    if (clubs == null) return const StatusView.loading();
    final active = clubs.where((c) => c.isMember).firstOrNull;
    final pending = clubs.where((c) => !c.isMember).toList();
    final header = <Widget>[
      SectionLabel(
        active == null ? 'Clubes' : 'Tu club',
        trailing: TextButton(
          onPressed: () => push(context, const SearchClubsScreen()),
          child: const Text('Buscar clubes'),
        ),
      ),
      const SizedBox(height: 4),
      for (final p in pending)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: RCard(
            onTap: () => push(context, ClubScreen(clubId: p.id, initial: p)),
            child: Row(
              children: [
                ClubLogo(initials: p.initials, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    p.status == 'invited'
                        ? 'Te han invitado a ${p.name}'
                        : 'Has pedido entrar en ${p.name}',
                    style: bodyStyle(context, 14),
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
    ];
    if (active == null) {
      return RefreshIndicator(
        color: AppColors.accent,
        onRefresh: _load,
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 2, side, 24),
          children: [
            ...header,
            StatusView(
              icon: Icons.groups_outlined,
              title: 'No estás en ningún club',
              text: 'Busca uno de tu zona o crea el tuyo.',
              action: 'Crear club',
              onAction: () => push(context, const CreateClubScreen()),
            ),
          ],
        ),
      );
    }
    return PagedList<DemoMeetup>(
      key: ValueKey('club-${active.id}'),
      padding: EdgeInsets.fromLTRB(side, 2, side, 24),
      load: (cursor) => ClubsApi.meetups(active.id, cursor: cursor),
      header: [
        ...header,
        _MyClubCard(club: active),
        const SizedBox(height: 10),
        const InfoNote(
          icon: Icons.info_outline,
          text:
              'Solo puedes estar en un club. Para unirte a otro, sal de este.',
        ),
        const SizedBox(height: 18),
        const SectionLabel('Próximas quedadas del club'),
        const SizedBox(height: 10),
      ],
      itemBuilder: meetupTile,
      empty: const StatusView(
        icon: Icons.event_busy_outlined,
        title: 'Tu club no tiene quedadas próximas',
        text: 'Crea una y elige tu club al hacerlo.',
      ),
    );
  }
}

class _MyClubCard extends StatelessWidget {
  const _MyClubCard({required this.club});
  final Club club;

  @override
  Widget build(BuildContext context) {
    final unread = club.chatUnread ?? 0;
    return LayoutBuilder(
      builder: (context, lc) {
        final narrow = lc.maxWidth < 400;
        return RCard(
          onTap: () =>
              push(context, ClubScreen(clubId: club.id, initial: club)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClubLogo(initials: club.initials, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(club.name, style: titleStyle(context, 17)),
                        Text(
                          club.memberCount == 1
                              ? '1 miembro'
                              : '${club.memberCount} miembros',
                          style: bodyStyle(
                            context,
                            13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Ver club ›',
                    style: bodyStyle(
                      context,
                      13,
                      color: AppColors.accent,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      label: unread > 0
                          ? (narrow
                                ? 'Chat · $unread'
                                : 'Chat del club · $unread')
                          : (narrow ? 'Chat' : 'Chat del club'),
                      icon: Icons.chat_bubble_outline,
                      height: 46,
                      onPressed: () =>
                          push(context, ClubChatScreen(club: club)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Muro',
                      icon: Icons.dynamic_feed_outlined,
                      height: 46,
                      borderColor: AppColors.borderStrong,
                      onPressed: () => push(
                        context,
                        ClubScreen(clubId: club.id, initial: club),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
