import 'package:flutter/material.dart';

import '../apps/app_registry.dart';
import '../core/theme.dart';
import '../features/admob/revenue_page.dart';
import '../features/app_data.dart';
import '../features/releases/releases_page.dart';
import '../features/settings/settings_page.dart';
import '../features/users/users_page.dart';
import 'dashboard_page.dart';
import 'log_page.dart';

class _NavItem {
  const _NavItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _nav = [
  _NavItem('Dashboard', Icons.space_dashboard_outlined),
  _NavItem('Usuarios', Icons.groups_outlined),
  _NavItem('Ingresos', Icons.euro_outlined),
  _NavItem('Versiones', Icons.system_update_alt),
  _NavItem('Registro', Icons.receipt_long_outlined),
  _NavItem('Ajustes', Icons.settings_outlined),
];

/// Marco de una app: menú lateral (se pliega en ventanas estrechas) y página.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.app, this.initialIndex = 0});
  final int initialIndex;
  final ManagedApp app;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _data = AppData(widget.app)..start();
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  void go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, c) {
          final compact = c.maxWidth < 1000;
          return Row(
            children: [
              _Sidebar(
                app: widget.app,
                index: _index,
                compact: compact,
                onTap: go,
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: ListenableBuilder(
                  listenable: _data,
                  builder: (context, _) => switch (_index) {
                    0 => DashboardPage(data: _data, onGo: go),
                    1 => UsersPage(data: _data),
                    2 => RevenuePage(data: _data),
                    3 => ReleasesPage(app: widget.app),
                    4 => const LogPage(),
                    _ => SettingsPage(data: _data),
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.app,
    required this.index,
    required this.compact,
    required this.onTap,
  });
  final ManagedApp app;
  final int index;
  final bool compact;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: compact ? 76 : 240,
      color: PColors.sidebar,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: app.color.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(app.icon, color: app.color, size: 22),
              ),
              if (!compact) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(app.name, style: h2),
                      const Text('Administración', style: TextStyle(fontSize: 11, color: PColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 28),
          for (final (i, item) in _nav.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Tooltip(
                message: compact ? item.label : '',
                child: Material(
                  color: i == index ? PColors.accent.withValues(alpha: .14) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onTap(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                        children: [
                          Icon(
                            item.icon,
                            size: 20,
                            color: i == index ? PColors.accent : PColors.textSecondary,
                          ),
                          if (!compact) ...[
                            const SizedBox(width: 12),
                            Text(
                              item.label,
                              style: TextStyle(
                                fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                                color: i == index ? PColors.text : PColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Tooltip(
            message: compact ? 'Cambiar de app' : '',
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.apps, size: 18),
              label: compact ? const SizedBox.shrink() : const Text('Cambiar de app'),
              style: TextButton.styleFrom(foregroundColor: PColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
