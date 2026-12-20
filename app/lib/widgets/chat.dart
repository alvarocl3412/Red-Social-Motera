import 'package:flutter/material.dart';

import '../data/media_route.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

/// One chat message bubble (mine on the right in orange).
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.text,
    required this.time,
    this.mine = false,
    this.author,
    this.authorInitials,
    this.authorColor,
    this.photo,
    this.attachment,
  });

  /// Algo que va dentro de la burbuja en lugar del texto (p. ej. una
  /// publicación compartida).
  final Widget? attachment;

  final String text;
  final String time;
  final bool mine;
  final String? author;
  final String? authorInitials;
  final Color? authorColor;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width.clamp(0, 600) * .75;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxW.toDouble()),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: mine ? AppColors.accent : AppColors.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine ? 16 : 4),
          bottomRight: Radius.circular(mine ? 4 : 16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (author != null && !mine)
            Text(
              author!,
              style: bodyStyle(
                context,
                12,
                color: authorColor ?? AppColors.accent,
                weight: FontWeight.w600,
              ),
            ),
          if (photo != null) ...[
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: photo!.startsWith('http')
                  ? Image(
                      image: MediaImage.sized(
                        photo!,
                        cacheWidth: screenCacheWidth(context),
                      ),
                      height: 150,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 150,
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    )
                  : Image.asset(
                      photo!,
                      height: 150,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
            ),
            const SizedBox(height: 6),
          ],
          if (attachment != null) ...[
            const SizedBox(height: 4),
            attachment!,
            const SizedBox(height: 4),
          ],
          if (text.isNotEmpty)
            Text(
              text,
              style: bodyStyle(
                context,
                14.5,
                color: mine ? Colors.white : AppColors.textPrimary,
                height: 1.35,
              ),
            ),
          const SizedBox(height: 2),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              time,
              style: bodyStyle(
                context,
                11,
                color: mine
                    ? Colors.white.withValues(alpha: .8)
                    : AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine && authorInitials != null) ...[
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: (authorColor ?? AppColors.accent).withValues(alpha: .18),
                shape: BoxShape.circle,
              ),
              child: Text(
                authorInitials!,
                style: bodyStyle(
                  context,
                  11,
                  color: authorColor ?? AppColors.accent,
                  weight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(child: bubble),
        ],
      ),
    );
  }
}

/// Text box + photo + send, pinned above the keyboard.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.onSend,
    this.onPhoto,
    this.hint = 'Escribe un mensaje…',
  });

  final ValueChanged<String> onSend;

  /// Enviar una foto (el padre la elige y la sube). Null = sin botón.
  final Future<void> Function(ImageSource source)? onPhoto;
  final String hint;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool _sendingPhoto = false;

  Future<void> _photo() async {
    final source = await pickPhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => _sendingPhoto = true);
    try {
      await widget.onPhoto!(source);
    } finally {
      if (mounted) setState(() => _sendingPhoto = false);
    }
  }

  void _send() {
    final t = _c.text.trim();
    if (t.isEmpty) return;
    widget.onSend(t);
    _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: RColors.sheet,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
          child: Row(
            children: [
              if (widget.onPhoto != null)
                _sendingPhoto
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Enviar foto',
                        onPressed: _photo,
                        icon: const Icon(
                          Icons.photo_camera_outlined,
                          color: AppColors.textSecondary,
                        ),
                      )
              else
                const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _c,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: rInput(context, widget.hint).copyWith(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: AppColors.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Enviar',
                onPressed: _send,
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  fixedSize: const Size(46, 46),
                ),
                icon: const Icon(
                  Icons.send_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small day separator ("Hoy").
class DayDivider extends StatelessWidget {
  const DayDivider(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: bodyStyle(context, 12, color: AppColors.textSecondary),
      ),
    ),
  );
}

/// Hoja «Hacer foto / Elegir de la galería». Null si se cierra.
Future<ImageSource?> pickPhotoSource(
  BuildContext context, {
  String? removeLabel,
  VoidCallback? onRemove,
}) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: RColors.sheet,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Hacer foto'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
          if (onRemove != null)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: RColors.danger),
              title: Text(
                removeLabel ?? 'Quitar foto',
                style: const TextStyle(color: RColors.danger),
              ),
              onTap: () {
                Navigator.pop(ctx);
                onRemove();
              },
            ),
        ],
      ),
    ),
  );
}
