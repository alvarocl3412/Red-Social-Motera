import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

/// Route rating with 1–5 motorbikes instead of stars.
class MotoRating extends StatelessWidget {
  const MotoRating({super.key, required this.value, this.size = 20});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final full = value.round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(
              Icons.two_wheeler,
              size: size,
              color: i <= full ? AppColors.accent : RColors.disabled,
            ),
          ),
      ],
    );
  }
}

/// Five tappable motorbikes to vote (tap again to remove the vote).
class MotoRatingInput extends StatelessWidget {
  const MotoRatingInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 26,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final double size;

  static const labels = [
    'Mala',
    'Regular',
    'Bien',
    'Muy buena',
    'Imprescindible',
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var k = 1; k <= 5; k++)
          Semantics(
            button: true,
            label: '$k de 5',
            selected: k <= value,
            child: Material(
              color: k <= value ? RColors.accentSoft : RColors.sheet,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onChanged(value == k ? 0 : k),
                child: SizedBox(
                  width: 48,
                  height: 44,
                  child: Icon(
                    Icons.two_wheeler,
                    size: size,
                    color: k <= value ? AppColors.accent : RColors.disabled,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Number + small label, used in route stats rows.
class StatCell extends StatelessWidget {
  const StatCell({
    super.key,
    required this.value,
    required this.label,
    this.big = 24,
  });

  final String value;
  final String label;
  final double big;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: titleStyle(context, big)),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bodyStyle(context, 11, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
