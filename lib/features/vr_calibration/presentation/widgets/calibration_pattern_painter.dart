import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';

/// Renders split-screen calibration test patterns matching Sites in VR's
/// calibration editor (`frag_07_calibration_editor.as`) centered on each eye's
/// physical optical axis.
class CalibrationPatternPainter extends CustomPainter {
  final VrCalibrationParam param;
  final VrViewerProfile profile;
  final VrOpticsGeometry geometry;

  const CalibrationPatternPainter({
    required this.param,
    required this.profile,
    required this.geometry,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final eyeW = size.width * 0.5;
    final eyeH = size.height;

    _paintEye(canvas, Rect.fromLTWH(0, 0, eyeW, eyeH), true);
    _paintEye(canvas, Rect.fromLTWH(eyeW, 0, eyeW, eyeH), false);

    if (profile.showCenterDivider) {
      final divider = Paint()
        ..color = Colors.white38
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(eyeW, 0),
        Offset(eyeW, eyeH),
        divider,
      );
    }
  }

  void _paintEye(Canvas canvas, Rect bounds, bool isLeft) {
    canvas.save();
    canvas.clipRect(bounds);

    final bgColor =
        param == VrCalibrationParam.fieldOfView ? Colors.white : Colors.black;
    canvas.drawRect(bounds, Paint()..color = bgColor);

    final lensOffsetX = isLeft ? geometry.lensOffsetX : -geometry.lensOffsetX;
    final convShift = isLeft
        ? geometry.convergenceShift
        : -geometry.convergenceShift;
    final center = Offset(
      bounds.center.dx + lensOffsetX +
          (param == VrCalibrationParam.eyeSeparation ? convShift : 0.0),
      bounds.center.dy + geometry.lensOffsetY,
    );

    switch (param) {
      case VrCalibrationParam.lensSeparation:
        _drawConcentricRings(canvas, bounds, center);
      case VrCalibrationParam.eyeSeparation:
        _drawConcentricSquares(canvas, bounds, center);
      case VrCalibrationParam.verticalCenter:
        _drawConcentricRings(canvas, bounds, center);
        _drawVerticalCenterGuide(canvas, bounds, center);
      case VrCalibrationParam.screenToLens:
      case VrCalibrationParam.fieldOfView:
        _drawDegreeRings(
          canvas,
          bounds,
          center,
          lightBg: param == VrCalibrationParam.fieldOfView,
        );
      case VrCalibrationParam.innerDistortion:
      case VrCalibrationParam.outerDistortion:
        _drawDistortionGrid(canvas, bounds, center);
      case VrCalibrationParam.chromaticAberration:
        _drawChromaticGrid(canvas, bounds, center);
      case VrCalibrationParam.screenSize:
        _drawConcentricRings(canvas, bounds, center);
    }

    canvas.restore();
  }

  void _drawConcentricRings(Canvas canvas, Rect bounds, Offset center) {
    final maxR = math.max(bounds.width, bounds.height) * 0.72;
    const step = 18.0;
    final rings = (maxR / step).ceil();
    for (int i = rings; i >= 1; i--) {
      final r = i * step;
      final isWhite = i.isOdd;
      canvas.drawCircle(
        center,
        r,
        Paint()..color = isWhite ? Colors.white : Colors.black,
      );
    }
    _drawCrosshair(canvas, center, Colors.amberAccent);
  }

  void _drawConcentricSquares(Canvas canvas, Rect bounds, Offset center) {
    final maxHalf = math.max(bounds.width, bounds.height) * 0.65;
    const step = 18.0;
    final count = (maxHalf / step).ceil();
    for (int i = count; i >= 1; i--) {
      final half = i * step;
      canvas.drawRect(
        Rect.fromCenter(center: center, width: half * 2, height: half * 2),
        Paint()..color = i.isOdd ? Colors.white : Colors.black,
      );
    }
    _drawCrosshair(canvas, center, Colors.cyanAccent);
  }

  void _drawVerticalCenterGuide(Canvas canvas, Rect bounds, Offset center) {
    canvas.drawRect(
      Rect.fromLTWH(bounds.left, center.dy - 6, bounds.width, 12),
      Paint()..color = Colors.amberAccent,
    );
    canvas.drawCircle(center, 16, Paint()..color = Colors.black);
    _drawCrosshair(canvas, center, Colors.amberAccent);
  }

  void _drawDegreeRings(
    Canvas canvas,
    Rect bounds,
    Offset center, {
    required bool lightBg,
  }) {
    final maxR = math.sqrt(
      bounds.width * bounds.width + bounds.height * bounds.height,
    );
    final ringColor = lightBg ? const Color(0xFF202060) : Colors.white;
    final labelColor = lightBg ? const Color(0xFF4040C0) : Colors.white;

    for (int deg = 25; deg < 180; deg += 10) {
      final r = profile.screenToLensMm *
          geometry.dpPerMm *
          math.tan((deg * math.pi) / 360.0);
      if (r <= 4 || r > maxR) continue;

      final isMajor = deg % 20 == 5 || (deg - 30) % 20 == 0;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = isMajor ? 2.0 : 0.8,
      );

      if (deg >= 30 && (deg - 30) % 20 == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: '$deg°',
            style: TextStyle(
              color: labelColor,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              backgroundColor: lightBg ? Colors.white : Colors.black,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy + r - 7));
      }
    }

    if (param == VrCalibrationParam.fieldOfView) {
      final activeR = profile.screenToLensMm *
          geometry.dpPerMm *
          math.tan((profile.fovDeg * math.pi) / 360.0);
      canvas.drawCircle(
        center,
        activeR,
        Paint()
          ..color = Colors.amber
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      );
    }

    _drawCrosshair(canvas, center, Colors.redAccent);
  }

  void _drawDistortionGrid(Canvas canvas, Rect bounds, Offset center) {
    final half = math.min(bounds.width, bounds.height) * 0.44;
    const step = 22.0;
    final normR = math.max(half, 60.0);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    for (double x = -half; x <= half + 0.1; x += step) {
      final path = Path();
      bool started = false;
      for (double y = -half; y <= half + 0.1; y += 8.0) {
        final p = _warpPoint(
          Offset(center.dx + x, center.dy + y),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
        );
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path, paint);
    }

    for (double y = -half; y <= half + 0.1; y += step) {
      final path = Path();
      bool started = false;
      for (double x = -half; x <= half + 0.1; x += 8.0) {
        final p = _warpPoint(
          Offset(center.dx + x, center.dy + y),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
        );
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path, paint);
    }

    _drawCrosshair(canvas, center, Colors.amberAccent);
  }

  void _drawChromaticGrid(Canvas canvas, Rect bounds, Offset center) {
    final half = math.min(bounds.width, bounds.height) * 0.42;
    const step = 28.0;
    final normR = math.max(half, 60.0);

    void drawChannel(Color color, double scale) {
      final paint = Paint()
        ..color = color
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2;

      for (double r = step; r <= half; r += step) {
        final tl = _warpPoint(
          Offset(center.dx - r, center.dy - r),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
          channelScale: scale,
        );
        final tr = _warpPoint(
          Offset(center.dx + r, center.dy - r),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
          channelScale: scale,
        );
        final br = _warpPoint(
          Offset(center.dx + r, center.dy + r),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
          channelScale: scale,
        );
        final bl = _warpPoint(
          Offset(center.dx - r, center.dy + r),
          center,
          normR,
          profile.innerDistortion,
          profile.outerDistortion,
          profile.edgeDistortion,
          channelScale: scale,
        );
        final path = Path()
          ..moveTo(tl.dx, tl.dy)
          ..lineTo(tr.dx, tr.dy)
          ..lineTo(br.dx, br.dy)
          ..lineTo(bl.dx, bl.dy)
          ..close();
        canvas.drawPath(path, paint);
      }
    }

    drawChannel(const Color(0xFFFF0000), profile.chromaRed);
    drawChannel(const Color(0xFF00FF00), 1.0);
    drawChannel(const Color(0xFF0000FF), profile.chromaBlue);
  }

  Offset _warpPoint(
    Offset p,
    Offset center,
    double normRadius,
    double k1,
    double k2,
    double k3, {
    double channelScale = 1.0,
  }) {
    final dx = (p.dx - center.dx) * channelScale;
    final dy = (p.dy - center.dy) * channelScale;
    if (k1.abs() < 1e-4 && k2.abs() < 1e-4 && k3.abs() < 1e-4) {
      return Offset(center.dx + dx, center.dy + dy);
    }
    final r2 = (dx * dx + dy * dy) / (normRadius * normRadius);
    final poly = 1.0 + k1 * r2 + k2 * r2 * r2 + k3 * r2 * r2 * r2;
    final factor = 1.0 / poly.clamp(0.25, 8.0);
    return Offset(center.dx + dx * factor, center.dy + dy * factor);
  }

  void _drawCrosshair(Canvas canvas, Offset center, Color color) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(center.dx - 10, center.dy),
      Offset(center.dx + 10, center.dy),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 10),
      Offset(center.dx, center.dy + 10),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CalibrationPatternPainter oldDelegate) =>
      oldDelegate.param != param ||
      oldDelegate.profile != profile ||
      oldDelegate.geometry.lensOffsetX != geometry.lensOffsetX ||
      oldDelegate.geometry.lensOffsetY != geometry.lensOffsetY ||
      oldDelegate.geometry.convergenceShift != geometry.convergenceShift;
}