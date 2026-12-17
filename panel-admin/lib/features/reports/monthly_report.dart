import 'dart:io';

import '../../apps/app_registry.dart';
import '../../core/format.dart';
import '../../core/log.dart';
import '../admin/admin_api.dart';
import '../admob/admob_api.dart';

/// Una línea del informe: el valor de este mes y el del anterior.
class ReportLine {
  const ReportLine(this.label, this.value, this.previous, {this.money = false, this.decimals = 0});
  final String label;
  final double? value;
  final double? previous;
  final bool money;
  final int decimals;

  String format(double? v) => v == null
      ? '—'
      : money
      ? fmtEur(v)
      : decimals > 0
      ? fmtDec(v, decimals)
      : fmtInt(v.round());

  /// «+12 (+25 %)», «−3 (−10 %)» o «=».
  String get diff {
    if (value == null || previous == null) return '';
    final d = value! - previous!;
    if (d.abs() < (money ? 0.005 : 0.05)) return '=';
    final sign = d > 0 ? '+' : '−';
    final abs = format(d.abs());
    if (previous == 0) return '$sign$abs';
    return '$sign$abs ($sign${fmtDec((d / previous!).abs() * 100, 0)} %)';
  }

  int get trend => value == null || previous == null ? 0 : (value! - previous!).sign.toInt();
}

class ReportSection {
  const ReportSection(this.title, this.lines, {this.note});
  final String title;
  final List<ReportLine> lines;
  final String? note;
}

class MonthlyReport {
  MonthlyReport(this.month, this.complete, this.sections);
  final DateTime month; // día 1 del mes
  final bool complete;
  final List<ReportSection> sections;

  static String key(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';
  static String title(DateTime m) {
    final s = fmtMonth(m);
    return s[0].toUpperCase() + s.substring(1);
  }

  /// Informe en texto, para copiarlo o guardarlo.
  String toText(String appName) {
    final b = StringBuffer()
      ..writeln('Informe de $appName · ${title(month)}${complete ? '' : ' (mes en curso)'}')
      ..writeln('Comparado con ${title(DateTime(month.year, month.month - 1))}')
      ..writeln();
    for (final s in sections) {
      b.writeln(s.title.toUpperCase());
      for (final l in s.lines) {
        final d = l.diff;
        b.writeln('  ${l.label}: ${l.format(l.value)}  (antes ${l.format(l.previous)}${d.isEmpty ? '' : ', $d'})');
      }
      if (s.note != null) b.writeln('  ${s.note}');
      b.writeln();
    }
    b.writeln('Generado el ${fmtDateTime(DateTime.now())}');
    return b.toString();
  }
}

/// Monta el informe de un mes con la API de la app y AdMob.
class MonthlyReports {
  MonthlyReports(this.app, this.admin, this.admob);
  final ManagedApp app;
  final AdminApi admin;
  final AdmobApi admob;

  Future<Map<String, dynamic>> _stats(DateTime m) =>
      admin.api.request('GET', '/admin/v1/stats/month?month=${MonthlyReport.key(m)}');

  Future<AdDay?> _ads(DateTime m) async {
    if (!await AdmobApi.isLoggedIn()) return null;
    final today = DateTime.now();
    final last = DateTime(m.year, m.month + 1, 0);
    final to = last.isAfter(today) ? today : last;
    if (to.isBefore(m)) return AdDay(m);
    final days = await admob.daily(m, to);
    final total = AdDay(m);
    for (final d in days) {
      total.add(d);
    }
    return total;
  }

  Future<MonthlyReport> build(DateTime month) async {
    final prev = DateTime(month.year, month.month - 1);
    final r = await Future.wait([_stats(month), _stats(prev)]);
    final cur = r[0], old = r[1];
    String? adsError;
    AdDay? adCur, adOld;
    try {
      final a = await Future.wait([_ads(month), _ads(prev)]);
      adCur = a[0];
      adOld = a[1];
    } catch (e) {
      adsError = 'No se han podido leer los ingresos de AdMob: $e';
    }

    double? c(Map<String, dynamic> j, String name, String field) {
      final x = (j['counts'] as Map?)?[name] as Map?;
      return x == null ? null : asInt(x[field]).toDouble();
    }

    double? a(Map<String, dynamic> j, String field) {
      final v = (j['activity'] as Map?)?[field];
      return v is num ? v.toDouble() : null;
    }

    double? n(Map<String, dynamic> j, String field) {
      final v = j[field];
      return v is num ? v.toDouble() : null;
    }

    ReportLine line(String label, String name, String field) =>
        ReportLine(label, c(cur, name, field), c(old, name, field));

    final sections = [
      ReportSection('Usuarios', [
        line('Usuarios totales al acabar el mes', 'users', 'total'),
        line('Usuarios nuevos', 'users', 'month'),
        ReportLine('Activos de media cada día', a(cur, 'avg_daily_active'), a(old, 'avg_daily_active'), decimals: 1),
        ReportLine('Máximo de activos en un día', a(cur, 'max_daily_active'), a(old, 'max_daily_active')),
        ReportLine('Activos en los últimos 15 días del mes', a(cur, 'active_15d_end'), a(old, 'active_15d_end')),
      ], note: 'La actividad diaria se guarda desde el 15 de diciembre de 2026.'),
      ReportSection('Ingresos (AdMob)', [
        ReportLine('Dinero ganado', adCur?.earnings, adOld?.earnings, money: true),
        ReportLine('Anuncios vistos (impresiones)', adCur?.impressions.toDouble(), adOld?.impressions.toDouble()),
        ReportLine('eCPM (€ por mil anuncios)', adCur?.ecpm, adOld?.ecpm, money: true),
        ReportLine('Clics', adCur?.clicks.toDouble(), adOld?.clicks.toDouble()),
      ], note: adsError ?? (adCur == null ? 'Conecta AdMob en Ajustes para ver los ingresos.' : null)),
      ReportSection('Actividad', [
        line('Salidas grabadas', 'rides', 'month'),
        ReportLine('Kilómetros grabados', n(cur, 'ride_km'), n(old, 'ride_km'), decimals: 1),
        ReportLine('Horas en moto', n(cur, 'ride_hours'), n(old, 'ride_hours'), decimals: 1),
        line('Rutas creadas', 'routes', 'month'),
        line('Rutas generadas', 'generated_routes', 'month'),
        line('Quedadas creadas', 'meetups', 'month'),
      ]),
      ReportSection('Red social', [
        line('Publicaciones', 'posts', 'month'),
        line('Historias', 'stories', 'month'),
        line('Comentarios', 'comments', 'month'),
        line('«Me gusta»', 'likes', 'month'),
        line('Nuevos seguimientos', 'follows', 'month'),
        line('Mensajes', 'messages', 'month'),
      ]),
      ReportSection('Moderación', [
        line('Denuncias', 'reports', 'month'),
        line('Sugerencias', 'suggestions', 'month'),
      ]),
    ];
    return MonthlyReport(month, cur['complete'] == true, sections);
  }

  /// Carpeta Documentos\Informes MotoVerse.
  Directory folder() {
    final docs = '${Platform.environment['USERPROFILE']}\\Documents';
    return Directory('$docs\\Informes ${app.name}');
  }

  File fileFor(DateTime m) => File('${folder().path}\\Informe ${MonthlyReport.key(m)}.txt');

  /// Al abrir el panel: si el mes pasado ya acabó y no hay informe guardado,
  /// lo genera y lo guarda en Documentos.
  Future<File?> autoSaveLastMonth() async {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month - 1);
    final f = fileFor(last);
    if (await f.exists()) return null;
    try {
      final r = await build(last);
      await f.parent.create(recursive: true);
      await f.writeAsString(r.toText(app.name), flush: true);
      OpLog.ok('Informe de ${MonthlyReport.title(last)} guardado en ${f.path}');
      return f;
    } catch (e) {
      OpLog.error('Informe mensual', e);
      return null;
    }
  }
}
