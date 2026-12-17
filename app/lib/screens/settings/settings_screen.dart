import 'package:flutter/material.dart';

import '../../data/ads_service.dart';
import '../../data/auth_service.dart' as auth;

import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/setting_switch.dart';
import '../../widgets/ui.dart';
import '../login_screen.dart';
import '../profile/edit_profile_screen.dart';
import 'follow_requests_screen.dart';
import 'moderation_screen.dart';
import 'suggestion_screen.dart';

/// 5f · Ajustes (mirrors user_notification_settings).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  /// Los tests las sustituyen.
  static Future<void> Function() deleteAccount = auth.deleteAccount;
  static Future<void> Function() signOut = auth.signOut;
  static Future<bool> Function() adPrivacyRequired = Ads.privacyOptionsRequired;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _private = false;
  bool _push = true;
  final _notif = {
    'follows': true,
    'likes': true,
    'comments': true,
    'meetups': true,
    'messages': true,
    'achievements': false,
  };
  bool _showBlocked = false;
  bool _adPrivacy = false;

  /// Solo los administradores ven el panel de moderación.
  bool _admin = Session.cached?.isAdmin ?? false;

  @override
  void initState() {
    super.initState();
    Session.me().then((me) {
      if (mounted && me.isAdmin != _admin) setState(() => _admin = me.isAdmin);
    }, onError: (_) {});
    SettingsScreen.adPrivacyRequired().then((v) {
      if (mounted && v) setState(() => _adPrivacy = true);
    });
  }

  final _blocked = ['spam_motos'];

  static const _labels = {
    'follows': ('Nuevos seguidores', 'Y solicitudes de seguimiento'),
    'likes': ('Me gusta', 'En tus publicaciones e historias'),
    'comments': ('Comentarios', 'En tus publicaciones'),
    'meetups': ('Quedadas', 'Cambios, cancelaciones y recordatorios'),
    'messages': ('Mensajes', 'Mensajes privados y chat del club'),
    'achievements': ('Logros', 'Cuando consigues uno nuevo'),
  };

  Future<void> _deleteAccount() async {
    final c = TextEditingController();
    final ok = await showRSheet<bool>(
      context,
      title: '¿Borrar tu cuenta?',
      heightFactor: .62,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final ready = c.text.trim().toUpperCase() == 'BORRAR';
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text(
                'Se borrarán para siempre tu perfil, publicaciones, historias, rutas, garaje, logros y mensajes. '
                'Si presides un club, antes tendrás que pasar la presidencia a otro miembro. No se puede deshacer.',
                style: bodyStyle(
                  ctx,
                  14,
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Escribe '),
                    TextSpan(
                      text: 'BORRAR',
                      style: bodyStyle(ctx, 14, weight: FontWeight.w700),
                    ),
                    const TextSpan(text: ' para confirmar'),
                  ],
                ),
                style: bodyStyle(ctx, 14),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: c,
                onChanged: (_) => set(() {}),
                decoration: rInput(ctx, 'BORRAR'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: ready ? () => Navigator.of(ctx).pop(true) : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: RColors.danger,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: RColors.disabled,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Borrar mi cuenta'),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
            ],
          );
        },
      ),
    );
    // Sin dispose: la hoja aún lo usa mientras se cierra (lo recoge el GC).
    if (ok != true || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await SettingsScreen.deleteAccount();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
      showSnack(context, 'Tu cuenta se ha borrado.');
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      showSnack(context, errorText(e, 'No se ha podido borrar la cuenta.'));
    }
  }

  Future<void> _logout() async {
    await SettingsScreen.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const RHeader(title: 'Ajustes'),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          const divider = Divider(color: AppColors.border, height: 1);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 12, side, 32),
            children: [
              const _Section('Cuenta'),
              SettingLink(
                title: 'Editar perfil',
                onTap: () => openEditProfile(context),
              ),
              divider,
              SettingSwitch(
                title: 'Cuenta privada',
                subtitle: 'Solo tus seguidores ven tus publicaciones y rutas',
                value: _private,
                onChanged: (v) => setState(() => _private = v),
              ),
              divider,
              SettingLink(
                title: 'Solicitudes de seguimiento',
                trailing: '3',
                onTap: () => push(context, const FollowRequestsScreen()),
              ),
              divider,
              SettingLink(
                title: 'Usuarios bloqueados',
                trailing: '${_blocked.length}',
                onTap: () => setState(() => _showBlocked = !_showBlocked),
              ),
              if (_showBlocked)
                for (final b in List.of(_blocked))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Avatar(name: b, size: 36, color: RColors.disabled),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('@$b', style: bodyStyle(context, 14)),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _blocked.remove(b)),
                          child: const Text('Desbloquear'),
                        ),
                      ],
                    ),
                  ),
              const _Section('Notificaciones'),
              SettingSwitch(
                title: 'Notificaciones push',
                subtitle: 'Apágalo para no recibir ninguna',
                value: _push,
                onChanged: (v) => setState(() => _push = v),
              ),
              if (_push)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Column(
                    children: [
                      for (final e in _labels.entries) ...[
                        divider,
                        SettingSwitch(
                          title: e.value.$1,
                          subtitle: e.value.$2,
                          value: _notif[e.key]!,
                          onChanged: (v) => setState(() => _notif[e.key] = v),
                        ),
                      ],
                    ],
                  ),
                ),
              const _Section('Ayuda'),
              SettingLink(
                title: 'Enviar sugerencia',
                subtitle:
                    'Ideas, fallos o cualquier cosa que quieras contarnos',
                onTap: () => push(context, const SuggestionScreen()),
              ),
              if (_admin) ...[
                const _Section('Administración · solo tú'),
                SettingLink(
                  title: 'Panel de moderación',
                  onTap: () => push(context, const ModerationScreen()),
                ),
              ],
              if (_adPrivacy) ...[
                const _Section('Privacidad'),
                SettingLink(
                  title: 'Privacidad de anuncios',
                  onTap: Ads.showPrivacyOptions,
                ),
              ],
              const _Section('Sesión'),
              SettingLink(
                title: 'Cerrar sesión',
                color: AppColors.textPrimary,
                onTap: _logout,
              ),
              divider,
              SettingLink(
                title: 'Borrar mi cuenta',
                color: RColors.danger,
                onTap: _deleteAccount,
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  'MotoVerse 1.0 · Condiciones · Privacidad',
                  style: bodyStyle(context, 12, color: AppColors.textMuted),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 4),
    child: SectionLabel(text),
  );
}
