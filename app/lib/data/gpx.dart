import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';

import 'api_client.dart';

/// Ficheros GPX: exportar el trazado de una ruta para el GPS de la moto u
/// otras apps, e importar uno como ruta nueva.

/// Como mucho se guardan estos puntos (se simplifica el trazado si tiene más).
const gpxMaxPoints = 5000;

/// Tamaño máximo del fichero que se puede importar.
const gpxMaxBytes = 20 * 1024 * 1024;

/// Un trazado leído de un GPX.
class GpxTrack {
  const GpxTrack({required this.segments, this.name, this.durationS});

  final String? name;
  final List<List<LatLng>> segments;

  /// Tiempo entre el primer y el último punto, si el GPX trae horas.
  final int? durationS;

  List<LatLng> get points => [for (final s in segments) ...s];
  int get pointCount => segments.fold(0, (a, s) => a + s.length);

  /// Kilómetros recorridos (suma de los tramos).
  double get distanceKm {
    const d = Distance();
    var m = 0.0;
    for (final s in segments) {
      for (var i = 1; i < s.length; i++) {
        m += d.as(LengthUnit.Meter, s[i - 1], s[i]);
      }
    }
    return m / 1000;
  }
}

/// El fichero no es un GPX válido o no se puede usar.
class GpxException implements Exception {
  const GpxException(this.message);
  final String message;
  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// Exportar
// ---------------------------------------------------------------------------

/// GPX 1.1 con un track (un trkseg por tramo) y, si no hay trazado, una
/// ruta (rte) con la salida, los pasos y la llegada.
String buildGpx({
  required String name,
  List<List<LatLng>> segments = const [],
  List<LatLng> routePoints = const [],
}) {
  String n(double v) => v.toStringAsFixed(6);
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element(
    'gpx',
    attributes: {
      'version': '1.1',
      'creator': 'MotoVerse',
      'xmlns': 'http://www.topografix.com/GPX/1/1',
    },
    nest: () {
      b.element('metadata', nest: () => b.element('name', nest: name));
      final segs = [
        for (final s in segments)
          if (s.isNotEmpty) s,
      ];
      if (segs.isNotEmpty) {
        b.element(
          'trk',
          nest: () {
            b.element('name', nest: name);
            for (final s in segs) {
              b.element(
                'trkseg',
                nest: () {
                  for (final p in s) {
                    b.element(
                      'trkpt',
                      attributes: {'lat': n(p.latitude), 'lon': n(p.longitude)},
                    );
                  }
                },
              );
            }
          },
        );
      } else if (routePoints.isNotEmpty) {
        b.element(
          'rte',
          nest: () {
            b.element('name', nest: name);
            for (final p in routePoints) {
              b.element(
                'rtept',
                attributes: {'lat': n(p.latitude), 'lon': n(p.longitude)},
              );
            }
          },
        );
      }
    },
  );
  return b.buildDocument().toXmlString(pretty: true);
}

/// Nombre de fichero seguro a partir del título.
String gpxFileName(String title) {
  final clean = title
      .replaceAll(RegExp(r'[^\w\sáéíóúñüÁÉÍÓÚÑÜ-]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  final base = clean.isEmpty ? 'ruta' : clean;
  return '${base.length > 60 ? base.substring(0, 60) : base}.gpx';
}

/// Los tests lo sustituyen (no hay hoja de compartir).
Future<void> Function(File file, String title) shareGpxFile = (file, title) =>
    SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/gpx+xml')],
        subject: title,
      ),
    );

/// Escribe el GPX en un fichero temporal y abre la hoja de compartir.
Future<void> exportGpx({
  required String title,
  List<List<LatLng>> segments = const [],
  List<LatLng> routePoints = const [],
}) async {
  final gpx = buildGpx(
    name: title,
    segments: segments,
    routePoints: routePoints,
  );
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/${gpxFileName(title)}');
  await file.writeAsString(gpx);
  await shareGpxFile(file, title);
}

// ---------------------------------------------------------------------------
// Importar
// ---------------------------------------------------------------------------

/// Lee un GPX: los track (trkseg/trkpt); si no hay, la ruta (rtept); si
/// tampoco, los puntos sueltos (wpt). Lanza [GpxException] si no sirve.
GpxTrack parseGpx(String text) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } catch (_) {
    throw const GpxException('El fichero no es un GPX válido.');
  }
  final root = doc.rootElement;
  if (root.localName != 'gpx') {
    throw const GpxException('El fichero no es un GPX válido.');
  }
  Iterable<XmlElement> all(XmlElement e, String name) =>
      e.descendants.whereType<XmlElement>().where((x) => x.localName == name);
  XmlElement? child(XmlElement e, String name) =>
      e.childElements.where((x) => x.localName == name).firstOrNull;

  DateTime? first;
  DateTime? last;
  LatLng? point(XmlElement e) {
    final lat = double.tryParse(e.getAttribute('lat') ?? '');
    final lon = double.tryParse(e.getAttribute('lon') ?? '');
    if (lat == null || lon == null) return null;
    if (lat.abs() > 90 || lon.abs() > 180 || lat.isNaN || lon.isNaN) {
      return null;
    }
    final t = DateTime.tryParse(child(e, 'time')?.innerText.trim() ?? '');
    if (t != null) {
      first ??= t;
      last = t;
    }
    return LatLng(lat, lon);
  }

  List<LatLng> points(Iterable<XmlElement> es) => [
    for (final e in es) ?point(e),
  ];

  var segments = [
    for (final seg in all(root, 'trkseg')) points(all(seg, 'trkpt')),
  ].where((s) => s.length > 1).toList();
  if (segments.isEmpty) {
    segments = [
      for (final rte in all(root, 'rte')) points(all(rte, 'rtept')),
    ].where((s) => s.length > 1).toList();
  }
  if (segments.isEmpty) {
    final w = points(root.childElements.where((x) => x.localName == 'wpt'));
    if (w.length > 1) segments = [w];
  }
  if (segments.isEmpty) {
    throw const GpxException('El GPX no tiene ningún trazado.');
  }
  String? name;
  for (final where in [
    child(root, 'metadata'),
    all(root, 'trk').firstOrNull,
    all(root, 'rte').firstOrNull,
  ]) {
    final n = where == null ? null : child(where, 'name')?.innerText.trim();
    if (n != null && n.isNotEmpty) {
      name = n;
      break;
    }
  }
  final secs = (first != null && last != null)
      ? last!.difference(first!).inSeconds
      : null;
  return GpxTrack(
    segments: segments,
    name: name,
    durationS: secs != null && secs > 0 ? secs : null,
  );
}

/// Deja el trazado en [max] puntos como mucho (Douglas-Peucker: quita los
/// puntos que casi no cambian la forma). Si ya cabe, lo devuelve igual.
GpxTrack simplifyGpx(GpxTrack t, {int max = gpxMaxPoints}) {
  if (t.pointCount <= max) return t;
  var eps = 2.0; // metros
  var segs = t.segments;
  for (var i = 0; i < 20; i++) {
    segs = [for (final s in t.segments) _rdp(s, eps)];
    if (segs.fold<int>(0, (a, s) => a + s.length) <= max) break;
    eps *= 1.6;
  }
  return GpxTrack(segments: segs, name: t.name, durationS: t.durationS);
}

List<LatLng> _rdp(List<LatLng> pts, double eps) {
  if (pts.length < 3) return pts;
  // Plano local en metros (vale de sobra para distancias de una ruta).
  final lat0 = pts.first.latitude * math.pi / 180;
  const r = 6371000.0;
  final xy = [
    for (final p in pts)
      (
        p.longitude * math.pi / 180 * r * math.cos(lat0),
        p.latitude * math.pi / 180 * r,
      ),
  ];
  final keep = Uint8List(pts.length)
    ..[0] = 1
    ..[pts.length - 1] = 1;
  final stack = <(int, int)>[(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    final (ax, ay) = xy[a];
    final (bx, by) = xy[b];
    final dx = bx - ax, dy = by - ay;
    final len = math.sqrt(dx * dx + dy * dy);
    var best = -1.0;
    var idx = -1;
    for (var i = a + 1; i < b; i++) {
      final (px, py) = xy[i];
      final d = len == 0
          ? math.sqrt((px - ax) * (px - ax) + (py - ay) * (py - ay))
          : ((dy * px - dx * py + bx * ay - by * ax).abs() / len);
      if (d > best) {
        best = d;
        idx = i;
      }
    }
    if (idx != -1 && best > eps) {
      keep[idx] = 1;
      stack
        ..add((a, idx))
        ..add((idx, b));
    }
  }
  return [
    for (var i = 0; i < pts.length; i++)
      if (keep[i] == 1) pts[i],
  ];
}

/// Los tests lo sustituyen (no hay selector de ficheros).
Future<({String name, Uint8List bytes})?> Function() pickGpxFile = () async {
  final res = await FilePicker.pickFiles(withData: true);
  final f = res?.files.firstOrNull;
  if (f == null) return null;
  if (!f.name.toLowerCase().endsWith('.gpx')) {
    throw const GpxException('Elige un fichero .gpx.');
  }
  if (f.size > gpxMaxBytes) {
    throw const GpxException('El GPX es demasiado grande (máximo 20 MB).');
  }
  final bytes = f.bytes ?? await File(f.path!).readAsBytes();
  return (name: f.name, bytes: bytes);
};

/// Elige un GPX del móvil y lo lee (ya simplificado). null si se cancela.
Future<GpxTrack?> pickAndReadGpx() async {
  final f = await pickGpxFile();
  if (f == null) return null;
  // Se toleran caracteres mal codificados (nombres raros de otras apps).
  final text = const Utf8Decoder(allowMalformed: true).convert(f.bytes);
  final t = simplifyGpx(parseGpx(text));
  final fallback = f.name.replaceAll(
    RegExp(r'\.gpx$', caseSensitive: false),
    '',
  );
  return GpxTrack(
    segments: t.segments,
    name: (t.name ?? '').isNotEmpty ? t.name : fallback,
    durationS: t.durationS,
  );
}

/// Para mensajes de error de [ApiException] y [GpxException].
String gpxErrorText(Object e) => e is GpxException
    ? e.message
    : e is ApiException
    ? e.message
    : 'No se ha podido importar el GPX.';
