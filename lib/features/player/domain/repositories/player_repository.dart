import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/player_status.dart';
import '../../domain/entities/resolution_mode.dart';

/// Port (interface) describing the playback engine contract.
///
/// The domain depends only on this abstraction; the concrete engine
/// (media_kit) lives behind an adapter in the data layer (Clean Architecture).
abstract class PlayerRepository {
  /// Flutter texture id of the video output, populated once the first frame
  /// is available. UI renders the video through this id (single decode, even
  /// in split-screen VR).
  ValueListenable<int?> get textureId;

  /// Continuous playback state stream.
  Stream<PlayerStatus> get status;

  Future<void> open(String path, {Duration? startPosition});

  Future<void> stop();

  /// Recreate the engine at a new output resolution and resume the current
  /// media. Does not release the underlying file descriptor (so the same
  /// content-URI video keeps playing).
  Future<void> setResolution(ResolutionMode mode);

  Future<void> play();

  Future<void> pause();

  Future<void> playOrPause();

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume); // 0.0 - 1.0

  Future<void> dispose();
}