import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import 'gaze_target.dart';

class VrGazeFocusState {
  final int menuIndex;
  final String? browserTargetId;
  final String? deleteConfirmTargetId;
  final double? seekFraction;
  final String? hintLabel;
  final double progress;

  const VrGazeFocusState({
    this.menuIndex = -1,
    this.browserTargetId,
    this.deleteConfirmTargetId,
    this.seekFraction,
    this.hintLabel,
    this.progress = 0.0,
  });

  bool get hasFocus =>
      menuIndex >= 0 ||
      browserTargetId != null ||
      deleteConfirmTargetId != null ||
      seekFraction != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VrGazeFocusState &&
          menuIndex == other.menuIndex &&
          browserTargetId == other.browserTargetId &&
          deleteConfirmTargetId == other.deleteConfirmTargetId &&
          ((seekFraction == null && other.seekFraction == null) ||
              (seekFraction != null &&
                  other.seekFraction != null &&
                  (seekFraction! - other.seekFraction!).abs() < 0.002)) &&
          hintLabel == other.hintLabel &&
          (progress - other.progress).abs() < 0.005;

  @override
  int get hashCode => Object.hash(
        menuIndex,
        browserTargetId,
        deleteConfirmTargetId,
        seekFraction == null ? -1 : (seekFraction! * 500).round(),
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

  static const int row1Cols = 6;
  static const int row2Cols = 7;

  static const List<GazeTarget> targets = [
    // Row 1 (6 buttons)
    GazeTarget(action: GazeAction.prevVideo, icon: Icons.skip_previous, label: 'Пред. видео'),
    GazeTarget(action: GazeAction.seekBackward, icon: Icons.replay_10, label: '−10с'),
    GazeTarget(action: GazeAction.playPause, icon: Icons.play_arrow, label: 'Пауза/Пуск'),
    GazeTarget(action: GazeAction.seekForward, icon: Icons.forward_10, label: '+10с'),
    GazeTarget(action: GazeAction.nextVideo, icon: Icons.skip_next, label: 'След. видео'),
    GazeTarget(action: GazeAction.toggleBrowser, icon: Icons.folder_open, label: 'Папки и видео'),
    // Row 2 (7 buttons)
    GazeTarget(action: GazeAction.volumeDown, icon: Icons.volume_down, label: 'Тише'),
    GazeTarget(action: GazeAction.volumeUp, icon: Icons.volume_up, label: 'Громче'),
    GazeTarget(action: GazeAction.zoomOut, icon: Icons.zoom_out, label: 'Меньше'),
    GazeTarget(action: GazeAction.recenter, icon: Icons.center_focus_strong, label: 'Центр'),
    GazeTarget(action: GazeAction.zoomIn, icon: Icons.zoom_in, label: 'Больше'),
    GazeTarget(action: GazeAction.exit, icon: Icons.exit_to_app, label: 'Обычный режим'),
    GazeTarget(action: GazeAction.deleteVideo, icon: Icons.delete_outline, label: 'Удалить видео'),
  ];

  static double buttonSize(double width, double height) {
    const double hPad = 14.0;
    final double usableW = (width - hPad * 2).clamp(120.0, width);
    final double maxByWidth = (usableW / row2Cols) - 4.0;
    final double byHeight = height * 0.26;
    return math.min(byHeight, maxByWidth).clamp(24.0, 42.0);
  }

  /// Interactive seekbar bounds in top-left local coordinates of [GazeMenu].
  static Rect seekBarRect(double width, double height) {
    const double hPad = 18.0;
    final double top = (height * 0.145).clamp(18.0, 25.0);
    final double barH = (height * 0.15).clamp(18.0, 25.0);
    return Rect.fromLTWH(
      hPad,
      top,
      (width - hPad * 2).clamp(80.0, width),
      barH,
    );
  }

  /// Returns the center offset of button [index] relative to the center of the
  /// menu box ([width] x [height]).
  static Offset buttonLocalCenter(int index, double width, double height) {
    const double hPad = 14.0;
    final double usableW = (width - hPad * 2).clamp(120.0, width);
    final bool isRow1 = index < row1Cols;
    final int cols = isRow1 ? row1Cols : row2Cols;
    final int col = isRow1 ? index : (index - row1Cols);
    final double slotW = usableW / cols;
    final double x = -usableW / 2 + slotW * (col + 0.5);
    final double y = isRow1 ? height * 0.02 : height * 0.32;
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
      case GazeAction.deleteVideo:
        return state.filePath != null &&
            state.currentUri != null &&
            !state.isSwitchingVideo &&
            !state.isDeletingVideo;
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
    final double btnSize = buttonSize(width, height);
    final Rect seekRect = seekBarRect(width, height);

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
              final notice = state.vrNoticeMessage;
              final bool isSeekingGaze =
                  gaze.seekFraction != null &&
                  state.filePath != null &&
                  state.status.duration.inMilliseconds > 0;

              String headerText;
              Color headerColor = Colors.white;
              if (isSeekingGaze) {
                final targetMs =
                    (state.status.duration.inMilliseconds * gaze.seekFraction!)
                        .round();
                final targetDur = Duration(milliseconds: targetMs);
                headerText =
                    'Перемотка → ${_fmt(targetDur)} / ${_fmt(state.status.duration)}';
                headerColor = Colors.amberAccent;
              } else if (notice != null && focusedHint == null) {
                headerText = notice;
                headerColor = Colors.amberAccent;
              } else {
                final extraInfo = focusedHint != null
                    ? ' • $focusedHint'
                    : (state.currentTitle != null && state.filePath != null
                        ? ' • ${state.currentTitle}'
                        : '');
                headerText = '$statusLabel$extraInfo';
              }

              return Stack(
                children: [
                  Positioned(
                    left: 18,
                    right: 18,
                    top: 4,
                    child: Text(
                      headerText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: headerColor,
                        fontSize: 11.0,
                        fontWeight: isSeekingGaze
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: seekRect,
                    child: _VrSeekBar(
                      playFraction:
                          state.filePath != null ? _playFraction(state) : 0.0,
                      canSeek: state.filePath != null &&
                          state.status.duration.inMilliseconds > 0,
                      gazeFraction: isSeekingGaze ? gaze.seekFraction : null,
                      gazeDwellProgress: isSeekingGaze ? gaze.progress : 0.0,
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
    final bool isDanger = target.action == GazeAction.deleteVideo;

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
                color: isDanger ? Colors.redAccent : Colors.amber,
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
                    ? (isDanger
                        ? Colors.redAccent.withOpacity(0.92)
                        : Colors.amber.withOpacity(0.88))
                    : (highlighted
                        ? Colors.cyanAccent.withOpacity(0.24)
                        : (isDanger
                            ? Colors.redAccent.withOpacity(0.16)
                            : Colors.white10)),
                border: Border.all(
                  color: focused
                      ? (isDanger ? Colors.red.shade200 : Colors.amberAccent)
                      : (highlighted
                          ? Colors.cyanAccent
                          : (isDanger ? Colors.redAccent.withOpacity(0.7) : Colors.white30)),
                  width: 1,
                ),
              ),
              child: Icon(
                icon,
                color: focused
                    ? (isDanger ? Colors.white : Colors.black)
                    : (isDanger ? Colors.redAccent : Colors.white),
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
    final ms = state.status.duration.inMilliseconds;
    if (ms <= 0) return 0;
    return (state.status.position.inMilliseconds / ms).clamp(0.0, 1.0);
  }
}

class _VrSeekBar extends StatelessWidget {
  final double playFraction;
  final bool canSeek;
  final double? gazeFraction;
  final double gazeDwellProgress;

  const _VrSeekBar({
    required this.playFraction,
    required this.canSeek,
    this.gazeFraction,
    this.gazeDwellProgress = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final bool isHovering = canSeek && gazeFraction != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final trackH = isHovering ? 9.0 : 6.0;
        final playedW = (w * playFraction).clamp(0.0, w);
        final gazeX = isHovering ? (w * gazeFraction!).clamp(0.0, w) : 0.0;

        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (isHovering)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.amberAccent.withOpacity(0.55),
                        width: 1,
                      ),
                    ),
                  ),
                ),
              if (isHovering && gazeDwellProgress > 0)
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: gazeDwellProgress.clamp(0.0, 1.0),
                    child: ColoredBox(
                      color: Colors.cyanAccent.withOpacity(0.28),
                    ),
                  ),
                ),
              Center(
                child: Container(
                  width: w,
                  height: trackH,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(trackH / 2),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: playedW,
                      height: trackH,
                      decoration: BoxDecoration(
                        color: isHovering
                            ? Colors.amber.withOpacity(0.75)
                            : Colors.amber,
                        borderRadius: BorderRadius.circular(trackH / 2),
                      ),
                    ),
                  ),
                ),
              ),
              if (canSeek)
                Positioned(
                  left: (playedW - 4).clamp(0.0, math.max(0.0, w - 8)),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                  ),
                ),
              if (isHovering)
                Positioned(
                  left: (gazeX - 8).clamp(0.0, math.max(0.0, w - 16)),
                  top: (h - 16) / 2,
                  width: 16,
                  height: 16,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: gazeDwellProgress.clamp(0.0, 1.0),
                        strokeWidth: 2.5,
                        color: Colors.cyanAccent,
                        backgroundColor: Colors.white24,
                      ),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.amberAccent,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}