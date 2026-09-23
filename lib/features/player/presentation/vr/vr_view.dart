import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/listenables.dart';
import '../../domain/repositories/player_repository.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import '../widgets/video_surface.dart';
import 'gaze_menu.dart';
import 'gaze_target.dart';

/// Split-screen (side-by-side) VR view for cardboard-style headsets.
/// Rendered correctly with duplicate viewports for each eye to prevent split-screen overlap bugs.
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
  final ValueNotifier<double> _zoom = ValueNotifier(AppConstants.defaultPlaneScale);
  late final Timer _timer;

  int _focused = -1;
  int _locked = -1;
  double _progress = 0.0;
  DateTime? _focusStart;
  bool _seekActive = false;
  double _seekFraction = 0.5;

  // Single truth source for gaze state so both eyes perfectly sync visual changes.
  final ValueNotifier<GazeState> _gazeState = ValueNotifier(const GazeState(-1, 0.0, false, 0.5));

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 50), _tick);
  }

  void _tick(Timer _) {
    if (!mounted) return;
    final look = widget.gyro.look.value;

    const double lookDownThreshold = 0.08;
    final bool lookingDown = look.dy > lookDownThreshold;

    int focusedNow = -1;
    if (lookingDown) {
      const double halfYaw = 0.5;
      final double t = ((look.dx + halfYaw) / (2 * halfYaw)).clamp(0.0, 1.0);
      focusedNow = (t * (GazeMenu.targets.length - 1)).round();
    }

    if (focusedNow == _locked) focusedNow = -1;

    _seekActive = lookingDown && focusedNow < 0;
    if (_seekActive) {
      _seekFraction = (0.5 + look.dx / (2 * AppConstants.maxLookYaw)).clamp(0.0, 1.0);
      final s = widget.cubit.state.status;
      if (s.duration.inSeconds > 0) {
        widget.cubit.seek(Duration(seconds: (_seekFraction * s.duration.inSeconds).toInt()));
      }
    }

    if (focusedNow != _focused) {
      if (_focused == -1) _locked = -1;
      _focused = focusedNow;
      _focusStart = focusedNow >= 0 ? DateTime.now() : null;
      _progress = 0.0;
    }

    if (_focused >= 0) {
      final elapsed = DateTime.now().difference(_focusStart!).inMilliseconds;
      _progress = (elapsed / AppConstants.gazeDwellMs).clamp(0.0, 1.0);
      if (_progress >= 1.0) {
        _fireAction(_focused);
        _locked = _focused;
        _focused = -1;
        _focusStart = null;
        _progress = 0.0;
      }
    }

    _gazeState.value = GazeState(_focused, _progress, _seekActive, _seekFraction);
  }

  void _fireAction(int index) {
    final action = GazeMenu.targets[index].action;
    final cubit = widget.cubit;
    final vol = cubit.state.status.volume;
    if (action == GazeAction.playPause) {
      cubit.togglePlay();
    } else if (action == GazeAction.volumeUp) {
      cubit.setVolume((vol + AppConstants.volumeStep).clamp(0.0, 1.0));
    } else if (action == GazeAction.volumeDown) {
      cubit.setVolume((vol - AppConstants.volumeStep).clamp(0.0, 1.0));
    } else if (action == GazeAction.exit) {
      cubit.toggleViewMode();
    } else if (action == GazeAction.recenter) {
      widget.gyro.recenter();
    } else if (action == GazeAction.zoomIn) {
      _zoom.value = (_zoom.value + AppConstants.zoomStep)
          .clamp(AppConstants.minPlaneScale, AppConstants.maxPlaneScale);
    } else if (action == GazeAction.zoomOut) {
      _zoom.value = (_zoom.value - AppConstants.zoomStep)
          .clamp(AppConstants.minPlaneScale, AppConstants.maxPlaneScale);
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _zoom.dispose();
    _gazeState.dispose();
    super.dispose();
  }

  Widget _buildEye(BuildContext context, Size size, Offset look, double zoom, GazeState gaze, bool isLeft) {
    final ipdSign = isLeft ? 1.0 : -1.0;

    final videoMatrix = Matrix4.identity()
      ..setEntry(3, 2, AppConstants.perspective)
      ..translate(ipdSign * AppConstants.ipdOffset, 0.0, 0.0)
      ..rotateX(-look.dy)
      ..rotateY(-look.dx)
      ..translate(0.0, 0.0, -AppConstants.panoramaDepth)
      ..scale(zoom, zoom, 1.0);

    final double menuYOffset = 150.0 / (1.0 + AppConstants.panoramaDepth * AppConstants.perspective * look.dy);
    final menuMatrix = Matrix4.identity()
      ..setEntry(3, 2, AppConstants.perspective)
      ..translate(ipdSign * AppConstants.ipdOffset, 0.0, 0.0)
      ..rotateX(-look.dy)
      ..rotateY(-look.dx)
      ..translate(0.0, menuYOffset, -AppConstants.panoramaDepth);

    return Positioned(
      left: isLeft ? 0 : size.width / 2,
      top: 0,
      width: size.width / 2,
      height: size.height,
      child: ClipRect(
        child: Stack(
          children: [
            // Video rendered correctly in the eye's specific viewport
            OverflowBox(
              minWidth: size.width,
              maxWidth: size.width,
              minHeight: size.height,
              maxHeight: size.height,
              alignment: Alignment.center,
              child: Transform(
                alignment: Alignment.center,
                transform: videoMatrix,
                child: VideoSurface(widget.repository.textureId),
              ),
            ),
            // Menu
            OverflowBox(
              minWidth: size.width,
              maxWidth: size.width,
              minHeight: size.height,
              maxHeight: size.height,
              alignment: Alignment.center,
              child: Transform(
                alignment: Alignment.center,
                transform: menuMatrix,
                child: GazeMenu(
                  cubit: widget.cubit,
                  gaze: gaze,
                ),
              ),
            ),
            // Reticle properly positioned in the center of the viewport
            const Center(child: _Reticle()),
            // Progress properly centered
            Center(child: _ProgressOverlay(cubit: widget.cubit)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return ValueListenableBuilder2<Offset, double>(
      firstListenable: widget.gyro.look,
      secondListenable: _zoom,
      builder: (context, look, zoom, _) {
        return ValueListenableBuilder<GazeState>(
          valueListenable: _gazeState,
          builder: (context, gaze, _) {
            return Stack(
              children: [
                _buildEye(context, size, look, zoom, gaze, true),
                _buildEye(context, size, look, zoom, gaze, false),
                // Fixed Divider
                Positioned(
                  left: size.width / 2 - 1,
                  top: 0,
                  width: 2,
                  height: size.height,
                  child: Container(color: Colors.black),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ProgressOverlay extends StatelessWidget {
  final PlayerCubit cubit;

  const _ProgressOverlay({required this.cubit});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        final s = state.status;
        if (!s.isOpening && !s.isBuffering) return const SizedBox.shrink();
        final text = s.isOpening ? 'Открытие видео…' : 'Буферизация…';
        return Container(
          color: Colors.black54,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(text, style: const TextStyle(color: Colors.white)),
            ],
          ),
        );
      },
    );
  }
}

class _Reticle extends StatelessWidget {
  const _Reticle();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _ReticlePainter(),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.amber
      ..strokeWidth = 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, 8, paint);
    canvas.drawLine(Offset(c.dx - 12, c.dy), Offset(c.dx + 12, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - 12), Offset(c.dx, c.dy + 12), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}