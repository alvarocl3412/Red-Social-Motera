import 'package:flutter/material.dart';

import 'package:geocoding/geocoding.dart' as geo;

import '../../data/catalog.dart';
import '../../data/clubs_service.dart';
import '../../data/location_service.dart';
import '../../data/meetups_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import 'meetup_detail_screen.dart';

const _weekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String shortDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// 4e · Nueva quedada.
class CreateMeetupScreen extends StatefulWidget {
  const CreateMeetupScreen({super.key, this.clubId});

  /// Crear la quedada directamente para este club.
  final String? clubId;

  /// Coordenadas de una dirección. Los tests lo sustituyen.
  static Future<LatLng?> Function(String address) geocode = (address) async {
    try {
      final r = await geo.Geocoding().locationFromAddress(address);
      if (r.isEmpty) return null;
      return LatLng(r.first.latitude, r.first.longitude);
    } catch (_) {
      return null;
    }
  };

  /// Municipio y provincia de unas coordenadas.
  static Future<(String?, String?)> Function(LatLng p) reverseGeocode =
      (p) async {
        try {
          final r = await geo.Geocoding().placemarkFromCoordinates(
            p.lat,
            p.lng,
          );
          if (r.isEmpty) return (null, null);
          final pm = r.first;
          final city = [
            pm.locality,
            pm.subAdministrativeArea,
          ].firstWhere((x) => x != null && x.isNotEmpty, orElse: () => null);
          return (city, pm.subAdministrativeArea ?? pm.administrativeArea);
        } catch (_) {
          return (null, null);
        }
      };

  static LocationProvider location = currentLocation;

  @override
  State<CreateMeetupScreen> createState() => _CreateMeetupScreenState();
}

class _CreateMeetupScreenState extends State<CreateMeetupScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _place = TextEditingController();
  final _city = TextEditingController();
  String? _province;
  LatLng? _gps;
  late DateTime _day = _nextSaturday();
  String _time = '09:30';
  String _vis = 'public';
  int _seats = 0; // 0 = sin límite
  int _hours = 4; // duración aproximada (cierre automático = + 2 h)
  bool _sending = false;
  bool _locating = false;
  bool _tried = false;
  Club? _club;

  Map<String, (String, String)> get _vis3 => {
    'public': (
      'Todos',
      'Sale en Quedadas y en el inicio de quien esté a unos 50 km.',
    ),
    'followers': ('Seguidores', 'Solo la ven las personas que te siguen.'),
    if (_club != null)
      'club': (
        'Mi club',
        _club!.isPrivate
            ? 'Solo para los miembros de ${_club!.name}.'
            : 'Quedada de ${_club!.name}: sale en su lista y la ve todo el mundo.',
      ),
  };

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _place, _city]) {
      c.addListener(() => setState(() {}));
    }
    ClubsApi.mine()
        .then((clubs) {
          final active = clubs.where((c) => c.isMember).firstOrNull;
          if (!mounted || active == null) return;
          setState(() {
            _club = active;
            if (widget.clubId == active.id) _vis = 'club';
          });
        })
        .catchError((_) {});
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final loc = await CreateMeetupScreen.location();
    final p = loc.position;
    if (p == null) {
      if (!mounted) return;
      setState(() => _locating = false);
      showSnack(context, 'No hemos podido saber dónde estás.');
      return;
    }
    final (city, province) = await CreateMeetupScreen.reverseGeocode(p);
    if (!mounted) return;
    setState(() {
      _gps = p;
      _locating = false;
      if (city != null) _city.text = city;
      final prov = _matchProvince(province);
      if (prov != null) _province = prov;
    });
    showSnack(context, 'Punto de salida: tu ubicación actual.');
  }

  /// Nombre de provincia del catálogo que coincide con el del geocoder.
  String? _matchProvince(String? name) {
    if (name == null) return null;
    String norm(String s) => s
        .toLowerCase()
        .replaceAll(RegExp('[áà]'), 'a')
        .replaceAll(RegExp('[éè]'), 'e')
        .replaceAll(RegExp('[íì]'), 'i')
        .replaceAll(RegExp('[óò]'), 'o')
        .replaceAll(RegExp('[úùü]'), 'u');
    final n = norm(name);
    for (final p in kProvinces) {
      final q = norm(p);
      if (q == n || q.contains(n) || n.contains(q)) return p;
    }
    return null;
  }

  Future<void> _pickProvince() async {
    final p = await showRSheet<String>(
      context,
      title: 'Provincia',
      heightFactor: .7,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          ListTile(
            title: const Text('Sin provincia'),
            onTap: () => Navigator.of(ctx).pop(''),
          ),
          for (final p in kProvinces)
            ListTile(
              title: Text(p),
              selected: p == _province,
              onTap: () => Navigator.of(ctx).pop(p),
            ),
        ],
      ),
    );
    if (p != null) setState(() => _province = p.isEmpty ? null : p);
  }

  static DateTime _nextSaturday() {
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, now.day);
    return d.add(
      Duration(
        days: (DateTime.saturday - d.weekday + 7) % 7 == 0
            ? 7
            : (DateTime.saturday - d.weekday + 7) % 7,
      ),
    );
  }

  @override
  void dispose() {
    for (final c in [_name, _desc, _place, _city]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    final d = await showRSheet<DateTime>(
      context,
      title: 'Día de la quedada',
      heightFactor: .6,
      builder: (ctx) => GridView.extent(
        maxCrossAxisExtent: 110,
        childAspectRatio: 1.6,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (var i = 1; i <= 60; i++)
            _pickTile(
              ctx,
              shortDate(start.add(Duration(days: i))),
              start.add(Duration(days: i)) == _day,
              () => Navigator.of(ctx).pop(start.add(Duration(days: i))),
            ),
        ],
      ),
    );
    if (d != null) setState(() => _day = d);
  }

  Future<void> _pickTime() async {
    final times = [
      for (var h = 6; h <= 21; h++)
        for (final m in ['00', '15', '30', '45'])
          '${h.toString().padLeft(2, '0')}:$m',
    ];
    final t = await showRSheet<String>(
      context,
      title: 'Hora de salida',
      heightFactor: .6,
      builder: (ctx) => GridView.extent(
        maxCrossAxisExtent: 90,
        childAspectRatio: 1.7,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final t in times)
            _pickTile(ctx, t, t == _time, () => Navigator.of(ctx).pop(t)),
        ],
      ),
    );
    if (t != null) setState(() => _time = t);
  }

  Widget _pickTile(
    BuildContext ctx,
    String label,
    bool selected,
    VoidCallback onTap,
  ) => Material(
    color: selected ? AppColors.accent : AppColors.surface,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: bodyStyle(
            ctx,
            14,
            weight: FontWeight.w600,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    ),
  );

  Widget _selector(
    BuildContext context,
    IconData icon,
    String value,
    VoidCallback onTap,
  ) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: AppColors.border),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(icon, size: 20, color: AppColors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                style: bodyStyle(context, 15, weight: FontWeight.w500),
              ),
            ),
            const Icon(Icons.expand_more, color: AppColors.textMuted),
            const SizedBox(width: 8),
          ],
        ),
      ),
    ),
  );

  DateTime get _startsAt {
    final parts = _time.split(':');
    return DateTime(
      _day.year,
      _day.month,
      _day.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  bool get _valid =>
      _name.text.trim().isNotEmpty &&
      _place.text.trim().isNotEmpty &&
      _city.text.trim().isNotEmpty;

  Future<void> _create() async {
    setState(() => _tried = true);
    if (!_valid || _sending) {
      if (!_valid) {
        showSnack(context, 'Rellena el nombre, el lugar y el municipio.');
      }
      return;
    }
    setState(() => _sending = true);
    final place = _place.text.trim();
    final city = _city.text.trim();
    var point = _gps;
    point ??= await CreateMeetupScreen.geocode(
      [place, city, ?_province, 'España'].join(', '),
    );
    point ??= await CreateMeetupScreen.geocode(
      [city, ?_province, 'España'].join(', '),
    );
    if (!mounted) return;
    if (point == null) {
      setState(() => _sending = false);
      showSnack(
        context,
        'No encontramos «$city» en el mapa. Revisa el municipio o usa tu ubicación.',
      );
      return;
    }
    try {
      final m = await MeetupsApi.create(
        MeetupDraft(
          title: _name.text.trim(),
          startsAt: _startsAt,
          placeName: place,
          city: city,
          province: _province,
          lat: point.lat,
          lng: point.lng,
          description: _desc.text.trim(),
          isPublic: _vis != 'followers',
          maxAttendees: _seats == 0 ? null : _seats,
          durationMin: _hours * 60,
          clubId: _vis == 'club' ? _club?.id : null,
        ),
      );
      if (!mounted) return;
      showSnack(context, 'Quedada creada · te has apuntado');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MeetupDetailScreen(meetupId: m.id, initial: m),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, errorText(e, 'No se ha podido crear la quedada.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: RHeader(
        title: 'Nueva quedada',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              onPressed: _sending ? null : _create,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: RColors.disabled,
                shape: const StadiumBorder(),
              ),
              child: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Crear'),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 16, side, 32),
            children: [
              LabeledField(
                label: 'Nombre de la quedada',
                child: TextField(
                  controller: _name,
                  maxLength: 100,
                  decoration: rInput(
                    context,
                    'Ej.: Vuelta a la bahía',
                    error: _tried && _name.text.trim().isEmpty,
                  ).copyWith(counterText: ''),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: LabeledField(
                      label: 'Día',
                      child: _selector(
                        context,
                        Icons.event_outlined,
                        shortDate(_day),
                        _pickDay,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: LabeledField(
                      label: 'Hora de salida',
                      child: _selector(
                        context,
                        Icons.schedule,
                        _time,
                        _pickTime,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Punto de salida',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _place,
                      maxLength: 150,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: rInput(
                        context,
                        'Lugar exacto, p. ej. Plaza de la Estación',
                        error: _tried && _place.text.trim().isEmpty,
                        prefixIcon: const Icon(
                          Icons.place_outlined,
                          color: AppColors.accent,
                        ),
                      ).copyWith(counterText: ''),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _city,
                      maxLength: 100,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => _gps = null,
                      decoration: rInput(
                        context,
                        'Municipio (obligatorio)',
                        error: _tried && _city.text.trim().isEmpty,
                        prefixIcon: const Icon(
                          Icons.location_city_outlined,
                          color: AppColors.accent,
                        ),
                      ).copyWith(counterText: ''),
                    ),
                    const SizedBox(height: 8),
                    _selector(
                      context,
                      Icons.map_outlined,
                      _province ?? 'Provincia (opcional)',
                      _pickProvince,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _gps != null
                                ? 'Usaremos tu ubicación actual como punto exacto.'
                                : 'Buscaremos el punto en el mapa con estos datos.',
                            style: bodyStyle(
                              context,
                              12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                        _locating
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.accent,
                                  ),
                                ),
                              )
                            : TextButton.icon(
                                onPressed: _useMyLocation,
                                icon: const Icon(Icons.my_location, size: 18),
                                label: const Text('Usar mi ubicación'),
                              ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Quién puede verla',
                help: _vis3[_vis]!.$2,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final e in _vis3.entries)
                        Expanded(
                          child: Material(
                            color: _vis == e.key
                                ? AppColors.accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => setState(() => _vis = e.key),
                              child: SizedBox(
                                height: 40,
                                child: Center(
                                  child: Text(
                                    e.value.$1,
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
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Plazas',
                          style: bodyStyle(
                            context,
                            14,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Contándote a ti',
                          style: bodyStyle(
                            context,
                            12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _stepBtn(
                    Icons.remove,
                    'Menos plazas',
                    () => setState(() => _seats = _seats <= 2 ? 0 : _seats - 1),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      _seats == 0 ? 'Sin límite' : '$_seats',
                      textAlign: TextAlign.center,
                      style: bodyStyle(context, 15, weight: FontWeight.w600),
                    ),
                  ),
                  _stepBtn(
                    Icons.add,
                    'Más plazas',
                    () => setState(
                      () => _seats = _seats == 0
                          ? 10
                          : (_seats + 1).clamp(2, 1000),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Duración aproximada',
                          style: bodyStyle(
                            context,
                            14,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Se cierra sola 2 h después',
                          style: bodyStyle(
                            context,
                            12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _stepBtn(
                    Icons.remove,
                    'Menos tiempo',
                    () => setState(() => _hours = (_hours - 1).clamp(1, 12)),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      '$_hours h',
                      textAlign: TextAlign.center,
                      style: bodyStyle(context, 15, weight: FontWeight.w600),
                    ),
                  ),
                  _stepBtn(
                    Icons.add,
                    'Más tiempo',
                    () => setState(() => _hours = (_hours + 1).clamp(1, 12)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Descripción (opcional)',
                child: TextField(
                  controller: _desc,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  decoration: rInput(
                    context,
                    'Ritmo tranquilo, parada a tomar café en Somo. Llevad el depósito lleno.',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const InfoNote(
                icon: Icons.event_available,
                text: 'Como organizador, te apuntas tú primero.',
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _stepBtn(IconData icon, String tip, VoidCallback onTap) =>
      IconButton.outlined(
        tooltip: tip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          side: const BorderSide(color: AppColors.borderStrong),
          fixedSize: const Size(44, 44),
        ),
        icon: Icon(icon, color: AppColors.textPrimary, size: 20),
      );
}
