import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';

/// Builds the transform that anchors the video in the world and rotates the
/// *camera* with the head, producing a look-around (panorama) effect.
///
/// The video plane is first scaled by [planeScale] (so it overfills the
/// viewport and edges can pan into view), pushed to [depth] in front of the
/// camera, then rotated by the head orientation about the camera origin.
/// Because the plane is larger than the viewport and rotated about the origin —
/// not about its own centre — turning the phone pans the view across the video
/// instead of keeping it glued to the screen centre.
Matrix4 lookAroundTransform({
  required double yaw,
  required double pitch,
  double depth = AppConstants.panoramaDepth,
  double planeScale = AppConstants.videoPlaneScale,
  double perspective = 0.0015,
}) {
  return Matrix4.identity()
    ..setEntry(3, 2, perspective)
    ..rotateY(yaw)
    ..rotateX(pitch)
    ..translate(0.0, 0.0, -depth)
    ..scale(planeScale, planeScale, 1.0);
}
