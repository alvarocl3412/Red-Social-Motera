import 'package:flutter/material.dart';

import '../../data/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/rodada_logo.dart';
import '../../widgets/ui.dart';
import 'sign_up_profile_screen.dart';

/// 1c · Crear cuenta, paso 1 de 3: correo y contraseña.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  static const String photo = 'assets/images/login_rider.jpg';

  /// Cómo se crea la cuenta de Firebase. Los tests lo sustituyen.
  static CreateEmailAccount createAccount = createEmailAccount;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _loading = false;

  /// Errores que devuelve Firebase, por campo (se borran al escribir).
  String? _emailError;
  String? _passwordError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  /// 0..4 strength: length, numbers, symbols, mixed case.
  int get _strength {
    final p = _password.text;
    if (p.isEmpty) return 0;
    var s = p.length >= 8 ? 1 : 0;
    if (RegExp(r'\d').hasMatch(p)) s++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) s++;
    if (RegExp(r'[a-z]').hasMatch(p) && RegExp(r'[A-Z]').hasMatch(p)) s++;
    return s.clamp(1, 4);
  }

  String get _strengthText => switch (_strength) {
    0 => 'Mínimo 8 caracteres',
    1 => 'Seguridad baja: usa al menos 8 caracteres',
    2 => 'Seguridad media: añade un número o un símbolo',
    3 => 'Seguridad buena',
    _ => 'Seguridad muy buena',
  };

  Future<void> _next() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() => _emailError = _passwordError = null);
    if (!(_form.currentState?.validate() ?? false)) return;

    setState(() => _loading = true);
    try {
      await SignUpScreen.createAccount(_email.text.trim(), _password.text);
    } on SignUpFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (e.field == 'email') _emailError = e.message;
        if (e.field == 'password') _passwordError = e.message;
      });
      _form.currentState?.validate();
      if (e.field == null) showSnack(context, e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnack(
        context,
        'No se ha podido crear la cuenta. Inténtalo de nuevo.',
      );
      return;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    push(context, const SignUpProfileScreen());
  }

  @override
  Widget build(BuildContext context) {
    final photoHeight = (MediaQuery.sizeOf(context).height * .36).clamp(
      220.0,
      420.0,
    );
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: photoHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  SignUpScreen.photo,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -.4),
                  excludeFromSemantics: true,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x590F1115),
                        Color(0x1A0F1115),
                        Color(0xBF0F1115),
                        AppColors.background,
                      ],
                      stops: [0, .3, .7, 1],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            child: Form(
              key: _form,
              child: FormPage(
                top: 12,
                content: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: RBackButton(background: Color(0x8C0F1115)),
                  ),
                  SizedBox(height: (photoHeight - 200).clamp(24.0, 200.0)),
                  Row(
                    children: [
                      const RodadaLogo(size: 36, radius: 10, iconSize: 22),
                      const SizedBox(width: 10),
                      Text(
                        'ÚNETE A MOTOVERSE',
                        style: bodyStyle(
                          context,
                          12,
                          color: AppColors.accent,
                          weight: FontWeight.w700,
                        ).copyWith(letterSpacing: 1.4),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Crea tu cuenta', style: titleStyle(context, 28)),
                  const SizedBox(height: 10),
                  const SegmentBar(total: 3, filled: 1),
                  const SizedBox(height: 12),
                  Text(
                    'Paso 1 de 3 · Tu acceso. Después completarás tu perfil.',
                    style: bodyStyle(
                      context,
                      15,
                      color: AppColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  LabeledField(
                    label: 'Correo electrónico',
                    child: TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        if (_emailError != null) {
                          setState(() => _emailError = null);
                        }
                      },
                      decoration: rInput(
                        context,
                        'tu@correo.com',
                      ).copyWith(errorText: _emailError),
                      validator: (v) =>
                          RegExp(
                            r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                          ).hasMatch(v?.trim() ?? '')
                          ? null
                          : 'Escribe un correo válido',
                    ),
                  ),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: 'Contraseña',
                    child: PasswordField(
                      controller: _password,
                      hint: 'Mínimo 8 caracteres',
                      onChanged: (_) => setState(() => _passwordError = null),
                      validator: (v) => (v ?? '').length < 8
                          ? 'Usa al menos 8 caracteres'
                          : _passwordError,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentBar(total: 4, filled: _strength, gap: 4),
                  const SizedBox(height: 8),
                  Text(
                    _strengthText,
                    style: bodyStyle(
                      context,
                      12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: 'Repite la contraseña',
                    child: PasswordField(
                      controller: _repeat,
                      hint: 'Otra vez la misma',
                      textInputAction: TextInputAction.done,
                      validator: (v) => v != _password.text
                          ? 'Las contraseñas no coinciden'
                          : null,
                    ),
                  ),
                ],
                bottom: [
                  const InfoNote(
                    icon: Icons.mail_outline,
                    text: 'Te enviaremos un correo para confirmar que es tuyo.',
                  ),
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: 'Siguiente',
                    onPressed: _next,
                    loading: _loading,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '¿Ya tienes cuenta?',
                        style: bodyStyle(
                          context,
                          14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: Text(
                          'Inicia sesión',
                          style: bodyStyle(
                            context,
                            14,
                            color: AppColors.accent,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
