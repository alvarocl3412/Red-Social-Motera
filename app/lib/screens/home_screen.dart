import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/rodada_logo.dart';

/// Temporary home shown after logging in, until the feed is built.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RodadaLogo(size: 96, radius: 24, iconSize: 56),
              const SizedBox(height: 24),
              Text(
                'MOTOVERSE',
                style: textTheme.displaySmall?.copyWith(letterSpacing: 4),
              ),
              const SizedBox(height: 8),
              Text(
                'La red social de los moteros',
                style: textTheme.bodyLarge?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
