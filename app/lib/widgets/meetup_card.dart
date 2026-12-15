import 'package:flutter/material.dart';

import '../data/meetup_calendar.dart';
import '../data/demo.dart';
import '../data/meetups_service.dart';
import '../data/routes_service.dart';
import '../screens/routes/route_detail_screen.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Orange-outlined date box (day + month), never stretched.
class DateBox extends StatelessWidget {
  const DateBox({super.key, required this.day, required this.month});

  final int day;
  final String month;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accent, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$day', style: titleStyle(context, 24).copyWith(height: 1)),
          const SizedBox(height: 3),
          Text(
            month.toUpperCase(),
            style: bodyStyle(
              context,
              11,
              color: AppColors.accent,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Overlapping small avatars.
class AvatarStack extends StatelessWidget {
  const AvatarStack({
    super.key,
    required this.names,
    this.size = 22,
    this.border = RColors.card,
  });

  final List<String> names;
  final double size;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size,
      width: size + (names.length - 1) * (size - 8),
      child: Stack(
        children: [
          for (var i = 0; i < names.length; i++)
            Positioned(
              left: i * (size - 8),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 2),
                ),
                child: Avatar(name: names[i], size: size - 4),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Apuntarme" (orange outline, no icon) / "✓ Apuntado" (orange fill).
class JoinButton extends StatelessWidget {
  const JoinButton({
    super.key,
    required this.joined,
    required this.onPressed,
    this.compact = false,
  });

  final bool joined;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: joined ? AppColors.accent : Colors.transparent,
          foregroundColor: Colors.white,
          side: const BorderSide(color: AppColors.accent, width: 1.5),
          padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 18),
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: bodyStyle(context, 14, weight: FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (joined) ...[
              const Icon(Icons.check, size: 18),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(joined ? 'Apuntado' : 'Apuntarme'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small outlined action next to "Apuntarme" (Ver ruta, Cómo llegar).
class SmallOutlineButton extends StatelessWidget {
  const SmallOutlineButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.accent, width: 1.5),
          padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 16),
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: bodyStyle(context, 14, weight: FontWeight.w500),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null && !compact) ...[
              Icon(icon, size: 16),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Meetup card used in the feed (with the QUEDADA badge) and in Quedadas.
class MeetupCard extends StatefulWidget {
  const MeetupCard({
    super.key,
    required this.meetup,
    this.showBadge = false,
    this.initiallyJoined = false,
    this.onOpen,
    this.onAttendees,
    this.showDirections = false,
    this.onRoute,
    this.onJoin,
  });

  /// Se llama al apuntarse o desapuntarse (true = voy). Si falla, se deshace.
  final Future<void> Function(bool going)? onJoin;

  final DemoMeetup meetup;
  final bool showBadge;
  final bool initiallyJoined;
  final VoidCallback? onOpen;
  final VoidCallback? onAttendees;
  final bool showDirections;
  final VoidCallback? onRoute;

  @override
  State<MeetupCard> createState() => _MeetupCardState();
}

class _MeetupCardState extends State<MeetupCard> {
  late bool _joined = widget.initiallyJoined;

  bool get _mine =>
      widget.meetup.organizerId != null &&
      widget.meetup.organizerId == Session.cached?.id;

  /// Abre la ruta de la quedada (detalle con mapa, valorar, abrir en Maps).
  Future<void> _openRoute() async {
    final id = widget.meetup.routeId;
    if (id == null) {
      showSnack(context, 'Esta quedada no tiene ruta.');
      return;
    }
    try {
      final r = await RoutesApi.get(id);
      if (mounted) await push(context, RouteDetailScreen(route: r));
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido abrir la ruta.'));
      }
    }
  }

  Future<void> _directions() async {
    final ok = await openDirections(widget.meetup);
    if (!ok && mounted) showSnack(context, 'No hay ninguna app de mapas.');
  }

  Widget _joinButton({bool compact = false}) {
    if (widget.meetup.cancelled) {
      return SmallOutlineButton(label: 'Cancelada', compact: compact);
    }
    if (_mine) {
      return SmallOutlineButton(
        label: 'Organizas tú',
        compact: compact,
        onPressed: widget.onOpen,
      );
    }
    return JoinButton(joined: _joined, onPressed: _toggle, compact: compact);
  }

  Future<void> _toggle() async {
    final going = !_joined;
    setState(() => _joined = going);
    if (widget.onJoin == null) return;
    try {
      await widget.onJoin!(going);
    } catch (_) {
      if (!mounted) return;
      setState(() => _joined = !going);
      showSnack(context, 'No se ha podido guardar. Inténtalo de nuevo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.meetup;
    // m.going ya me incluye si venía apuntado.
    final others = m.going - (widget.initiallyJoined ? 1 : 0);
    final going = _joined ? 'Tú y $others más' : '$others apuntados';
    return RCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showBadge || m.organizer != null || m.inProgress) ...[
            Row(
              children: [
                if (m.inProgress) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3CCB7F),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'EN CURSO',
                      style: bodyStyle(
                        context,
                        11,
                        color: AppColors.background,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: .7),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.showBadge) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'QUEDADA',
                      style: bodyStyle(
                        context,
                        11,
                        color: AppColors.background,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: .7),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (m.organizer != null)
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Organiza '),
                          TextSpan(
                            text: m.organizer,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (m.organizerNote != null)
                            TextSpan(text: ' · ${m.organizerNote}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(
                        context,
                        12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              DateBox(day: m.day, month: m.month),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: widget.onOpen,
                      child: Text(
                        '${m.title} ›',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle(context, 16, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${m.when} · ${m.place}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(
                        context,
                        13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.place_outlined,
                          size: 14,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            m.distanceKm == null
                                ? m.city
                                : '${m.city} · ${distanceText(m.distanceKm!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: bodyStyle(context, 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    InkWell(
                      onTap: widget.onAttendees,
                      child: Row(
                        children: [
                          AvatarStack(names: [m.organizer ?? m.title]),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.onAttendees == null
                                  ? (m.km > 0 ? '$going · ${m.km} km' : going)
                                  : '$going · Ver ›',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: bodyStyle(
                                context,
                                12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.showDirections)
            LayoutBuilder(
              builder: (context, c) {
                // Three actions always fit in one row: on narrow phones
                // they share the width and drop the icon.
                final compact = c.maxWidth < 340;
                final gap = compact ? 6.0 : 10.0;
                final buttons = <Widget>[
                  _joinButton(compact: compact),
                  if (m.hasRoute)
                    SmallOutlineButton(
                      label: 'Ver ruta',
                      compact: compact,
                      onPressed: widget.onRoute ?? _openRoute,
                    ),
                  SmallOutlineButton(
                    label: 'Cómo llegar',
                    icon: Icons.navigation_outlined,
                    compact: compact,
                    onPressed: _directions,
                  ),
                ];
                if (!compact) {
                  return Wrap(
                    alignment: WrapAlignment.center,
                    spacing: gap,
                    runSpacing: 8,
                    children: buttons,
                  );
                }
                return Row(
                  children: [
                    for (var i = 0; i < buttons.length; i++) ...[
                      if (i > 0) SizedBox(width: gap),
                      Expanded(child: buttons[i]),
                    ],
                  ],
                );
              },
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 40,
              runSpacing: 8,
              children: [
                _joinButton(),
                if (m.hasRoute)
                  SmallOutlineButton(
                    label: 'Ver ruta',
                    onPressed: widget.onRoute ?? _openRoute,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// «a menos de 1 km», «a 25 km».
String distanceText(double km) =>
    km < 1 ? 'a menos de 1 km' : 'a ${km.round()} km';

/// Aviso de lo que ha pasado con el calendario del móvil.
void showCalendarSnack(BuildContext context, CalendarResult r, {String? ok}) {
  final calendar = switch (r) {
    CalendarResult.added => 'Añadida a tu calendario.',
    CalendarResult.removed => 'Quitada de tu calendario.',
    CalendarResult.noPermission =>
      'Sin permiso para el calendario: actívalo en Ajustes si la quieres ahí.',
    CalendarResult.failed => 'No se ha podido tocar tu calendario.',
    CalendarResult.nothing => null,
  };
  final text = [?ok, ?calendar].join(' ');
  if (text.isNotEmpty) showSnack(context, text);
}
