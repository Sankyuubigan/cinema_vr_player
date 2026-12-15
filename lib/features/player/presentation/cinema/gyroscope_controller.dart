import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/logger.dart';

/// Tracks relative head orientation from the gyroscope to drive the
/// "screen anchored in space" parallax / VR look-around approach.
class GyroscopeController {
  final ValueNotifier<Offset> look = ValueNotifier(Offset.zero);

  StreamSubscription<GyroscopeEvent>? _subscription;
  DateTime? _last;
  DateTime? _lastEmit;
  double _yaw = 0.0;
  double _pitch = 0.0;
  double _lastEmittedYaw = 0.0;
  double _lastEmittedPitch = 0.0;

  // Angular-velocity deadzone (rad/s) to suppress sensor bias/drift while still
  // responding immediately to slow head turns.
  static const double _velocityDeadzone = 0.04;

  /// UI updates are throttled to ~60 Hz.
  static const int _emitIntervalUs = 16000;

  void start() {
    _last = null;
    _lastEmit = null;
    _subscription = gyroscopeEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).listen(
      _onEvent,
      onError: (Object e, StackTrace st) {
        AppLogger.w('Gyroscope stream error: $e');
      },
    );
  }

  void _onEvent(GyroscopeEvent event) {
    final now = DateTime.now();

    if (_last != null) {
      final dt = now.difference(_last!).inMicroseconds / 1e6;
      if (dt > 0 && dt < 0.5) {
        final vx = event.x.abs() < _velocityDeadzone ? 0.0 : event.x;
        final vy = event.y.abs() < _velocityDeadzone ? 0.0 : event.y;

        final dyaw = vx * dt * AppConstants.gyroGain;
        final dpitch = vy * dt * AppConstants.gyroGain;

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
      if ((_yaw - _lastEmittedYaw).abs() > 1e-4 ||
          (_pitch - _lastEmittedPitch).abs() > 1e-4) {
        _lastEmittedYaw = _yaw;
        _lastEmittedPitch = _pitch;
        look.value = Offset(_yaw, _pitch);
      }
    }
  }

  void recenter() {
    _yaw = 0.0;
    _pitch = 0.0;
    _lastEmittedYaw = 0.0;
    _lastEmittedPitch = 0.0;
    look.value = Offset.zero;
    _last = null;
    _lastEmit = null;
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    look.dispose();
  }
}