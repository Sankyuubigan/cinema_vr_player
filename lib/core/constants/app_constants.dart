class AppConstants {
  // Gaze dwell time before an action fires (milliseconds).
  static const int gazeDwellMs = 2000;

  // Maximum head-look offset (radians) before the view is clamped.
  static const double maxLookYaw = 0.5;
  static const double maxLookPitch = 0.45;

  // Gain applied to integrated gyroscope angular velocity.
  static const double gyroGain = 1.0;

  // Look-around (world-anchored panorama) tuning. The video plane is pushed to
  // [panoramaDepth] in front of the camera and scaled by [videoPlaneScale] so
  // it overfills the viewport; rotating the head then pans across it instead of
  // keeping it glued to the centre.
  static const double panoramaDepth = 1.0;
  static const double videoPlaneScale = 1.4;

  // Radius (fraction of the smaller viewport dimension) at which gaze
  // targets are arranged around the screen centre in VR mode.
  static const double vrMenuRadius = 0.42;

  // Distance (radians) within which a gaze target is considered focused.
  static const double gazeFocusThreshold = 0.16;

  // Volume step applied by the gaze volume buttons.
  static const double volumeStep = 0.1;

  // Seek step (seconds) applied by the gaze seek buttons.
  static const int seekStepSeconds = 10;
}
