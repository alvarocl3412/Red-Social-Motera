import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../features/admob/revenue_page.dart';
import '../features/app_data.dart';
import '../features/users/users_api.dart';
import '../features/users/user_list_page.dart';
import '../features/users/users_page.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

/// Resumen: usuarios e ingresos de un vistazo.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.data, required this.onGo});
  final AppData data;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final s = d.userStats;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Hola, Alvaro',
          subtitle: 'Resumen de ${d.app.name}'
              '${d.usersAt == null ? '' : ' · actualizado ${ago(d.usersAt!)}'}',
          actions: [
            OutlinedButton.icon(
              onPressed: d.loadingUsers || d.loadingAdmob ? null : d.refreshAll,
              icon: d.loadingUsers || d.loadingAdmob
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        _sectionTitle('Usuarios', () => onGo(1)),
        if (d.usersError != null)
          Notice(
            message: '${d.usersError}',
            action: (d.usersError is PanelApiException &&
                    (d.usersError as PanelApiException).needsKey)
                ? 'Ir a Ajustes'
                : 'Reintentar',
            onAction: (d.usersError is PanelApiException &&
                    (d.usersError as PanelApiException).needsKey)
                ? () => onGo(5)
                : d.refreshUsers,
          )
        else if (s == null)
          const _Loading()
        else
          CardGrid(
            children: userCards(
              s,
              onOpen: (seg) => openUserList(context, d.users, seg),
            ),
          ),
        const SizedBox(height: 28),
        _sectionTitle('Ingresos · Google AdMob', () => onGo(2)),
        if (d.admobError != null)
          admobNotice(context, d)
        else if (d.adDays == null)
          const _Loading()
        else
          CardGrid(children: revenueCards(d)),
        const SizedBox(height: 28),
        LayoutBuilder(
          builder: (context, c) {
            final charts = [
              if (s != null) _usersChart(s),
              if (d.adDays != null) _earningsChart(d),
            ];
            if (charts.isEmpty) return const SizedBox.shrink();
            if (c.maxWidth < 1000 || charts.length == 1) {
              return Column(
                children: [
                  for (final w in charts) ...[w, const SizedBox(height: 16)],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: charts[0]),
                const SizedBox(width: 16),
                Expanded(child: charts[1]),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _sectionTitle(String t, VoidCallback more) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Text(t, style: h2),
        const Spacer(),
        TextButton(onPressed: more, child: const Text('Ver todo')),
      ],
    ),
  );

  Widget _usersChart(UserStats s) {
    final (labels, total, _) = growthSeries(s, 30);
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Usuarios · últimos 30 días', style: h2),
          const SizedBox(height: 20),
          TimeChart(
            labels: labels,
            height: 220,
            series: [Series('Usuarios totales', PColors.accent, total)],
          ),
        ],
      ),
    );
  }

  Widget _earningsChart(AppData d) {
    final days = groupDays(d.adDays!, Grain.day);
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ingresos · últimos 30 días', style: h2),
          const SizedBox(height: 20),
          TimeChart(
            labels: [for (final x in days) fmtDay(x.day)],
            height: 220,
            format: fmtEur,
            series: [
              Series('Ingresos', PColors.green, [for (final x in days) x.earnings]),
            ],
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(24),
    child: Center(child: CircularProgressIndicator()),
  );
}
