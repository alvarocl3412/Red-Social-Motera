import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:latlong2/latlong.dart';

import '../../data/ads_service.dart';
import '../../data/api_client.dart';
import '../../data/location_service.dart' as loc;
import '../../data/ride_recorder.dart';
import '../../data/routes_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/moto_rating.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import 'discover_view.dart' show kmText;
import 'my_routes_view.dart' show durationText;
import 'route_detail_screen.dart';

/// Generador de rutas (API: POST /v1/routes/generate, openrouteservice)
/// sobre el mapa real.
class GeneratorView extends StatefulWidget {
  const GeneratorView({super.key});

  /// Los tests las sustituyen.
  static loc.LocationProvider location = loc.currentLocation;
  static Future<RoutePoint?> Function(String text) geocode = _geocode;
  static Future<String?> Function(double lat, double lng) placeName =
      _placeName;

  @override
  State<GeneratorView> createState() => _GeneratorViewState();
}

Future<RoutePoint?> _geocode(String text) async {
  try {
    final r = await geo.Geocoding().locationFromAddress('$text, España');
    if (r.isEmpty) return null;
    return RoutePoint(r.first.latitude, r.first.longitude, text.trim());
  } catch (_) {
    return null;
  }
}

Future<String?> _placeName(double lat, double lng) async {
  try {
    final r = await geo.Geocoding().placemarkFromCoordinates(lat, lng);
    if (r.isEmpty) return null;
    for (final x in [r.first.locality, r.first.subAdministrativeArea]) {
      if (x != null && x.isNotEmpty) return x;
    }
  } catch (_) {}
  return null;
}

class _GeneratorViewState extends State<GeneratorView> {
  bool _loop = true;
  int _km = 150;
  bool _noHighways = true;
  bool _noTolls = true;
  final _destination = TextEditingController();
  final List<TextEditingController> _stops = [];

  RoutePoint? _me;
  String? _locationError;

  bool _busy = false;
  GenerateRequest? _req;
  GeneratedRoute? _route;
  String? _savedId;

  /// Vídeo ya visto que aún no ha dado ruta (la API falló después): la
  /// siguiente vez se genera sin otro anuncio.
  bool _adCredit = false;

  @override
  void initState() {
    super.initState();
    _locate();
    Ads.preload();
  }

  @override
  void dispose() {
    _destination.dispose();
    for (final s in _stops) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _locate() async {
    final r = await GeneratorView.location();
    final p = r.position;
    if (!mounted) return;
    if (p == null) {
      setState(
        () => _locationError =
            'Activa la ubicación para generar rutas desde donde estás.',
      );
      return;
    }
    setState(() {
      _me = RoutePoint(p.lat, p.lng);
      _locationError = null;
    });
    final name = await GeneratorView.placeName(p.lat, p.lng);
    if (!mounted || name == null) return;
    setState(() => _me = RoutePoint(p.lat, p.lng, name));
  }

  String get _meText => _me == null
      ? (_locationError == null ? 'Buscando tu ubicación…' : 'Sin ubicación')
      : 'Mi ubicación${_me!.name == null ? '' : ' · ${_me!.name}'}';

  Future<void> _generate({int seed = 0}) async {
    FocusScope.of(context).unfocus();
    final me = _me;
    if (me == null) {
      showSnack(context, _locationError ?? 'Aún no sé dónde estás.');
      if (_locationError != null) _locate();
      return;
    }
    setState(() => _busy = true);
    try {
      RoutePoint? dest;
      final stops = <RoutePoint>[];
      if (!_loop) {
        final text = _destination.text.trim();
        if (text.isEmpty) throw const _Msg('Escribe a dónde quieres ir.');
        dest = await GeneratorView.geocode(text);
        if (dest == null) throw _Msg('No encuentro «$text».');
        for (final c in _stops) {
          final t = c.text.trim();
          if (t.isEmpty) continue;
          final p = await GeneratorView.geocode(t);
          if (p == null) throw _Msg('No encuentro «$t».');
          stops.add(p);
        }
      }
      final req = GenerateRequest(
        origin: me,
        destination: dest,
        waypoints: stops,
        roundTripKm: _loop ? _km : null,
        seed: seed,
        avoidHighways: _noHighways,
        avoidTolls: _noTolls,
      );
      // Antes de generar, un vídeo con recompensa. Si no hay anuncio (sin
      // red, sin consentimiento…) se genera igualmente.
      if (!_adCredit) {
        final ad = await Ads.showRewarded();
        if (!mounted) return;
        if (ad == AdResult.skipped) {
          throw const _Msg('Mira el vídeo entero para generar la ruta.');
        }
        _adCredit = true;
      }
      final route = await RoutesApi.generate(req);
      _adCredit = false;
      if (!mounted) return;
      setState(() {
        _req = req;
        _route = route;
        _savedId = null;
      });
    } catch (e) {
      debugPrint('Generar ruta: $e');
      if (!mounted) return;
      showSnack(
        context,
        e is _Msg
            ? e.text
            : e is ApiException
            ? e.message
            : 'No se ha podido generar la ruta.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final req = _req;
    final route = _route;
    if (req == null || route == null) return;
    final name = TextEditingController(text: _title);
    var visibility = 'public';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: RColors.sheet,
          title: Text(
            'Guardar ruta',
            style: bodyStyle(ctx, 18, weight: FontWeight.w600),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                maxLength: 100,
                decoration: rInput(ctx, 'Nombre de la ruta'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: visibility == 'public',
                onChanged: (v) =>
                    set(() => visibility = v ? 'public' : 'private'),
                activeTrackColor: AppColors.accent,
                title: Text('Pública', style: bodyStyle(ctx, 15)),
                subtitle: Text(
                  visibility == 'public'
                      ? 'Sale en Descubrir para todos'
                      : 'Solo la ves tú',
                  style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    final title = name.text.trim();
    name.dispose();
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final id = await RoutesApi.saveGenerated(
        req,
        route,
        title: title.isEmpty ? _title : title,
        visibility: visibility,
      );
      if (!mounted) return;
      setState(() => _savedId = id);
      showSnack(
        context,
        visibility == 'public'
            ? 'Ruta guardada. Ya sale en Descubrir.'
            : 'Ruta guardada.',
      );
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        e is ApiException ? e.message : 'No se ha podido guardar la ruta.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSaved() async {
    final id = _savedId;
    if (id == null) return;
    try {
      final r = await RoutesApi.get(id);
      if (mounted) await push(context, RouteDetailScreen(route: r));
    } catch (_) {
      if (mounted) showSnack(context, 'No se ha podido abrir la ruta.');
    }
  }

  /// Google Maps con salida, hasta 8 puntos del trazado y llegada.
  Future<void> _openMaps() async {
    final pts = _route?.points ?? const <LatLng>[];
    if (pts.length < 2) return;
    String ll(LatLng p) =>
        '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';
    final step = (pts.length / 9).ceil().clamp(1, pts.length);
    final mid = [
      for (var i = step; i < pts.length - 1; i += step) pts[i],
    ].take(8);
    final url = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': ll(pts.first),
      'destination': ll(pts.last),
      if (mid.isNotEmpty) 'waypoints': mid.map(ll).join('|'),
      'travelmode': 'driving',
    });
    final ok = await RouteDetailScreen.openUrl(url);
    if (!ok && mounted) showSnack(context, 'No se ha podido abrir Maps.');
  }

  String get _title {
    final from = _req?.origin.name ?? 'mi zona';
    if (_req?.isLoop ?? _loop) return 'Vuelta por $from';
    return '$from → ${_req?.destination?.name ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // The form panel takes what it needs (up to 70 % of the height);
        // the map fills the rest.
        final panelMax = c.maxHeight < 520
            ? c.maxHeight - 70
            : c.maxHeight * (_route != null ? .55 : .72);
        final side = c.maxWidth > 600 ? (c.maxWidth - 560) / 2 : 0.0;
        return Stack(
          children: [
            Positioned.fill(
              child: RideMap(
                // Al cambiar de ruta se vuelve a encuadrar.
                key: ValueKey(_route),
                segments: [
                  if (_route != null)
                    RideSegment(1)..points.addAll(_route!.points),
                ],
                stops: const [],
                current: _me == null ? null : LatLng(_me!.lat, _me!.lng),
                zoom: 12,
                fit: _route != null,
              ),
            ),
            Positioned(
              left: side,
              right: side,
              bottom: 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: panelMax),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xD90F1115),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _me?.name == null ? 'Tú' : 'Tú · ${_me!.name}',
                          style: bodyStyle(
                            context,
                            12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Container(
                        decoration: const BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(22),
                          ),
                          border: Border(
                            top: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                          child: _route != null
                              ? _result(context)
                              : _form(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _modeButton(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: selected ? RColors.accentSoft : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: Text(
                label,
                style: bodyStyle(
                  context,
                  15,
                  weight: FontWeight.w600,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _place(
    String text, {
    bool origin = false,
    TextEditingController? controller,
    String? hint,
  }) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: origin ? AppColors.accent : Colors.transparent,
              border: Border.all(color: AppColors.accent, width: 2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: controller == null
                ? Text(text, style: bodyStyle(context, 16))
                : TextField(
                    controller: controller,
                    style: bodyStyle(context, 16),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: hint,
                      hintStyle: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow(String label, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: bodyStyle(context, 15)),
      value: value,
      onChanged: onChanged,
      activeColor: Colors.white,
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: RColors.disabled,
      inactiveThumbColor: Colors.white,
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    );
  }

  Widget _form(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _modeButton(
              'De A a B',
              !_loop,
              () => setState(() => _loop = false),
            ),
            const SizedBox(width: 10),
            _modeButton('Circular', _loop, () => setState(() => _loop = true)),
          ],
        ),
        const SizedBox(height: 12),
        _place(_meText, origin: true),
        if (!_loop) ...[
          for (final s in _stops) ...[
            const SizedBox(height: 8),
            _place('', controller: s, hint: 'Parada intermedia'),
          ],
          const SizedBox(height: 8),
          _place('', controller: _destination, hint: '¿A dónde vas?'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _stops.length >= 3
                  ? null
                  : () => setState(() => _stops.add(TextEditingController())),
              style: TextButton.styleFrom(foregroundColor: AppColors.accent),
              child: const Text('+ Añadir parada intermedia'),
            ),
          ),
        ] else ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Distancia aproximada',
                  style: bodyStyle(context, 14, color: AppColors.textSecondary),
                ),
              ),
              Text('$_km km', style: titleStyle(context, 22)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final v in const [80, 150, 250, 400]) ...[
                if (v != 80) const SizedBox(width: 8),
                Expanded(
                  child: RChip(
                    label: '$v km',
                    height: 40,
                    selected: v == _km,
                    onTap: () => setState(() => _km = v),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 4),
        _switchRow(
          'Evitar autopistas',
          _noHighways,
          (v) => setState(() => _noHighways = v),
        ),
        _switchRow(
          'Evitar peajes',
          _noTolls,
          (v) => setState(() => _noTolls = v),
        ),
        const SizedBox(height: 8),
        PrimaryButton(
          label: _busy ? 'Generando…' : 'Generar ruta',
          onPressed: _busy ? null : () => _generate(),
        ),
        const SizedBox(height: 8),
        Text(
          _adCredit
              ? 'Ya has visto el vídeo: la siguiente ruta va sin anuncio.'
              : 'Antes de generar la ruta verás un vídeo corto. Así MotoVerse '
                    'sigue siendo gratis.',
          textAlign: TextAlign.center,
          style: bodyStyle(context, 12, color: AppColors.textMuted),
        ),
      ],
    );
  }

  Widget _result(BuildContext context) {
    final route = _route!;
    final loop = _req?.isLoop ?? _loop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loop ? 'RUTA CIRCULAR' : 'DE A A B',
                    style: bodyStyle(
                      context,
                      12,
                      color: AppColors.accent,
                      weight: FontWeight.w700,
                    ).copyWith(letterSpacing: 1),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(context, 17, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                _route = null;
                _savedId = null;
              }),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              child: const Text('Editar'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: AppColors.border),
            ),
          ),
          child: Row(
            children: [
              StatCell(value: kmText(route.distanceM / 1000), label: 'km'),
              StatCell(
                value: durationText((route.durationS / 60).round()),
                label: 'aprox.',
              ),
              StatCell(value: _noHighways ? 'Sin' : 'Con', label: 'autopistas'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (loop) ...[
          SecondaryButton(
            label: _busy ? 'Generando…' : 'Otra ruta distinta',
            icon: Icons.refresh,
            height: 44,
            onPressed: _busy
                ? null
                : () => _generate(seed: ((_req?.seed ?? 0) + 1) % 90),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: _savedId != null
                  ? SecondaryButton(
                      label: '✓ Ver ruta',
                      foreground: AppColors.accent,
                      onPressed: _openSaved,
                    )
                  : PrimaryButton(
                      label: 'Guardar ruta',
                      height: 52,
                      onPressed: _busy ? null : _save,
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SecondaryButton(
                label: 'Abrir en Maps',
                borderColor: AppColors.borderStrong,
                onPressed: _openMaps,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Msg implements Exception {
  const _Msg(this.text);
  final String text;
}
