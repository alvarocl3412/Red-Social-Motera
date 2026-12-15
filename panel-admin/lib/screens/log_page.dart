import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

/// Registro de operaciones y errores de esta sesión.
class LogPage extends StatelessWidget {
  const LogPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OpLog.instance,
      builder: (context, _) {
        final items = OpLog.instance.entries;
        return ListView(
          padding: const EdgeInsets.all(32),
          children: [
            FutureBuilder(
              future: OpLog.instance.filePath(),
              builder: (_, s) => PageHeader(
                title: 'Registro',
                subtitle: s.data == null
                    ? 'Operaciones y errores'
                    : 'También se guarda en ${s.data}',
              ),
            ),
            PCard(
              padding: 8,
              child: items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Aún no hay nada.', style: muted),
                    )
                  : Column(
                      children: [
                        for (final e in items)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              switch (e.level) {
                                'error' => Icons.error_outline,
                                'ok' => Icons.check_circle_outline,
                                _ => Icons.info_outline,
                              },
                              size: 18,
                              color: switch (e.level) {
                                'error' => PColors.red,
                                'ok' => PColors.green,
                                _ => PColors.textSecondary,
                              },
                            ),
                            title: SelectableText(e.message),
                            trailing: Text(fmtTime(e.at), style: muted),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
