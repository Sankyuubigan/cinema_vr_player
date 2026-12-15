import 'dart:async';

import 'package:flutter/services.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/video_source.dart';

/// Picks a local video via the system SAF document picker and opens it directly
/// through a content-URI file descriptor (`fd://`), avoiding multi-GB cache copies.
class NativeVideoPicker {
  static const MethodChannel _channel =
      MethodChannel('com.vrplayer/videopicker');

  int? _lastFd;

  Future<VideoSource?> pick() async {
    try {
      final dynamic result = await _channel.invokeMethod('pickVideo');
      if (result == null) {
        AppLogger.i('No file selected.');
        return null;
      }
      final map = result as Map;
      final uri = map['uri'] as String?;
      final name = (map['name'] as String?) ?? 'video';
      if (uri == null) return null;

      final sw = Stopwatch()..start();
      final fdUrl = await _channel.invokeMethod<String>('openFd', {'uri': uri});
      if (fdUrl == null) return null;

      final fd = int.tryParse(fdUrl.replaceFirst('fd://', ''));
      _lastFd = fd;
      AppLogger.i('Picked video via fd: $fdUrl (name=$name, ${sw.elapsedMilliseconds} ms)');
      return VideoSource(fdUrl, name, uri: uri);
    } on PlatformException catch (e, st) {
      AppLogger.e('Native video pick failed: $e\n$st');
      return null;
    }
  }

  /// Close the file descriptor parsed from [path] (e.g. `fd://42`), avoiding
  /// races when a new file is opened while an old PlayerScreen finishes disposing.
  Future<void> releasePath(String path) async {
    if (!path.startsWith('fd://')) return;
    final fd = int.tryParse(path.substring(5));
    if (fd == null) return;
    if (_lastFd == fd) _lastFd = null;
    try {
      await _channel.invokeMethod<void>('closeFd', {'fd': fd});
    } on PlatformException catch (e, st) {
      AppLogger.e('closeFd($fd) failed: $e\n$st');
    }
  }

  /// Close the file descriptor opened for the last picked video.
  Future<void> releaseLast() async {
    final fd = _lastFd;
    if (fd == null) return;
    _lastFd = null;
    try {
      await _channel.invokeMethod<void>('closeFd', {'fd': fd});
    } on PlatformException catch (e, st) {
      AppLogger.e('closeFd failed: $e\n$st');
    }
  }

  /// Re-open a file descriptor for a previously picked SAF content URI.
  /// Returns the fd:// URL, or null on failure.
  Future<String?> openFromUri(String uri) async {
    try {
      final sw = Stopwatch()..start();
      final fdUrl = await _channel.invokeMethod<String>('openFd', {'uri': uri});
      if (fdUrl == null) return null;
      final fd = int.tryParse(fdUrl.replaceFirst('fd://', ''));
      _lastFd = fd;
      AppLogger.i('Reopened video via fd: $fdUrl (${sw.elapsedMilliseconds} ms)');
      return fdUrl;
    } on PlatformException catch (e, st) {
      AppLogger.e('openFromUri failed: $e\n$st');
      return null;
    }
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', {'enabled': enabled});
    } on PlatformException catch (e) {
      AppLogger.w('setKeepScreenOn($enabled) failed: ${e.message}');
    }
  }
}