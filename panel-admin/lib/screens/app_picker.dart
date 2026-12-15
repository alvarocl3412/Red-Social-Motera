import 'package:flutter/material.dart';

import '../apps/app_registry.dart';
import '../core/theme.dart';
import 'shell.dart';

/// Primera pantalla: elegir qué app gestionar.
class AppPicker extends StatefulWidget {
  const AppPicker({super.key});

  @override
  State<AppPicker> createState() => _AppPickerState();
}

/// Solo para capturas en desarrollo: abre directamente una página.
const _startPage = int.fromEnvironment('PANEL_START_PAGE', defaultValue: -1);

class _AppPickerState extends State<AppPicker> {
  @override
  void initState() {
    super.initState();
    if (_startPage >= 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Shell(app: managedApps.first, initialIndex: _startPage),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.dashboard_customize_outlined, color: PColors.accent, size: 30),
                    SizedBox(width: 12),
                    Text('Panel de administración', style: h1),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Elige la aplicación que quieres gestionar.', style: muted),
                const SizedBox(height: 32),
                Wrap(
                  spacing: 20,
                  runSpacing: 20,
                  children: [
                    for (final a in managedApps) _AppTile(app: a),
                    const _ComingSoon(),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppTile extends StatefulWidget {
  const _AppTile({required this.app});
  final ManagedApp app;
  @override
  State<_AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<_AppTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.app;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => Shell(app: a)),
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 260,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _hover ? PColors.cardHover : PColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _hover ? a.color : PColors.border, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: a.color.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(a.icon, color: a.color, size: 32),
              ),
              const SizedBox(height: 20),
              Text(a.name, style: h2.copyWith(fontSize: 20)),
              const SizedBox(height: 4),
              Text(a.description, style: muted),
              const SizedBox(height: 16),
              Text(a.androidPackage, style: const TextStyle(fontSize: 11, color: PColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  const _ComingSoon();

  @override
  Widget build(BuildContext context) => Container(
    width: 260,
    height: 228,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: PColors.border, style: BorderStyle.solid),
    ),
    child: const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.add_circle_outline, color: PColors.textMuted, size: 32),
        SizedBox(height: 10),
        Text('Próximas apps', style: muted),
      ],
    ),
  );
}
