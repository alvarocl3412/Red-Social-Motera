import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../routes/routes_screen.dart' show SegmentedTabs;

class _Report {
  const _Report(
    this.id,
    this.type,
    this.reason,
    this.text,
    this.author,
    this.previousBans,
    this.count,
    this.when, {
    this.image,
    this.hidden = false,
  });
  final int id;
  final String type;
  final String reason;
  final String text;
  final String author;
  final int previousBans;
  final String count;
  final String when;
  final String? image;
  final bool hidden;
}

const _reports = [
  _Report(
    1,
    'PUBLICACIÓN',
    'Conducción temeraria',
    '«A 200 por la nacional, sin miedo»',
    '@speed_demon',
    1,
    '4 denuncias',
    'hace 2 h',
    image: 'assets/images/post_carretera.jpg',
    hidden: true,
  ),
  _Report(
    2,
    'COMENTARIO',
    'Insultos o acoso',
    '«Vaya paquete, véndela ya…»',
    '@troll_88',
    0,
    '1 denuncia',
    'hace 5 h',
  ),
  _Report(
    3,
    'USUARIO',
    'Spam o publicidad',
    '@ofertas_cascos · enlaces a tienda en cada comentario',
    '@ofertas_cascos',
    2,
    '3 denuncias',
    'ayer',
    hidden: true,
  ),
  _Report(
    4,
    'HISTORIA',
    'Otro motivo',
    '«Sale mi matrícula sin tapar»',
    '@lu_curvas',
    0,
    '1 denuncia',
    'ayer',
    image: 'assets/images/garage_bike.jpg',
  ),
];

const _bans = ['sin sanciones', '1 baneo (15 días)', '2 baneos (15 y 30 días)'];
const _done = {
  'dismiss': 'Descartada: el contenido sigue visible.',
  'remove': 'Contenido retirado y oculto para todos.',
  'ban1': 'Retirado y baneado 15 días.',
  'ban2': 'Retirado y baneado 30 días.',
  'ban3': 'Cuenta eliminada y bloqueada.',
};

/// 6c · Panel de moderación (solo administradores).
class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key});

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  int _tab = 0;
  final _st = <int, String>{};

  int _tabOf(_Report r) {
    final v = _st[r.id];
    return v == null
        ? 0
        : v == 'dismiss'
        ? 1
        : 2;
  }

  Future<void> _sanction(_Report r) async {
    final next = r.previousBans + 1;
    const levels = [
      (1, 'Baneo de 15 días', 'No puede entrar ni publicar'),
      (2, 'Baneo de 30 días', 'Segundo aviso'),
      (3, 'Eliminar la cuenta', 'Su cuenta de Google no podrá volver'),
    ];
    final pick = await showRSheet<int>(
      context,
      title: 'Sancionar a ${r.author}',
      heightFactor: .62,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(
            'Historial: ${_bans[r.previousBans]}. Toca la sanción que toca ahora.',
            style: bodyStyle(ctx, 13.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          for (final l in levels)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Opacity(
                opacity: l.$1 == next ? 1 : .45,
                child: RCard(
                  color: l.$1 == next ? RColors.accentSoft : RColors.card,
                  onTap: l.$1 == next
                      ? () => Navigator.of(ctx).pop(l.$1)
                      : null,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: l.$1 == 3
                            ? RColors.danger
                            : AppColors.accent,
                        child: Text(
                          '${l.$1}',
                          style: bodyStyle(
                            ctx,
                            14,
                            color: Colors.white,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.$2,
                              style: bodyStyle(
                                ctx,
                                15,
                                weight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              l.$3,
                              style: bodyStyle(
                                ctx,
                                12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (l.$1 == next)
                        Text(
                          'TOCA',
                          style: bodyStyle(
                            ctx,
                            11,
                            color: AppColors.accent,
                            weight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (pick != null) setState(() => _st[r.id] = 'ban$pick');
  }

  @override
  Widget build(BuildContext context) {
    final counts = [
      0,
      1,
      2,
    ].map((t) => _reports.where((r) => _tabOf(r) == t).length).toList();
    final list = _reports.where((r) => _tabOf(r) == _tab).toList();
    return Scaffold(
      appBar: const RHeader(
        title: 'Moderación',
        subtitle: 'Solo lo ves tú como administrador',
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 12, side, 24),
            children: [
              SegmentedTabs(
                labels: [
                  'Abiertas (${counts[0]})',
                  'Descartadas (${counts[1]})',
                  'Retiradas (${counts[2]})',
                ],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 12),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.verified_outlined,
                        size: 44,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(height: 8),
                      Text('Todo revisado', style: titleStyle(context, 18)),
                      Text(
                        'No quedan denuncias en esta lista.',
                        style: bodyStyle(
                          context,
                          14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              for (final r in list) ...[
                _card(context, r),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, _Report r) {
    final st = _st[r.id];
    return RCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF22262D),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  r.type,
                  style: bodyStyle(context, 10.5, weight: FontWeight.w700),
                ),
              ),
              Text(
                r.reason,
                style: bodyStyle(
                  context,
                  13,
                  color: RColors.danger,
                  weight: FontWeight.w600,
                ),
              ),
              if (r.hidden && st == null)
                Text(
                  '· oculto hasta revisar',
                  style: bodyStyle(context, 12, color: AppColors.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (r.image != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    r.image!,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.text, style: bodyStyle(context, 14.5, height: 1.35)),
                    const SizedBox(height: 4),
                    Text(
                      'Autor ${r.author} · ${_bans[r.previousBans]}',
                      style: bodyStyle(
                        context,
                        12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      '${r.count} · ${r.when}',
                      style: bodyStyle(context, 12, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (st != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _done[st]!,
                    style: bodyStyle(
                      context,
                      13,
                      color: RColors.success,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _st.remove(r.id)),
                  child: const Text('Deshacer'),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Descartar',
                    height: 42,
                    padding: 4,
                    borderColor: AppColors.borderStrong,
                    onPressed: () => setState(() => _st[r.id] = 'dismiss'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SecondaryButton(
                    label: 'Retirar',
                    height: 42,
                    padding: 4,
                    onPressed: () => setState(() => _st[r.id] = 'remove'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SecondaryButton(
                    label: 'Sancionar',
                    height: 42,
                    padding: 4,
                    borderColor: RColors.danger,
                    foreground: RColors.danger,
                    onPressed: () => _sanction(r),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
