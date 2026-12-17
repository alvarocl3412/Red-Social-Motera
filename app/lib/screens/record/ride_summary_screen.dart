import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../../data/garage_service.dart';
import '../../data/ride_draft.dart';
import '../../data/ride_recorder.dart';
import '../../data/rides_service.dart';
import '../../data/users_service.dart' show thousands;
import '../../theme/app_theme.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';

/// 3e · Ruta terminada: name, stats, bike, new achievement, rating, type,
/// visibility and Guardar / Publicar / Descartar.
class RideSummaryScreen extends StatefulWidget {
  const RideSummaryScreen({super.key, required this.ride, this.bike});

  /// La grabación ya terminada.
  final RideRecorder ride;

  /// Moto elegida al grabar (null = sin moto).
  final Motorcycle? bike;

  @override
  State<RideSummaryScreen> createState() => _RideSummaryScreenState();
}

class _RideSummaryScreenState extends State<RideSummaryScreen> {
  final _name = TextEditingController();
  int _rate = 0;
  final _tags = <String>{};
  String _vis = 'public';
  bool _saving = false;
  String? _error;

  RideRecorder get _ride => widget.ride;

  String get _title =>
      _name.text.trim().isEmpty ? 'Mi ruta' : _name.text.trim();

  String _km(double km) => km.toStringAsFixed(1).replaceAll('.', ',');

  String get _subtitle {
    String hm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
    final start = _ride.startedAt ?? DateTime.now();
    final end = _ride.endedAt ?? DateTime.now();
    if (_ride.days > 1) return '${_ride.days} días · desde las ${hm(start)}';
    return 'Hoy · ${hm(start)} – ${hm(end)}';
  }

  String get _movingText {
    final m = _ride.movingTime.inMinutes;
    return m < 60
        ? '$m'
        : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
  }

  static const _tagLabels = {
    'curves': 'Curvas',
    'mountain_pass': 'Puertos',
    'offroad': 'Off-road',
  };
  static const _visLabels = {
    'public': 'Pública',
    'followers': 'Seguidores',
    'private': 'Solo yo',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Guarda en la API. Con [publish] además la publica como ruta y abre
  /// «Crear publicación».
  Future<void> _save({bool publish = false}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await RidesApi.save(
        _ride,
        motorcycleId: widget.bike?.id,
        title: _title,
      );
      String? routeId;
      if (publish && saved.rideIds.isNotEmpty) {
        routeId = await RidesApi.publish(
          saved.rideIds.last,
          ride: _ride,
          title: _title,
          visibility: _vis,
          tags: _tags.toList(),
          rating: _rate == 0 ? null : _rate,
        );
      }
      await RideDraft.clear();
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (publish) {
        // La ruta sale en Rutas (Descubrir y Mis rutas), no en el Inicio:
        // ya no se abre «Nueva publicación» al publicarla.
        showSnack(
          context,
          routeId == null
              ? 'Ruta guardada · ${_km(_ride.km)} km sumados'
              : 'Ruta publicada · ${_km(_ride.km)} km sumados',
        );
        nav.pop();
      } else {
        showSnack(
          context,
          saved.newAchievements.isEmpty
              ? 'Ruta guardada · ${_km(_ride.km)} km sumados'
              : '¡Ruta guardada y logro nuevo!',
        );
        nav.pop();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.code == 'MEDIA_DISABLED'
            ? 'Todavía no se pueden guardar rutas: falta activar el '
                  'almacenamiento de trazados en el servidor.'
            : e.message;
      });
    }
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RColors.sheet,
        title: const Text('¿Descartar la ruta?'),
        content: const Text('Se borrará la grabación y no sumará kilómetros.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Descartar',
              style: TextStyle(color: RColors.danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await RideDraft.clear();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: RHeader(
        title: 'Ruta terminada',
        subtitle: _subtitle,
        actions: const [],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          final mapH = (c.maxWidth * 180 / 390).clamp(120.0, 260.0).toDouble();
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    SizedBox(
                      height: c.maxHeight < 600 ? 120 : mapH,
                      child: RideMap(
                        segments: _ride.segments,
                        stops: _ride.stops,
                        initialCenter: _ride.current,
                        interactive: false,
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 10, side, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _name,
                            maxLength: 80,
                            style: titleStyle(context, 18),
                            onChanged: (_) => setState(() {}),
                            decoration: rInput(
                              context,
                              'Ponle nombre a la ruta',
                            ).copyWith(counterText: ''),
                          ),
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (context, cc) {
                              final w = (cc.maxWidth - 8) / 2;
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final s in [
                                    (_km(_ride.km), ' km', 'Distancia'),
                                    (_movingText, ' min', 'En marcha'),
                                    (
                                      _ride.avgSpeedKmh == null
                                          ? '–'
                                          : '${_ride.avgSpeedKmh!.round()}',
                                      ' km/h',
                                      'Media',
                                    ),
                                    _ride.days > 1
                                        ? (
                                            '${_ride.days}',
                                            ' días',
                                            '${_ride.pauseCount} paradas',
                                          )
                                        : (
                                            '${_ride.pauseCount}',
                                            ' paradas',
                                            'Pausas para el café',
                                          ),
                                  ])
                                    SizedBox(
                                      width: w,
                                      child: _StatBox(s.$1, s.$2, s.$3),
                                    ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          _Box(
                            child: Row(
                              children: [
                                Text(
                                  'Moto',
                                  style: bodyStyle(
                                    context,
                                    13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.bike?.name ?? 'Sin moto',
                                    style: bodyStyle(
                                      context,
                                      14,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  widget.bike == null
                                      ? 'No suma a ninguna moto'
                                      : '+${thousands(_ride.km.round())} km',
                                  style: bodyStyle(
                                    context,
                                    13,
                                    color: RColors.accentLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          _Box(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '¿Qué tal la ruta?',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: bodyStyle(
                                      context,
                                      13,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                                for (var n = 1; n <= 5; n++)
                                  SizedBox(
                                    width: 40,
                                    height: 44,
                                    child: IconButton(
                                      tooltip: n == 1 ? '1 moto' : '$n motos',
                                      padding: EdgeInsets.zero,
                                      onPressed: () =>
                                          setState(() => _rate = n),
                                      icon: Icon(
                                        Icons.two_wheeler,
                                        size: 24,
                                        color: n <= _rate
                                            ? AppColors.accent
                                            : RColors.disabled,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Text(
                                  'Tipo',
                                  style: bodyStyle(
                                    context,
                                    13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              for (final e in _tagLabels.entries)
                                RChip(
                                  label: e.value,
                                  selected: _tags.contains(e.key),
                                  onTap: () => setState(
                                    () => _tags.contains(e.key)
                                        ? _tags.remove(e.key)
                                        : _tags.add(e.key),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                for (final e in _visLabels.entries)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      child: Material(
                                        color: _vis == e.key
                                            ? AppColors.accent
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(9),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                          onTap: () =>
                                              setState(() => _vis = e.key),
                                          child: SizedBox(
                                            height: 40,
                                            child: Center(
                                              child: Text(
                                                e.value,
                                                style: bodyStyle(
                                                  context,
                                                  13,
                                                  weight: FontWeight.w600,
                                                  color: _vis == e.key
                                                      ? Colors.white
                                                      : AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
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
              ),
              Container(
                decoration: const BoxDecoration(
                  color: RColors.sheet,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(side, 10, side, 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: bodyStyle(
                                context,
                                13,
                                color: RColors.danger,
                              ),
                            ),
                          ),
                        if (_saving)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: LinearProgressIndicator(),
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: SecondaryButton(
                                label: 'Guardar',
                                height: 50,
                                onPressed: _saving ? null : () => _save(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 50,
                                child: FilledButton(
                                  onPressed: _saving
                                      ? null
                                      : () => _save(publish: true),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.accent,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    textStyle: bodyStyle(
                                      context,
                                      15,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  child: const Text('Publicar'),
                                ),
                              ),
                            ),
                          ],
                        ),
                        TextButton(
                          onPressed: _discard,
                          child: Text(
                            'Descartar ruta',
                            style: bodyStyle(
                              context,
                              14,
                              color: RColors.danger,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
}

class _StatBox extends StatelessWidget {
  const _StatBox(this.value, this.unit, this.label);
  final String value;
  final String unit;
  final String label;

  @override
  Widget build(BuildContext context) => _Box(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: value, style: titleStyle(context, 22)),
                TextSpan(
                  text: unit,
                  style: bodyStyle(
                    context,
                    13,
                    color: AppColors.textSecondary,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: bodyStyle(context, 12, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}
