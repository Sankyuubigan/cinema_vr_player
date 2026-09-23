import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';

/// Builds the transform that anchors the video in the world and rotates the
/// *camera* with the head, producing a look-around (panorama) effect.
/// 
/// The translation happens in world space BEFORE rotation, so the video plane 
/// stays anchored at [panoramaDepth] while the camera rotates around the origin.
Matrix4 lookAroundTransform({
  required double yaw,
  required double pitch,
  double depth = AppConstants.panoramaDepth,
  double planeScale = AppConstants.videoPlaneScale,
  double perspective = AppConstants.perspective,
}) {
  return Matrix4.identity()
    ..setEntry(3, 2, perspective)
    ..rotateX(-pitch) // Inverted for camera simulation
    ..rotateY(-yaw)   // Inverted for camera simulation
    ..translate(0.0, 0.0, -depth)
    ..scale(planeScale, planeScale, 1.0);
}

/// Transform for the VR menu, placing it physically below the video in 3D space.
/// It inherits the same camera rotation so it stays anchored in the virtual world.
Matrix4 menuTransform({
  required double yaw,
  required double pitch,
  double perspective = AppConstants.perspective,
  double yOffset = 150.0, // Pushed down below the video plane
  double depth = AppConstants.panoramaDepth,
}) {
  final double compensatedY = yOffset / (1.0 + depth * perspective * pitch);
  return Matrix4.identity()
    ..setEntry(3, 2, perspective)
    ..rotateX(-pitch)
    ..rotateY(-yaw)
    ..translate(0.0, compensatedY, -depth);
}