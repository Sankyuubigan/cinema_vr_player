import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../../player/presentation/cinema/gyroscope_controller.dart';
import '../../../player/presentation/widgets/look_transform.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../cubit/vr_calibration_cubit.dart';

/// Live split-screen VR Test Room (mirrors Sites in VR `TEST-2` / `Test Room`)
/// using the active calibrated optics and gyroscope head-tracking.
class VrTestRoomScreen extends StatefulWidget {
  const VrTestRoomScreen({super.key});

  @override
  State<VrTestRoomScreen> createState() => _VrTestRoomScreenState();
}

class _VrTestRoomScreenState extends State<VrTestRoomScreen> {
  late final VrCalibrationCubit _cubit;
  late final GyroscopeController _gyro;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _cubit = sl<VrCalibrationCubit>();
    _gyro = GyroscopeController()..start();
  }

  @override
  void dispose() {
    _gyro.dispose();
    _cubit.flushPendingSave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
        bloc: _cubit,
        builder: (context, state) {
          final profile = state.activeProfile;
          final metrics = state.screenMetrics.resolveForContext(size, dpr);
          final geo = VrOpticsGeometry.compute(size, 16 / 9, profile, metrics);

          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _gyro.recenter,
            onDoubleTap: () => setState(() => _showControls = !_showControls),
            child: Stack(
              children: [
                _buildEye(geo, profile, true),
                _buildEye(geo, profile, false),
                if (profile.showCenterDivider)
                  Positioned(
                    left: size.width * 0.5 - 1,
                    top: 0,
                    width: 2,
                    height: size.height,
                    child: const ColoredBox(color: Colors.white24),
                  ),
                Positioned(
                  top: 8,
                  left: 12,
                  child: SafeArea(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        tooltip: 'Выйти из тест-комнаты',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
                if (_showControls)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 10,
                    child: SafeArea(
                      top: false,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.84),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Линзы: ${profile.lensSeparationMm.toStringAsFixed(1)} мм',
                                style: const TextStyle(fontSize: 12),
                              ),
                              IconButton(
                                icon: const Icon(Icons.remove, size: 18),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _cubit.updateActiveParams(
                                  (p) => p.copyWith(
                                    lensSeparationMm:
                                        (p.lensSeparationMm - 0.5)
                                            .clamp(45.0, 80.0),
                                  ),
                                  immediateSave: true,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add, size: 18),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _cubit.updateActiveParams(
                                  (p) => p.copyWith(
                                    lensSeparationMm:
                                        (p.lensSeparationMm + 0.5)
                                            .clamp(45.0, 80.0),
                                  ),
                                  immediateSave: true,
                                ),
                              ),
                              TextButton.icon(
                                icon: const Icon(
                                  Icons.center_focus_strong,
                                  size: 16,
                                ),
                                label: const Text('Центр'),
                                onPressed: _gyro.recenter,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildEye(
    VrOpticsGeometry geo,
    VrViewerProfile profile,
    bool isLeft,
  ) {
    final eyeW = geo.viewportSize.width * 0.5;
    final eyeH = geo.viewportSize.height;
    final lensOffsetX = isLeft ? geo.lensOffsetX : -geo.lensOffsetX;
    final lensOffsetY = geo.lensOffsetY;
    final convergenceShift =
        isLeft ? geo.convergenceShift : -geo.convergenceShift;

    return Positioned(
      left: isLeft ? 0 : eyeW,
      top: 0,
      width: eyeW,
      height: eyeH,
      child: ClipRect(
        child: Transform.translate(
          offset: Offset(lensOffsetX, lensOffsetY),
          child: Center(
            child: OverflowBox(
              minWidth: 0,
              maxWidth: double.infinity,
              minHeight: 0,
              maxHeight: double.infinity,
              child: ValueListenableBuilder<Offset>(
                valueListenable: _gyro.look,
                builder: (context, look, child) {
                  return Transform(
                    alignment: Alignment.center,
                    transform: worldPlaneTransform(
                      yaw: look.dx,
                      pitch: look.dy,
                      yOffset: geo.worldVideoY,
                      ipdShift: convergenceShift,
                    ),
                    child: child,
                  );
                },
                child: SizedBox(
                  width: geo.worldVideoW,
                  height: geo.worldVideoH,
                  child: CustomPaint(
                    painter: _TestRoomPanelPainter(profile: profile),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TestRoomPanelPainter extends CustomPainter {
  final VrViewerProfile profile;

  const _TestRoomPanelPainter({required this.profile});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = const Color(0xFF101824));

    final gridPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    const cols = 10;
    const rows = 6;
    for (int i = 0; i <= cols; i++) {
      final x = size.width * (i / cols);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (int j = 0; j <= rows; j++) {
      final y = size.height * (j / rows);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    canvas.drawRect(
      rect.deflate(2),
      Paint()
        ..color = Colors.amberAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      26,
      Paint()
        ..color = Colors.cyanAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(c, 5, Paint()..color = Colors.amberAccent);

    final tp = TextPainter(
      text: TextSpan(
        text: '${profile.name}\n'
            'Линзы ${profile.lensSeparationMm.toStringAsFixed(1)} мм • '
            'FOV ${profile.fovDeg.round()}°',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 24);
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy + 38));
  }

  @override
  bool shouldRepaint(covariant _TestRoomPanelPainter oldDelegate) =>
      oldDelegate.profile != profile;
}