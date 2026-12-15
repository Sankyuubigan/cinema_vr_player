import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/listenables.dart';
import '../../domain/repositories/player_repository.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import '../widgets/look_transform.dart';
import '../widgets/player_loading_overlay.dart';
import '../widgets/video_surface.dart';
import 'gaze_menu.dart';
import 'gaze_target.dart';

class _VrGeometry {
  final Size viewportSize;
  final double worldVideoW;
  final double worldVideoH;
  final double worldVideoY;
  final double worldMenuW;
  final double worldMenuH;
  final double worldMenuY;

  const _VrGeometry({
    required this.viewportSize,
    required this.worldVideoW,
    required this.worldVideoH,
    required this.worldVideoY,
    required this.worldMenuW,
    required this.worldMenuH,
    required this.worldMenuY,
  });

  factory _VrGeometry.compute(Size size, double aspectRatio) {
    final eyeW = size.width / 2;
    final eyeH = size.height;
    final ar = aspectRatio > 0 ? aspectRatio : 16 / 9;

    const depth = AppConstants.panoramaDepth;
    const persp = AppConstants.perspective;
    const w0 = 1.0 + depth * persp;

    // Fit the virtual video screen cleanly inside the upper portion of each eye.
    final maxScreenW = eyeW * 0.86;
    final maxScreenH = eyeH * 0.50;
    double screenVideoW = maxScreenW;
    double screenVideoH = screenVideoW / ar;
    if (screenVideoH > maxScreenH) {
      screenVideoH = maxScreenH;
      screenVideoW = screenVideoH * ar;
    }

    final screenVideoY = -eyeH * 0.11;
    final screenMenuW = math.min(eyeW * 0.90, 360.0);
    final screenMenuH = (eyeH * 0.30).clamp(98.0, 122.0);
    final screenGap = (eyeH * 0.03).clamp(10.0, 18.0);
    final screenMenuY =
        (screenVideoY + screenVideoH / 2) + screenGap + screenMenuH / 2;

    return _VrGeometry(
      viewportSize: size,
      worldVideoW: screenVideoW * w0,
      worldVideoH: screenVideoH * w0,
      worldVideoY: screenVideoY * w0,
      worldMenuW: screenMenuW * w0,
      worldMenuH: screenMenuH * w0,
      worldMenuY: screenMenuY * w0,
    );
  }
}

/// Split-screen (side-by-side) VR view for cardboard-style headsets.
class VrView extends StatefulWidget {
  final PlayerRepository repository;
  final PlayerCubit cubit;
  final GyroscopeController gyro;

  const VrView({
    super.key,
    required this.repository,
    required this.cubit,
    required this.gyro,
  });

  @override
  State<VrView> createState() => _VrViewState();
}

class _VrViewState extends State<VrView> {
  final ValueNotifier<double> _zoom = ValueNotifier(AppConstants.vrDefaultZoom);
  final ValueNotifier<GazeState> _gazeState =
      ValueNotifier(const GazeState(-1, 0.0));
  late final Timer _timer;

  _VrGeometry? _geometry;
  int _focused = -1;
  int _locked = -1;
  double _progress = 0.0;
  DateTime? _focusStart;

  @override
  void initState() {
    super.initState();
    widget.gyro.recenter();
    _timer = Timer.periodic(const Duration(milliseconds: 50), _tick);
  }

  void _tick(Timer _) {
    final geo = _geometry;
    if (!mounted || geo == null) return;

    final look = widget.gyro.look.value;
    final cyclopeanMenuMatrix = worldPlaneTransform(
      yaw: look.dx,
      pitch: look.dy,
      yOffset: geo.worldMenuY,
    );

    // Hit-test each button by projecting its exact 3D local center onto the
    // eye center where the reticle sits (0, 0).
    int hit = -1;
    double bestDist = AppConstants.gazeHitRadius;
    for (int i = 0; i < GazeMenu.targets.length; i++) {
      final local =
          GazeMenu.buttonLocalCenter(i, geo.worldMenuW, geo.worldMenuH);
      final projected =
          projectPlanePoint(cyclopeanMenuMatrix, local.dx, local.dy);
      if (projected == null) continue;
      final d = projected.distance;
      if (d <= bestDist) {
        bestDist = d;
        hit = i;
      }
    }

    if (hit != _locked) {
      _locked = -1;
    }

    final int focusedNow = (hit == _locked) ? -1 : hit;

    if (focusedNow != _focused) {
      _focused = focusedNow;
      _focusStart = focusedNow >= 0 ? DateTime.now() : null;
      _progress = 0.0;
    }

    if (_focused >= 0 && _focusStart != null) {
      final elapsed = DateTime.now().difference(_focusStart!).inMilliseconds;
      _progress = (elapsed / AppConstants.gazeDwellMs).clamp(0.0, 1.0);
      if (_progress >= 1.0) {
        final triggered = _focused;
        _locked = triggered;
        _focused = -1;
        _focusStart = null;
        _progress = 0.0;
        _fireAction(triggered);
      }
    }

    final nextState = GazeState(_focused, _progress);
    if (_gazeState.value != nextState) {
      _gazeState.value = nextState;
    }
  }

  void _fireAction(int index) {
    final action = GazeMenu.targets[index].action;
    final cubit = widget.cubit;
    final vol = cubit.state.status.volume;
    switch (action) {
      case GazeAction.seekBackward:
        cubit.seekBy(const Duration(seconds: -AppConstants.seekStepSeconds));
      case GazeAction.playPause:
        cubit.togglePlay();
      case GazeAction.seekForward:
        cubit.seekBy(const Duration(seconds: AppConstants.seekStepSeconds));
      case GazeAction.volumeUp:
        cubit.setVolume((vol + AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.volumeDown:
        cubit.setVolume((vol - AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.zoomIn:
        _zoom.value = (_zoom.value + AppConstants.vrZoomStep)
            .clamp(AppConstants.vrMinZoom, AppConstants.vrMaxZoom);
      case GazeAction.zoomOut:
        _zoom.value = (_zoom.value - AppConstants.vrZoomStep)
            .clamp(AppConstants.vrMinZoom, AppConstants.vrMaxZoom);
      case GazeAction.recenter:
        widget.gyro.recenter();
      case GazeAction.exit:
        cubit.toggleViewMode();
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _zoom.dispose();
    _gazeState.dispose();
    super.dispose();
  }

  Widget _buildEye(_VrGeometry geo, double aspectRatio, bool isLeft) {
    final size = geo.viewportSize;
    final eyeW = size.width / 2;
    final eyeH = size.height;
    final ipdShift = (isLeft ? 1.0 : -1.0) * AppConstants.ipdOffset;

    final videoChild = RepaintBoundary(
      child: SizedBox(
        width: geo.worldVideoW,
        height: geo.worldVideoH,
        child: VideoSurface(
          widget.repository.textureId,
          aspectRatio: aspectRatio,
        ),
      ),
    );

    final menuChild = RepaintBoundary(
      child: GazeMenu(
        cubit: widget.cubit,
        gazeListenable: _gazeState,
        width: geo.worldMenuW,
        height: geo.worldMenuH,
      ),
    );

    return Positioned(
      left: isLeft ? 0 : eyeW,
      top: 0,
      width: eyeW,
      height: eyeH,
      child: ClipRect(
        child: Stack(
          children: [
            // 1. Virtual cinema screen in upper 3D space.
            Center(
              child: OverflowBox(
                minWidth: 0,
                maxWidth: double.infinity,
                minHeight: 0,
                maxHeight: double.infinity,
                child: ValueListenableBuilder2<Offset, double>(
                  firstListenable: widget.gyro.look,
                  secondListenable: _zoom,
                  child: videoChild,
                  builder: (context, look, zoom, child) {
                    return Transform(
                      alignment: Alignment.center,
                      transform: worldPlaneTransform(
                        yaw: look.dx,
                        pitch: look.dy,
                        yOffset: geo.worldVideoY,
                        planeScale: zoom,
                        ipdShift: ipdShift,
                      ),
                      child: child,
                    );
                  },
                ),
              ),
            ),
            // 2. Virtual gaze console physically below the video screen.
            Center(
              child: OverflowBox(
                minWidth: 0,
                maxWidth: double.infinity,
                minHeight: 0,
                maxHeight: double.infinity,
                child: ValueListenableBuilder<Offset>(
                  valueListenable: widget.gyro.look,
                  child: menuChild,
                  builder: (context, look, child) {
                    return Transform(
                      alignment: Alignment.center,
                      transform: worldPlaneTransform(
                        yaw: look.dx,
                        pitch: look.dy,
                        yOffset: geo.worldMenuY,
                        ipdShift: ipdShift,
                      ),
                      child: child,
                    );
                  },
                ),
              ),
            ),
            // 3. Center gaze reticle.
            Center(
              child: ValueListenableBuilder<GazeState>(
                valueListenable: _gazeState,
                builder: (context, gaze, _) =>
                    _Reticle(active: gaze.focusedIndex >= 0),
              ),
            ),
            // 4. Honest opening/buffering/error indicator per eye.
            PlayerLoadingOverlay(
              cubit: widget.cubit,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: () => widget.cubit.toggleViewMode(),
      child: ColoredBox(
        color: Colors.black,
        child: BlocSelector<PlayerCubit, PlayerState, double>(
          bloc: widget.cubit,
          selector: (state) {
            final w = state.status.width;
            final h = state.status.height;
            if (w != null && h != null && w > 0 && h > 0) {
              return w / h;
            }
            return 16 / 9;
          },
          builder: (context, aspectRatio) {
            final geo = _VrGeometry.compute(size, aspectRatio);
            _geometry = geo;
            return Stack(
              children: [
                _buildEye(geo, aspectRatio, true),
                _buildEye(geo, aspectRatio, false),
                Positioned(
                  left: size.width / 2 - 1,
                  top: 0,
                  width: 2,
                  height: size.height,
                  child: const ColoredBox(color: Colors.black),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Reticle extends StatelessWidget {
  final bool active;

  const _Reticle({required this.active});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _ReticlePainter(active: active),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  final bool active;

  _ReticlePainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = active ? Colors.amberAccent : Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 2.5 : 1.8;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, active ? 9 : 7, paint);
    canvas.drawLine(Offset(c.dx - 11, c.dy), Offset(c.dx + 11, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - 11), Offset(c.dx, c.dy + 11), paint);
  }

  @override
  bool shouldRepaint(covariant _ReticlePainter oldDelegate) =>
      oldDelegate.active != active;
}