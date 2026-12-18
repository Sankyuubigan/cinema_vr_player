import 'package:flutter/material.dart';

/// Logical action triggered by a gaze target.
enum GazeAction {
  prevVideo,
  seekBackward,
  playPause,
  seekForward,
  nextVideo,
  toggleBrowser,
  volumeDown,
  volumeUp,
  zoomOut,
  recenter,
  zoomIn,
  exit,
  deleteVideo,
}

/// A gaze-selectable target in the VR HUD bar.
class GazeTarget {
  final GazeAction action;
  final IconData icon;
  final String label;

  const GazeTarget({
    required this.action,
    required this.icon,
    required this.label,
  });
}