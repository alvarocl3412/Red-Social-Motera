import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../../data/demo.dart';
import '../../data/live_location.dart';
import '../../data/location_service.dart';
import '../../data/meetups_service.dart';
import '../../data/session.dart';
import '../../data/share_links.dart';
import '../../theme/app_theme.dart';
import '../../widgets/meetup_card.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/ui.dart';
import 'attendees_screen.dart';
import 'live_map_screen.dart';

const _weekdaysLong = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];
const _monthsLong = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

String longDate(DateTime d) =>
    '${_weekdaysLong[d.weekday - 1]} ${d.day} de ${_monthsLong[d.month - 1]}, '
    '${d.hour}:${d.minute.toString().padLeft(2, '0')}';

/// 4h · Detalle de quedada.
class MeetupDetailScreen extends StatefulWidget {
  const MeetupDetailScreen({super.key, this.meetupId, this.initial});

  final String? meetupId;

  /// Lo que ya se conoce (de la tarjeta) mientras carga.
  final DemoMeetup? initial;

  /// Ubicación precisa para iniciar la quedada o hacer check-in (los tests
  /// la sustituyen).
  static Future<LocationResult> Function() locate = () =>
      currentLocation(wait: 10);

  @override
  State<MeetupDetailScreen> createState() => _MeetupDetailScreenState();
}

class _MeetupDetailScreenState extends State<MeetupDetailScreen> {
  late DemoMeetup? _m = widget.initial;
  bool _loading = true;
  String? _error;
  bool _saving = false;

  String? get _id => widget.meetupId ?? widget.initial?.id;
  bool get _mine =>
      _m?.organizerId != null && _m!.organizerId == Session.cached?.id;

  @override
  void initState() {
    super.initState();
    Session.me().then((_) {
      if (mounted) setState(() {});
    }).ignore();
    _load();
  }

  Future<void> _load() async {
    final id = _id;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = 'Esta quedada no está disponible.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = await MeetupsApi.get(id);
      if (!mounted) return;
      setState(() {
        _m = _keepDistance(m);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(e, 'No se ha podido cargar la quedada.');
      });
    }
  }

  /// La API solo da la distancia si se manda la ubicación: se conserva la de
  /// la tarjeta.
  DemoMeetup _keepDistance(DemoMeetup m) {
    final d = widget.initial?.distanceKm;
    if (m.distanceKm != null || d == null) return m;
    return DemoMeetup(
      id: m.id,
      title: m.title,
      day: m.day,
      month: m.month,
      when: m.when,
      place: m.place,
      city: m.city,
      km: m.km,
      going: m.going,
      organizer: m.organizer,
      distanceKm: d,
      hasRoute: m.hasRoute,
      description: m.description,
      startsAt: m.startsAt,
      lat: m.lat,
      lng: m.lng,
      organizerId: m.organizerId,
      cancelled: m.cancelled,
      maxAttendees: m.maxAttendees,
      myResponse: m.myResponse,
      isPublic: m.isPublic,
      clubId: m.clubId,
      routeId: m.routeId,
      liveState: m.liveState,
      checkedIn: m.checkedIn,
      checkedInCount: m.checkedInCount,
      closed: m.closed,
    );
  }

  Future<void> _respond(String response) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final (m, calendar) = await MeetupsApi.setAttendance(_id!, response);
      if (!mounted) return;
      setState(() => _m = _keepDistance(m));
      showCalendarSnack(
        context,
        calendar,
        ok: switch (response) {
          'going' => '¡Apuntado! Nos vemos allí.',
          'maybe' => 'Has dicho «quizá».',
          _ => 'Ya no estás apuntado.',
        },
      );
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _more() async {
    final m = _m;
    if (m == null) return;
    if (!_mine) {
      await showReportMenu(context, what: 'quedada', user: m.organizer ?? '');
      return;
    }
    if (m.cancelled) {
      showSnack(context, 'Esta quedada ya está cancelada.');
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Cancelar quedada',
      message: 'Avisaremos a todos los apuntados. No se puede deshacer.',
      confirm: 'Cancelar quedada',
    );
    if (!ok || !mounted) return;
    try {
      await MeetupsApi.cancel(_id!);
      if (!mounted) return;
      showSnack(context, 'Quedada cancelada');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  bool _liveBusy = false;

  /// Posición del GPS para iniciar o hacer check-in; si no hay, avisa y
  /// devuelve null.
  Future<LatLng?> _here() async {
    final r = await MeetupDetailScreen.locate();
    if (r.position != null) return r.position;
    if (mounted) {
      showSnack(context, switch (r.problem!) {
        LocationProblem.serviceOff =>
          'Activa la ubicación del móvil para comprobar que estás en la salida.',
        LocationProblem.denied || LocationProblem.deniedForever =>
          'MotoVerse necesita tu ubicación para comprobar que estás en la salida.',
        LocationProblem.unavailable =>
          'No se encuentra el GPS. Prueba de nuevo al aire libre.',
      });
    }
    return null;
  }

  /// Organizador: «Iniciar quedada» desde el punto de salida. Los apuntados
  /// ya pueden hacer check-in y compartir su ubicación.
  Future<void> _startLive() async {
    setState(() => _liveBusy = true);
    try {
      final p = await _here();
      if (p == null) return;
      final m = await MeetupsApi.start(_id!, p.lat, p.lng);
      if (!mounted) return;
      setState(() => _m = _keepDistance(m));
      showSnack(context, 'Quedada iniciada. Hemos avisado a los apuntados.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _liveBusy = false);
    }
  }

  /// Apuntado: «Estoy en la salida» (check-in con el GPS).
  Future<void> _checkIn() async {
    setState(() => _liveBusy = true);
    try {
      final p = await _here();
      if (p == null) return;
      final m = await MeetupsApi.checkIn(_id!, p.lat, p.lng);
      if (!mounted) return;
      setState(() => _m = _keepDistance(m));
      showSnack(context, 'Check-in hecho: cuentas como asistente.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _liveBusy = false);
    }
  }

  /// Organizador: «Finalizar quedada». Todos dejan de compartir.
  Future<void> _finishLive() async {
    final ok = await confirmAction(
      context,
      title: 'Finalizar quedada',
      message:
          'Todos dejarán de compartir su ubicación y se cerrará el mapa en directo. '
          'Se contarán como asistentes los que hicieron check-in y se darán los logros. '
          'No se puede volver a iniciar.',
      confirm: 'Finalizar',
    );
    if (!ok || !mounted) return;
    setState(() => _liveBusy = true);
    try {
      final m = await MeetupsApi.finish(_id!);
      final a = LiveMeetup.active.value;
      if (a != null && a.meetupId == _id) a.close();
      if (!mounted) return;
      setState(() => _m = _keepDistance(m));
      showSnack(context, 'Quedada finalizada. Asistencias contadas.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _liveBusy = false);
    }
  }

  Future<void> _directions() async {
    final ok = await openDirections(_m!);
    if (!ok && mounted) showSnack(context, 'No hay ninguna app de mapas.');
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    return Scaffold(
      appBar: RHeader(
        title: 'Quedada',
        actions: [
          if (m != null && _id != null)
            IconButton(
              tooltip: 'Compartir',
              onPressed: () => shareAsText(
                context,
                () => [
                  '🏍️ ${m.title}',
                  'Apúntate a esta quedada en MotoVerse:',
                  meetupLink(_id!),
                ].join('\n'),
              ),
              icon: const Icon(
                Icons.share_outlined,
                color: AppColors.textPrimary,
              ),
            ),
          if (m != null)
            IconButton(
              tooltip: 'Más opciones',
              onPressed: _more,
              icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          if (m == null) {
            return _loading
                ? const StatusView.loading()
                : Center(
                    child: StatusView.error(
                      message: _error ?? 'No se ha podido cargar.',
                      onAction: _load,
                    ),
                  );
          }
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.accent,
                  onRefresh: _load,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(side, 16, side, 20),
                    children: [
                      if (m.cancelled) ...[
                        const InfoNote(
                          icon: Icons.event_busy,
                          text: 'Esta quedada se ha cancelado.',
                        ),
                        const SizedBox(height: 14),
                      ],
                      Row(
                        children: [
                          DateBox(day: m.day, month: m.month),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.title, style: titleStyle(context, 22)),
                                const SizedBox(height: 2),
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      const TextSpan(text: 'Organiza '),
                                      TextSpan(
                                        text: _mine
                                            ? 'tú'
                                            : (m.organizer ?? 'un motero'),
                                        style: bodyStyle(
                                          context,
                                          13,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                      TextSpan(
                                        text: m.isPublic
                                            ? ' · pública'
                                            : ' · solo seguidores',
                                      ),
                                    ],
                                  ),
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
                      const SizedBox(height: 16),
                      _InfoRow(
                        icon: Icons.event_outlined,
                        title: m.startsAt == null
                            ? '${m.when}, ${m.day} ${m.month}'
                            : longDate(m.startsAt!),
                        subtitle: 'Hora de salida',
                      ),
                      _InfoRow(
                        icon: Icons.place_outlined,
                        title: m.place,
                        subtitle: m.distanceKm == null
                            ? m.city
                            : '${m.city} · ${distanceText(m.distanceKm!)} de ti',
                        action: 'Cómo llegar ›',
                        onTap: _directions,
                      ),
                      if (!m.cancelled &&
                          (_mine ||
                              m.myResponse == 'going' ||
                              m.myResponse == 'maybe') &&
                          (m.inProgress || liveWindowOpen(m.startsAt)))
                        _LiveCard(
                          meetup: m,
                          organizer: _mine,
                          busy: _liveBusy,
                          onStart: _startLive,
                          onFinish: _finishLive,
                          onCheckIn: _checkIn,
                        ),
                      if (m.hasRoute)
                        const _InfoRow(
                          icon: Icons.route_outlined,
                          title: 'Tiene una ruta adjunta',
                          subtitle: 'Pronto podrás verla aquí',
                        ),
                      if (m.description != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          m.description!,
                          style: bodyStyle(context, 14.5, height: 1.5),
                        ),
                      ],
                      const SizedBox(height: 16),
                      RCard(
                        onTap: () => push(context, AttendeesScreen(meetup: m)),
                        child: Row(
                          children: [
                            AvatarStack(names: [m.organizer ?? m.title]),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.going == 1 ? '1 va' : '${m.going} van',
                                    style: bodyStyle(
                                      context,
                                      14.5,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    m.maxAttendees == null
                                        ? 'Sin límite de plazas'
                                        : 'Quedan ${(m.maxAttendees! - m.going).clamp(0, 1000)} plazas de ${m.maxAttendees}',
                                    style: bodyStyle(
                                      context,
                                      12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              'Ver todos ›',
                              style: bodyStyle(
                                context,
                                13,
                                color: AppColors.accent,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!m.cancelled) _bottomBar(context, m, side),
            ],
          );
        },
      ),
    );
  }

  Widget _bottomBar(BuildContext context, DemoMeetup m, double side) {
    final going = m.myResponse == 'going';
    final maybe = m.myResponse == 'maybe';
    Widget main;
    if (_mine) {
      main = SecondaryButton(
        label: 'Cancelar quedada',
        borderColor: RColors.danger,
        onPressed: _more,
      );
    } else if (going) {
      main = SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: _saving ? null : () => _respond('not_going'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: bodyStyle(context, 15, weight: FontWeight.w600),
          ),
          child: const Text('✓ Apuntado'),
        ),
      );
    } else {
      main = SecondaryButton(
        label: maybe ? 'Apuntarme (dijiste quizá)' : 'Apuntarme',
        onPressed: _saving ? null : () => _respond('going'),
      );
    }
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: main),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Cómo llegar',
                      icon: Icons.navigation_outlined,
                      borderColor: AppColors.borderStrong,
                      onPressed: _directions,
                    ),
                  ),
                ],
              ),
              if (!_mine && !going && !maybe)
                TextButton(
                  onPressed: _saving ? null : () => _respond('maybe'),
                  child: const Text('Quizá voy'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quedada en curso: el organizador la inicia y la finaliza; mientras está
/// en curso, los apuntados ven el mapa y pueden compartir su ubicación.
class _LiveCard extends StatelessWidget {
  const _LiveCard({
    required this.meetup,
    required this.organizer,
    required this.busy,
    required this.onStart,
    required this.onFinish,
    required this.onCheckIn,
  });
  final DemoMeetup meetup;
  final bool organizer;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onFinish;
  final VoidCallback onCheckIn;

  void _openMap(BuildContext context) => push(
    context,
    LiveMapScreen(
      meetupId: meetup.id,
      title: meetup.title,
      meetingPoint: meetup.lat == null || meetup.lng == null
          ? null
          : ll.LatLng(meetup.lat!, meetup.lng!),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiveMeetup?>(
      valueListenable: LiveMeetup.active,
      builder: (context, active, _) {
        final sharing = active?.meetupId == meetup.id && active!.sharing;
        final live = meetup.inProgress;
        final String title;
        final String text;
        if (live) {
          title = 'Quedada en curso';
          text = sharing
              ? 'Estás compartiendo tu ubicación con el grupo'
              : 'Mira en el mapa dónde va cada uno y comparte tu ubicación';
        } else if (meetup.finished) {
          title = 'Quedada terminada';
          final n = meetup.checkedInCount;
          text = meetup.checkedIn
              ? 'Asististe: hiciste check-in en la salida.'
              : '$n ${n == 1 ? 'motero hizo' : 'moteros hicieron'} check-in en la salida.';
        } else {
          title = organizer ? 'Iniciar quedada' : 'Ubicación en directo';
          text = organizer
              ? 'Iníciala en el punto de salida (a menos de 500 m): los apuntados podrán hacer check-in y compartir su ubicación.'
              : 'Disponible cuando el organizador inicie la quedada';
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: RCard(
            onTap: live ? () => _openMap(context) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      live ? Icons.sensors : Icons.sensors_off,
                      color: live ? AppColors.accent : AppColors.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: bodyStyle(
                              context,
                              14.5,
                              weight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            text,
                            style: bodyStyle(
                              context,
                              12.5,
                              color: sharing
                                  ? AppColors.accent
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (live)
                      Text(
                        'Ver mapa ›',
                        style: bodyStyle(
                          context,
                          13,
                          color: AppColors.accent,
                          weight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                if (live && !organizer) ...[
                  const SizedBox(height: 12),
                  meetup.checkedIn
                      ? Row(
                          children: [
                            const Icon(
                              Icons.verified,
                              color: AppColors.accent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Check-in hecho: cuentas como asistente',
                                style: bodyStyle(
                                  context,
                                  13,
                                  weight: FontWeight.w600,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PrimaryButton(
                              label: 'Estoy en la salida',
                              icon: Icons.where_to_vote_outlined,
                              loading: busy,
                              onPressed: onCheckIn,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Haz check-in en el punto de salida para que cuente tu asistencia.',
                              textAlign: TextAlign.center,
                              style: bodyStyle(
                                context,
                                12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                ],
                if (organizer && !meetup.finished) ...[
                  const SizedBox(height: 12),
                  live
                      ? SecondaryButton(
                          label: 'Finalizar quedada',
                          icon: Icons.flag_outlined,
                          onPressed: busy ? null : onFinish,
                        )
                      : PrimaryButton(
                          label: 'Iniciar quedada',
                          icon: Icons.play_arrow_rounded,
                          loading: busy,
                          onPressed: onStart,
                        ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.accent, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: bodyStyle(context, 14.5, weight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    style: bodyStyle(
                      context,
                      12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null)
              Text(
                action!,
                style: bodyStyle(
                  context,
                  13,
                  color: AppColors.accent,
                  weight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
