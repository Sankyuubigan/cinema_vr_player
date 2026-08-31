import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import 'gaze_target.dart';

/// Gaze-and-dwell HUD for VR mode. Targets are arranged on a ring around the
/// screen centre; as the head rotates the whole ring shifts (world-anchored),
/// so the target the user is looking at drifts under the centre reticle.
/// Holding the gaze on a target for [AppConstants.gazeDwellMs] fires its action.
///
/// A seek bar at the bottom is controlled by gaze while looking downward:
/// horizontal head rotation scrubs the playhead immediately.
class GazeMenu extends StatefulWidget {
  final GyroscopeController gyro;
  final PlayerCubit cubit;

  const GazeMenu({super.key, required this.gyro, required this.cubit});

  @override
  State<GazeMenu> createState() => _GazeMenuState();
}

class _GazeMenuState extends State<GazeMenu> {
  static const List<GazeTarget> _targets = [
    GazeTarget(
        action: GazeAction.playPause,
        icon: Icons.play_arrow,
        label: 'Play',
        dir: Offset(0, -1)),
    GazeTarget(
        action: GazeAction.volumeUp,
        icon: Icons.volume_up,
        label: 'Vol +',
        dir: Offset(1, -0.35)),
    GazeTarget(
        action: GazeAction.volumeDown,
        icon: Icons.volume_down,
        label: 'Vol -',
        dir: Offset(-1, -0.35)),
    GazeTarget(
        action: GazeAction.recenter,
        icon: Icons.center_focus_strong,
        label: 'Center',
        dir: Offset(-1, 0.6)),
    GazeTarget(
        action: GazeAction.exit,
        icon: Icons.exit_to_app,
        label: 'Тач',
        dir: Offset(1, 0.6)),
  ];

  int _focused = -1;
  int _locked = -1;
  double _progress = 0.0;
  DateTime? _focusStart;
  Timer? _timer;

  bool _seekActive = false;
  double _seekFraction = 0.5;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 50), _tick);
  }

  void _tick(Timer _) {
    if (!mounted) return;
    final look = widget.gyro.look.value;
    final size = MediaQuery.of(context).size;
    final minDim = min(size.width, size.height);
    final R = AppConstants.vrMenuRadius * minDim;
    final k = R / AppConstants.maxLookYaw;
    // Ring shifts opposite to the head (world-anchored) so the looked-at
    // target drifts to the centre reticle.
    final aim = Offset(-look.dx, -look.dy) * k;

    int best = -1;
    double bestDist = double.infinity;
    for (int i = 0; i < _targets.length; i++) {
      final pos = Offset(_targets[i].dir.dx * R, _targets[i].dir.dy * R) + aim;
      final d = pos.distance;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    final focusThreshold = AppConstants.gazeFocusThreshold * minDim;
    var focusedNow = bestDist < focusThreshold ? best : -1;
    // Ignore the target we just fired until the gaze leaves it.
    if (focusedNow == _locked) focusedNow = -1;

    // Seek bar: active when looking downward and no discrete target is focused.
    _seekActive = look.dy < -0.05 && focusedNow < 0;
    if (_seekActive) {
      _seekFraction =
          (0.5 + look.dx / (2 * AppConstants.maxLookYaw)).clamp(0.0, 1.0);
      final s = widget.cubit.state.status;
      if (s.duration.inSeconds > 0) {
        widget.cubit.seek(Duration(
            seconds: (_seekFraction * s.duration.inSeconds).toInt()));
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
        _fire(_targets[_focused].action);
        _locked = _focused;
        _focused = -1;
        _focusStart = null;
        _progress = 0.0;
      }
    }

    if (mounted) setState(() {});
  }

  void _fire(GazeAction action) {
    final cubit = widget.cubit;
    final vol = cubit.state.status.volume;
    switch (action) {
      case GazeAction.playPause:
        cubit.togglePlay();
      case GazeAction.volumeUp:
        cubit.setVolume((vol + AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.volumeDown:
        cubit.setVolume((vol - AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.exit:
        cubit.toggleViewMode();
      case GazeAction.recenter:
        widget.gyro.recenter();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final center = Offset(size.width / 2, size.height / 2);
    final minDim = min(size.width, size.height);
    final R = AppConstants.vrMenuRadius * minDim;
    final k = R / AppConstants.maxLookYaw;
    final look = widget.gyro.look.value;
    final aim = Offset(-look.dx, -look.dy) * k;

    return Stack(
      children: [
        for (int i = 0; i < _targets.length; i++)
          _targetWidget(
            _targets[i],
            center +
                Offset(_targets[i].dir.dx * R, _targets[i].dir.dy * R) +
                aim,
            i == _focused,
          ),
        Positioned(
          left: size.width * 0.15,
          right: size.width * 0.15,
          bottom: size.height * 0.04,
          child: Column(
            children: [
              LinearProgressIndicator(
                value: _seekActive ? _seekFraction : _playFraction(),
                color: _seekActive ? Colors.amber : Colors.white70,
                backgroundColor: Colors.black45,
              ),
              const SizedBox(height: 4),
              Text(
                _seekActive
                    ? 'Скраб: ${(_seekFraction * 100).toInt()}%'
                    : 'Перемотка — смотрите вниз и влево/вправо',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  double _playFraction() {
    final s = widget.cubit.state.status;
    if (s.duration.inSeconds <= 0) return 0;
    return s.position.inSeconds / s.duration.inSeconds;
  }

  Widget _targetWidget(GazeTarget t, Offset pos, bool focused) {
    const double size = 56;
    return Positioned(
      left: pos.dx - size / 2,
      top: pos.dy - size / 2,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: focused ? _progress : 0,
              color: Colors.amber,
              backgroundColor: Colors.white24,
              strokeWidth: 4,
            ),
            Container(
              width: size - 16,
              height: size - 16,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused ? Colors.amber : Colors.black54,
              ),
              child: Icon(t.icon, color: Colors.white, size: 26),
            ),
          ],
        ),
      ),
    );
  }
}
