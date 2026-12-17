import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../apps/app_registry.dart';
import '../../core/log.dart';
import '../../core/secrets.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../admin/admin_api.dart';
import '../admin/admin_pages.dart' show EmailSettingsCard;
import '../admob/admob_api.dart';
import '../app_data.dart';

/// Credenciales del panel. Se guardan cifradas por Windows en este PC.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.data});
  final AppData data;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  ManagedApp get app => widget.data.app;
  final _panelKey = TextEditingController();
  final _clientId = TextEditingController();
  final _clientSecret = TextEditingController();
  final _github = TextEditingController();
  final _cloudflare = TextEditingController();
  bool _googleConnected = false;
  final _saved = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_panelKey, _clientId, _clientSecret, _github, _cloudflare]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final keys = {
      'panel': Secrets.panelKey(app.id),
      'cid': Secrets.googleClientId,
      'csecret': Secrets.googleClientSecret,
      'github': Secrets.githubToken,
      'cloudflare': Secrets.cloudflareToken,
    };
    for (final e in keys.entries) {
      _saved[e.key] = await Secrets.read(e.value) != null;
    }
    // No borra lo que se esté escribiendo si aún no se ha guardado
    final storedId = await Secrets.read(Secrets.googleClientId);
    if (storedId != null) _clientId.text = storedId;
    _googleConnected = await AdmobApi.isLoggedIn();
    if (mounted) setState(() {});
  }

  Future<void> _save(String key, TextEditingController c, String what) async {
    final v = c.text.trim();
    if (v.isEmpty) return;
    await Secrets.write(key, v);
    if (key != Secrets.googleClientId) c.clear();
    OpLog.ok('Guardado: $what');
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$what guardado en este PC.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        const PageHeader(
          title: 'Ajustes',
          subtitle:
              'Las claves se guardan cifradas por Windows solo en este PC. '
              'En cada PC se ponen una vez.',
        ),
        _section(
          title: 'API de ${app.name}',
          icon: Icons.cloud_outlined,
          help:
              'Clave del panel: la misma que se guardó en Cloudflare como '
              'secreto ADMIN_PANEL_KEY del Worker rodada-api.',
          children: [
            _secretField(
              _panelKey,
              'Clave del panel',
              'panel',
              () async {
                await _save(Secrets.panelKey(app.id), _panelKey, 'Clave del panel');
                widget.data.refreshUsers();
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        _section(
          title: 'Google AdMob',
          icon: Icons.monetization_on_outlined,
          help:
              'Cliente OAuth de tipo «App de escritorio» del proyecto de Google '
              'Cloud con la AdMob API activada. Luego pulsa «Conectar con '
              'Google» e inicia sesión con la cuenta de AdMob.',
          link: ('Abrir Google Cloud', 'https://console.cloud.google.com/apis/credentials'),
          children: [
            TextField(
              controller: _clientId,
              decoration: const InputDecoration(labelText: 'ID de cliente'),
              onSubmitted: (_) =>
                  _save(Secrets.googleClientId, _clientId, 'ID de cliente de Google'),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () =>
                    _save(Secrets.googleClientId, _clientId, 'ID de cliente de Google'),
                child: const Text('Guardar ID'),
              ),
            ),
            _secretField(
              _clientSecret,
              'Secreto del cliente',
              'csecret',
              () => _save(
                Secrets.googleClientSecret,
                _clientSecret,
                'Secreto del cliente de Google',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  _googleConnected ? Icons.check_circle : Icons.link_off,
                  color: _googleConnected ? PColors.green : PColors.textMuted,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _googleConnected
                        ? 'Conectado a AdMob en este PC'
                        : 'Sin conectar',
                  ),
                ),
                if (_googleConnected)
                  OutlinedButton(
                    onPressed: () async {
                      await AdmobApi.logout();
                      _load();
                    },
                    child: const Text('Desconectar'),
                  )
                else
                  FilledButton(
                    onPressed: () async {
                      try {
                        // Guarda lo escrito aunque no se haya pulsado «Guardar»
                        final id = _clientId.text.trim();
                        if (id.isNotEmpty &&
                            id != await Secrets.read(Secrets.googleClientId)) {
                          await Secrets.write(Secrets.googleClientId, id);
                          OpLog.ok('Guardado: ID de cliente de Google');
                        }
                        final secret = _clientSecret.text.trim();
                        if (secret.isNotEmpty) {
                          await Secrets.write(Secrets.googleClientSecret, secret);
                          _clientSecret.clear();
                          OpLog.ok('Guardado: Secreto del cliente de Google');
                        }
                        await AdmobApi.login();
                        widget.data.refreshAdmob();
                      } catch (e) {
                        OpLog.error('Conectar con Google', e);
                        if (context.mounted) {
                          showDialog<void>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('No se ha podido conectar'),
                              content: Text('$e'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('Vale'),
                                ),
                              ],
                            ),
                          );
                        }
                      }
                      _load();
                    },
                    child: const Text('Conectar con Google'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _section(
          title: 'GitHub (compilar y publicar)',
          icon: Icons.rocket_launch_outlined,
          help:
              'Token «fine-grained» solo para ${app.githubRepo}, con permisos '
              '«Actions: lectura y escritura» y «Contents: solo lectura».',
          link: (
            'Crear token en GitHub',
            'https://github.com/settings/personal-access-tokens/new',
          ),
          children: [
            _secretField(
              _github,
              'Token de GitHub',
              'github',
              () => _save(Secrets.githubToken, _github, 'Token de GitHub'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _section(
          title: 'Cloudflare (consumo)',
          icon: Icons.data_usage_outlined,
          help:
              'Token de solo lectura para la pestaña Consumo. En Cloudflare: '
              'My Profile → API Tokens → Create Token → Custom token, con un '
              'solo permiso de cuenta: «Account Analytics: Read».',
          link: ('Crear token en Cloudflare', 'https://dash.cloudflare.com/profile/api-tokens'),
          children: [
            _secretField(
              _cloudflare,
              'Token de Cloudflare',
              'cloudflare',
              () => _save(Secrets.cloudflareToken, _cloudflare, 'Token de Cloudflare'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        EmailSettingsCard(api: AdminApi(widget.data.users)),
      ],
    );
  }

  Widget _section({
    required String title,
    required IconData icon,
    required String help,
    (String, String)? link,
    required List<Widget> children,
  }) => PCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: PColors.accent, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: h2)),
            if (link != null)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(link.$2)),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(link.$1),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(help, style: muted),
        const SizedBox(height: 16),
        ...children,
      ],
    ),
  );

  Widget _secretField(
    TextEditingController c,
    String label,
    String savedKey,
    VoidCallback onSave,
  ) {
    final saved = _saved[savedKey] ?? false;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: c,
            obscureText: true,
            decoration: InputDecoration(
              labelText: label,
              hintText: saved ? '•••••••• (guardada; escribe para cambiarla)' : null,
              suffixIcon: saved
                  ? const Icon(Icons.lock, size: 18, color: PColors.green)
                  : null,
            ),
            onSubmitted: (_) => onSave(),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(onPressed: onSave, child: const Text('Guardar')),
      ],
    );
  }
}
