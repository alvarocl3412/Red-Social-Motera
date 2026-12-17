import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../admin/admin_api.dart';
import 'cloudflare_api.dart';

/// Consumo de los límites gratuitos: Cloudflare (base de datos, imágenes,
/// API) y el cupo diario de openrouteservice para generar rutas.
class UsagePage extends StatefulWidget {
  const UsagePage({super.key, required this.admin, required this.onOpenSettings});
  final AdminApi admin;
  final VoidCallback onOpenSettings;

  @override
  State<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends State<UsagePage> {
  final _cf = CloudflareApi(
    accountId: 'f50d30acfbb2e0dc52e52adb1bb2045d',
    databaseName: 'rodada',
    databaseId: 'b687982d-6014-4595-9fa4-b6b89fdaff60',
    bucketName: 'rodada-media',
    workerName: 'rodada-api',
  );
  List<MeterGroup>? _groups;
  MeterGroup? _ors;
  String? _cfError;
  bool _needsToken = false;
  bool _loading = false;
  DateTime? _at;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final results = await Future.wait([_loadCloudflare(), _loadOrs()]);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _at = DateTime.now();
      _ors = results[1] as MeterGroup;
    });
  }

  Future<MeterGroup?> _loadCloudflare() async {
    try {
      final g = await _cf.load();
      if (mounted) {
        setState(() {
          _groups = g;
          _cfError = null;
          _needsToken = false;
        });
      }
      OpLog.info('Consumo de Cloudflare actualizado');
    } on CloudflareException catch (e) {
      if (mounted) {
        setState(() {
          _cfError = e.message;
          _needsToken = e.needsToken;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _cfError = '$e');
      OpLog.error('Consumo de Cloudflare', e);
    }
    return null;
  }

  Future<MeterGroup> _loadOrs() async {
    const title = 'Generar rutas';
    const sub = 'openrouteservice · plan gratuito';
    try {
      final j = await widget.admin.api.request('GET', '/admin/v1/usage');
      if (j['ors_configured'] == false) {
        return const MeterGroup(title, sub, [
          Meter('Rutas de hoy', null, 1, error: 'El generador de rutas no tiene clave de openrouteservice.'),
        ]);
      }
      final o = j['ors'] as Map?;
      final calls = asInt(o?['calls']).toDouble();
      final limit = asInt(o?['limit']) > 0 ? asInt(o!['limit']).toDouble() : 2000.0;
      final remaining = o?['remaining'] == null ? null : asInt(o!['remaining']).toDouble();
      final used = remaining != null ? limit - remaining : calls;
      final last = o?['at'] == null
          ? 'todavía no se ha generado ninguna ruta'
          : 'última ${ago(DateTime.fromMillisecondsSinceEpoch(asInt(o!['at']) * 1000))}';
      return MeterGroup(title, sub, [
        Meter(
          'Cupo de hoy',
          used,
          limit,
          note: '${fmtInt(calls)} pedidas desde la app hoy · $last. '
              'Una ruta A→B gasta 1; una vuelta circular, hasta 3. '
              'Se reinicia 24 h después de la primera del día.',
        ),
      ]);
    } catch (e) {
      return MeterGroup(title, sub, [Meter('Cupo de hoy', null, 1, error: '$e')]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = [...?_groups, ?_ors];
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Consumo',
          subtitle: _at == null
              ? 'Cuánto se ha gastado de cada límite gratuito'
              : 'Cuánto se ha gastado de cada límite gratuito · actualizado ${ago(_at!)}',
          actions: [
            FilledButton.icon(
              onPressed: _loading ? null : _load,
              icon: _loading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        if (_cfError != null) ...[
          Notice(
            message: _needsToken
                ? '$_cfError\nCrea un token de Cloudflare de solo lectura y pégalo en Ajustes.'
                : 'No se ha podido leer Cloudflare: $_cfError',
            color: _needsToken ? PColors.yellow : PColors.red,
            icon: _needsToken ? Icons.key_outlined : Icons.error_outline,
            action: _needsToken ? 'Ir a Ajustes' : null,
            onAction: widget.onOpenSettings,
          ),
          const SizedBox(height: 16),
        ],
        if (groups.isEmpty && _loading) const LinearProgressIndicator(),
        for (final g in groups) ...[
          _GroupCard(group: g),
          const SizedBox(height: 16),
        ],
        const Text(
          'Verde: menos del 70 %. Amarillo: del 70 al 90 %. Rojo: más del 90 %. '
          'Si la base de datos pasa de sus filas diarias, las consultas fallan hasta '
          'las 00:00 UTC (las 01:00 en España en invierno).',
          style: muted,
        ),
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group});
  final MeterGroup group;

  @override
  Widget build(BuildContext context) => PCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(group.title, style: h2),
        const SizedBox(height: 2),
        Text(group.subtitle, style: muted),
        const SizedBox(height: 18),
        for (final m in group.meters) ...[
          _MeterRow(meter: m),
          const SizedBox(height: 16),
        ],
      ],
    ),
  );
}

class _MeterRow extends StatelessWidget {
  const _MeterRow({required this.meter});
  final Meter meter;

  static String _fmt(double v, String unit) {
    if (unit != 'bytes') return fmtInt(v.round());
    const units = ['B', 'KB', 'MB', 'GB'];
    var x = v;
    var i = 0;
    while (x >= 1000 && i < units.length - 1) {
      x /= 1000;
      i++;
    }
    return '${fmtDec(x, i == 0 ? 0 : 1)} ${units[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final m = meter;
    final f = m.fraction;
    final color = f == null
        ? PColors.textMuted
        : f >= .9
        ? PColors.red
        : f >= .7
        ? PColors.yellow
        : PColors.green;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600))),
            if (m.value != null)
              Text(
                '${_fmt(m.value!, m.unit)} de ${_fmt(m.limit, m.unit)}',
                style: const TextStyle(color: PColors.textSecondary, fontSize: 13),
              ),
            const SizedBox(width: 12),
            SizedBox(
              width: 64,
              child: Text(
                f == null ? '—' : '${fmtDec(f * 100, f < .01 && f > 0 ? 2 : 1)} %',
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: f ?? 0,
            minHeight: 10,
            backgroundColor: PColors.border,
            color: color,
          ),
        ),
        if (m.error != null || m.note != null) ...[
          const SizedBox(height: 6),
          Text(
            m.error ?? m.note!,
            style: TextStyle(fontSize: 12, color: m.error != null ? PColors.red : PColors.textMuted),
          ),
        ],
      ],
    );
  }
}
