import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/demo.dart';
import '../data/messages_service.dart';
import '../data/share_links.dart';
import '../data/users_service.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Gente a la que puedo mandar algo por chat. Variables para los tests.
class ShareToChat {
  ShareToChat._();

  /// Quien sigo o me sigue (GET /v1/me/contacts), filtrado por [q].
  static Future<List<UserSummary>> Function(String q) contacts = (q) async {
    final query = q.trim().isEmpty
        ? ''
        : '?q=${Uri.encodeQueryComponent(q.trim())}';
    final j = await ApiClient.instance.get('/v1/me/contacts$query');
    return [
      for (final u in (j['items'] as List? ?? const []))
        UserSummary.fromJson(u as Map<String, dynamic>),
    ];
  };

  /// Manda el enlace de la publicación por el chat privado con [to].
  static Future<void> Function(UserSummary to, String postId) send =
      (to, postId) async {
        final c = await MessagesApi.open(to.id);
        await MessagesApi.send(c.id, postLink(postId));
      };
}

/// Hoja «Enviar a…» con mis seguidores y seguidos para pasar [post] por chat.
Future<void> sendPostToChat(BuildContext context, DemoPost post) async {
  final id = post.id;
  if (id == null) return;
  await showRSheet<void>(
    context,
    title: 'Enviar a…',
    heightFactor: .8,
    builder: (_) => _SendSheet(postId: id),
  );
}

class _SendSheet extends StatefulWidget {
  const _SendSheet({required this.postId});
  final String postId;

  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<UserSummary>? _people;
  String? _error;
  final _sent = <String>{};
  final _sending = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final q = _q.text;
    try {
      final people = await ShareToChat.contacts(q);
      if (!mounted || q != _q.text) return;
      setState(() {
        _people = people;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, 'No se ha podido cargar.'));
      }
    }
  }

  Future<void> _send(UserSummary u) async {
    if (_sent.contains(u.id) || _sending.contains(u.id)) return;
    setState(() => _sending.add(u.id));
    try {
      await ShareToChat.send(u, widget.postId);
      if (mounted) setState(() => _sent.add(u.id));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e, 'No se ha podido enviar.'));
    } finally {
      if (mounted) setState(() => _sending.remove(u.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _q,
            decoration: rInput(context, 'Buscar'),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 300), _load);
            },
          ),
        ),
        Expanded(
          child: _error != null
              ? Center(child: Text(_error!, style: bodyStyle(context, 14)))
              : people == null
              ? const Center(child: CircularProgressIndicator())
              : people.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _q.text.trim().isEmpty
                        ? 'Cuando sigas a alguien o te sigan, podrás enviarles publicaciones por chat.'
                        : 'No hay nadie con ese nombre.',
                    textAlign: TextAlign.center,
                    style: bodyStyle(
                      context,
                      14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  itemCount: people.length,
                  itemBuilder: (_, i) {
                    final u = people[i];
                    final sent = _sent.contains(u.id);
                    final busy = _sending.contains(u.id);
                    return ListTile(
                      leading: Avatar(name: u.name, image: u.avatarUrl),
                      title: Text(u.name),
                      subtitle: Text('@${u.username}'),
                      trailing: SizedBox(
                        width: 96,
                        child: sent
                            ? OutlinedButton(
                                onPressed: null,
                                child: const Text('Enviado'),
                              )
                            : FilledButton(
                                onPressed: busy ? null : () => _send(u),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: Colors.white,
                                ),
                                child: busy
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text('Enviar'),
                              ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
