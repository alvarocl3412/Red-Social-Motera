import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/theme.dart';
import '../../widgets/charts.dart';
import '../../widgets/common.dart';
import '../app_data.dart';
import 'admob_api.dart';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Tarjetas principales de ingresos (también en el Dashboard).
List<Widget> revenueCards(AppData d, {bool full = false}) {
  final t = _today();
  final today = d.adSum(t, t);
  final month = d.adSum(DateTime(t.year, t.month), t);
  final total = d.adSum(DateTime(2000), t);
  return [
    StatCard(
      label: 'Ingresos de hoy',
      value: fmtEur(today.earnings),
      icon: Icons.euro,
      color: PColors.green,
      note: 'Estimación: AdMob la ajusta durante el día',
    ),
    StatCard(
      label: 'Ingresos del mes',
      value: fmtEur(month.earnings),
      icon: Icons.calendar_month_outlined,
      color: PColors.green,
      note: '${fmtInt(month.impressions)} impresiones',
    ),
    StatCard(
      label: 'Impresiones del mes',
      value: fmtInt(month.impressions),
      icon: Icons.visibility_outlined,
      color: PColors.blue,
      note: 'Anuncios vistos (cada impresión es un vídeo mostrado)',
    ),
    StatCard(
      label: 'eCPM del mes',
      value: fmtEur(month.ecpm),
      icon: Icons.trending_up,
      color: PColors.yellow,
      note: 'Ingresos por cada 1.000 impresiones',
    ),
    if (full) ...[
      StatCard(
        label: 'Clics del mes',
        value: fmtInt(month.clicks),
        icon: Icons.ads_click,
        color: PColors.purple,
        note: 'CTR ${fmtDec(month.ctr * 100)} %',
      ),
      StatCard(
        label: 'Solicitudes del mes',
        value: fmtInt(month.requests),
        icon: Icons.call_made,
        color: PColors.textSecondary,
        note: 'Coincidencia ${fmtDec(month.matchRate * 100, 0)} %',
        tooltip:
            'Veces que la app pidió un anuncio. La coincidencia es el % de '
            'veces que AdMob tenía uno para dar.',
      ),
      StatCard(
        label: 'Ingresos estimados (total)',
        value: fmtEur(total.earnings),
        icon: Icons.savings_outlined,
        color: PColors.accent,
        note: 'Últimos 2 años · ${fmtInt(total.impressions)} impresiones',
      ),
    ],
  ];
}

enum Grain { day, week, month, year }

const grainLabels = {
  Grain.day: 'Diario',
  Grain.week: 'Semanal',
  Grain.month: 'Mensual',
  Grain.year: 'Anual',
};

/// Agrupa los días por semana, mes o año (rellenando los vacíos).
List<AdDay> groupDays(List<AdDay> days, Grain g) {
  final t = _today();
  DateTime keyOf(DateTime d) => switch (g) {
    Grain.day => d,
    Grain.week => d.subtract(Duration(days: d.weekday - 1)),
    Grain.month => DateTime(d.year, d.month),
    Grain.year => DateTime(d.year),
  };
  DateTime next(DateTime d) => switch (g) {
    Grain.day => DateTime(d.year, d.month, d.day + 1),
    Grain.week => DateTime(d.year, d.month, d.day + 7),
    Grain.month => DateTime(d.year, d.month + 1),
    Grain.year => DateTime(d.year + 1),
  };
  final count = switch (g) {
    Grain.day => 30,
    Grain.week => 16,
    Grain.month => 12,
    Grain.year => 3,
  };
  var start = keyOf(t);
  for (var i = 1; i < count; i++) {
    start = switch (g) {
      Grain.day => DateTime(start.year, start.month, start.day - 1),
      Grain.week => DateTime(start.year, start.month, start.day - 7),
      Grain.month => DateTime(start.year, start.month - 1),
      Grain.year => DateTime(start.year - 1),
    };
  }
  final buckets = <DateTime, AdDay>{};
  for (var k = start; !k.isAfter(t); k = next(k)) {
    buckets[k] = AdDay(k);
  }
  for (final d in days) {
    buckets[keyOf(d.day)]?.add(d);
  }
  return buckets.values.toList();
}

String grainLabel(DateTime d, Grain g) => switch (g) {
  Grain.day => fmtDay(d),
  Grain.week => fmtDay(d),
  Grain.month => fmtMonth(d),
  Grain.year => '${d.year}',
};

/// Aviso de AdMob con el botón de conectar si hace falta.
Widget admobNotice(BuildContext context, AppData d) {
  final e = d.admobError;
  final login = e is AdmobException && e.needsLogin;
  return Notice(
    message: '$e',
    icon: login ? Icons.link : Icons.error_outline,
    color: login ? PColors.blue : PColors.red,
    action: login ? 'Conectar con Google' : 'Reintentar',
    onAction: () async {
      if (login) {
        try {
          await AdmobApi.login();
        } catch (err) {
          OpLog.error('Conectar con Google', err);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('$err')),
            );
          }
          return;
        }
      }
      d.refreshAdmob();
    },
  );
}

class RevenuePage extends StatefulWidget {
  const RevenuePage({super.key, required this.data});
  final AppData data;

  @override
  State<RevenuePage> createState() => _RevenuePageState();
}

class _RevenuePageState extends State<RevenuePage> {
  Grain _grain = Grain.day;
  String _metric = 'earnings';

  static const _metrics = {
    'earnings': 'Ingresos',
    'impressions': 'Impresiones',
    'clicks': 'Clics',
    'ecpm': 'eCPM',
  };

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Ingresos y publicidad',
          subtitle: d.admobAt == null
              ? 'Google AdMob'
              : 'Google AdMob · actualizado ${ago(d.admobAt!)} · se refresca '
                    'cada 15 min',
          actions: [
            OutlinedButton.icon(
              onPressed: d.loadingAdmob ? null : d.refreshAdmob,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        if (d.admobError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: admobNotice(context, d),
          ),
        if (d.adDays == null && d.admobError == null)
          const Center(child: CircularProgressIndicator()),
        if (d.adDays != null) ...[
          CardGrid(children: revenueCards(d, full: true)),
          const SizedBox(height: 24),
          _chart(d.adDays!),
          const SizedBox(height: 16),
          const Text(
            'Los datos de AdMob llegan con unas horas de retraso: los de hoy '
            'son una estimación y la cifra definitiva está al día siguiente.',
            style: TextStyle(fontSize: 12, color: PColors.textMuted),
          ),
        ],
      ],
    );
  }

  Widget _chart(List<AdDay> days) {
    final groups = groupDays(days, _grain);
    double value(AdDay x) => switch (_metric) {
      'impressions' => x.impressions.toDouble(),
      'clicks' => x.clicks.toDouble(),
      'ecpm' => x.ecpm,
      _ => x.earnings,
    };
    final money = _metric == 'earnings' || _metric == 'ecpm';
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 12,
            spacing: 12,
            children: [
              const Text('Evolución', style: h2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Segmented(
                    options: _metrics,
                    value: _metric,
                    onChanged: (v) => setState(() => _metric = v),
                  ),
                  const SizedBox(width: 12),
                  Segmented(
                    options: grainLabels,
                    value: _grain,
                    onChanged: (v) => setState(() => _grain = v),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          TimeChart(
            labels: [for (final g in groups) grainLabel(g.day, _grain)],
            bars: _grain != Grain.day,
            format: money ? fmtEur : (v) => fmtInt(v.round()),
            series: [
              Series(
                _metrics[_metric]!,
                money ? PColors.green : PColors.blue,
                [for (final g in groups) value(g)],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
