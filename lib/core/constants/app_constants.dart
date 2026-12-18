class AppConstants {
  // Gaze dwell time before an action fires (milliseconds).
  static const int gazeDwellMs = 1300;

  // Extended gaze dwell times to prevent accidental seek or file deletion.
  static const int gazeSeekDwellMs = 2200;
  static const int gazeDeleteConfirmDwellMs = 2000;

  // Number of folder/file cards shown per page inside the VR browser.
  static const int vrBrowserPageSize = 4;

  // Delay (seconds) after triggering the VR "Центр" gaze button so the user
  // can turn their head to the desired forward direction.
  static const int vrRecenterDelaySeconds = 3;

  // Maximum head-look offset (radians) before the view is clamped.
  static const double maxLookYaw = 0.85;
  static const double maxLookPitch = 1.05;

  // Gain applied to integrated gyroscope angular velocity.
  static const double gyroGain = 1.0;

  // Look-around (world-anchored panorama) tuning.
  // With negative Z (-panoramaDepth) and -perspective on Matrix4(3,2), w' > 1
  // everywhere in view, eliminating perspective blow-up/inversion.
  static const double panoramaDepth = 360.0;
  static const double videoPlaneScale = 1.2;
  static const double perspective = 0.0012;

  // Radius (fraction of the smaller viewport dimension) at which gaze
  // targets are arranged around the screen centre in VR mode.
  static const double vrMenuRadius = 0.42;

  // Distance (radians) within which a gaze target is considered focused.
  static const double gazeFocusThreshold = 0.16;

  // Screen-space radius (logical px) from the reticle to a VR button center.
  static const double gazeHitRadius = 28.0;

  // Volume step applied by the gaze volume buttons.
  static const double volumeStep = 0.1;

  // Seek step (seconds) applied by the gaze seek buttons.
  static const int seekStepSeconds = 10;

  // Cinema zoom: plane scale controls how "close" the virtual screen appears.
  static const double defaultPlaneScale = 1.2;
  static const double zoomStep = 0.25;
  static const double minPlaneScale = 0.6;
  static const double maxPlaneScale = 2.6;

  // VR zoom limits (keeps the screen comfortably framed above the gaze console).
  static const double vrDefaultZoom = 1.0;
  static const double vrZoomStep = 0.2;
  static const double vrMinZoom = 0.7;
  static const double vrMaxZoom = 1.8;

  // VR HUD bar height (fraction of screen height).
  static const double vrBarHeight = 0.18;

  // IPD offset in logical pixels for VR split-screen.
  static const double ipdOffset = 22.0;
}