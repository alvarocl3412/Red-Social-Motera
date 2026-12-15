import 'package:flutter/material.dart';

import 'meetups/meetup_detail_screen.dart';
import 'meetups/meetups_screen.dart';
import 'posts/post_detail_screen.dart';
import 'profile/profile_screen.dart';
import 'record/record_screen.dart';
import 'record/ride_summary_screen.dart';
import 'routes/route_detail_screen.dart';
import 'routes/routes_screen.dart';

import '../data/garage_service.dart';
import '../data/push_service.dart';
import '../data/routes_service.dart';
import '../data/share_links.dart';
import '../data/ride_draft.dart';
import '../data/ride_recorder.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/tab_shown.dart';
import '../widgets/ui.dart';
import 'home/feed_screen.dart';
import 'notifications/notifications_screen.dart';

/// App frame after logging in: bottom bar with Inicio, Rutas, Grabar
/// (big orange button), Quedadas and Perfil.
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialTab = 0, this.tabs});

  final int initialTab;

  /// Screens for Inicio, Rutas, Quedadas and Perfil (filled in as they
  /// are built).
  final List<Widget>? tabs;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int _index = widget.initialTab;

  /// Una señal por pestaña: suena al tocarla para que vuelva a pedir sus
  /// datos (las pestañas siguen vivas en el IndexedStack).
  final _shown = List.generate(4, (_) => ShownSignal());

  void _openTab(int i) {
    setState(() => _index = i);
    if (i < _shown.length) _shown[i].fire();
  }

  List<Widget> get _tabs =>
      widget.tabs ??
      const [FeedScreen(), RoutesScreen(), MeetupsScreen(), ProfileScreen()];

  /// «Grabar»: si hay una grabación sin guardar, sigue con ella.
  Future<void> _record() async {
    if (!await _resumeRide()) {
      if (mounted) push(context, const RecordScreen());
    }
  }

  /// Si se cerró la app con una ruta grabándose (o terminada sin guardar ni
  /// descartar), vuelve a ella. Devuelve false si no había ninguna.
  Future<bool> _resumeRide() async {
    final draft = await RideDraft.load();
    final ride = draft?['ride'];
    if (draft == null || ride is! Map<String, dynamic> || !mounted) {
      return false;
    }
    final RideRecorder rec;
    try {
      rec = RideRecorder.fromJson(ride, positions: RecordScreen.positions);
    } catch (e) {
      debugPrint('Grabación guardada ilegible: $e');
      await RideDraft.clear();
      return false;
    }
    if (!rec.finished) {
      rec.dispose();
      if (mounted) push(context, RecordScreen(draft: draft));
      return true;
    }
    Motorcycle? bike;
    final bikeId = draft['bikeId'];
    if (bikeId != null) {
      try {
        final me = await Session.me();
        final bikes = await GarageApi.list(me.id);
        bike = bikes.where((b) => b.id == bikeId).firstOrNull;
      } catch (_) {}
    }
    if (mounted) push(context, RideSummaryScreen(ride: rec, bike: bike));
    return true;
  }

  @override
  void initState() {
    super.initState();
    // Al tocar una notificación push se abre la lista de avisos, que ya
    // sabe llevarte a la publicación, quedada o perfil de cada uno.
    Push.onOpen = (data) {
      if (!mounted) return;
      // «Ha iniciado la quedada»: directo a la quedada para compartir.
      if (data['type'] == 'meetup_started' &&
          '${data['target_id'] ?? ''}' != '') {
        push(context, MeetupDetailScreen(meetupId: '${data['target_id']}'));
        return;
      }
      push(context, const NotificationsScreen());
    };
    Push.onForeground = (body, data) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(body),
            action: SnackBarAction(
              label: 'Ver',
              textColor: AppColors.accent,
              onPressed: () => Push.onOpen?.call(data),
            ),
          ),
        );
    };
    Push.start();
    _resumeRide();
    // Enlace compartido (ruta, publicación o quedada): se abre al tener
    // sesión, también si llegó con la app cerrada o antes del login.
    DeepLinks.pending.addListener(_openLink);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openLink());
  }

  Future<void> _openLink() async {
    if (!mounted || DeepLinks.pending.value == null) return;
    final t = DeepLinks.take()!;
    switch (t.kind) {
      case ShareKind.post:
        push(context, PostDetailScreen(postId: t.id));
      case ShareKind.meetup:
        push(context, MeetupDetailScreen(meetupId: t.id));
      case ShareKind.route:
        try {
          final r = await RoutesApi.get(t.id);
          if (mounted) push(context, RouteDetailScreen(route: r));
        } catch (_) {
          if (mounted) {
            showSnack(context, 'No puedes ver esta ruta o ya no existe.');
          }
        }
    }
  }

  @override
  void dispose() {
    Push.onOpen = null;
    Push.onForeground = null;
    DeepLinks.pending.removeListener(_openLink);
    for (final s in _shown) {
      s.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (final (i, tab) in _tabs.indexed)
            i < _shown.length ? TabShown(signal: _shown[i], child: tab) : tab,
        ],
      ),
      bottomNavigationBar: _BottomBar(
        index: _index,
        onTap: _openTab,
        onRecord: _record,
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.onTap,
    required this.onRecord,
  });

  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    Widget item(int i, IconData icon, IconData activeIcon, String label) {
      final on = index == i;
      final color = on ? AppColors.accent : AppColors.textSecondary;
      return Expanded(
        child: InkWell(
          onTap: () => onTap(i),
          child: Semantics(
            selected: on,
            button: true,
            label: label,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(on ? activeIcon : icon, color: color, size: 24),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: bodyStyle(
                    context,
                    11,
                    color: color,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      height: 76 + bottom,
      padding: EdgeInsets.only(bottom: bottom),
      decoration: const BoxDecoration(
        color: RColors.sheet,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              item(0, Icons.home_outlined, Icons.home, 'Inicio'),
              item(1, Icons.alt_route, Icons.alt_route, 'Rutas'),
              Expanded(
                child: Center(
                  child: Transform.translate(
                    offset: const Offset(0, -12),
                    child: Semantics(
                      button: true,
                      label: 'Grabar ruta',
                      child: Material(
                        color: AppColors.accent,
                        shape: const CircleBorder(
                          side: BorderSide(
                            color: AppColors.background,
                            width: 5,
                          ),
                        ),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onRecord,
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: Center(
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: const BoxDecoration(
                                  color: AppColors.background,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              item(2, Icons.groups_outlined, Icons.groups, 'Quedadas'),
              item(3, Icons.person_outline, Icons.person, 'Perfil'),
            ],
          ),
        ),
      ),
    );
  }
}
