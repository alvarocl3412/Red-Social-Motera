import 'package:flutter/material.dart';

import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';

/// 2b · Nueva publicación: basta con la descripción; foto y lugar son
/// opcionales. Las fotos llegarán cuando exista el almacenamiento (R2).
///
/// Al publicar, devuelve la publicación creada.
class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({
    super.key,
    this.route,
    this.routeId,
    this.clubId,
    this.clubName,
  });

  /// Ruta ya adjunta (al venir de «Publicar» tras grabar): texto a mostrar.
  final String? route;

  /// Id de la ruta publicada, para enlazarla con la publicación.
  final String? routeId;

  /// Publicar en el muro de este club.
  final String? clubId;
  final String? clubName;

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final _text = TextEditingController();
  final _place = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final text = _text.text.trim();
    if (_sending) return;
    if (text.isEmpty) {
      showSnack(context, 'Escribe una descripción para poder publicar.');
      return;
    }
    setState(() => _sending = true);
    try {
      final post = await PostsApi.create(
        text: text,
        placeName: _place.text.trim(),
        clubId: widget.clubId,
        routeId: widget.routeId,
      );
      contentChanged.value++;
      if (!mounted) return;
      showSnack(context, 'Publicación creada');
      Navigator.pop(context, post);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(
        context,
        errorText(e, 'No se ha podido publicar. Inténtalo de nuevo.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // El botón se ve apagado sin descripción, pero al tocarlo explica qué
    // falta (antes no hacía nada y no se sabía por qué).
    final ready = _text.text.trim().isNotEmpty && !_sending;
    return Scaffold(
      appBar: RHeader(
        title: 'Nueva publicación',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              onPressed: _sending ? null : _publish,
              style: FilledButton.styleFrom(
                backgroundColor: ready ? AppColors.accent : RColors.disabled,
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
                  : const Text('Publicar'),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 14, side, 28),
            children: [
              if (widget.clubName != null) ...[
                InfoNote(
                  icon: Icons.groups_outlined,
                  text: 'Se publicará en el muro de ${widget.clubName}.',
                ),
                const SizedBox(height: 12),
              ],
              if (widget.route != null) ...[
                InfoNote(
                  icon: Icons.route_outlined,
                  text: 'Ruta adjunta: ${widget.route}',
                ),
                const SizedBox(height: 12),
              ],
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => showSnack(context, 'Las fotos llegarán pronto.'),
                child: Container(
                  height: 120,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.add_photo_alternate_outlined,
                        color: AppColors.textMuted,
                        size: 30,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Añadir fotos (opcional, llegarán pronto)',
                        style: bodyStyle(
                          context,
                          13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                minLines: 4,
                maxLines: 10,
                maxLength: 2200,
                autofocus: true,
                decoration: rInput(
                  context,
                  'Descripción: escribe algo sobre tu ruta…',
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _place,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                decoration:
                    rInput(
                      context,
                      'Lugar (opcional), p. ej. Puerto de San Glorio',
                    ).copyWith(
                      prefixIcon: const Icon(
                        Icons.place_outlined,
                        color: AppColors.accent,
                      ),
                    ),
              ),
            ],
          );
        },
      ),
    );
  }
}
