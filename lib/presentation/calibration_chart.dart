import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/work_session.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/app_formats.dart';

/// Visualizes recorded points only; no interpolation or conversion algorithm.
class CalibrationChart extends StatelessWidget {
  const CalibrationChart({super.key, required this.points, required this.readingUnit,
    this.axisPoints, this.selectedPoint});
  final List<CalibrationPoint>? axisPoints;
  final CalibrationPoint? selectedPoint;
  final List<CalibrationPoint> points;
  final String readingUnit;
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final valid = points.where((p) => p.volume.isFinite && p.reading.isFinite).toList();
    if (valid.length < 2) return Text(strings.chartNeedPoints);
    final axes = [...valid, ...?axisPoints].where((p) => p.volume.isFinite && p.reading.isFinite).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(strings.chartSensor(readingUnit.isEmpty ? strings.chartNoUnit : readingUnit)),
      const SizedBox(height: 8),
      Semantics(label: strings.chartSemantics(AppFormats.count(valid.length, locale)),
        child: LayoutBuilder(builder: (context, constraints) => SizedBox(
          height: constraints.maxWidth >= 560 ? 260 : 190, width: double.infinity,
          child: CustomPaint(painter: _PointPainter(valid, axes, selectedPoint, Theme.of(context).colorScheme, locale.languageCode))))),
      Text(strings.chartFooter),
    ]);
  }
}

class _PointPainter extends CustomPainter {
  _PointPainter(this.points, this.axes, this.selectedPoint, this.colors, this.languageCode);
  final List<CalibrationPoint> axes;
  final CalibrationPoint? selectedPoint;
  final List<CalibrationPoint> points;
  final ColorScheme colors;
  final String languageCode;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 70 || size.height < 50) return;
    final rect = Rect.fromLTRB(38, 8, size.width - 12, size.height - 25);
    final xs = axes.map((p) => p.volume);
    final ys = axes.map((p) => p.reading);
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    final minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    double fraction(double v, double lo, double hi) {
      if (hi == lo) return .5;
      // Scaling first avoids overflow for large finite values.
      final scale = math.max(lo.abs(), hi.abs());
      return scale == 0 ? .5 : ((v / scale - lo / scale) / (hi / scale - lo / scale)).clamp(0.0, 1.0).toDouble();
    }
    final axis = Paint()..color = colors.outline..strokeWidth = 1;
    canvas.drawLine(rect.bottomLeft, rect.topLeft, axis);
    canvas.drawLine(rect.bottomLeft, rect.bottomRight, axis);
    final dot = Paint()..color = colors.primary;
    for (final p in points) {
      final center = Offset(rect.left + rect.width * fraction(p.volume, minX, maxX),
        rect.bottom - rect.height * fraction(p.reading, minY, maxY));
      canvas.drawCircle(center, 4, dot);
      if (identical(p, selectedPoint)) {
        canvas.drawCircle(center, 8, Paint()..color = colors.onSurface
          ..style = PaintingStyle.stroke..strokeWidth = 2);
      }
    }
    void label(double value, Offset offset, {bool alignEnd = false}) {
      final tp = TextPainter(text: TextSpan(text: languageCode == 'id' ? value.toStringAsPrecision(3).replaceFirst('.', ',') : value.toStringAsPrecision(3),
        style: TextStyle(color: colors.onSurface, fontSize: 10)),
        textDirection: TextDirection.ltr)..layout(maxWidth: 38);
      tp.paint(canvas, Offset(alignEnd ? offset.dx - tp.width : offset.dx, offset.dy));
    }
    label(minX, rect.bottomLeft + const Offset(0, 3));
    if (maxX != minX) label(maxX, rect.bottomRight + const Offset(0, 3), alignEnd: true);
    label(minY, Offset(rect.left - 4, rect.bottom - 10), alignEnd: true);
    if (maxY != minY) label(maxY, Offset(rect.left - 4, rect.top), alignEnd: true);
  }

  @override
  bool shouldRepaint(covariant _PointPainter oldDelegate) => true;
}
