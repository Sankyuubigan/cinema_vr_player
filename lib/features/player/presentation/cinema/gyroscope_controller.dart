import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../../core/constants/app_constants.dart';

/// Tracks relative head orientation from the gyroscope to drive the
/// "screen anchored in space" parallax / VR look-around approach.
///
/// The pipeline is intentionally minimal:
///  1. Integrate raw angular velocity into (yaw, pitch) angles.
///  2. Apply a deadzone to suppress DC bias and sensor noise.
///  3. Clamp to reasonable limits.
///
/// No calibration window, no EMA — just let the raw signal through so the
/// user immediately feels the head-tracking response.
class GyroscopeController {
  final ValueNotifier<Offset> look = ValueNotifier(Offset.zero);

  StreamSubscription<GyroscopeEvent>? _subscription;
  DateTime? _last;
  DateTime? _lastEmit;
  double _yaw = 0.0;
  double _pitch = 0.0;

  // ── Deadzone — filters DC bias (~0.1 rad/s) at 50 Hz: ────────────────
  //   bias contribution = 0.1 * 0.02 = 0.002 < 0.005  → filtered
  //   real movement (0.3 rad/s):       0.3 * 0.02 = 0.006 > 0.005 → passes
  static const double _deadzone = 0.005;

  /// UI updates are throttled to ~60 Hz.
  static const int _emitIntervalUs = 16000;

  void start() {
    _last = null;
    _lastEmit = null;
    _subscription = gyroscopeEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).listen(_onEvent);
  }

  void _onEvent(GyroscopeEvent event) {
    final now = DateTime.now();

    if (_last != null) {
      final dt = now.difference(_last!).inMicroseconds / 1e6;
      if (dt > 0 && dt < 0.5) {
        // Device axes are fixed in portrait; in landscape:
        //   event.x (portrait +right) → yaw  (head left/right)
        //   event.y (portrait +up)    → pitch (nod up/down)
        var dyaw = event.x * dt * AppConstants.gyroGain;
        var dpitch = event.y * dt * AppConstants.gyroGain;

        if (dyaw.abs() < _deadzone) dyaw = 0;
        if (dpitch.abs() < _deadzone) dpitch = 0;

        _yaw = (_yaw + dyaw).clamp(
          -AppConstants.maxLookYaw,
          AppConstants.maxLookYaw,
        );
        _pitch = (_pitch + dpitch).clamp(
          -AppConstants.maxLookPitch,
          AppConstants.maxLookPitch,
        );
      }
    }
    _last = now;

    if (_lastEmit == null ||
        now.difference(_lastEmit!).inMicroseconds >= _emitIntervalUs) {
      _lastEmit = now;
      look.value = Offset(_yaw, _pitch);
    }
  }

  void recenter() {
    _yaw = 0.0;
    _pitch = 0.0;
    look.value = Offset.zero;
    _last = null;
    _lastEmit = null;
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
