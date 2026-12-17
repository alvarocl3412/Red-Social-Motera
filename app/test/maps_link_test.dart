import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:rodada/data/routes_service.dart';

void main() {
  test('Google Maps follows the whole track with 9 stops', () {
    final track = [for (var i = 0; i <= 100; i++) LatLng(43, -4 + i / 100)];
    final url = googleMapsUrl(track);
    expect(url.host, 'www.google.com');
    expect(url.queryParameters['origin'], '43.00000,-4.00000');
    expect(url.queryParameters['destination'], '43.00000,-3.00000');
    final stops = url.queryParameters['waypoints']!.split('|');
    expect(stops, hasLength(9));
    // Repartidas a lo largo del recorrido, en orden.
    final lngs = [for (final s in stops) double.parse(s.split(',')[1])];
    expect(lngs.first, closeTo(-3.9, 0.02));
    expect(lngs.last, closeTo(-3.1, 0.02));
    for (var i = 1; i < lngs.length; i++) {
      expect(lngs[i], greaterThan(lngs[i - 1]));
    }
  });

  test('Short routes keep their points and never repeat ends', () {
    final url = googleMapsUrl(const [
      LatLng(43, -4),
      LatLng(43.1, -4),
      LatLng(43.2, -4),
    ]);
    expect(url.queryParameters['waypoints'], '43.10000,-4.00000');
    expect(
      googleMapsUrl(const [LatLng(43, -4), LatLng(43.2, -4)])
          .queryParameters
          .containsKey('waypoints'),
      isFalse,
    );
  });
}
