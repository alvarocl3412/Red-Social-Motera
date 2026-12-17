import 'dart:async';

import 'package:flutter/material.dart';

import '../apps/app_registry.dart';
import '../core/theme.dart';
import '../features/admin/admin_api.dart';
import '../features/admin/admin_pages.dart';
import '../features/admob/revenue_page.dart';
import '../features/app_data.dart';
import '../features/releases/releases_page.dart';
import '../features/reports/monthly_report.dart';
import '../features/reports/reports_page.dart';
import '../features/settings/settings_page.dart';
import '../features/usage/usage_page.dart';
import '../features/users/user_list_page.dart';
import '../features/users/users_api.dart';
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
  _NavItem('Consumo', Icons.data_usage_outlined),
  _NavItem('Informes', Icons.assessment_outlined),
  _NavItem('Versiones', Icons.system_update_alt),
  _NavItem('Registro', Icons.receipt_long_outlined),
  _NavItem('Ajustes', Icons.settings_outlined),
];

/// Sección «Administrador», debajo de Ajustes.
const _adminNav = [
  _NavItem('Usuarios', Icons.manage_accounts_outlined),
  _NavItem('Rutas', Icons.route_outlined),
  _NavItem('Publicaciones', Icons.photo_library_outlined),
  _NavItem('Quedadas', Icons.event_outlined),
  _NavItem('Sugerencias', Icons.lightbulb_outline),
  _NavItem('Denuncias', Icons.flag_outlined),
];
const _adminStart = 8; // índice de la primera página de Administrador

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
  late final _admin = AdminApi(_data.users);
  late final _reports = MonthlyReports(widget.app, _admin, _data.admob);
  late int _index = widget.initialIndex;
  AdminCounts? _counts;
  Timer? _countsTimer;

  @override
  void initState() {
    super.initState();
    _refreshCounts();
    // Al empezar un mes, guarda el informe del mes pasado en Documentos.
    Future.delayed(const Duration(seconds: 5), _reports.autoSaveLastMonth);
    _countsTimer = Timer.periodic(const Duration(minutes: 2), (_) => _refreshCounts());
  }

  Future<void> _refreshCounts() async {
    try {
      final c = await _admin.counts();
      if (mounted) setState(() => _counts = c);
    } catch (_) {
      // Sin clave o sin conexión: no se muestran los contadores.
    }
  }

  @override
  void dispose() {
    _countsTimer?.cancel();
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
                badges: {
                  _adminStart + 4: _counts?.newSuggestions ?? 0,
                  _adminStart + 5: _counts?.openReports ?? 0,
                },
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: ListenableBuilder(
                  listenable: _data,
                  builder: (context, _) => switch (_index) {
                    0 => DashboardPage(data: _data, onGo: go),
                    1 => UsersPage(data: _data),
                    2 => RevenuePage(data: _data),
                    3 => UsagePage(admin: _admin, onOpenSettings: () => go(7)),
                    4 => MonthlyReportsPage(reports: _reports),
                    5 => ReleasesPage(app: widget.app),
                    6 => const LogPage(),
                    7 => SettingsPage(data: _data),
                    8 => UserListPage(
                      key: const ValueKey('admin-users'),
                      api: _data.users,
                      segment: UserSegment.all,
                      embedded: true,
                    ),
                    9 => ContentPage(api: _admin, kind: ContentKind.routes),
                    10 => ContentPage(api: _admin, kind: ContentKind.posts),
                    11 => ContentPage(api: _admin, kind: ContentKind.meetups),
                    12 => SuggestionsPage(api: _admin, onChanged: _refreshCounts),
                    _ => ReportsPage(api: _admin, onChanged: _refreshCounts),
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
    this.badges = const {},
  });
  final ManagedApp app;
  final int index;
  final bool compact;
  final ValueChanged<int> onTap;
  final Map<int, int> badges;

  Widget _item(int i, _NavItem item) {
    final selected = i == index;
    final badge = badges[i] ?? 0;
    final icon = Icon(
      item.icon,
      size: 20,
      color: selected ? PColors.accent : PColors.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: compact ? item.label : '',
        child: Material(
          color: selected ? PColors.accent.withValues(alpha: .14) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: Semantics(
            button: true,
            selected: selected,
            label: badge > 0 ? '${item.label} ($badge)' : item.label,
            excludeSemantics: true,
            onTap: () => onTap(i),
            child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onTap(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  if (compact && badge > 0)
                    Badge(label: Text('$badge'), backgroundColor: PColors.red, child: icon)
                  else
                    icon,
                  if (!compact) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.label,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? PColors.text : PColors.textSecondary,
                        ),
                      ),
                    ),
                    if (badge > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(
                          color: PColors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge > 99 ? '99+' : '$badge',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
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
    );
  }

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
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final (i, item) in _nav.indexed) _item(i, item),
                const SizedBox(height: 8),
                const Divider(color: PColors.border, height: 1),
                const SizedBox(height: 14),
                if (!compact)
                  const Padding(
                    padding: EdgeInsets.only(left: 14, bottom: 8),
                    child: Text(
                      'ADMINISTRADOR',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: PColors.textMuted,
                      ),
                    ),
                  ),
                for (final (i, item) in _adminNav.indexed) _item(_adminStart + i, item),
              ],
            ),
          ),
          const SizedBox(height: 8),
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
