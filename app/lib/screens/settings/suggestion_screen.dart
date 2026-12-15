import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';

/// Envía una sugerencia (o un fallo) al administrador.
class SuggestionScreen extends StatefulWidget {
  const SuggestionScreen({super.key});

  /// Los tests la sustituyen.
  static Future<void> Function(String category, String body) send =
      (category, body) => ApiClient.instance.post('/v1/suggestions', {
            'category': category,
            'body': body,
          });

  @override
  State<SuggestionScreen> createState() => _SuggestionScreenState();
}

class _SuggestionScreenState extends State<SuggestionScreen> {
  static const _kinds = {
    'idea': ('Idea', Icons.lightbulb_outline),
    'bug': ('Algo falla', Icons.bug_report_outlined),
    'other': ('Otra cosa', Icons.chat_bubble_outline),
  };
  String _kind = 'idea';
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.length < 3) {
      showSnack(context, 'Escribe un poco más.');
      return;
    }
    setState(() => _sending = true);
    try {
      await SuggestionScreen.send(_kind, body);
      if (!mounted) return;
      showSnack(context, '¡Gracias! Hemos recibido tu sugerencia.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const RHeader(
        title: 'Enviar sugerencia',
        subtitle: 'Ideas, fallos o lo que quieras contarnos',
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 16, side, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in _kinds.entries)
                    ChoiceChip(
                      avatar: Icon(e.value.$2, size: 18),
                      label: Text(e.value.$1),
                      selected: _kind == e.key,
                      onSelected: (_) => setState(() => _kind = e.key),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _text,
                minLines: 6,
                maxLines: 12,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: _kind == 'bug'
                      ? 'Cuéntanos qué ha pasado y en qué pantalla'
                      : 'Escribe aquí tu sugerencia',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Lo lee directamente el equipo de MotoVerse. No compartas datos '
                'personales de otras personas.',
                style: bodyStyle(context, 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 20),
              PrimaryButton(
                label: 'Enviar',
                icon: Icons.send_outlined,
                loading: _sending,
                onPressed: _send,
              ),
            ],
          );
        },
      ),
    );
  }
}
