import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import 'gaze_target.dart';

class GazeState {
  final int focusedIndex;
  final double progress;
  final bool seekActive;
  final double seekFraction;

  const GazeState(this.focusedIndex, this.progress, this.seekActive, this.seekFraction);
}

/// VR HUD bar that exists inside the 3D virtual space (placed below the video).
/// Made stateless to allow safe duplication across both eyes in VR split-screen.
class GazeMenu extends StatelessWidget {
  final PlayerCubit cubit;
  final GazeState gaze;

  const GazeMenu({
    super.key,
    required this.cubit,
    required this.gaze,
  });

  static const List<GazeTarget> targets = [
    GazeTarget(action: GazeAction.zoomOut, icon: Icons.zoom_out, label: 'Zoom−'),
    GazeTarget(action: GazeAction.volumeDown, icon: Icons.volume_down, label: 'Vol−'),
    GazeTarget(action: GazeAction.playPause, icon: Icons.play_arrow, label: 'Play'),
    GazeTarget(action: GazeAction.volumeUp, icon: Icons.volume_up, label: 'Vol+'),
    GazeTarget(action: GazeAction.zoomIn, icon: Icons.zoom_in, label: 'Zoom+'),
    GazeTarget(action: GazeAction.recenter, icon: Icons.center_focus_strong, label: 'Center'),
    GazeTarget(action: GazeAction.exit, icon: Icons.exit_to_app, label: 'Touch'),
  ];

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        return Container(
          width: 800,
          height: 160,
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.85),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white24, width: 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      value: gaze.seekActive ? gaze.seekFraction : _playFraction(state),
                      color: gaze.seekActive ? Colors.amber : Colors.white70,
                      backgroundColor: Colors.white24,
                      minHeight: 4,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      gaze.seekActive ? 'Scrub: ${(gaze.seekFraction * 100).toInt()}%' : _timeText(state),
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 64,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (int i = 0; i < targets.length; i++)
                      _targetWidget(targets[i], i == gaze.focusedIndex),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _timeText(PlayerState state) {
    final s = state.status;
    return '${_fmt(s.position)} / ${_fmt(s.duration)}';
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}$m:$sec';
  }

  double _playFraction(PlayerState state) {
    final s = state.status;
    if (s.duration.inSeconds <= 0) return 0;
    return s.position.inSeconds / s.duration.inSeconds;
  }

  Widget _targetWidget(GazeTarget t, bool focused) {
    const double btnSize = 56;
    return SizedBox(
      width: btnSize,
      height: btnSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: focused ? gaze.progress : 0,
            color: Colors.amber,
            backgroundColor: Colors.white24,
            strokeWidth: 4,
          ),
          Container(
            width: btnSize - 12,
            height: btnSize - 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: focused ? Colors.amber.withOpacity(0.8) : Colors.black54,
            ),
            child: Icon(t.icon, color: Colors.white, size: 24),
          ),
        ],
      ),
    );
  }
}