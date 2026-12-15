import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';

/// Builds the transform that anchors a plane in the virtual world at [depth]
/// (with optional [yOffset] and [ipdShift]) and rotates the camera with head
/// orientation ([yaw], [pitch]).
///
/// Uses `-perspective` on row 3 col 2 so negative Z (`-depth`) produces `w' > 1`.
Matrix4 worldPlaneTransform({
  required double yaw,
  required double pitch,
  double depth = AppConstants.panoramaDepth,
  double planeScale = 1.0,
  double yOffset = 0.0,
  double ipdShift = 0.0,
  double perspective = AppConstants.perspective,
}) {
  return Matrix4.identity()
    ..setEntry(3, 2, -perspective)
    ..translate(ipdShift, 0.0, 0.0)
    ..rotateX(-pitch)
    ..rotateY(-yaw)
    ..translate(0.0, yOffset, -depth)
    ..scale(planeScale, planeScale, 1.0);
}

Matrix4 lookAroundTransform({
  required double yaw,
  required double pitch,
  double depth = AppConstants.panoramaDepth,
  double planeScale = AppConstants.videoPlaneScale,
  double perspective = AppConstants.perspective,
}) {
  return worldPlaneTransform(
    yaw: yaw,
    pitch: pitch,
    depth: depth,
    planeScale: planeScale,
    perspective: perspective,
  );
}

/// Projects a local point (lx, ly, 0) through [matrix] into screen coordinates
/// relative to the transform's center. Returns null if behind camera (w <= 0).
Offset? projectPlanePoint(Matrix4 matrix, double lx, double ly) {
  final m = matrix.storage;
  final x = m[0] * lx + m[4] * ly + m[12];
  final y = m[1] * lx + m[5] * ly + m[13];
  final w = m[3] * lx + m[7] * ly + m[15];
  if (w <= 0.001) return null;
  return Offset(x / w, y / w);
}

/// Intersects the central gaze ray (screen center `(0, 0)`) with the local
/// plane `(lx, ly, 0)` transformed by [matrix]. Returns local `(lx, ly)`
/// relative to the plane center, or `null` if parallel or behind the camera.
Offset? intersectPlaneLocal(Matrix4 matrix) {
  final m = matrix.storage;
  final det = m[0] * m[5] - m[4] * m[1];
  if (det.abs() < 1e-6) return null;
  final lx = (m[4] * m[13] - m[5] * m[12]) / det;
  final ly = (m[1] * m[12] - m[0] * m[13]) / det;
  final w = m[3] * lx + m[7] * ly + m[15];
  if (w <= 0.001) return null;
  return Offset(lx, ly);
}