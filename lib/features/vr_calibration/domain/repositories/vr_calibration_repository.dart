import '../entities/vr_calibration_settings.dart';

/// Port (Clean Architecture) for reading hardware screen metrics and
/// persisting VR headset calibration profiles.
abstract class VrCalibrationRepository {
  Future<ScreenMetrics> fetchScreenMetrics();

  Future<VrCalibrationState?> loadState(ScreenMetrics metrics);

  Future<void> saveState(VrCalibrationState state);
}