import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../data/uploads.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart' show pickPhotoSource;
import '../../widgets/ui.dart';

/// 2b · Nueva publicación: hasta 10 fotos (galería o cámara) y/o una
/// descripción; hace falta al menos una de las dos. El lugar es opcional.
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
  final List<Uint8List> _photos = [];
  bool _sending = false;
  String? _progress;

  static const maxPhotos = 10;

  Future<void> _addPhotos() async {
    final left = maxPhotos - _photos.length;
    if (left <= 0) {
      showSnack(context, 'Como mucho $maxPhotos fotos por publicación.');
      return;
    }
    final source = await pickPhotoSource(context);
    if (source == null || !mounted) return;
    try {
      final picked = source == ImageSource.camera
          ? [?await Uploads.pickPhoto(source: ImageSource.camera)]
          : await Uploads.pickPhotos(limit: left);
      if (!mounted || picked.isEmpty) return;
      setState(() {
        _photos.addAll(picked.take(left).map((p) => p.bytes));
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e, 'No se ha podido añadir.'));
    }
  }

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
    if (text.isEmpty && _photos.isEmpty) {
      showSnack(context, 'Añade una foto o escribe una descripción.');
      return;
    }
    setState(() => _sending = true);
    try {
      final keys = <String>[];
      for (var i = 0; i < _photos.length; i++) {
        if (_photos.length > 1) {
          setState(
            () => _progress = 'Subiendo foto ${i + 1} de ${_photos.length}…',
          );
        }
        keys.add(await Uploads.upload('post_photo', _photos[i]));
      }
      final post = await PostsApi.create(
        text: text,
        photoKeys: keys,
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
      setState(() {
        _sending = false;
        _progress = null;
      });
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
    final ready =
        (_text.text.trim().isNotEmpty || _photos.isNotEmpty) && !_sending;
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
              if (_photos.isEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _sending ? null : _addPhotos,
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
                          'Añadir fotos (hasta $maxPhotos)',
                          style: bodyStyle(
                            context,
                            13.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                _PhotoStrip(
                  photos: _photos,
                  canAdd: _photos.length < maxPhotos && !_sending,
                  onAdd: _addPhotos,
                  onRemove: _sending
                      ? null
                      : (i) => setState(() => _photos.removeAt(i)),
                ),
              if (_progress != null) ...[
                const SizedBox(height: 8),
                Text(
                  _progress!,
                  style: bodyStyle(
                    context,
                    12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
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

/// Miniaturas de las fotos elegidas, en orden, con «×» para quitar y un
/// hueco al final para añadir más.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({
    required this.photos,
    required this.canAdd,
    required this.onAdd,
    required this.onRemove,
  });

  final List<Uint8List> photos;
  final bool canAdd;
  final VoidCallback onAdd;
  final void Function(int index)? onRemove;

  @override
  Widget build(BuildContext context) {
    const side = 104.0;
    return SizedBox(
      height: side,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length + (canAdd ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == photos.length) {
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onAdd,
              child: Container(
                width: side,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Icon(
                  Icons.add_photo_alternate_outlined,
                  color: AppColors.textMuted,
                  semanticLabel: 'Añadir más fotos',
                ),
              ),
            );
          }
          return Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  photos[i],
                  width: side,
                  height: side,
                  fit: BoxFit.cover,
                  cacheWidth: 300,
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => onRemove!(i),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close,
                          size: 16,
                          color: Colors.white,
                          semanticLabel: 'Quitar foto',
                        ),
                      ),
                    ),
                  ),
                ),
              if (i == 0 && photos.length > 1)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Portada',
                      style: TextStyle(color: Colors.white, fontSize: 11),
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
