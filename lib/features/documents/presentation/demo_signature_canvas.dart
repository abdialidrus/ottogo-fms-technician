import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../domain/demo_handover.dart';

/// Local scratch gesture buffer, not authoritative signing state. Never writes
/// bytes or accepts signer identity. Caller binds result to the reviewed draft.
Future<DemoStrokeSample?> showDemoStrokeCanvas(BuildContext context) =>
    showDialog<DemoStrokeSample>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CanvasDialog(),
    );

class _CanvasDialog extends StatefulWidget {
  const _CanvasDialog();
  @override
  State<_CanvasDialog> createState() => _CanvasDialogState();
}

class _CanvasDialogState extends State<_CanvasDialog> {
  final _strokes = <List<DemoPoint>>[];
  int _count = 0;
  bool _drawing = false;
  int? _pointer;

  void _append(Offset point, Size size) {
    if (!_drawing || _count >= 2048 || size.width <= 0 || size.height <= 0) return;
    final x = (point.dx / size.width * 1000).clamp(0, 1000).round();
    final y = (point.dy / size.height * 1000).clamp(0, 1000).round();
    final stroke = _strokes.last;
    if (stroke.isNotEmpty && stroke.last == (x, y)) return;
    setState(() { stroke.add((x,y)); _count++; });
  }

  void _end(PointerEvent event) {
    if (_pointer != event.pointer) return;
    setState(() { _drawing = false; _pointer = null; });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final sample = DemoStrokeSample(_strokes);
    return AlertDialog(
      scrollable: true,
      title: Text(strings.handoverCanvasTitle),
      content: SizedBox(width: 480, child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(strings.handoverCanvasNotice),
          const SizedBox(height: 12),
          AspectRatio(aspectRatio: 1.6, child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              return Semantics(
                container: true,
                label: strings.handoverCanvasTitle,
                hint: strings.handoverCanvasNotice,
                child: RawGestureDetector(
                gestures: <Type, GestureRecognizerFactory>{
                  EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new, (_) {},
                  ),
                },
                child: Listener(
                key: const ValueKey('demo-stroke-pad'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  if (_pointer != null || _strokes.length >= 32 || _count >= 2048) return;
                  setState(() {
                    _pointer = event.pointer;
                    _drawing = true;
                    _strokes.add([]);
                  });
                  _append(event.localPosition, size);
                },
                onPointerMove: (event) {
                  if (event.pointer == _pointer) _append(event.localPosition, size);
                },
                onPointerUp: _end,
                onPointerCancel: (event) {
                  if (event.pointer != _pointer) return;
                  setState(() {
                    _count -= _strokes.removeLast().length;
                    _pointer = null;
                    _drawing = false;
                  });
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.white,
                    border: Border.all(color: Colors.black54)),
                  child: CustomPaint(painter: _StrokePainter(sample)),
                ),
              )));
            },
          )),
          TextButton(onPressed: _drawing || _strokes.isEmpty ? null : () {
            setState(() { _strokes.clear(); _count = 0; });
          }, child: Text(strings.handoverClearCanvas)),
        ],
      )),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(strings.cancel)),
        FilledButton(onPressed: _drawing || !sample.valid ? null :
          () => Navigator.of(context).pop(sample), child: Text(strings.handoverSaveCapture)),
      ],
    );
  }
}

class _StrokePainter extends CustomPainter {
  const _StrokePainter(this.sample);
  final DemoStrokeSample sample;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = Colors.black..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final stroke in sample.strokes) {
      if (stroke.length < 2) continue;
      final path = Path();
      for (final (index, point) in stroke.indexed) {
        final x = point.$1 / 1000 * size.width;
        final y = point.$2 / 1000 * size.height;
        if (index == 0) { path.moveTo(x,y); } else { path.lineTo(x,y); }
      }
      canvas.drawPath(path, ink);
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(_StrokePainter oldDelegate) => !identical(oldDelegate.sample, sample);
}
