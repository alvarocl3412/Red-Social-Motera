import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'api_client.dart';
import 'ride_recorder.dart' show GpsFix;

/// Ubicación en directo durante una quedada: ver en el mapa dónde va cada uno
/// del grupo y, si quieres, compartir la tuya.
///
/// - Solo para los apuntados (voy / quizá) y solo el día de la quedada:
///   desde 2 h antes de la hora hasta 12 h después (la API lo comprueba).
/// - Se habla con la API por WebSocket; el servidor solo guarda la última
///   posición de cada uno mientras dura la quedada (no hay historial).
/// - Mientras compartes, Android enseña una notificación fija y se sigue
///   enviando con la pantalla apagada (servicio en primer plano, el mismo
///   que usa el grabador; no hace falta el permiso «ubicación todo el rato»).

/// Ventana de la quedada en la que hay ubicación en directo.
const liveBefore = Duration(hours: 2);
const liveAfter = Duration(hours: 12);

/// ¿Se puede usar el directo ahora en una quedada que empieza a [startsAt]?
bool liveWindowOpen(DateTime? startsAt, {DateTime? now}) {
  if (startsAt == null) return false;
  final t = now ?? DateTime.now();
  return !t.isBefore(startsAt.subtract(liveBefore)) &&
      !t.isAfter(startsAt.add(liveAfter));
}

/// La última posición conocida de un motero.
class LivePosition {
  const LivePosition({
    required this.userId,
    required this.username,
    required this.name,
    required this.point,
    required this.at,
    this.avatarUrl,
    this.speedKmh,
    this.heading,
  });

  factory LivePosition.fromJson(Map<String, dynamic> j) => LivePosition(
    userId: '${j['user_id']}',
    username: '${j['username'] ?? ''}',
    name: '${j['display_name'] ?? j['username'] ?? 'Motero'}',
    avatarUrl: j['avatar_url'] as String?,
    point: LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
    speedKmh: (j['speed'] as num?)?.toDouble(),
    heading: (j['heading'] as num?)?.toDouble(),
    at: DateTime.fromMillisecondsSinceEpoch((j['ts'] as num).toInt()),
  );

  final String userId;
  final String username;
  final String name;
  final String? avatarUrl;
  final LatLng point;
  final double? speedKmh;
  final double? heading;
  final DateTime at;
}

/// «hace 20 s», «hace 3 min».
String liveAgo(DateTime at, {DateTime? now}) {
  final s = (now ?? DateTime.now()).difference(at).inSeconds;
  if (s < 10) return 'ahora';
  if (s < 60) return 'hace $s s';
  return 'hace ${s ~/ 60} min';
}

/// La conexión con el servidor (en los tests, una falsa).
abstract class LiveSocket {
  Stream<dynamic> get stream;
  void send(String data);
  Future<void> close([int? code]);

  /// Código con el que la cerró el servidor (null si fue un corte).
  int? get closeCode;
}

class _IoSocket implements LiveSocket {
  _IoSocket(this._ws);
  final WebSocket _ws;
  @override
  Stream<dynamic> get stream => _ws;
  @override
  void send(String data) => _ws.add(data);
  @override
  Future<void> close([int? code]) =>
      _ws.close(code ?? WebSocketStatus.normalClosure);
  @override
  int? get closeCode => _ws.closeCode;
}

/// Error al conectar que no se arregla reintentando (no apuntado, fuera de
/// la ventana, quedada cancelada…).
class LiveRefused implements Exception {
  const LiveRefused(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<LiveSocket> _connect(String meetupId) async {
  final url = ApiClient.baseUrl.replaceFirst(RegExp('^http'), 'ws');
  final headers = await ApiClient.instance.authHeaders();
  try {
    final ws = await WebSocket.connect(
      '$url/v1/meetups/$meetupId/live',
      headers: headers,
    ).timeout(ApiClient.timeout);
    ws.pingInterval = const Duration(seconds: 25);
    return _IoSocket(ws);
  } on WebSocketException catch (e) {
    // La API contesta 403/404 con un JSON; aquí solo llega el código.
    final m = RegExp(r'status code (\d{3})').firstMatch(e.message);
    final code = int.tryParse(m?.group(1) ?? '');
    if (code == 403 || code == 404) {
      throw const LiveRefused(
        'La quedada no está en curso: la ubicación en directo se abre cuando el organizador la inicia.',
      );
    }
    rethrow;
  }
}

/// Posiciones del GPS para compartir. En Android, con servicio en primer
/// plano y notificación fija (sigue con la pantalla apagada).
Stream<GpsFix> livePositions() {
  final LocationSettings settings;
  if (defaultTargetPlatform == TargetPlatform.android) {
    settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15,
      intervalDuration: const Duration(seconds: 5),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'MotoVerse está compartiendo tu ubicación',
        notificationText:
            'Los de tu quedada ven dónde vas. Entra en la quedada para dejar de compartir.',
        enableWakeLock: true,
      ),
    );
  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
    settings = AppleSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15,
      activityType: ActivityType.automotiveNavigation,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
      pauseLocationUpdatesAutomatically: false,
    );
  } else {
    settings = const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15,
    );
  }
  return Geolocator.getPositionStream(
    locationSettings: settings,
  ).map(GpsFix.fromPosition);
}

enum LiveStatus { connecting, live, offline, ended, refused }

/// El directo de una quedada. Mientras compartes sigue vivo aunque salgas
/// de la pantalla ([LiveMeetup.active]); si solo miras, se cierra al salir.
class LiveMeetup extends ChangeNotifier {
  LiveMeetup._(this.meetupId, this.title);

  /// La quedada en la que estás compartiendo ahora (solo una a la vez).
  static final ValueNotifier<LiveMeetup?> active = ValueNotifier(null);

  /// Los tests las sustituyen.
  static Future<LiveSocket> Function(String meetupId) connect = _connect;
  static Stream<GpsFix> Function() positions = livePositions;
  static Duration sendEvery = const Duration(seconds: 10);

  /// La del directo que ya está compartiendo, o una nueva.
  static LiveMeetup open(String meetupId, String title) {
    final a = active.value;
    if (a != null && a.meetupId == meetupId && !a._closed) return a;
    return LiveMeetup._(meetupId, title).._start();
  }

  final String meetupId;
  final String title;

  LiveStatus status = LiveStatus.connecting;
  String? error;

  /// Mi id (lo dice el servidor al conectar).
  String? me;

  /// Hasta cuándo dura el directo.
  DateTime? until;

  /// Los demás, por id.
  final Map<String, LivePosition> others = {};

  bool sharing = false;

  /// Mi última posición (si comparto).
  LatLng? myPoint;

  LiveSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  StreamSubscription<GpsFix>? _gpsSub;
  Timer? _retry;
  Timer? _endTimer;
  int _attempt = 0;
  DateTime? _lastSent;
  GpsFix? _pending;
  bool _closed = false;

  Future<void> _start() async {
    if (_closed) return;
    status = LiveStatus.connecting;
    notifyListeners();
    try {
      final s = await connect(meetupId);
      if (_closed) {
        await s.close();
        return;
      }
      _socket = s;
      _socketSub = s.stream.listen(
        _onMessage,
        onDone: _onDone,
        onError: (_) => _onDone(),
        cancelOnError: true,
      );
    } on LiveRefused catch (e) {
      status = LiveStatus.refused;
      error = e.message;
      await _stopGps();
      notifyListeners();
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _onMessage(dynamic data) {
    if (data is! String) return;
    final Map<String, dynamic> m;
    try {
      m = (jsonDecode(data) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'hello':
        _attempt = 0;
        status = LiveStatus.live;
        error = null;
        me = m['me'] as String?;
        final u = (m['until'] as num?)?.toInt();
        if (u != null) {
          until = DateTime.fromMillisecondsSinceEpoch(u * 1000);
          _endTimer?.cancel();
          final left = until!.difference(DateTime.now());
          _endTimer = Timer(left.isNegative ? Duration.zero : left, _ended);
        }
        others.clear();
        for (final p in (m['positions'] as List? ?? const [])) {
          final lp = LivePosition.fromJson((p as Map).cast());
          others[lp.userId] = lp;
        }
        // Al volver a conectar, se manda enseguida dónde estoy.
        _lastSent = null;
        if (_pending != null) _send(_pending!);
      case 'pos':
        final lp = LivePosition.fromJson(m);
        if (lp.userId != me) others[lp.userId] = lp;
      case 'gone':
        others.remove('${m['user_id']}');
      case 'ended':
        _ended();
        return;
    }
    notifyListeners();
  }

  void _onDone() {
    final code = _socket?.closeCode;
    _socketSub?.cancel();
    _socketSub = null;
    _socket = null;
    if (_closed || status == LiveStatus.ended) return;
    if (code == 4001) return _ended();
    if (code == 4003) {
      // Conectado desde otro sitio (otra pantalla u otro móvil).
      status = LiveStatus.offline;
      error = 'Has abierto el directo en otro sitio.';
      _stopGps();
      notifyListeners();
      return;
    }
    if (code == 4002) {
      // Hay que renovar el token: se reconecta ya.
      _attempt = 0;
      _start();
      return;
    }
    _scheduleRetry();
  }

  /// Reintenta con esperas cada vez más largas (2, 4, 8… hasta 60 s).
  void _scheduleRetry() {
    if (_closed) return;
    status = LiveStatus.offline;
    notifyListeners();
    final wait = math.min(60, 2 << math.min(_attempt, 5));
    _attempt++;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: wait), _start);
  }

  void _ended() {
    status = LiveStatus.ended;
    others.clear();
    _stopGps();
    _closeSocket();
    notifyListeners();
  }

  /// Empieza a compartir mi ubicación (el permiso ya se ha pedido).
  void startSharing() {
    if (sharing || _closed) return;
    if (status == LiveStatus.ended || status == LiveStatus.refused) return;
    final prev = active.value;
    if (prev != null && prev != this) prev.stopSharing();
    sharing = true;
    active.value = this;
    _gpsSub = positions().listen((fix) {
      myPoint = LatLng(fix.lat, fix.lng);
      _pending = fix;
      final last = _lastSent;
      if (last == null || DateTime.now().difference(last) >= sendEvery) {
        _send(fix);
      }
      notifyListeners();
    }, onError: (_) {});
    notifyListeners();
  }

  void _send(GpsFix fix) {
    final s = _socket;
    if (s == null || status != LiveStatus.live) return;
    try {
      s.send(
        jsonEncode({
          'type': 'pos',
          'lat': double.parse(fix.lat.toStringAsFixed(6)),
          'lng': double.parse(fix.lng.toStringAsFixed(6)),
          if (fix.speedKmh != null) 'speed': fix.speedKmh!.clamp(0, 400),
        }),
      );
      _lastSent = DateTime.now();
    } catch (_) {}
  }

  /// Deja de compartir: los demás dejan de verte al momento.
  void stopSharing() {
    if (!sharing) return;
    try {
      _socket?.send(jsonEncode({'type': 'stop'}));
    } catch (_) {}
    _stopGps();
    notifyListeners();
  }

  Future<void> _stopGps() async {
    sharing = false;
    myPoint = null;
    _pending = null;
    if (active.value == this) active.value = null;
    final sub = _gpsSub;
    _gpsSub = null;
    await sub?.cancel();
  }

  void _closeSocket() {
    _retry?.cancel();
    _socketSub?.cancel();
    _socketSub = null;
    _socket?.close();
    _socket = null;
  }

  /// La pantalla del mapa se cierra: si no comparto, se corta el directo.
  void release() {
    if (sharing) return;
    close();
  }

  /// Corta todo.
  void close() {
    if (_closed) return;
    _closed = true;
    _endTimer?.cancel();
    if (sharing) stopSharing();
    _closeSocket();
  }

  /// Para los tests.
  @visibleForTesting
  static void resetForTests() {
    active.value?.close();
    active.value = null;
  }
}
