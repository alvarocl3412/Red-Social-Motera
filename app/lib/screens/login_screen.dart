import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../data/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/rodada_logo.dart';
import '../widgets/ui.dart';
import 'auth/recover_password_screen.dart';
import 'auth/sign_up_profile_screen.dart';
import 'auth/sign_up_screen.dart';
import 'main_shell.dart';

/// "1 · Iniciar sesión": email and password, Google sign-in and links to
/// password recovery and sign-up.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  static const String photo = 'assets/images/login_rider.jpg';

  /// Cómo se inicia sesión con correo y contraseña. Los tests lo sustituyen.
  static EmailSignIn signIn = signInWithEmail;

  /// Cómo se entra con Google. Los tests lo sustituyen.
  static GoogleSignInFn googleSignIn = signInWithGoogle;

  /// Nombre de la cuenta (el de Google) para rellenar el registro.
  static String? Function() googleDisplayName = () => currentDisplayName;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  /// Photo height: at least 420 (as in the design), and taller on long screens.
  static double _photoHeight(double screenHeight) =>
      screenHeight * 0.6 < 420 ? 420 : screenHeight * 0.6;

  static double _sidePadding(double width) =>
      width > 488 ? (width - 440) / 2 : 24;

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  /// Mientras se comprueban las credenciales (botón con indicador de carga).
  bool _loading = false;

  /// Credenciales rechazadas: los dos campos se ponen en rojo.
  bool _badCredentials = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Escribe tu correo electrónico';
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    return valid ? null : 'Ese correo no parece válido';
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Escribe tu contraseña';
    return null;
  }

  void _clearCredentialsError() {
    if (_badCredentials) setState(() => _badCredentials = false);
  }

  Future<void> _submit() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() => _badCredentials = false);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    await _run(
      () => LoginScreen.signIn(
        _emailController.text.trim(),
        _passwordController.text,
      ),
    );
  }

  Future<void> _signInWithGoogle() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() => _badCredentials = false);
    await _run(LoginScreen.googleSignIn);
  }

  /// Ejecuta un inicio de sesión y actúa según el resultado.
  Future<void> _run(Future<LoginOutcome> Function() signIn) async {
    setState(() => _loading = true);
    final LoginOutcome outcome;
    try {
      outcome = await signIn();
    } on LoginFailure catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('No se ha podido iniciar sesión. Inténtalo de nuevo.');
      return;
    }
    if (!mounted) return;

    switch (outcome) {
      case LoginOutcome.ok:
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const MainShell()),
          (_) => false,
        );
      case LoginOutcome.badCredentials:
        setState(() {
          _loading = false;
          _badCredentials = true;
        });
      case LoginOutcome.cancelled:
        setState(() => _loading = false);
      case LoginOutcome.notRegistered:
        // Cuenta sin perfil de MotoVerse: completar el registro.
        setState(() => _loading = false);
        _showError('Completa tu perfil para empezar a rodar.');
        push(
          context,
          SignUpProfileScreen(initialName: LoginScreen.googleDisplayName()),
        );
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Stack(
                  children: [
                    _HeaderPhoto(height: _photoHeight(constraints.maxHeight)),
                    Padding(
                      // On tablets the form keeps a phone-like width (440).
                      padding: EdgeInsets.fromLTRB(
                        _sidePadding(constraints.maxWidth),
                        0,
                        _sidePadding(constraints.maxWidth),
                        32 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The form sits low on the screen: any extra
                            // height goes above it, so more of the photo
                            // shows. On short phones it only keeps a small
                            // gap at the top so the buttons still fit.
                            SizedBox(
                              height:
                                  MediaQuery.paddingOf(context).top +
                                  (constraints.maxHeight < 700 ? 16 : 56),
                            ),
                            const Spacer(),
                            _brandRow(textTheme),
                            const SizedBox(height: 14),
                            Text(
                              'Inicia sesión',
                              style: textTheme.headlineMedium?.copyWith(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Comparte tus rutas y encuentra con quién rodar.',
                              style: textTheme.bodyMedium?.copyWith(
                                fontSize: 15,
                                height: 1.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _LabeledField(
                              label: 'Correo electrónico',
                              child: TextFormField(
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                autocorrect: false,
                                validator: _validateEmail,
                                onChanged: (_) => _clearCredentialsError(),
                                decoration: _inputDecoration('tu@correo.com')
                                    .copyWith(
                                      errorText: _badCredentials ? '' : null,
                                    ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            _LabeledField(
                              label: 'Contraseña',
                              child: TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                validator: _validatePassword,
                                onFieldSubmitted: (_) => _submit(),
                                onChanged: (_) => _clearCredentialsError(),
                                decoration: _inputDecoration('Tu contraseña')
                                    .copyWith(
                                      errorText: _badCredentials
                                          ? 'Correo o contraseña incorrectos'
                                          : null,
                                      suffixIcon: IconButton(
                                        tooltip: _obscurePassword
                                            ? 'Mostrar contraseña'
                                            : 'Ocultar contraseña',
                                        onPressed: () => setState(
                                          () => _obscurePassword =
                                              !_obscurePassword,
                                        ),
                                        icon: Icon(
                                          _obscurePassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          color: AppColors.textSecondary,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => push(
                                  context,
                                  const RecoverPasswordScreen(),
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.accent,
                                  padding: EdgeInsets.zero,
                                  textStyle: textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                child: const Text(
                                  '¿Has olvidado tu contraseña?',
                                ),
                              ),
                            ),
                            const SizedBox(height: 28),
                            _primaryButton(textTheme),
                            const SizedBox(height: 16),
                            const _OrDivider(),
                            const SizedBox(height: 16),
                            _googleButton(textTheme),
                            const SizedBox(height: 16),
                            _signUpRow(textTheme),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _brandRow(TextTheme textTheme) {
    return Row(
      children: [
        const RodadaLogo(size: 36, radius: 10, iconSize: 22),
        const SizedBox(width: 10),
        Text(
          'MOTOVERSE',
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 12 * .12,
            color: AppColors.accent,
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textMuted),
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      enabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.accent),
      errorBorder: border(Theme.of(context).colorScheme.error),
      focusedErrorBorder: border(Theme.of(context).colorScheme.error),
    );
  }

  Widget _primaryButton(TextTheme textTheme) {
    return SizedBox(
      height: 56,
      child: FilledButton(
        onPressed: _loading ? null : _submit,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.background,
          disabledBackgroundColor: AppColors.accent.withValues(alpha: .6),
          disabledForegroundColor: AppColors.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: textTheme.bodyLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: _loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.background,
                ),
              )
            : const Text('Iniciar sesión'),
      ),
    );
  }

  Widget _googleButton(TextTheme textTheme) {
    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: _loading ? null : _signInWithGoogle,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgPicture.string(_googleLogoSvg, width: 20, height: 20),
            const SizedBox(width: 12),
            const Flexible(
              child: Text(
                'Continuar con Google',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _signUpRow(TextTheme textTheme) {
    final style = textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      color: AppColors.textSecondary,
    );
    // Wrap instead of Row so very narrow screens or big system fonts
    // move "Crear cuenta" to the next line instead of overflowing.
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('¿No tienes cuenta?', style: style),
        TextButton(
          onPressed: () => push(context, const SignUpScreen()),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accent,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            textStyle: style?.copyWith(fontWeight: FontWeight.w600),
          ),
          child: const Text('Crear cuenta'),
        ),
      ],
    );
  }
}

/// Rider photo at the top, fading into the background.
class _HeaderPhoto extends StatelessWidget {
  const _HeaderPhoto({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            LoginScreen.photo,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.56),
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
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    const line = Expanded(
      child: Divider(color: AppColors.border, height: 1, thickness: 1),
    );
    return Row(
      children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'o',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 13,
              color: AppColors.textMuted,
            ),
          ),
        ),
        line,
      ],
    );
  }
}

const String _googleLogoSvg = '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
<path fill="#4285F4" d="M22 12.2c0-.7-.1-1.4-.2-2H12v3.8h5.6a4.8 4.8 0 0 1-2.1 3.1v2.6h3.4c2-1.8 3.1-4.5 3.1-7.5z"/>
<path fill="#34A853" d="M12 22c2.8 0 5.2-.9 6.9-2.5l-3.4-2.6c-.9.6-2.1 1-3.5 1-2.7 0-5-1.8-5.8-4.3H2.7v2.7A10 10 0 0 0 12 22z"/>
<path fill="#FBBC05" d="M6.2 13.6a6 6 0 0 1 0-3.8V7.1H2.7a10 10 0 0 0 0 9.2z"/>
<path fill="#EA4335" d="M12 6c1.5 0 2.9.5 4 1.6l3-3A10 10 0 0 0 2.7 7.1l3.5 2.7C7 7.8 9.3 6 12 6z"/>
</svg>
''';
