import 'package:flutter/material.dart';

import '../../data/media_route.dart';
import 'package:flutter/services.dart';

import '../../data/garage_service.dart';
import '../../data/uploads.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart' show pickPhotoSource;
import '../../widgets/setting_switch.dart';
import '../../widgets/ui.dart';

String _fmt(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]}.',
);

/// 5b · Editar moto (o añadir una nueva si [bike] es null).
/// Al guardar o quitarla devuelve true para que el garaje se recargue.
class EditBikeScreen extends StatefulWidget {
  const EditBikeScreen({super.key, this.bike});

  final Motorcycle? bike;

  bool get isNew => bike == null;

  @override
  State<EditBikeScreen> createState() => _EditBikeScreenState();
}

class _EditBikeScreenState extends State<EditBikeScreen> {
  Motorcycle? get _b => widget.bike;
  late final _brand = TextEditingController(text: _b?.brand ?? '');
  late final _model = TextEditingController(text: _b?.model ?? '');
  late final _year = TextEditingController(text: _b?.year?.toString() ?? '');
  late final _cc = TextEditingController(text: _b?.cc?.toString() ?? '');
  late final _km = TextEditingController(
    text: _b == null ? '' : _fmt(_b!.odometerKm),
  );
  late bool _main = _b?.isMain ?? false;
  bool _busy = false;

  int get _rodadaKm => (_b?.rodadaKm ?? 0).round();
  int get _kmValue => int.tryParse(_km.text.replaceAll('.', '')) ?? 0;
  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  @override
  void dispose() {
    for (final c in [_brand, _model, _year, _cc, _km]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Foto nueva elegida (se sube al guardar).
  Uint8List? _photo;

  Future<void> _pickPhoto() async {
    final source = await pickPhotoSource(context);
    if (source == null) return;
    try {
      final p = await Uploads.pickPhoto(source: source);
      if (p != null && mounted) setState(() => _photo = p.bytes);
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido abrir la foto.'));
      }
    }
  }

  /// Sube la foto nueva como principal y quita la anterior.
  Future<void> _uploadPhoto(Motorcycle bike) async {
    final bytes = _photo;
    if (bytes == null) return;
    final key = await Uploads.upload('motorcycle_photo', bytes);
    await GarageApi.addPhoto(bike.id, key);
    final old = bike.photoId;
    if (old != null) {
      try {
        await GarageApi.deletePhoto(bike.id, old);
      } catch (_) {}
    }
  }

  Future<void> _save() async {
    final brand = _brand.text.trim();
    final model = _model.text.trim();
    if (brand.isEmpty || model.isEmpty) {
      showSnack(context, 'Escribe la marca y el modelo.');
      return;
    }
    final year = _int(_year);
    if (year != null && (year < 1885 || year > DateTime.now().year + 1)) {
      showSnack(context, 'Ese año no parece correcto.');
      return;
    }
    final cc = _int(_cc);
    if (cc != null && (cc < 1 || cc > 5000)) {
      showSnack(context, 'La cilindrada va de 1 a 5.000 cc.');
      return;
    }
    final km = _km.text.trim().isEmpty ? null : _kmValue;
    final b = _b;
    final Map<String, Object?> data;
    if (b == null) {
      data = {
        'brand': brand,
        'model': model,
        'year': year,
        'displacement_cc': cc,
        'is_main': _main,
        'odometer_km': km,
      };
    } else {
      data = {
        if (brand != b.brand) 'brand': brand,
        if (model != b.model) 'model': model,
        if (year != b.year) 'year': year,
        if (cc != b.cc) 'displacement_cc': cc,
        if (_main != b.isMain) 'is_main': _main,
        if (km != null && km != b.odometerKm) 'odometer_km': km,
      };
      if (data.isEmpty && _photo == null) {
        Navigator.of(context).pop(false);
        return;
      }
    }
    setState(() => _busy = true);
    try {
      final saved = b == null
          ? await GarageApi.create(data)
          : data.isEmpty
          ? b
          : await GarageApi.update(b.id, data);
      try {
        await _uploadPhoto(saved);
      } catch (e) {
        if (mounted) {
          showSnack(
            context,
            errorText(
              e,
              'La moto se ha guardado, pero la foto no se ha podido subir.',
            ),
          );
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, errorText(e, 'No se ha podido guardar la moto.'));
      }
    }
  }

  Future<void> _remove() async {
    final b = _b;
    if (b == null) return;
    final ok = await confirmAction(
      context,
      title: 'Quitar del garaje',
      message:
          'Se quitará la ${b.name} de tu garaje. Las rutas que grabaste con '
          'ella siguen contando en tu perfil.',
      confirm: 'Quitar',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await GarageApi.delete(b.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, errorText(e, 'No se ha podido quitar la moto.'));
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController c,
    String hint, {
    bool number = false,
    String? suffix,
  }) => LabeledField(
    label: label,
    child: TextField(
      controller: c,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
      decoration: rInput(context, hint).copyWith(suffixText: suffix),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rodada = _rodadaKm;
    final base = (_kmValue - rodada).clamp(0, 1 << 31);
    return Scaffold(
      appBar: RHeader(
        title: widget.isNew ? 'Añadir moto' : 'Editar moto',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              child: Text(_busy ? 'Guardando…' : 'Guardar'),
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
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: (c.maxWidth * .45).clamp(150.0, 260.0).toDouble(),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_photo != null)
                        Image.memory(_photo!, fit: BoxFit.cover)
                      else if (_b?.photoUrl == null)
                        Container(color: RColors.sheet)
                      else
                        Image(
                          image: MediaImage.sized(
                            _b!.photoUrl!,
                            cacheWidth: screenCacheWidth(context),
                          ),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              Container(color: RColors.sheet),
                        ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _pickPhoto,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.background.withValues(
                              alpha: .85,
                            ),
                            foregroundColor: AppColors.textPrimary,
                          ),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _b?.photoUrl == null && _photo == null
                                ? 'Añadir foto'
                                : 'Cambiar foto',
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
                  Expanded(child: _field('Marca', _brand, 'Yamaha')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('Modelo', _model, 'MT-07')),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: _field('Año', _year, '2021', number: true)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(
                      'Cilindrada',
                      _cc,
                      '689',
                      number: true,
                      suffix: 'cc',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              LabeledField(
                label: 'Km actuales del cuentakilómetros',
                child: TextField(
                  controller: _km,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    _ThousandsFormatter(),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: rInput(
                    context,
                    '18.300',
                  ).copyWith(suffixText: 'km'),
                ),
              ),
              const SizedBox(height: 10),
              RCard(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Los que traía la moto',
                            style: bodyStyle(
                              context,
                              13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '${_fmt(base)} km',
                          style: bodyStyle(
                            context,
                            14,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Grabados con MotoVerse',
                            style: bodyStyle(
                              context,
                              13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '+ ${_fmt(rodada)} km',
                          style: bodyStyle(
                            context,
                            14,
                            color: RColors.accentLight,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const InfoNote(
                icon: Icons.info_outline,
                text:
                    'Las rutas que grabes con esta moto se suman solas. Los km que escribes aquí no cuentan '
                    'para los km de tu perfil ni para los logros.',
              ),
              const SizedBox(height: 8),
              SettingSwitch(
                title: 'Moto principal',
                subtitle: 'Sale elegida al empezar a grabar',
                value: _main,
                onChanged: (v) => setState(() => _main = v),
              ),
              if (!widget.isNew) ...[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _busy ? null : _remove,
                  child: Text(
                    'Quitar del garaje',
                    style: bodyStyle(
                      context,
                      15,
                      color: RColors.danger,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Formats digits as 18.300 while typing.
class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll('.', '');
    if (digits.isEmpty) return newValue.copyWith(text: '');
    final n = int.parse(digits).clamp(0, 2000000);
    final t = _fmt(n);
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}
