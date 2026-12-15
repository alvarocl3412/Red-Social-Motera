import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/fake_map.dart';
import '../../widgets/moto_rating.dart';
import '../../widgets/ui.dart';

class _Stage {
  const _Stage(this.from, this.to, this.date, this.km, this.time, this.stops);
  final String from, to, date, time, stops;
  final int km;
}

/// 3f · Viaje de varios días: one map with a color per day and its stages.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key});

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  int _day = 0; // 0 = todo
  bool _published = false;

  static const _colors = [AppColors.accent, RColors.blue, RColors.yellow];
  static const _hex = ['#FF7A2F', '#6FA8FF', '#F5C451'];
  static const _paths = [
    'M330 248 C 290 240, 260 214, 236 200 S 196 168, 176 150',
    'M176 150 C 196 96, 160 52, 112 50 C 64 48, 30 60, 42 92',
    'M42 92 C 70 140, 120 200, 190 214 S 300 262, 330 248',
  ];
  // [day, x, y]
  static const _pins = [
    [1, 262, 216],
    [1, 210, 182],
    [2, 150, 120],
    [2, 118, 92],
    [2, 88, 80],
    [2, 58, 84],
    [3, 120, 186],
  ];
  static const _stages = [
    _Stage(
      'Torrelavega',
      'Potes',
      'Sáb 12 dic',
      132,
      '2 h 52',
      'Café · Gasolina',
    ),
    _Stage(
      'Potes',
      'Cangas de Onís',
      'Dom 13 dic',
      168,
      '3 h 34',
      '2 miradores · Comida · Gasolina',
    ),
    _Stage(
      'Cangas de Onís',
      'Torrelavega',
      'Lun 14 dic',
      186,
      '3 h 14',
      'Café',
    ),
  ];

  String _svg() {
    const streets =
        '<path d="M-10 60 L400 40 M-10 230 L400 214 M70 -10 L86 300 M200 -10 L214 300 M320 -10 L330 300" stroke="#22262E" stroke-width="7"/>'
        '<path d="M-10 170 C 60 140, 110 196, 190 160 S 330 120, 400 150" stroke="#1E3A4A" stroke-width="14"/>';
    final b = StringBuffer(streets);
    for (var i = 0; i < 3; i++) {
      final on = _day == 0 || _day == i + 1;
      b.write(
        '<path d="${_paths[i]}" stroke="${_hex[i]}" stroke-width="${on ? 6 : 4}" '
        'stroke-linecap="round" fill="none" opacity="${on ? 1 : .25}"/>',
      );
    }
    for (final p in _pins) {
      final on = _day == 0 || _day == p[0];
      if (!on) continue;
      b.write(
        stopPin(
          p[1].toDouble(),
          p[2].toDouble(),
          ring: _hex[p[0] - 1],
          dot: _hex[p[0] - 1],
        ),
      );
    }
    b.write(startSquare(330, 248));
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final km = _day == 0 ? 486 : _stages[_day - 1].km;
    final time = _day == 0 ? '9 h 40' : _stages[_day - 1].time;
    return Scaffold(
      appBar: RHeader(
        title: 'Picos de Europa',
        subtitle: 'Viaje · 3 días · 12 – 14 dic · Ténéré 700',
        actions: [
          IconButton(
            tooltip: 'Más opciones',
            onPressed: () => comingSoon(context, 'Opciones del viaje'),
            icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          final fit = c.maxWidth * 290 / 390;
          final mapH = fit < c.maxHeight * .45 ? fit : c.maxHeight * .45;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    SizedBox(
                      height: mapH,
                      child: FakeMap(
                        width: 390,
                        height: 290,
                        streets: false,
                        extraSvg: _svg(),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 14, side, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              RChip(
                                label: 'Todo',
                                selected: _day == 0,
                                onTap: () => setState(() => _day = 0),
                              ),
                              for (var d = 1; d <= 3; d++)
                                _DayChip(
                                  day: d,
                                  color: _colors[d - 1],
                                  selected: _day == d,
                                  onTap: () => setState(() => _day = d),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          RCard(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 6,
                            ),
                            child: Row(
                              children: [
                                StatCell(value: '$km', label: 'km'),
                                StatCell(value: time, label: 'en moto'),
                                StatCell(
                                  value: _day == 0 ? '3' : '1',
                                  label: _day == 0 ? 'días' : 'día',
                                ),
                                StatCell(
                                  value: _day == 0
                                      ? '7'
                                      : '${_pins.where((p) => p[0] == _day).length}',
                                  label: 'paradas',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          const SectionLabel('Etapas'),
                          const SizedBox(height: 10),
                          for (var i = 0; i < 3; i++) ...[
                            _StageTile(
                              stage: _stages[i],
                              day: i + 1,
                              color: _colors[i],
                              dimmed: _day != 0 && _day != i + 1,
                            ),
                            const SizedBox(height: 8),
                          ],
                          const SizedBox(height: 8),
                          RCard(
                            color: RColors.accentSoft,
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.emoji_events_outlined,
                                  color: AppColors.accent,
                                  size: 28,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Logro: Viaje de varios días',
                                        style: bodyStyle(
                                          context,
                                          14.5,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Tu primer viaje de más de un día',
                                        style: bodyStyle(
                                          context,
                                          12.5,
                                          color: RColors.accentLight,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: EdgeInsets.fromLTRB(side, 10, side, 12),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _published
                                ? SecondaryButton(
                                    label: '✓ Publicado',
                                    onPressed: () =>
                                        setState(() => _published = false),
                                  )
                                : PrimaryButton(
                                    label: 'Publicar viaje',
                                    height: 52,
                                    onPressed: () =>
                                        setState(() => _published = true),
                                  ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 52,
                            height: 52,
                            child: IconButton.outlined(
                              tooltip: 'Compartir',
                              onPressed: () => comingSoon(context, 'Compartir'),
                              style: IconButton.styleFrom(
                                side: const BorderSide(
                                  color: AppColors.borderStrong,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(
                                Icons.ios_share,
                                color: AppColors.textPrimary,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _published
                            ? 'Público · las 3 etapas se ven en tu perfil y en Descubrir'
                            : 'Privado · solo tú lo ves hasta que lo publiques',
                        textAlign: TextAlign.center,
                        style: bodyStyle(
                          context,
                          12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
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

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.day,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int day;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color.withValues(alpha: .18) : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? color : AppColors.borderStrong),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                'Día $day',
                style: bodyStyle(context, 13, weight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({
    required this.stage,
    required this.day,
    required this.color,
    required this.dimmed,
  });

  final _Stage stage;
  final int day;
  final Color color;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? .45 : 1,
      child: RCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color, width: 1.5),
              ),
              child: Text(
                '$day',
                style: titleStyle(context, 17).copyWith(color: color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Día $day · ${stage.date}',
                    style: bodyStyle(context, 12, color: AppColors.textMuted),
                  ),
                  Text(
                    '${stage.from} → ${stage.to}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(context, 15, weight: FontWeight.w600),
                  ),
                  Text(
                    '${stage.km} km · ${stage.time} · ${stage.stops}',
                    maxLines: 2,
                    style: bodyStyle(
                      context,
                      12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
