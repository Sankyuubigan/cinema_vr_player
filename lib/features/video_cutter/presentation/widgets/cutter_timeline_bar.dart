import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/entities/cut_models.dart';

enum _DragTarget { none, playhead, markerA, markerB }

class CutterTimelineBar extends StatefulWidget {
  final int durationUs;
  final int playheadUs;
  final int markerAUs;
  final int markerBUs;
  final CutterMarkerKind activeMarker;
  final List<int> keyframesUs;
  final List<CutRange> cuts;
  final ValueChanged<CutterMarkerKind> onMarkerDragStart;
  final ValueChanged<int> onMarkerAChanged;
  final ValueChanged<int> onMarkerBChanged;
  final VoidCallback onMarkerDragEnd;
  final ValueChanged<int> onPlayheadChanged;

  const CutterTimelineBar({
    super.key,
    required this.durationUs,
    required this.playheadUs,
    required this.markerAUs,
    required this.markerBUs,
    required this.activeMarker,
    required this.keyframesUs,
    required this.cuts,
    required this.onMarkerDragStart,
    required this.onMarkerAChanged,
    required this.onMarkerBChanged,
    required this.onMarkerDragEnd,
    required this.onPlayheadChanged,
  });

  @override
  State<CutterTimelineBar> createState() => _CutterTimelineBarState();
}

class _CutterTimelineBarState extends State<CutterTimelineBar> {
  static const double _hPad = 24.0;
  static const double _handleWidth = 26.0;
  static const double _playheadRailBottom = 25.0;

  _DragTarget _dragTarget = _DragTarget.none;
  double _grabOffsetX = 0.0;

  double _trackWidth(double totalWidth) =>
      math.max(40.0, totalWidth - _hPad * 2);

  double _xForUs(int timeUs, double totalWidth) {
    if (widget.durationUs <= 0) return _hPad;
    final frac = (timeUs / widget.durationUs).clamp(0.0, 1.0);
    return _hPad + frac * _trackWidth(totalWidth);
  }

  int _usForX(double dx, double totalWidth) {
    if (widget.durationUs <= 0) return 0;
    final frac = ((dx - _hPad) / _trackWidth(totalWidth)).clamp(0.0, 1.0);
    return (frac * widget.durationUs).round();
  }

  void _handleTouchStart(Offset pos, double totalWidth) {
    final xA = _xForUs(widget.markerAUs, totalWidth);
    final xB = _xForUs(widget.markerBUs, totalWidth);

    if (pos.dy <= _playheadRailBottom) {
      _dragTarget = _DragTarget.playhead;
      _grabOffsetX = 0.0;
      widget.onPlayheadChanged(_usForX(pos.dx, totalWidth));
      return;
    }

    final handleACenter = xA - _handleWidth * 0.5;
    final handleBCenter = xB + _handleWidth * 0.5;
    final distA = (pos.dx - handleACenter).abs();
    final distB = (pos.dx - handleBCenter).abs();

    if (distA <= distB) {
      _dragTarget = _DragTarget.markerA;
      _grabOffsetX = distA <= 28.0 ? (xA - pos.dx) : 0.0;
      widget.onMarkerDragStart(CutterMarkerKind.a);
      widget.onMarkerAChanged(_usForX(pos.dx + _grabOffsetX, totalWidth));
    } else {
      _dragTarget = _DragTarget.markerB;
      _grabOffsetX = distB <= 28.0 ? (xB - pos.dx) : 0.0;
      widget.onMarkerDragStart(CutterMarkerKind.b);
      widget.onMarkerBChanged(_usForX(pos.dx + _grabOffsetX, totalWidth));
    }
  }

  void _handleTouchMove(Offset pos, double totalWidth) {
    final targetUs = _usForX(pos.dx + _grabOffsetX, totalWidth);
    switch (_dragTarget) {
      case _DragTarget.playhead:
        widget.onPlayheadChanged(targetUs);
      case _DragTarget.markerA:
        widget.onMarkerAChanged(targetUs);
      case _DragTarget.markerB:
        widget.onMarkerBChanged(targetUs);
      case _DragTarget.none:
        break;
    }
  }

  void _handleTouchEnd() {
    if (_dragTarget == _DragTarget.markerA ||
        _dragTarget == _DragTarget.markerB) {
      widget.onMarkerDragEnd();
    }
    _dragTarget = _DragTarget.none;
    _grabOffsetX = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            _handleTouchStart(d.localPosition, w);
            _handleTouchEnd();
          },
          onHorizontalDragStart: (d) => _handleTouchStart(d.localPosition, w),
          onHorizontalDragUpdate: (d) => _handleTouchMove(d.localPosition, w),
          onHorizontalDragEnd: (_) => _handleTouchEnd(),
          onHorizontalDragCancel: _handleTouchEnd,
          child: SizedBox(
            width: w,
            height: 68,
            child: CustomPaint(
              painter: _CutterTimelinePainter(
                durationUs: widget.durationUs,
                playheadUs: widget.playheadUs,
                markerAUs: widget.markerAUs,
                markerBUs: widget.markerBUs,
                activeMarker: widget.activeMarker,
                keyframesUs: widget.keyframesUs,
                cuts: widget.cuts,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CutterTimelinePainter extends CustomPainter {
  static const double _hPad = 24.0;
  static const double _handleWidth = 26.0;

  final int durationUs;
  final int playheadUs;
  final int markerAUs;
  final int markerBUs;
  final CutterMarkerKind activeMarker;
  final List<int> keyframesUs;
  final List<CutRange> cuts;

  const _CutterTimelinePainter({
    required this.durationUs,
    required this.playheadUs,
    required this.markerAUs,
    required this.markerBUs,
    required this.activeMarker,
    required this.keyframesUs,
    required this.cuts,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final trackW = math.max(40.0, size.width - _hPad * 2);
    double xAt(int us) {
      if (durationUs <= 0) return _hPad;
      return _hPad + (us / durationUs).clamp(0.0, 1.0) * trackW;
    }

    const double barTop = 21.0;
    const double barHeight = 16.0;
    const double barBottom = barTop + barHeight;
    final barRect = Rect.fromLTWH(_hPad, barTop, trackW, barHeight);

    canvas.drawRRect(
      RRect.fromRectAndRadius(barRect, const Radius.circular(5)),
      Paint()..color = const Color(0xFF233547),
    );

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(barRect, const Radius.circular(5)),
    );

    final cutFill = Paint()..color = const Color(0xFFD9383A);
    final cutHatch = Paint()
      ..color = Colors.black.withOpacity(0.28)
      ..strokeWidth = 1.5;

    for (final c in cuts) {
      final left = xAt(c.startUs);
      final right = xAt(c.endUs);
      if (right <= left) continue;
      final r = Rect.fromLTRB(left, barTop, right, barBottom);
      canvas.drawRect(r, cutFill);
      for (double sx = left - barHeight; sx < right; sx += 7.0) {
        canvas.drawLine(
          Offset(sx, barBottom),
          Offset(sx + barHeight, barTop),
          cutHatch,
        );
      }
    }

    final xA = xAt(markerAUs);
    final xB = xAt(markerBUs);
    if (xB > xA) {
      final selRect = Rect.fromLTRB(xA, barTop, xB, barBottom);
      canvas.drawRect(
        selRect,
        Paint()..color = Colors.amber.withOpacity(0.36),
      );
      canvas.drawRect(
        selRect,
        Paint()
          ..color = Colors.amberAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    if (keyframesUs.isNotEmpty && durationUs > 0) {
      final stride = math.max(1, (keyframesUs.length / 140).ceil());
      final tickPaint = Paint()
        ..color = Colors.white.withOpacity(0.30)
        ..strokeWidth = 1.0;
      for (int i = 0; i < keyframesUs.length; i += stride) {
        final kx = xAt(keyframesUs[i]);
        canvas.drawLine(
          Offset(kx, barBottom - 4),
          Offset(kx, barBottom),
          tickPaint,
        );
      }
    }
    canvas.restore();

    canvas.drawRRect(
      RRect.fromRectAndRadius(barRect, const Radius.circular(5)),
      Paint()
        ..color = Colors.white24
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    _drawMarkerHandle(
      canvas: canvas,
      x: xA,
      barTop: barTop,
      barBottom: barBottom,
      bottomY: size.height - 2,
      label: 'A',
      color: const Color(0xFF00D2FF),
      alignLeft: true,
      isActive: activeMarker == CutterMarkerKind.a,
    );
    _drawMarkerHandle(
      canvas: canvas,
      x: xB,
      barTop: barTop,
      barBottom: barBottom,
      bottomY: size.height - 2,
      label: 'Б',
      color: const Color(0xFFFF7A2F),
      alignLeft: false,
      isActive: activeMarker == CutterMarkerKind.b,
    );

    final px = xAt(playheadUs);
    canvas.drawLine(
      Offset(px, 12),
      Offset(px, barBottom + 2),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.0,
    );
    final knob = Path()
      ..moveTo(px - 6, 4)
      ..lineTo(px + 6, 4)
      ..lineTo(px + 6, 11)
      ..lineTo(px, 17)
      ..lineTo(px - 6, 11)
      ..close();
    canvas.drawPath(knob, Paint()..color = Colors.white);
    canvas.drawPath(
      knob,
      Paint()
        ..color = Colors.black87
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  void _drawMarkerHandle({
    required Canvas canvas,
    required double x,
    required double barTop,
    required double barBottom,
    required double bottomY,
    required String label,
    required Color color,
    required bool alignLeft,
    required bool isActive,
  }) {
    canvas.drawLine(
      Offset(x, barTop - 2),
      Offset(x, barBottom + 4),
      Paint()
        ..color = color
        ..strokeWidth = isActive ? 2.6 : 2.0,
    );

    final pillLeft = alignLeft ? (x - _handleWidth) : x;
    final pillRect = RRect.fromRectAndCorners(
      Rect.fromLTRB(pillLeft, barBottom + 3, pillLeft + _handleWidth, bottomY),
      topLeft: alignLeft ? const Radius.circular(6) : Radius.zero,
      bottomLeft: const Radius.circular(6),
      topRight: alignLeft ? Radius.zero : const Radius.circular(6),
      bottomRight: const Radius.circular(6),
    );

    canvas.drawRRect(pillRect, Paint()..color = color);
    if (isActive) {
      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 12,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        pillRect.left + (pillRect.width - tp.width) * 0.5,
        pillRect.top + (pillRect.height - tp.height) * 0.5,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _CutterTimelinePainter oldDelegate) =>
      oldDelegate.durationUs != durationUs ||
      oldDelegate.playheadUs != playheadUs ||
      oldDelegate.markerAUs != markerAUs ||
      oldDelegate.markerBUs != markerBUs ||
      oldDelegate.activeMarker != activeMarker ||
      oldDelegate.keyframesUs != keyframesUs ||
      !CutRange.listEquals(oldDelegate.cuts, cuts);
}