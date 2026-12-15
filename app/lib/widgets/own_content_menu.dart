import 'package:flutter/material.dart';

import '../data/media_actions.dart';
import 'ui.dart';

/// Menú de algo mío (historia o publicación): guardar en la galería,
/// compartir y borrar. [onDelete] ya pide confirmación por su cuenta.
Future<void> showOwnContentMenu(
  BuildContext context, {
  required List<MediaItem> media,
  required String what,
  required Future<void> Function() onDelete,
  String? shareText,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: RColors.sheet,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (media.isNotEmpty) ...[
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Guardar en la galería'),
              onTap: () => Navigator.pop(ctx, 'save'),
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Compartir'),
              onTap: () => Navigator.pop(ctx, 'share'),
            ),
          ],
          ListTile(
            leading: const Icon(Icons.delete_outline, color: RColors.danger),
            title: Text(
              'Borrar $what',
              style: const TextStyle(color: RColors.danger),
            ),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'delete':
      await onDelete();
    case 'save':
      showSnack(context, 'Guardando…');
      try {
        final n = await MediaActions.saveToGallery(media);
        if (context.mounted) {
          showSnack(
            context,
            n == 1
                ? 'Guardado en la galería'
                : '$n archivos guardados en la galería',
          );
        }
      } catch (e) {
        if (context.mounted) {
          showSnack(context, _msg(e, 'No se ha podido guardar.'));
        }
      }
    case 'share':
      try {
        await MediaActions.share(media, text: shareText);
      } catch (e) {
        if (context.mounted) {
          showSnack(context, _msg(e, 'No se ha podido compartir.'));
        }
      }
  }
}

String _msg(Object e, String fallback) =>
    e is MediaActionException ? e.message : errorText(e, fallback);
