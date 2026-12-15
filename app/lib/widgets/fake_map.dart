import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// One line drawn on the map (SVG path in the map's own coordinates).
class MapLine {
  const MapLine(
    this.d, {
    this.color = '#FF7A2F',
    this.width = 6,
    this.opacity = 1,
  });
  final String d;
  final String color;
  final double width;
  final double opacity;
}

/// Simple drawn map (streets, river and routes) until a real map
/// (e.g. Google Maps or MapLibre) is plugged in. It fills its box like a
/// photo (cover), so it looks right on any screen size.
class FakeMap extends StatelessWidget {
  const FakeMap({
    super.key,
    this.width = 390,
    this.height = 300,
    this.lines = const [],
    this.extraSvg = '',
    this.background = '#171A20',
    this.streets = true,
    this.alignment = Alignment.center,
  });

  final double width;
  final double height;
  final List<MapLine> lines;
  final String extraSvg;
  final String background;
  final bool streets;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final w = width, h = height;
    final b = StringBuffer()
      ..write(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $w $h" fill="none">',
      )
      ..write('<rect width="$w" height="$h" fill="$background"/>');
    if (streets) {
      b
        ..write(
          '<path d="M-20 ${h * .17} L${w + 30} ${h * .07} M-20 ${h * .5} L${w + 30} ${h * .4} '
          'M-20 ${h * .79} L${w + 30} ${h * .71} M${w * .18} -10 L${w * .28} ${h + 20} '
          'M${w * .64} -10 L${w * .74} ${h + 20}" stroke="#22262E" stroke-width="8"/>',
        )
        ..write(
          '<path d="M-10 ${h * .62} C ${w * .2} ${h * .6}, ${w * .31} ${h * .43}, ${w * .51} ${h * .45} '
          'S ${w * .85} ${h * .29}, ${w + 10} ${h * .33}" stroke="#1E3A4A" stroke-width="14"/>',
        );
    }
    for (final l in lines) {
      b.write(
        '<path d="${l.d}" stroke="${l.color}" stroke-width="${l.width}" '
        'stroke-linecap="round" stroke-linejoin="round" opacity="${l.opacity}"/>',
      );
    }
    b
      ..write(extraSvg)
      ..write('</svg>');
    return ClipRect(
      child: SvgPicture.string(
        b.toString(),
        fit: BoxFit.cover,
        alignment: alignment,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// "You are here" dot.
String meDot(double x, double y) =>
    '<circle cx="$x" cy="$y" r="22" fill="#FF7A2F" opacity="0.15"/>'
    '<circle cx="$x" cy="$y" r="10" fill="#FF7A2F" stroke="#0F1115" stroke-width="4"/>';

/// End-of-route ring.
String endDot(double x, double y) =>
    '<circle cx="$x" cy="$y" r="9" fill="#0F1115" stroke="#FF7A2F" stroke-width="3"/>';

/// Stop marker (ring with a dot), e.g. café, petrol or viewpoint.
String stopPin(
  double x,
  double y, {
  String ring = '#FF7A2F',
  String dot = '#FFB27F',
}) =>
    '<circle cx="$x" cy="$y" r="11" fill="#0F1115" stroke="$ring" stroke-width="2.5"/>'
    '<circle cx="$x" cy="$y" r="4" fill="$dot"/>';

/// Start marker (white square).
String startSquare(double x, double y) =>
    '<rect x="${x - 7}" y="${y - 7}" width="14" height="14" rx="3" fill="#F3F4F6" stroke="#0F1115" stroke-width="3"/>';
