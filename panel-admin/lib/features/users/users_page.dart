import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/charts.dart';
import '../../widgets/common.dart';
import '../app_data.dart';
import 'user_list_page.dart';
import 'users_api.dart';

/// Tarjetas principales de usuarios (también en el Dashboard).
/// Tarjetas de usuarios. Con [onOpen], cada una abre la lista de su grupo.
List<Widget> userCards(
  UserStats s, {
  bool full = false,
  void Function(UserSegment)? onOpen,
}) => [
  StatCard(
    label: 'Usuarios totales',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.all),
    value: fmtInt(s.total),
    icon: Icons.groups_outlined,
    color: PColors.accent,
    note: 'Cuentas registradas',
  ),
  StatCard(
    label: 'Usuarios activos',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.active),
    value: fmtInt(s.active),
    icon: Icons.bolt_outlined,
    color: PColors.green,
    note: s.total == 0
        ? 'Usaron la app en ${s.activeDays} días'
        : '${(s.active / s.total * 100).round()} % del total · últimos ${s.activeDays} días',
    tooltip: 'Han abierto la app al menos una vez en los últimos ${s.activeDays} días.',
  ),
  StatCard(
    label: 'En línea ahora',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.online),
    value: fmtInt(s.online),
    icon: Icons.wifi_tethering,
    color: PColors.blue,
    live: true,
    note: 'Activos en los últimos ${s.onlineMinutes} min',
    tooltip: 'Aproximado: han usado la app en los últimos ${s.onlineMinutes} minutos.',
  ),
  StatCard(
    label: 'Nuevos hoy',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.today),
    value: fmtInt(s.newToday),
    icon: Icons.person_add_alt,
    color: PColors.purple,
    note: '${fmtInt(s.newWeek)} esta semana · ${fmtInt(s.newMonth)} este mes',
  ),
  if (full) ...[
    StatCard(
      label: 'Activos en 24 h',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.active24h),
      value: fmtInt(s.active24h),
      icon: Icons.today_outlined,
      color: PColors.yellow,
      note: 'Usaron la app desde ayer',
    ),
    StatCard(
      label: 'Nuevos esta semana',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.week),
      value: fmtInt(s.newWeek),
      icon: Icons.date_range_outlined,
      color: PColors.purple,
      note: 'Desde el lunes',
    ),
    StatCard(
      label: 'Nuevos este mes',
    onTap: onOpen == null ? null : () => onOpen(UserSegment.month),
      value: fmtInt(s.newMonth),
      icon: Icons.calendar_month_outlined,
      color: PColors.purple,
      note: 'Desde el día 1',
    ),
  ],
];

enum Range { d30, d90, y1 }

const rangeLabels = {Range.d30: '30 días', Range.d90: '90 días', Range.y1: '1 año'};

int rangeDays(Range r) => switch (r) {
  Range.d30 => 30,
  Range.d90 => 90,
  Range.y1 => 365,
};

/// Rellena los días sin altas y acumula el total: un punto por día.
(List<String>, List<double>, List<double>) growthSeries(UserStats s, int days) {
  final now = DateTime.now().toUtc();
  final today = DateTime.utc(now.year, now.month, now.day);
  final first = today.subtract(Duration(days: days - 1));
  final byDay = {for (final d in s.signups) d.day: d.count};
  var acc = s.usersBefore;
  for (final d in s.signups) {
    if (d.day.isBefore(first)) acc += d.count;
  }
  final labels = <String>[];
  final total = <double>[];
  final news = <double>[];
  for (var i = 0; i < days; i++) {
    final d = first.add(Duration(days: i));
    final n = byDay[d] ?? 0;
    acc += n;
    labels.add(fmtDay(d));
    total.add(acc.toDouble());
    news.add(n.toDouble());
  }
  return (labels, total, news);
}

class UsersPage extends StatefulWidget {
  const UsersPage({super.key, required this.data});
  final AppData data;

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  Range _range = Range.d30;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final s = d.userStats;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Usuarios',
          subtitle: d.usersAt == null
              ? 'Cargando…'
              : 'Actualizado ${ago(d.usersAt!)} · se refresca cada minuto',
          actions: [
            OutlinedButton.icon(
              onPressed: d.loadingUsers ? null : d.refreshUsers,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        if (d.usersError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Notice(message: '${d.usersError}'),
          ),
        if (s == null && d.usersError == null)
          const Center(child: CircularProgressIndicator()),
        if (s != null) ...[
          CardGrid(
            children: userCards(
              s,
              full: true,
              onOpen: (seg) => openUserList(context, d.users, seg),
            ),
          ),
          const SizedBox(height: 24),
          _growth(s),
          const SizedBox(height: 24),
          _activeHistory(s),
          if (d.activity != null) ...[
            const SizedBox(height: 24),
            _activity(d.activity!),
          ],
        ],
      ],
    );
  }

  Widget _growth(UserStats s) {
    final (labels, total, news) = growthSeries(s, rangeDays(_range));
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth > 1000;
        final a = PCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Evolución de usuarios', style: h2)),
                  Segmented(
                    options: rangeLabels,
                    value: _range,
                    onChanged: (v) => setState(() => _range = v),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TimeChart(
                labels: labels,
                series: [Series('Usuarios totales', PColors.accent, total)],
              ),
            ],
          ),
        );
        final b = PCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Altas por día', style: h2),
              const SizedBox(height: 20),
              TimeChart(
                labels: labels,
                bars: true,
                series: [Series('Nuevos', PColors.purple, news)],
              ),
            ],
          ),
        );
        return wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: a),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: b),
                ],
              )
            : Column(children: [a, const SizedBox(height: 16), b]);
      },
    );
  }

  Widget _activeHistory(UserStats s) {
    final days = s.daily.length > rangeDays(_range)
        ? s.daily.sublist(s.daily.length - rangeDays(_range))
        : s.daily;
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Usuarios activos día a día', style: h2),
          const SizedBox(height: 4),
          const Text(
            'Se guarda una foto cada noche desde que se activó el panel.',
            style: muted,
          ),
          const SizedBox(height: 20),
          TimeChart(
            labels: [for (final x in days) fmtDay(x.day)],
            series: [
              Series(
                'Activos ese día',
                PColors.blue,
                [for (final x in days) x.active1d.toDouble()],
              ),
              Series(
                'Activos (15 días)',
                PColors.green,
                [for (final x in days) x.active15d.toDouble()],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _activity(ActivityStats a) {
    const names = {
      'posts': ('Publicaciones', Icons.photo_library_outlined),
      'rides': ('Rutas grabadas', Icons.route_outlined),
      'routes': ('Rutas guardadas', Icons.map_outlined),
      'meetups': ('Quedadas', Icons.event_outlined),
      'stories': ('Historias activas', Icons.amp_stories_outlined),
      'messages': ('Mensajes', Icons.chat_bubble_outline),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Actividad en la app', style: h2),
        const SizedBox(height: 12),
        CardGrid(
          minWidth: 200,
          children: [
            for (final e in names.entries)
              if (a.items[e.key] case final v?)
                StatCard(
                  label: e.value.$1,
                  value: fmtInt(v.$1),
                  icon: e.value.$2,
                  color: PColors.textSecondary,
                  note: '+${fmtInt(v.$2)} en los últimos 7 días',
                ),
          ],
        ),
      ],
    );
  }
}
