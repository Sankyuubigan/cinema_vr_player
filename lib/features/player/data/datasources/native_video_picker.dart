import 'dart:async';

import 'package:flutter/services.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/video_source.dart';

/// Picks a local video via the system SAF document picker and opens it directly
/// through a content-URI file descriptor (`fd://`), exactly like pro players
/// (VLC / MX / ExoPlayer). This avoids copying multi-GB files into the app
/// cache — the previous `file_picker` approach silently copied 2.9 GB and froze
/// the UI for ~2 minutes.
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

      final fdUrl = await _channel.invokeMethod<String>('openFd', {'uri': uri});
      if (fdUrl == null) return null;

      final fd = int.tryParse(fdUrl.replaceFirst('fd://', ''));
      _lastFd = fd;
      AppLogger.i('Picked video via fd: $fdUrl (name=$name)');
      return VideoSource(fdUrl, name, uri: uri);
    } on PlatformException catch (e, st) {
      AppLogger.e('Native video pick failed: $e\n$st');
      return null;
    }
  }

  /// Close the file descriptor opened for the last picked video so the OS
  /// resource is released (called on player exit).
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
      final fdUrl = await _channel.invokeMethod<String>('openFd', {'uri': uri});
      if (fdUrl == null) return null;
      final fd = int.tryParse(fdUrl.replaceFirst('fd://', ''));
      _lastFd = fd;
      AppLogger.i('Reopened video via fd: $fdUrl (uri=$uri)');
      return fdUrl;
    } on PlatformException catch (e, st) {
      AppLogger.e('openFromUri failed: $e\n$st');
      return null;
    }
  }
}
