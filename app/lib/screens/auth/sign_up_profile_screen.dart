import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/auth_service.dart';
import '../../data/catalog.dart';
import '../../data/uploads.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart' show pickPhotoSource;
import '../../widgets/ui.dart';
import 'sign_up_style_screen.dart';

/// 1d · Crear cuenta, paso 2 de 3: foto, nombre, usuario, nacimiento y provincia.
class SignUpProfileScreen extends StatefulWidget {
  const SignUpProfileScreen({super.key, this.initialName});

  /// Nombre que viene de Google, para no tener que escribirlo.
  final String? initialName;

  @override
  State<SignUpProfileScreen> createState() => _SignUpProfileScreenState();
}

class _SignUpProfileScreenState extends State<SignUpProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);
  final _username = TextEditingController();
  final _birth = TextEditingController();
  Uint8List? _avatar;

  Future<void> _pickAvatar() async {
    final source = await pickPhotoSource(
      context,
      onRemove: _avatar == null ? null : () => setState(() => _avatar = null),
    );
    if (source == null) return;
    try {
      final p = await Uploads.pickPhoto(source: source, maxSide: 800);
      if (p != null && mounted) setState(() => _avatar = p.bytes);
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido abrir la foto.'));
      }
    }
  }

  String? _province;
  bool _provinceMissing = false;

  /// Usuario que la API dijo que está cogido (al pulsar «Crear cuenta»).
  /// No hay forma de preguntarlo antes de tener perfil.
  String? _takenUsername;

  /// Error de fecha que devuelve la API (menos de 16 años).
  String? _birthError;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _birth.dispose();
    super.dispose();
  }

  bool get _usernameFormatOk =>
      RegExp(r'^[a-zA-Z0-9_]{3,30}$').hasMatch(_username.text);
  bool get _usernameFree =>
      _takenUsername == null ||
      _takenUsername!.toLowerCase() != _username.text.toLowerCase();

  String? _validateBirth(String? v) {
    final m = RegExp(r'^(\d{2}) / (\d{2}) / (\d{4})$').firstMatch(v ?? '');
    if (m == null) return 'Escribe tu fecha como DD / MM / AAAA';
    final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
    final date = DateTime(y, mo, d);
    if (date.day != d || date.month != mo || y < 1900) {
      return 'Esa fecha no existe';
    }
    final now = DateTime.now();
    var age = now.year - y;
    if (now.month < mo || (now.month == mo && now.day < d)) age--;
    if (age < kMinAge) return 'Necesitas tener $kMinAge años o más';
    return _birthError;
  }

  Future<void> _pickProvince() async {
    final picked = await showRSheet<String>(
      context,
      title: 'Elige tu provincia',
      builder: (ctx) => ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        itemCount: kProvinces.length,
        itemBuilder: (ctx, i) {
          final name = kProvinces[i];
          final on = name == _province;
          return Material(
            color: on ? RColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: ListTile(
              minTileHeight: 48,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              title: Text(
                name,
                style: bodyStyle(
                  ctx,
                  16,
                  color: on ? RColors.accentLight : AppColors.textPrimary,
                  weight: on ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              trailing: on
                  ? const Icon(Icons.check, color: AppColors.accent)
                  : null,
              onTap: () => Navigator.of(ctx).pop(name),
            ),
          );
        },
      ),
    );
    if (picked != null) {
      setState(() {
        _province = picked;
        _provinceMissing = false;
      });
    }
  }

  DateTime get _birthDate {
    final m = RegExp(r'^(\d{2}) / (\d{2}) / (\d{4})$').firstMatch(_birth.text)!;
    return DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }

  Future<void> _next() async {
    FocusScope.of(context).unfocus();
    final ok = _form.currentState?.validate() ?? false;
    setState(() => _provinceMissing = _province == null);
    if (!ok || _province == null) return;

    final profile = SignUpProfile(
      displayName: _name.text.trim(),
      username: _username.text,
      birthDate: _birthDate,
      provinceId: kProvinceIds[_province]!,
      avatar: _avatar,
    );
    // El paso 3 crea el perfil. Si la API rechaza el usuario o la fecha,
    // vuelve aquí con el error para marcar ese campo en rojo.
    final failure = await push<SignUpFailure>(
      context,
      SignUpStyleScreen(profile: profile),
    );
    if (failure == null || !mounted) return;
    setState(() {
      if (failure.field == 'username') _takenUsername = _username.text;
      if (failure.field == 'birth') _birthError = failure.message;
    });
    _form.currentState?.validate();
    showSnack(context, failure.message);
  }

  @override
  Widget build(BuildContext context) {
    final userOk =
        _username.text.isNotEmpty && _usernameFormatOk && _usernameFree;
    final userTaken = _usernameFormatOk && !_usernameFree;
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: FormPage(
            top: 12,
            content: [
              const StepsHeader(step: 2),
              const SizedBox(height: 18),
              Text('Tu perfil', style: titleStyle(context, 28)),
              const SizedBox(height: 6),
              Text(
                'Así te verán los demás moteros.',
                style: bodyStyle(
                  context,
                  15,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _pickAvatar,
                    child: SizedBox(
                      width: 84,
                      height: 84,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 84,
                            height: 84,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.surface,
                              border: Border.all(
                                color: AppColors.accent,
                                width: 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: _avatar == null
                                ? const Icon(
                                    Icons.photo_camera_outlined,
                                    color: AppColors.accent,
                                    size: 30,
                                  )
                                : Image.memory(
                                    _avatar!,
                                    fit: BoxFit.cover,
                                    width: 84,
                                    height: 84,
                                  ),
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.background,
                                  width: 3,
                                ),
                              ),
                              child: const Icon(
                                Icons.add,
                                size: 16,
                                color: AppColors.background,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Foto de perfil\n',
                            style: bodyStyle(
                              context,
                              14,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const TextSpan(
                            text: 'Opcional. Puedes ponerla más tarde.',
                          ),
                        ],
                      ),
                      style: bodyStyle(
                        context,
                        14,
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Nombre',
                child: TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  maxLength: 50,
                  buildCounter: _noCounter,
                  decoration: rInput(context, 'Cómo quieres que te llamen'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Escribe tu nombre' : null,
                ),
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Nombre de usuario',
                help: 'Entre 3 y 30 caracteres. Letras, números y guion bajo.',
                child: TextFormField(
                  controller: _username,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')),
                    LengthLimitingTextInputFormatter(30),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: rInput(
                    context,
                    'tu_usuario',
                    borderColor: userOk
                        ? RColors.successBorder
                        : userTaken
                        ? RColors.danger
                        : null,
                    suffix: _username.text.length < 3
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(right: 14),
                            child: Text(
                              userOk
                                  ? '✓ Disponible'
                                  : (userTaken ? 'Ocupado' : ''),
                              style: bodyStyle(
                                context,
                                12,
                                weight: FontWeight.w600,
                                color: userOk
                                    ? RColors.success
                                    : RColors.danger,
                              ),
                            ),
                          ),
                  ).copyWith(suffixIconConstraints: const BoxConstraints()),
                  validator: (_) {
                    if (!_usernameFormatOk) {
                      return 'Entre 3 y 30: letras, números o _';
                    }
                    if (!_usernameFree) return 'Ese usuario ya está cogido';
                    return null;
                  },
                ),
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Fecha de nacimiento',
                child: TextFormField(
                  controller: _birth,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [_DateSlashFormatter()],
                  decoration: rInput(context, 'DD / MM / AAAA'),
                  validator: _validateBirth,
                  onChanged: (_) => _birthError = null,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Día / mes / año. Privada: nadie la verá. Solo comprobamos que tienes $kMinAge años o más.',
                      style: bodyStyle(
                        context,
                        12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Provincia',
                help: _provinceMissing
                    ? null
                    : 'Para enseñarte quedadas y moteros cerca de ti.',
                child: Material(
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: _provinceMissing
                          ? RColors.danger
                          : AppColors.border,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickProvince,
                    child: SizedBox(
                      height: 52,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              _province ?? 'Elige tu provincia',
                              style: bodyStyle(
                                context,
                                16,
                                color: _province == null
                                    ? AppColors.textMuted
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.expand_more,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_provinceMissing) ...[
                const SizedBox(height: 6),
                Text(
                  'Elige tu provincia',
                  style: bodyStyle(context, 12, color: RColors.danger),
                ),
              ],
            ],
            bottom: [PrimaryButton(label: 'Siguiente', onPressed: _next)],
          ),
        ),
      ),
    );
  }

  static Widget? _noCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) => null;
}

/// Back arrow + 3-step bar + "2/3".
class StepsHeader extends StatelessWidget {
  const StepsHeader({super.key, required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Transform.translate(
          offset: const Offset(-10, 0),
          child: const RBackButton(),
        ),
        const SizedBox(width: 2),
        Expanded(child: SegmentBar(total: 3, filled: step)),
        SizedBox(
          width: 34,
          child: Text(
            '$step/3',
            textAlign: TextAlign.right,
            style: bodyStyle(context, 13, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Turns typed digits into "DD / MM / AAAA".
class _DateSlashFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    // Deleting right after a slash removes the digit before it.
    if (newValue.text.length < oldValue.text.length &&
        oldValue.text.endsWith(' / ') &&
        digits.length == oldValue.text.replaceAll(RegExp(r'\D'), '').length) {
      digits = digits.substring(0, digits.length - 1);
    }
    if (digits.length > 8) digits = digits.substring(0, 8);
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      b.write(digits[i]);
      if ((i == 1 || i == 3) && i != digits.length - 1) b.write(' / ');
      if ((i == 1 || i == 3) &&
          i == digits.length - 1 &&
          digits.length < 8 &&
          newValue.text.length > oldValue.text.length) {
        b.write(' / ');
      }
    }
    final text = b.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
