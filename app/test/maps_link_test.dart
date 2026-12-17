import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:rodada/data/routes_service.dart';

void main() {
  List<String> stops(Uri u) =>
      u.queryParameters['waypoints']?.split('|') ?? const [];

  test('A straight road needs no stops', () {
    final track = [for (var i = 0; i <= 100; i++) LatLng(43, -4 + i / 100)];
    final url = googleMapsUrl(track);
    expect(url.host, 'www.google.com');
    expect(url.queryParameters['origin'], '43.00000,-4.00000');
    expect(url.queryParameters['destination'], '43.00000,-3.00000');
    expect(stops(url), isEmpty);
  });

  test('A detour gets a stop at its farthest point', () {
    final track = [
      for (var i = 0; i <= 100; i++)
        LatLng(
          43 + (i >= 40 && i <= 60 ? 0.2 - (i - 50).abs() / 50 : 0),
          -4 + i / 100,
        ),
    ];
    expect(stops(googleMapsUrl(track)), contains('43.20000,-3.50000'));
  });

  test('A winding route gets 9 stops in order on its bends', () {
    final track = [
      for (var i = 0; i <= 400; i++)
        LatLng(43 + 0.05 * math.sin(i / 400 * 10 * math.pi), -4 + i / 400),
    ];
    final s = stops(googleMapsUrl(track));
    expect(s, hasLength(9));
    final lngs = [for (final p in s) double.parse(p.split(',')[1])];
    for (var i = 1; i < lngs.length; i++) {
      expect(lngs[i], greaterThan(lngs[i - 1]));
    }
    // Están en las curvas (lejos de la línea recta).
    for (final p in s) {
      expect((double.parse(p.split(',')[0]) - 43).abs(), greaterThan(0.03));
    }
  });

  test('A loop keeps its far side', () {
    final track = [
      for (var i = 0; i <= 100; i++)
        LatLng(
          43 + 0.1 * math.sin(i / 100 * 2 * math.pi),
          -4 + 0.1 * (1 - math.cos(i / 100 * 2 * math.pi)),
        ),
    ];
    expect(stops(googleMapsUrl(track)), isNotEmpty);
  });
}
