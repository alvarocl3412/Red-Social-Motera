import 'package:flutter/material.dart';

import '../../data/achievements.dart';
import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../main_shell.dart';
import '../posts/create_post_screen.dart';

/// 5e · ¡Logro conseguido! Enseña el logro del aviso que se ha tocado
/// ([achievementId]) con su nombre, fecha y el siguiente del grupo.
class AchievementUnlockedScreen extends StatefulWidget {
  const AchievementUnlockedScreen({super.key, this.achievementId});

  /// Id del logro (el target_id del aviso). Null = el último conseguido.
  final String? achievementId;

  @override
  State<AchievementUnlockedScreen> createState() =>
      _AchievementUnlockedScreenState();
}

class _AchievementUnlockedScreenState extends State<AchievementUnlockedScreen> {
  UnlockedAchievement? _a;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await Session.me();
      final a = await loadUnlockedAchievement(me.id, widget.achievementId);
      if (!mounted) return;
      setState(() {
        _a = a;
        if (a == null) _error = 'No encuentro este logro.';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, 'No se ha podido cargar.'));
      }
    }
  }

  String _when(DateTime d) {
    final now = DateTime.now();
    final today =
        d.year == now.year && d.month == now.month && d.day == now.day;
    final date = '${d.day} de ${_monthsLong[d.month - 1]}';
    return today ? 'Conseguido hoy, $date' : 'Conseguido el $date de ${d.year}';
  }

  static const _monthsLong = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) {
      return Scaffold(
        appBar: const RHeader(title: 'Logro'),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: bodyStyle(context, 15),
                  ),
                ),
        ),
      );
    }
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
                                  a.badge,
                                  style: titleStyle(context, badge * .26)
                                      .copyWith(
                                        color: AppColors.accent,
                                        height: 1,
                                      ),
                                ),
                                Text(
                                  a.isKm ? 'KM' : a.group.toUpperCase(),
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
                            a.name,
                            textAlign: TextAlign.center,
                            style: titleStyle(context, 32),
                          ),
                          const SizedBox(height: 10),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: '${a.description}.'),
                                if (a.next != null) ...[
                                  const TextSpan(text: ' El siguiente es '),
                                  TextSpan(
                                    text: a.next,
                                    style: bodyStyle(
                                      context,
                                      15,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const TextSpan(text: '.'),
                                ],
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
                            '${_when(a.unlockedAt)} · ${a.earnedCount} de ${a.total} logros',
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
