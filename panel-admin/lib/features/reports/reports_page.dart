import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'monthly_report.dart';

/// Informe de un mes comparado con el anterior.
class MonthlyReportsPage extends StatefulWidget {
  const MonthlyReportsPage({super.key, required this.reports});
  final MonthlyReports reports;

  @override
  State<MonthlyReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<MonthlyReportsPage> {
  late final List<DateTime> _months = () {
    final now = DateTime.now();
    return [for (var i = 0; i < 13; i++) DateTime(now.year, now.month - i)];
  }();
  late DateTime _month = _months[1]; // el último mes terminado
  MonthlyReport? _report;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.reports.build(_month);
      if (mounted) setState(() => _report = r);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final r = _report;
    if (r == null) return;
    final f = widget.reports.fileFor(r.month);
    await f.parent.create(recursive: true);
    await f.writeAsString(r.toText(widget.reports.app.name), flush: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Guardado en ${f.path}'),
        action: SnackBarAction(
          label: 'Abrir carpeta',
          onPressed: () => Process.run('explorer.exe', [f.parent.path]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Informes',
          subtitle: 'Resumen de cada mes y la diferencia con el mes anterior. '
              'Al empezar un mes, el panel guarda solo el informe del mes pasado en '
              'Documentos\\Informes ${widget.reports.app.name}.',
          actions: [
            DropdownButton<DateTime>(
              value: _month,
              onChanged: _loading
                  ? null
                  : (m) {
                      if (m == null) return;
                      setState(() => _month = m);
                      _load();
                    },
              items: [
                for (final (i, m) in _months.indexed)
                  DropdownMenuItem(
                    value: m,
                    child: Text('${MonthlyReport.title(m)}${i == 0 ? ' (en curso)' : ''}'),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: r == null
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: r.toText(widget.reports.app.name)));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Informe copiado.')),
                      );
                    },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copiar'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: r == null ? null : _save,
              icon: const Icon(Icons.save_alt, size: 18),
              label: const Text('Guardar'),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Notice(message: 'No se ha podido hacer el informe: $_error'),
        if (r != null) ...[
          if (!r.complete)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Notice(
                message: 'Este mes todavía no ha terminado: los números irán subiendo hasta el día 1.',
                icon: Icons.schedule,
                color: PColors.yellow,
              ),
            ),
          for (final s in r.sections) ...[
            _SectionCard(section: s, month: r.month),
            const SizedBox(height: 16),
          ],
        ],
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section, required this.month});
  final ReportSection section;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontSize: 12, color: PColors.textMuted, fontWeight: FontWeight.w600);
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(section.title, style: h2),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(flex: 5, child: SizedBox()),
              Expanded(flex: 2, child: Text(MonthlyReport.title(month), textAlign: TextAlign.right, style: head)),
              Expanded(
                flex: 2,
                child: Text(
                  MonthlyReport.title(DateTime(month.year, month.month - 1)),
                  textAlign: TextAlign.right,
                  style: head,
                ),
              ),
              const Expanded(flex: 3, child: Text('Diferencia', textAlign: TextAlign.right, style: head)),
            ],
          ),
          const Divider(height: 18),
          for (final l in section.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(flex: 5, child: Text(l.label)),
                  Expanded(
                    flex: 2,
                    child: Text(
                      l.format(l.value),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      l.format(l.previous),
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: PColors.textSecondary),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      l.diff,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: l.trend > 0
                            ? PColors.green
                            : l.trend < 0
                            ? PColors.red
                            : PColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (section.note != null) ...[
            const SizedBox(height: 6),
            Text(section.note!, style: const TextStyle(fontSize: 12, color: PColors.textMuted)),
          ],
        ],
      ),
    );
  }
}
