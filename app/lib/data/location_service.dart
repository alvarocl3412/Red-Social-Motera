import 'package:geolocator/geolocator.dart';

/// Ubicación del móvil (para las quedadas cercanas del inicio).
class LatLng {
  const LatLng(this.lat, this.lng);
  final double lat;
  final double lng;
}

/// Por qué no hay ubicación.
enum LocationProblem { serviceOff, denied, deniedForever, unavailable }

class LocationResult {
  const LocationResult.ok(LatLng this.position) : problem = null;
  const LocationResult.fail(LocationProblem this.problem) : position = null;

  final LatLng? position;
  final LocationProblem? problem;
}

typedef LocationProvider = Future<LocationResult> Function();

/// Pide permiso (si hace falta) y devuelve la ubicación actual.
/// Si tarda, usa la última conocida.
/// Ubicación aproximada y rápida, para listas «cerca de ti» (inicio,
/// quedadas, descubrir): vale la última conocida si es reciente, y si no se
/// espera como mucho 4 s. Para 50 km de radio no hace falta más precisión.
Future<LocationResult> quickLocation() =>
    currentLocation(maxAge: const Duration(minutes: 30), wait: 4);

/// Ubicación del móvil. Con [maxAge], si la última posición conocida es así
/// de reciente se usa sin esperar al GPS.
Future<LocationResult> currentLocation({Duration? maxAge, int wait = 8}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const LocationResult.fail(LocationProblem.serviceOff);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      return const LocationResult.fail(LocationProblem.denied);
    }
    if (permission == LocationPermission.deniedForever) {
      return const LocationResult.fail(LocationProblem.deniedForever);
    }
    Position? pos;
    if (maxAge != null) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null &&
            DateTime.now().difference(last.timestamp) < maxAge) {
          return LocationResult.ok(LatLng(last.latitude, last.longitude));
        }
      } catch (_) {}
    }
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          // Una sola lectura: con «low» algunos móviles (y el emulador) no
          // piden posición nueva y se quedan con una antigua.
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: wait),
        ),
      );
    } catch (_) {
      pos = await Geolocator.getLastKnownPosition();
    }
    if (pos == null) {
      return const LocationResult.fail(LocationProblem.unavailable);
    }
    return LocationResult.ok(LatLng(pos.latitude, pos.longitude));
  } catch (_) {
    return const LocationResult.fail(LocationProblem.unavailable);
  }
}

/// Abre los ajustes del móvil para dar permiso de ubicación.
Future<void> openLocationSettings(LocationProblem problem) async {
  if (problem == LocationProblem.serviceOff) {
    await Geolocator.openLocationSettings();
  } else {
    await Geolocator.openAppSettings();
  }
}
