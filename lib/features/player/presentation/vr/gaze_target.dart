import 'package:flutter/material.dart';

/// Logical action triggered by a gaze target.
enum GazeAction {
  playPause,
  volumeUp,
  volumeDown,
  exit,
  recenter,
  zoomIn,
  zoomOut,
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
