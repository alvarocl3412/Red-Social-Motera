import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../main_shell.dart';
import '../posts/create_post_screen.dart';

/// 5e · ¡Logro conseguido! (full screen, after finishing a ride).
class AchievementUnlockedScreen extends StatelessWidget {
  const AchievementUnlockedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -.35),
            radius: .9,
            colors: [Color(0xFF3A2414), AppColors.background],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, c) {
              final side = sidePadding(c.maxWidth, base: 24);
              final badge = (c.maxHeight * .24).clamp(130.0, 200.0).toDouble();
              return Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(
                        Icons.close,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: Column(
                        children: [
                          SizedBox(height: c.maxHeight < 650 ? 8 : 32),
                          Container(
                            width: badge,
                            height: badge,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: RColors.accentSoft,
                              border: Border.all(
                                color: AppColors.accent,
                                width: 4,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.accent.withValues(
                                    alpha: .35,
                                  ),
                                  blurRadius: 40,
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '1.000',
                                  style: titleStyle(context, badge * .26)
                                      .copyWith(
                                        color: AppColors.accent,
                                        height: 1,
                                      ),
                                ),
                                Text(
                                  'KM',
                                  style: bodyStyle(
                                    context,
                                    badge * .1,
                                    color: RColors.accentLight,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(
                            '¡LOGRO CONSEGUIDO!',
                            style: bodyStyle(
                              context,
                              13,
                              color: AppColors.accent,
                              weight: FontWeight.w700,
                            ).copyWith(letterSpacing: 1.5),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Mil kilómetros',
                            textAlign: TextAlign.center,
                            style: titleStyle(context, 32),
                          ),
                          const SizedBox(height: 10),
                          Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(
                                  text:
                                      'Has recorrido 1.000 km grabando tus rutas con MotoVerse. El siguiente es ',
                                ),
                                TextSpan(
                                  text: 'Cinco mil',
                                  style: bodyStyle(
                                    context,
                                    15,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                const TextSpan(text: '.'),
                              ],
                            ),
                            textAlign: TextAlign.center,
                            style: bodyStyle(
                              context,
                              15,
                              color: AppColors.textSecondary,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Conseguido hoy, 9 de diciembre · 7 de 21 logros',
                            textAlign: TextAlign.center,
                            style: bodyStyle(
                              context,
                              12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PrimaryButton(
                          label: 'Compartir en una publicación',
                          onPressed: () =>
                              push(context, const CreatePostScreen()),
                        ),
                        const SizedBox(height: 10),
                        SecondaryButton(
                          label: 'Ver mis logros',
                          borderColor: AppColors.borderStrong,
                          onPressed: () =>
                              Navigator.of(context).pushAndRemoveUntil(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const MainShell(initialTab: 3),
                                ),
                                (_) => false,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
