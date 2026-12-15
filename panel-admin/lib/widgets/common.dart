import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Tarjeta base con borde.
class PCard extends StatelessWidget {
  const PCard({super.key, required this.child, this.padding = 20});
  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: PColors.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: PColors.border),
    ),
    child: child,
  );
}

/// Tarjeta de un número: icono, valor, título y nota.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = PColors.accent,
    this.note,
    this.live = false,
    this.tooltip,
    this.onTap,
  });

  /// Si se da, la tarjeta se puede pulsar (por ejemplo, para ver la lista).
  final VoidCallback? onTap;
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? note;

  /// Punto verde que late (datos en directo).
  final bool live;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final card = PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const Spacer(),
              if (live) const LiveDot(),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right, color: PColors.textMuted, size: 20),
              ],
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: PColors.text,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note!,
              style: const TextStyle(fontSize: 12, color: PColors.textMuted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
    final Widget body = onTap == null
        ? card
        : Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              hoverColor: Colors.white.withValues(alpha: .03),
              onTap: onTap,
              child: card,
            ),
          );
    return tooltip == null ? body : Tooltip(message: tooltip!, child: body);
  }
}

class LiveDot extends StatefulWidget {
  const LiveDot({super.key});
  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      FadeTransition(
        opacity: Tween(begin: .35, end: 1.0).animate(_c),
        child: Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: PColors.green,
            shape: BoxShape.circle,
          ),
        ),
      ),
      const SizedBox(width: 6),
      const Text(
        'En directo',
        style: TextStyle(fontSize: 11, color: PColors.green),
      ),
    ],
  );
}

/// Rejilla de tarjetas que se adapta al ancho de la ventana.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children, this.minWidth = 220});
  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = (c.maxWidth / minWidth).floor().clamp(1, children.length);
      final w = (c.maxWidth - (cols - 1) * 16) / cols;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [for (final x in children) SizedBox(width: w, child: x)],
      );
    },
  );
}

/// Cabecera de página: título, subtítulo y acciones.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      spacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: h1),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: muted),
            ],
          ],
        ),
        Row(mainAxisSize: MainAxisSize.min, children: actions),
      ],
    ),
  );
}

/// Aviso de error o de algo que falta, con botón opcional.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.message,
    this.icon = Icons.error_outline,
    this.color = PColors.red,
    this.action,
    this.onAction,
  });
  final String message;
  final IconData icon;
  final Color color;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .35)),
    ),
    child: Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: PColors.text, fontSize: 13),
          ),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

/// Selector de opciones en forma de pastillas (Día / Semana / Mes…).
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: PColors.bg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: PColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in options.entries)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => onChanged(e.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: e.key == value ? PColors.card : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                e.value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: e.key == value ? PColors.text : PColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Estado de una fase: pendiente, en curso, hecha, error u omitida.
enum PhaseState { pending, running, done, failed, skipped }

class PhaseRow extends StatelessWidget {
  const PhaseRow({
    super.key,
    required this.index,
    required this.title,
    required this.state,
    this.detail,
  });
  final int index;
  final String title;
  final PhaseState state;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final (Color color, Widget icon, String label) = switch (state) {
      PhaseState.pending => (
        PColors.textMuted,
        Text('$index', style: const TextStyle(color: PColors.textMuted)),
        'Pendiente',
      ),
      PhaseState.running => (
        PColors.blue,
        const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: PColors.blue),
        ),
        'En ejecución',
      ),
      PhaseState.done => (
        PColors.green,
        const Icon(Icons.check, size: 18, color: PColors.green),
        'Completada',
      ),
      PhaseState.failed => (
        PColors.red,
        const Icon(Icons.close, size: 18, color: PColors.red),
        'Error',
      ),
      PhaseState.skipped => (
        PColors.textMuted,
        const Icon(Icons.remove, size: 18, color: PColors.textMuted),
        'Omitida',
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .12),
              border: Border.all(color: color.withValues(alpha: .5)),
            ),
            child: icon,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                Text(
                  title,
                  style: TextStyle(
                    color: state == PhaseState.pending
                        ? PColors.textSecondary
                        : PColors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(detail!, style: muted),
                  ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
