import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import 'gaze_target.dart';

class VrGazeFocusState {
  final int menuIndex;
  final String? browserTargetId;
  final String? hintLabel;
  final double progress;

  const VrGazeFocusState({
    this.menuIndex = -1,
    this.browserTargetId,
    this.hintLabel,
    this.progress = 0.0,
  });

  bool get hasFocus => menuIndex >= 0 || browserTargetId != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VrGazeFocusState &&
          menuIndex == other.menuIndex &&
          browserTargetId == other.browserTargetId &&
          hintLabel == other.hintLabel &&
          (progress - other.progress).abs() < 0.005;

  @override
  int get hashCode => Object.hash(
        menuIndex,
        browserTargetId,
        hintLabel,
        (progress * 200).round(),
      );
}

/// VR HUD console placed below the video/browser in 3D space (6x2 grid).
/// Deterministic button coordinates are shared with [VrView]'s projection
/// hit-tester so the center reticle aligns pixel-for-pixel with each button.
class GazeMenu extends StatelessWidget {
  final PlayerCubit cubit;
  final ValueListenable<VrGazeFocusState> gazeListenable;
  final double width;
  final double height;

  const GazeMenu({
    super.key,
    required this.cubit,
    required this.gazeListenable,
    required this.width,
    required this.height,
  });

  static const int colsPerRow = 6;

  static const List<GazeTarget> targets = [
    // Row 1 (6 buttons)
    GazeTarget(action: GazeAction.prevVideo, icon: Icons.skip_previous, label: 'Пред. видео'),
    GazeTarget(action: GazeAction.seekBackward, icon: Icons.replay_10, label: '−10с'),
    GazeTarget(action: GazeAction.playPause, icon: Icons.play_arrow, label: 'Пауза/Пуск'),
    GazeTarget(action: GazeAction.seekForward, icon: Icons.forward_10, label: '+10с'),
    GazeTarget(action: GazeAction.nextVideo, icon: Icons.skip_next, label: 'След. видео'),
    GazeTarget(action: GazeAction.toggleBrowser, icon: Icons.folder_open, label: 'Папки и видео'),
    // Row 2 (6 buttons)
    GazeTarget(action: GazeAction.volumeDown, icon: Icons.volume_down, label: 'Тише'),
    GazeTarget(action: GazeAction.volumeUp, icon: Icons.volume_up, label: 'Громче'),
    GazeTarget(action: GazeAction.zoomOut, icon: Icons.zoom_out, label: 'Меньше'),
    GazeTarget(action: GazeAction.recenter, icon: Icons.center_focus_strong, label: 'Центр'),
    GazeTarget(action: GazeAction.zoomIn, icon: Icons.zoom_in, label: 'Больше'),
    GazeTarget(action: GazeAction.exit, icon: Icons.exit_to_app, label: 'Обычный режим'),
  ];

  /// Returns the center offset of button [index] relative to the center of the
  /// menu box ([width] x [height]).
  static Offset buttonLocalCenter(int index, double width, double height) {
    const double hPad = 14.0;
    final double usableW = (width - hPad * 2).clamp(120.0, width);
    final int row = index < colsPerRow ? 0 : 1;
    final int col = index % colsPerRow;
    final double slotW = usableW / colsPerRow;
    final double x = -usableW / 2 + slotW * (col + 0.5);
    final double y = row == 0 ? -height * 0.04 : height * 0.30;
    return Offset(x, y);
  }

  static bool isTargetEnabled(GazeAction action, PlayerState state) {
    switch (action) {
      case GazeAction.prevVideo:
        return state.hasPrevious;
      case GazeAction.nextVideo:
        return state.hasNext;
      case GazeAction.seekBackward:
      case GazeAction.playPause:
      case GazeAction.seekForward:
        return state.filePath != null;
      case GazeAction.toggleBrowser:
      case GazeAction.volumeDown:
      case GazeAction.volumeUp:
      case GazeAction.zoomOut:
      case GazeAction.recenter:
      case GazeAction.zoomIn:
      case GazeAction.exit:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final double btnSize = (height * 0.28).clamp(30.0, 46.0);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.90),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white24, width: 1.5),
      ),
      child: ValueListenableBuilder<VrGazeFocusState>(
        valueListenable: gazeListenable,
        builder: (context, gaze, _) {
          return BlocBuilder<PlayerCubit, PlayerState>(
            bloc: cubit,
            builder: (context, state) {
              final focusedHint = _focusedHint(gaze, state);
              final statusLabel = state.filePath != null
                  ? _timeText(state)
                  : (state.currentFolderTitle ?? 'VR Библиотека');
              final extraInfo = focusedHint != null
                  ? ' • $focusedHint'
                  : (state.currentTitle != null && state.filePath != null
                      ? ' • ${state.currentTitle}'
                      : '');

              return Stack(
                children: [
                  Positioned(
                    left: 18,
                    right: 18,
                    top: 7,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LinearProgressIndicator(
                          value: state.filePath != null ? _playFraction(state) : 0,
                          color: Colors.amber,
                          backgroundColor: Colors.white24,
                          minHeight: 4,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$statusLabel$extraInfo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (int i = 0; i < targets.length; i++)
                    _positionedButton(
                      i,
                      targets[i],
                      state,
                      gaze,
                      btnSize,
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  String? _focusedHint(VrGazeFocusState gaze, PlayerState state) {
    if (gaze.menuIndex >= 0 && gaze.menuIndex < targets.length) {
      final t = targets[gaze.menuIndex];
      if (t.action == GazeAction.toggleBrowser &&
          state.vrBrowserOpen &&
          state.filePath != null) {
        return 'К видео';
      }
      if (t.action == GazeAction.exit && state.filePath == null) {
        return 'Выйти из VR';
      }
      return t.label;
    }
    return gaze.hintLabel;
  }

  Widget _positionedButton(
    int index,
    GazeTarget target,
    PlayerState state,
    VrGazeFocusState gaze,
    double btnSize,
  ) {
    final center = buttonLocalCenter(index, width, height);
    final left = width / 2 + center.dx - btnSize / 2;
    final top = height / 2 + center.dy - btnSize / 2;
    final enabled = isTargetEnabled(target.action, state);
    final focused = enabled && index == gaze.menuIndex;

    IconData icon = target.icon;
    if (target.action == GazeAction.playPause) {
      icon = state.status.isPlaying ? Icons.pause : Icons.play_arrow;
    } else if (target.action == GazeAction.toggleBrowser &&
        state.vrBrowserOpen &&
        state.filePath != null) {
      icon = Icons.ondemand_video;
    }

    final bool highlighted =
        target.action == GazeAction.toggleBrowser && state.vrBrowserOpen;

    return Positioned(
      left: left,
      top: top,
      width: btnSize,
      height: btnSize,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: focused ? gaze.progress : 0,
                color: Colors.amber,
                backgroundColor: Colors.white12,
                strokeWidth: 3.2,
              ),
            ),
            Container(
              width: btnSize - 9,
              height: btnSize - 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused
                    ? Colors.amber.withOpacity(0.88)
                    : (highlighted
                        ? Colors.cyanAccent.withOpacity(0.24)
                        : Colors.white10),
                border: Border.all(
                  color: focused
                      ? Colors.amberAccent
                      : (highlighted ? Colors.cyanAccent : Colors.white30),
                  width: 1,
                ),
              ),
              child: Icon(
                icon,
                color: focused ? Colors.black : Colors.white,
                size: btnSize * 0.46,
              ),
            ),
          ],
        ),
      ),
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
    return (s.position.inSeconds / s.duration.inSeconds).clamp(0.0, 1.0);
  }
}