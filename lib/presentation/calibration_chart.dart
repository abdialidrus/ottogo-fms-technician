import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/work_session.dart';

/// Visualizes recorded points only; no interpolation or conversion algorithm.
class CalibrationChart extends StatelessWidget {
  const CalibrationChart({super.key, required this.points, required this.readingUnit});
  final List<CalibrationPoint> points;
  final String readingUnit;
  @override
  Widget build(BuildContext context) {
    final valid = points.where((p) => p.volume.isFinite && p.reading.isFinite).toList();
    if (valid.length < 2) return const Text('Tambahkan dua titik untuk melihat grafik.');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Nilai sensor (${readingUnit.isEmpty ? "satuan belum diisi" : readingUnit})'),
      const SizedBox(height: 8),
      Semantics(label: 'Grafik ${valid.length} titik pengukuran; nilai lengkap tersedia pada daftar.',
        child: LayoutBuilder(builder: (context, constraints) => SizedBox(
          height: constraints.maxWidth >= 560 ? 260 : 190, width: double.infinity,
          child: CustomPaint(painter: _PointPainter(valid, Theme.of(context).colorScheme))))),
      const Text('Volume (L) · titik pengukuran aktual, tanpa interpolasi'),
    ]);
  }
}

class _PointPainter extends CustomPainter {
  _PointPainter(this.points, this.colors);
  final List<CalibrationPoint> points;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 70 || size.height < 50) return;
    final rect = Rect.fromLTRB(38, 8, size.width - 12, size.height - 25);
    final xs = points.map((p) => p.volume);
    final ys = points.map((p) => p.reading);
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
      canvas.drawCircle(Offset(rect.left + rect.width * fraction(p.volume, minX, maxX),
        rect.bottom - rect.height * fraction(p.reading, minY, maxY)), 4, dot);
    }
    void label(double value, Offset offset, {bool alignEnd = false}) {
      final tp = TextPainter(text: TextSpan(text: value.toStringAsPrecision(3),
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
