import 'package:flutter/material.dart';

import '../../data/auth_service.dart' as auth;
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';

/// 1b · Recuperar contraseña (Firebase sends the reset link).
class RecoverPasswordScreen extends StatefulWidget {
  const RecoverPasswordScreen({super.key});

  @override
  State<RecoverPasswordScreen> createState() => _RecoverPasswordScreenState();

  /// Los tests la sustituyen.
  static Future<void> Function(String email) sendReset = auth.sendPasswordReset;
}

class _RecoverPasswordScreenState extends State<RecoverPasswordScreen> {
  final _email = TextEditingController();
  bool _sent = false;
  bool _tried = false;
  bool _sending = false;

  bool get _valid =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    if (!_valid) {
      setState(() => _tried = true);
      return;
    }
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await RecoverPasswordScreen.sendReset(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          e is auth.LoginFailure
              ? e.message
              : 'No se ha podido enviar. Revisa tu conexión.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _tried && !_valid;
    return Scaffold(
      appBar: const RHeader(title: ''),
      body: FormPage(
        top: 20,
        content: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: RColors.accentSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                _sent ? Icons.mail_outline : Icons.lock_outline,
                color: AppColors.accent,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _sent ? 'Revisa tu correo' : '¿Has olvidado tu contraseña?',
            style: titleStyle(context, 28),
          ),
          const SizedBox(height: 14),
          Text(
            _sent
                ? 'Si hay una cuenta con ${_email.text.trim()}, te hemos enviado un enlace para crear una contraseña nueva.'
                : 'Escribe el correo con el que te registraste y te mandaremos un enlace para crear una nueva.',
            style: bodyStyle(
              context,
              15,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          if (!_sent) ...[
            LabeledField(
              label: 'Correo electrónico',
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                onChanged: (_) => setState(() => _tried = false),
                onSubmitted: (_) => _send(),
                decoration: rInput(
                  context,
                  'tu@correo.com',
                  borderColor: error ? RColors.danger : null,
                ),
              ),
            ),
            if (error) ...[
              const SizedBox(height: 8),
              Text(
                'Escribe un correo válido.',
                style: bodyStyle(context, 13, color: RColors.danger),
              ),
            ],
            const SizedBox(height: 14),
            PrimaryButton(
              label: _sending ? 'Enviando…' : 'Enviar enlace',
              height: 52,
              enabled: _valid && !_sending,
              onPressed: _send,
            ),
          ] else ...[
            PrimaryButton(
              label: 'Volver a iniciar sesión',
              height: 52,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() => _sent = false),
              style: TextButton.styleFrom(foregroundColor: AppColors.accent),
              child: Text(
                'No me ha llegado: cambiar correo',
                style: bodyStyle(
                  context,
                  15,
                  color: AppColors.accent,
                  weight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              'Mira también en spam. El enlace caduca en 1 hora.',
              textAlign: TextAlign.center,
              style: bodyStyle(context, 13, color: AppColors.textMuted),
            ),
          ],
        ],
        bottom: [
          Text(
            '¿Entraste con Google? Tu contraseña la gestiona Google, no MotoVerse.',
            textAlign: TextAlign.center,
            style: bodyStyle(context, 13, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
