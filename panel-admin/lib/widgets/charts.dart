import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Una serie de la gráfica: nombre, color y un valor por punto.
class Series {
  const Series(this.name, this.color, this.values);
  final String name;
  final Color color;
  final List<double> values;
}

/// Gráfica de líneas o de barras con etiquetas en el eje X y tooltip al pasar
/// el ratón.
class TimeChart extends StatelessWidget {
  const TimeChart({
    super.key,
    required this.labels,
    required this.series,
    this.bars = false,
    this.format = _plain,
    this.height = 280,
  });

  final List<String> labels;
  final List<Series> series;
  final bool bars;
  final String Function(double) format;
  final double height;

  static String _plain(double v) => v.round().toString();

  double get _maxY {
    var m = 0.0;
    for (final s in series) {
      for (final v in s.values) {
        m = math.max(m, v);
      }
    }
    if (m <= 0) return 1;
    // Un poco de aire por arriba, redondeado.
    final mag = math.pow(10, (math.log(m) / math.ln10).floor()).toDouble();
    return ((m * 1.15) / mag).ceil() * mag;
  }

  Widget _bottom(double value, TitleMeta meta) {
    final i = value.round();
    if (i < 0 || i >= labels.length || value != i.toDouble()) {
      return const SizedBox.shrink();
    }
    final step = math.max(1, (labels.length / 8).ceil());
    if (i % step != 0 && i != labels.length - 1) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      child: Text(
        labels[i],
        style: const TextStyle(fontSize: 11, color: PColors.textMuted),
      ),
    );
  }

  Widget _left(double value, TitleMeta meta) {
    if (value == meta.max && value != 0) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      child: Text(
        format(value),
        style: const TextStyle(fontSize: 11, color: PColors.textMuted),
      ),
    );
  }

  FlTitlesData get _titles => FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: _bottom,
      ),
    ),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 56,
        interval: _maxY / 4,
        getTitlesWidget: _left,
      ),
    ),
  );

  FlGridData get _grid => FlGridData(
    drawVerticalLine: false,
    horizontalInterval: _maxY / 4,
    getDrawingHorizontalLine: (_) =>
        const FlLine(color: PColors.border, strokeWidth: 1, dashArray: [4, 4]),
  );

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) {
      return SizedBox(
        height: height,
        child: const Center(
          child: Text('Aún no hay datos para este periodo.', style: muted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 16,
              children: [
                for (final s in series)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: s.color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(s.name, style: muted),
                    ],
                  ),
              ],
            ),
          ),
        SizedBox(height: height, child: bars ? _barChart() : _lineChart()),
      ],
    );
  }

  Widget _lineChart() => LineChart(
    LineChartData(
      minY: 0,
      maxY: _maxY,
      minX: 0,
      maxX: math.max(1, labels.length - 1).toDouble(),
      titlesData: _titles,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => PColors.cardHover,
          tooltipBorder: const BorderSide(color: PColors.border),
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipItems: (spots) => [
            for (final (k, s) in spots.indexed)
              LineTooltipItem(
                '${k == 0 ? '${labels[s.x.round()]}\n' : ''}'
                '${series[s.barIndex].name}: ${format(s.y)}',
                TextStyle(
                  color: series[s.barIndex].color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
      lineBarsData: [
        for (final s in series)
          LineChartBarData(
            spots: [
              for (final (i, v) in s.values.indexed) FlSpot(i.toDouble(), v),
            ],
            isCurved: true,
            preventCurveOverShooting: true,
            color: s.color,
            barWidth: 2.5,
            dotData: FlDotData(show: s.values.length < 20),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  s.color.withValues(alpha: .25),
                  s.color.withValues(alpha: 0),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _barChart() => LayoutBuilder(
    builder: (context, c) {
      final groups = labels.length;
      final width = math.max(
        2.0,
        math.min(28.0, (c.maxWidth - 70) / groups / series.length * .6),
      );
      return BarChart(
        BarChartData(
          minY: 0,
          maxY: _maxY,
          titlesData: _titles,
          gridData: _grid,
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => PColors.cardHover,
              tooltipBorder: const BorderSide(color: PColors.border),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (g, _, rod, ri) => BarTooltipItem(
                '${labels[g.x]}\n${series[ri].name}: ${format(rod.toY)}',
                TextStyle(
                  color: series[ri].color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < groups; i++)
              BarChartGroupData(
                x: i,
                barsSpace: 3,
                barRods: [
                  for (final s in series)
                    BarChartRodData(
                      toY: i < s.values.length ? s.values[i] : 0,
                      color: s.color,
                      width: width,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(4),
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
    },
  );
}
