import 'dart:async';

import 'package:flutter/material.dart';

import '../data/media_actions.dart';
import '../data/share_links.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

const _reasons = [
  ('spam', 'Spam o publicidad'),
  ('offensive', 'Insultos o acoso'),
  ('violence', 'Violencia o amenazas'),
  ('nudity', 'Desnudos o contenido sexual'),
  ('dangerous_driving', 'Conducción temeraria'),
  ('other', 'Otro motivo'),
];

/// 6b · Menú «···»: denunciar (motivos de la BD) o bloquear.
/// [what] is e.g. «publicación», «historia», «perfil».
Future<void> showReportMenu(
  BuildContext context, {
  String what = 'publicación',
  String user = 'dani_gs',
  String firstName = 'Dani',

  /// Texto para «Compartir» (WhatsApp, Telegram…). Puede tardar (p. ej. si
  /// pide el enlace de Google Maps de una ruta). Sin él no sale la opción.
  FutureOr<String> Function()? shareText,
}) async {
  final choice = await showRSheet<String>(
    context,
    title: 'Opciones',
    heightFactor: .42,
    builder: (ctx) => ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      children: [
        _menuRow(
          ctx,
          Icons.flag_outlined,
          'Denunciar $what',
          RColors.danger,
          'report',
        ),
        _menuRow(ctx, Icons.block, 'Bloquear a $user', RColors.danger, 'block'),
        if (shareText != null)
          _menuRow(
            ctx,
            Icons.share_outlined,
            'Compartir',
            AppColors.textPrimary,
            'share',
          ),
      ],
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'share') {
    await shareAsText(context, shareText!);
  } else if (choice == 'report') {
    await _report(context, what, user, firstName);
  } else {
    await _block(context, user);
  }
}

Widget _menuRow(
  BuildContext ctx,
  IconData icon,
  String label,
  Color color,
  String value,
) => ListTile(
  minTileHeight: 56,
  leading: Icon(icon, color: color),
  title: Text(
    label,
    style: bodyStyle(ctx, 15.5, color: color, weight: FontWeight.w500),
  ),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  onTap: () => Navigator.of(ctx).pop(value),
);

Future<void> _report(
  BuildContext context,
  String what,
  String user,
  String firstName,
) async {
  String? reason;
  final sent = await showRSheet<bool>(
    context,
    title: '¿Por qué la denuncias?',
    heightFactor: .8,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text(
                    '$firstName no sabrá quién la ha denunciado.',
                    style: bodyStyle(ctx, 13.5, color: AppColors.textSecondary),
                  ),
                ),
                for (final r in _reasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: reason == r.$1
                          ? RColors.accentSoft
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: reason == r.$1
                              ? AppColors.accent
                              : AppColors.border,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => set(() => reason = r.$1),
                        child: SizedBox(
                          height: 52,
                          child: Row(
                            children: [
                              const SizedBox(width: 12),
                              Icon(
                                reason == r.$1
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                color: reason == r.$1
                                    ? AppColors.accent
                                    : RColors.disabled,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(r.$2, style: bodyStyle(ctx, 15)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (reason == 'other')
                  TextField(
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 300,
                    decoration: rInput(ctx, 'Cuéntanos qué pasa (opcional)'),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: 'Enviar denuncia',
                  enabled: reason != null,
                  onPressed: reason == null
                      ? null
                      : () => Navigator.of(ctx).pop(true),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (sent == true && context.mounted) {
    final blockToo = await _done(
      context,
      'Gracias por avisar',
      'Revisaremos la denuncia. Si incumple las normas, la retiraremos.',
      user,
    );
    if (blockToo == true && context.mounted) await _block(context, user);
  }
}

Future<void> _block(BuildContext context, String user) async {
  final ok = await showRSheet<bool>(
    context,
    title: '¿Bloquear a $user?',
    heightFactor: .45,
    builder: (ctx) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      children: [
        Text(
          'No podrá ver tu perfil, tus publicaciones ni tus historias, ni escribirte o comentar. '
          'Dejaréis de seguiros. No le avisaremos. Puedes desbloquearle en Ajustes.',
          style: bodyStyle(
            ctx,
            14,
            color: AppColors.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: RColors.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('Bloquear'),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await _done(
      context,
      'Has bloqueado a $user',
      'Ya no verás su contenido. Puedes desbloquearle en Ajustes.',
      null,
    );
  }
}

Future<bool?> _done(
  BuildContext context,
  String title,
  String text,
  String? offerBlock,
) => showRSheet<bool>(
  context,
  title: title,
  heightFactor: .4,
  builder: (ctx) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    children: [
      Text(
        text,
        style: bodyStyle(ctx, 14, color: AppColors.textSecondary, height: 1.45),
      ),
      const SizedBox(height: 16),
      if (offerBlock != null)
        SecondaryButton(
          label: 'Bloquear también a $offerBlock',
          borderColor: RColors.danger,
          foreground: RColors.danger,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      const SizedBox(height: 8),
      PrimaryButton(
        label: 'Hecho',
        onPressed: () => Navigator.of(ctx).pop(false),
      ),
    ],
  ),
);

/// Abre el menú de compartir del móvil con un texto.
Future<void> shareAsText(
  BuildContext context,
  FutureOr<String> Function() text,
) async {
  try {
    await MediaActions.share(const [], text: await text());
  } catch (e) {
    if (context.mounted) {
      showSnack(context, errorText(e, 'No se ha podido compartir.'));
    }
  }
}

/// Texto al compartir una publicación mía: su texto y su enlace.
String? ownPostShareText(String? text, String? id) {
  final parts = [
    if ((text ?? '').trim().isNotEmpty) text!.trim(),
    if (id != null) postLink(id),
  ];
  return parts.isEmpty ? null : parts.join('\n\n');
}

/// Texto para compartir una publicación (con su enlace, si se sabe su id).
String postShareText(
  String author,
  String username,
  String? text, {
  String? id,
}) {
  final t = (text ?? '').trim();
  return [
    'Mira esta publicación de $author (@$username) en MotoVerse 🏍️',
    if (t.isNotEmpty) '«$t»',
    if (id != null) postLink(id),
  ].join('\n\n');
}
