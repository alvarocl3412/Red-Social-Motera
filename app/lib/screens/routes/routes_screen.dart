import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import 'discover_view.dart';
import 'generator_view.dart';
import 'my_routes_view.dart';

/// 3 · Rutas: Generar / Mis rutas / Descubrir.
class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen>
    with ReloadOnShow<RoutesScreen>, TabSignals<RoutesScreen> {
  late int _tab = widget.initialTab;

  @override
  int get tabCount => 3;

  @override
  int get currentTab => _tab;

  void _openTab(int i) {
    setState(() => _tab = i);
    signals[i].fire();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final side = sidePadding(c.maxWidth, base: 16);
              return Padding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Rutas', style: titleStyle(context, 26)),
                    const SizedBox(height: 12),
                    SegmentedTabs(
                      labels: const ['Generar', 'Mis rutas', 'Descubrir'],
                      index: _tab,
                      onChanged: _openTab,
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: wrapTabs(const [
                GeneratorView(),
                MyRoutesView(),
                DiscoverView(),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grey pill with 2–4 options; the selected one is lighter.
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                child: Material(
                  color: i == index
                      ? const Color(0xFF2A2E36)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => onChanged(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          labels[i],
                          maxLines: 1,
                          style: bodyStyle(
                            context,
                            14,
                            weight: i == index
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: i == index
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
