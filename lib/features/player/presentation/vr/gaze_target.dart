import 'package:flutter/material.dart';

/// Logical action triggered by a gaze target.
enum GazeAction {
  playPause,
  volumeUp,
  volumeDown,
  exit,
  recenter,
}

/// A gaze-selectable target arranged on a ring around the screen centre.
class GazeTarget {
  final GazeAction action;
  final IconData icon;
  final String label;
  /// Unit direction (screen space, y down) from centre to this target's slot.
  final Offset dir;

  const GazeTarget({
    required this.action,
    required this.icon,
    required this.label,
    required this.dir,
  });
}
