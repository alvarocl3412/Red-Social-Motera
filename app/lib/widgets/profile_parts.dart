import 'package:flutter/material.dart';

import '../data/achievements.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Number + label, as in the profile header (km, seguidores, seguidos).
class ProfileStat extends StatelessWidget {
  const ProfileStat(this.value, this.label, {super.key, this.onTap});
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: titleStyle(context, 20)),
            ),
            Text(
              label,
              style: bodyStyle(context, 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Read-only rider tag pill.
class TagPill extends StatelessWidget {
  const TagPill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: RColors.accentSoft,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: bodyStyle(
        context,
        12.5,
        color: RColors.accentLight,
        weight: FontWeight.w500,
      ),
    ),
  );
}

/// Grid of post thumbnails (3 per row, square).
class PostGrid extends StatelessWidget {
  const PostGrid({super.key, required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  static const _photos = [
    'assets/images/post_puerto.jpg',
    'assets/images/post_carretera.jpg',
    'assets/images/garage_bike.jpg',
  ];
  static const _tones = [
    Color(0xFF262A32),
    Color(0xFF2A2F38),
    Color(0xFF232730),
    Color(0xFF2E333D),
  ];

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 3,
      crossAxisSpacing: 3,
      children: [
        for (var i = 0; i < count; i++)
          InkWell(
            onTap: onTap,
            child: i < _photos.length
                ? Image.asset(_photos[i], fit: BoxFit.cover)
                : ColoredBox(color: _tones[i % _tones.length]),
          ),
      ],
    );
  }
}

/// Achievement badge circle.
class AchievementBadge extends StatelessWidget {
  const AchievementBadge({
    super.key,
    required this.text,
    required this.earned,
    this.size = 48,
  });
  final String text;
  final bool earned;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: earned ? RColors.accentSoft : RColors.sheet,
      border: Border.all(
        color: earned ? AppColors.accent : RColors.disabled,
        width: 2,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: titleStyle(
            context,
            size * .3,
          ).copyWith(color: earned ? AppColors.accent : AppColors.textMuted),
        ),
      ),
    ),
  );
}

/// One row of the Logros list: badge, name, status/progress.
class AchievementRow extends StatelessWidget {
  const AchievementRow({super.key, required this.a});
  final Achievement a;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          AchievementBadge(text: a.badge, earned: a.earned),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        a.name,
                        style: bodyStyle(
                          context,
                          14.5,
                          weight: FontWeight.w600,
                          color: a.earned
                              ? AppColors.textPrimary
                              : const Color(0xFFC9CDD4),
                        ),
                      ),
                    ),
                    Text(
                      a.earned ? '✓ ${a.gotOn}' : a.progress ?? '',
                      style: bodyStyle(
                        context,
                        12,
                        color: a.earned
                            ? RColors.accentLight
                            : AppColors.textSecondary,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                Text(
                  a.description,
                  style: bodyStyle(
                    context,
                    12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (!a.earned && a.percent > 0) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: a.percent,
                      minHeight: 5,
                      color: AppColors.accent,
                      backgroundColor: AppColors.border,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// All the achievement groups with the summary bar.
class AchievementList extends StatelessWidget {
  const AchievementList({super.key, required this.groups});
  final List<AchievementGroup> groups;

  @override
  Widget build(BuildContext context) {
    final total = groups.fold(0, (n, g) => n + g.items.length);
    final done = groups.fold(0, (n, g) => n + g.earned);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$done de $total conseguidos',
          style: bodyStyle(context, 14, weight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : done / total,
            minHeight: 8,
            color: AppColors.accent,
            backgroundColor: AppColors.border,
          ),
        ),
        for (final g in groups) ...[
          const SizedBox(height: 18),
          SectionLabel(
            g.title,
            trailing: Text(
              '${g.earned} de ${g.items.length}',
              style: bodyStyle(context, 12, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(height: 4),
          for (final a in g.items) AchievementRow(a: a),
        ],
      ],
    );
  }
}
