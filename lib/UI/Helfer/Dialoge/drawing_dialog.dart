import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../../Daten/language/locales.dart';

/// Zeichenfläche als Dialog.
///
/// Ohne [backgroundBytes] ist die Fläche weiß ("Zeichnung"); mit
/// Hintergrundbild kann darauf gemalt werden ("Bild markieren"). Beim
/// Bestätigen wird die Fläche als PNG zurückgegeben (`Navigator.pop`).
class DrawingDialog extends StatefulWidget {
  final Uint8List? backgroundBytes;

  const DrawingDialog({super.key, this.backgroundBytes});

  @override
  State<DrawingDialog> createState() => _DrawingDialogState();
}

class _DrawingDialogState extends State<DrawingDialog> {
  /// Schlüssel der Fläche, die als Bild exportiert wird.
  final _boundaryKey = GlobalKey();

  /// Gezeichnete Punkte; `null` trennt einzelne Striche.
  final List<Offset?> _points = [];
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final boundary =
          _boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted || data == null) return;
      Navigator.pop(context, data.buffer.asUint8List());
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('drawing_export_failed', {'e': '$e'}))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('drawing')),
    content: SizedBox(
      width: 360,
      height: 360,
      child: RepaintBoundary(
        key: _boundaryKey,
        child: GestureDetector(
          onPanStart: (details) =>
              setState(() => _points.add(details.localPosition)),
          onPanUpdate: (details) =>
              setState(() => _points.add(details.localPosition)),
          onPanEnd: (_) => setState(() => _points.add(null)),
          child: CustomPaint(
            foregroundPainter: _DrawingPainter(List.of(_points)),
            child: widget.backgroundBytes == null
                ? const ColoredBox(
                    color: Colors.white,
                    child: SizedBox.expand(),
                  )
                : Image.memory(
                    widget.backgroundBytes!,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => setState(_points.clear),
        child: Text(tr('clear')),
      ),
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: Text(tr('cancel')),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? tr('saving') : tr('attach')),
      ),
    ],
  );
}

/// Zeichnet die Striche als Linien; einzelne Punkte als kleiner Kreis.
class _DrawingPainter extends CustomPainter {
  final List<Offset?> points;

  const _DrawingPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < points.length - 1; index++) {
      final start = points[index];
      final end = points[index + 1];
      if (start != null && end != null) {
        canvas.drawLine(start, end, paint);
      } else if (start != null) {
        canvas.drawCircle(start, paint.strokeWidth / 2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DrawingPainter oldDelegate) => true;
}
