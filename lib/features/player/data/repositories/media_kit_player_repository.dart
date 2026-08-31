import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/player_status.dart';
import '../../domain/entities/resolution_mode.dart';
import '../../domain/repositories/player_repository.dart';

/// media_kit (libmpv) adapter implementing [PlayerRepository].
///
/// Bundles FFmpeg + dav1d, so AV1 (incl. 4K 10-bit) decodes without relying on
/// the device MediaCodec — but software decoding of high-resolution AV1 is too
/// slow for real-time on phones that lack an AV1 hardware decoder. We surface
/// that honestly (§2.2) instead of silently dropping frames.
class MediaKitPlayerRepository implements PlayerRepository {
  late Player _player;
  late VideoController _controller;
  final PlaybackSettings _settings;

  final ValueNotifier<int?> _textureNotifier = ValueNotifier<int?>(null);
  String? _currentPath;

  final StreamController<PlayerStatus> _statusController =
      StreamController<PlayerStatus>.broadcast();

  PlayerStatus _current = PlayerStatus.initial();

  DateTime? _openStart;
  bool _firstFrameLogged = false;

  String _sinceOpen() {
    if (_openStart == null) return '?';
    return DateTime.now().difference(_openStart!).inMilliseconds.toString();
  }

  MediaKitPlayerRepository(this._settings) {
    _buildEngine();
  }

  /// (Re)create the player + video controller. The [PlaybackSettings] decide
  /// the output [VideoControllerConfiguration.width/height] (the downscale used
  /// by Part 4 / 2c fallback) and [hwdec].
  void _buildEngine() {
    _player = Player();
    // Hardware acceleration (MediaCodec/GPU) is on by default; set explicitly
    // so a future config change cannot silently disable it.
    //
    // Surface-direct path for 4K: attach the Android Surface to MediaCodec.
    // We do NOT force vo (leave it to media_kit's default) and explicitly
    // request the 'mediacodec' hwdec so the decoder renders straight to the
    // Surface instead of falling back to the slow "frame by frame" copy path.
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        androidAttachSurfaceAfterVideoParameters: true,
        hwdec: 'mediacodec',
        width: _settings.width,
        height: _settings.height,
      ),
    );
    _controller.id.addListener(() {
      _textureNotifier.value = _controller.id.value;
    });
    _textureNotifier.value = _controller.id.value;
    _wire();
    AppLogger.i('MediaKitPlayerRepository engine built (resolution=${_settings.mode}).');
  }

  void _wire() {
    _player.stream.playing.listen((v) {
      _emit(isPlaying: v, isOpening: false);
      if (v) AppLogger.i('MILESTONE playing=true at +${_sinceOpen()} ms');
    });
    _player.stream.position.listen((v) {
      _emit(position: v);
      if (!_firstFrameLogged && v.inMilliseconds > 0) {
        _firstFrameLogged = true;
        AppLogger.i('MILESTONE first frame presented at +${_sinceOpen()} ms');
      }
    });
    _player.stream.duration.listen((v) => _emit(duration: v));
    _player.stream.buffering.listen((v) {
      _emit(isBuffering: v);
      AppLogger.i('MILESTONE buffering=$v at +${_sinceOpen()} ms');
    });
    _player.stream.volume.listen((v) => _emit(volume: v / 100.0));
    _player.stream.width.listen((v) {
      _emit(width: v);
      if (v != null) AppLogger.i('MILESTONE width=$v at +${_sinceOpen()} ms');
    });
    _player.stream.height.listen((v) {
      _emit(height: v);
      if (v != null) AppLogger.i('MILESTONE height=$v at +${_sinceOpen()} ms');
    });
    _player.stream.track.listen((t) {
      final c = t.video.codec;
      if (c != null && c.isNotEmpty) _emit(codec: c);
    });
    _player.stream.log.listen(_handleLog);
    _player.stream.error.listen((e) {
      if (e.isNotEmpty) {
        AppLogger.e('Playback error: $e');
        _emit(error: e);
        _maybeFlagSoftwareDecode(e);
      }
    });
  }

  void _handleLog(PlayerLog log) {
    final level = log.level.toLowerCase();
    if (level == 'error' || level == 'warn' || level == 'fatal') {
      AppLogger.w('[mpv ${log.prefix}] ${log.text}');
    }
    _maybeFlagSoftwareDecode(log.text);
  }

  /// Detect a hardware-decode fallback (codec could not be opened by MediaCodec
  /// or mpv switched to software decoding / frame-by-frame) and flag it so the
  /// UI can warn.
  void _maybeFlagSoftwareDecode(String text) {
    final lower = text.toLowerCase();
    final mentionsCodec = lower.contains('codec') || lower.contains('кодек');
    final mentionsOpen = lower.contains('open') || lower.contains('откр');
    final codecFailed = lower.contains('could not open codec') ||
        (mentionsCodec && mentionsOpen) ||
        lower.contains('using software decoding') ||
        lower.contains('frame by frame');
    if (!codecFailed) return;
    if (!_current.hardwareAccelerated) return; // already flagged once
    AppLogger.w('Hardware decode unavailable for ${_current.codec ?? 'video'}.');
    _emit(
      hardwareAccelerated: false,
      decodeWarning: _decodeWarningText(),
    );
  }

  String _decodeWarningText() {
    final label = _codecLabel(_current.codec);
    final codecPart = label != null ? ' Кодек: $label.' : '';
    return 'Аппаратный декодер недоступен — включён медленный софтверный.'
        '$codecPart Ожидайте низкий FPS. Используйте H.264/HEVC '
        'или понизьте разрешение в настройках (1080p/720p).';
  }

  static String? _codecLabel(String? codec) {
    switch (codec?.toLowerCase()) {
      case 'av01':
      case 'av1':
        return 'AV1';
      case 'h264':
      case 'avc':
        return 'H.264';
      case 'hevc':
      case 'h265':
        return 'H.265/HEVC';
      case 'vp9':
        return 'VP9';
      case 'vp8':
        return 'VP8';
      default:
        return null;
    }
  }

  void _emit({
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    bool? isBuffering,
    double? volume,
    int? width,
    int? height,
    String? error,
    String? codec,
    bool? hardwareAccelerated,
    String? decodeWarning,
    bool? isOpening,
  }) {
    _current = _current.copyWith(
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      isBuffering: isBuffering,
      volume: volume,
      width: width,
      height: height,
      error: error,
      codec: codec,
      hardwareAccelerated: hardwareAccelerated,
      decodeWarning: decodeWarning,
      isOpening: isOpening,
    );
    if (!_statusController.isClosed) _statusController.add(_current);
  }

  @override
  ValueListenable<int?> get textureId => _textureNotifier;

  @override
  Stream<PlayerStatus> get status => _statusController.stream;

  @override
  Future<void> open(String path) async {
    _currentPath = path;
    _openStart = DateTime.now();
    _firstFrameLogged = false;
    _emit(isOpening: true);
    final sw = Stopwatch()..start();
    AppLogger.i('OPEN start: $path');
    if (path.startsWith('fd://')) {
      // Content-URI file descriptor opened directly in the engine — no cache
      // copy (see NativeVideoPicker). Skip stat; the path is not a real file.
      AppLogger.i('OPEN fd:// open — no copy, no File stat.');
    } else {
      try {
        final f = File(path);
        if (f.existsSync()) {
          final size = f.lengthSync();
          AppLogger.i(
            'OPEN file exists, size=${(size / 1024 / 1024).toStringAsFixed(1)} MB',
          );
        } else {
          AppLogger.w('OPEN file NOT found: $path');
        }
      } catch (e, st) {
        AppLogger.w('OPEN file stat failed: $e\n$st');
      }
    }
    try {
      await _player.open(Media(path));
      AppLogger.i('OPEN player.open() returned in ${sw.elapsedMilliseconds} ms');
    } catch (e, st) {
      AppLogger.e(
        'OPEN player.open() FAILED after ${sw.elapsedMilliseconds} ms: $e\n$st',
      );
      rethrow;
    } finally {
      _emit(isOpening: false);
    }
  }

  @override
  Future<void> setResolution(ResolutionMode mode) async {
    if (_settings.mode == mode) return;
    _settings.mode = mode;
    final path = _currentPath;
    AppLogger.i('Resolution change -> ${mode.name}; recreating engine.');
    try {
      await _player.stop();
    } catch (e, st) {
      AppLogger.e('stop on res change failed: $e\n$st');
    }
    try {
      await _player.dispose();
    } catch (e, st) {
      AppLogger.e('player dispose on res change failed: $e\n$st');
    }
    _buildEngine();
    if (path != null) {
      try {
        await _player.open(Media(path));
        AppLogger.i('Reopened after resolution change: $path');
      } catch (e, st) {
        AppLogger.e('Reopen after res change FAILED: $e\n$st');
      }
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume((volume.clamp(0.0, 1.0) * 100.0));

  @override
  Future<void> dispose() async {
    AppLogger.i('Disposing player engine.');
    try {
      // Stop playback so audio/video cannot continue in the background
      // (e.g. after the user presses back).
      await _player.stop();
    } catch (e, st) {
      AppLogger.e('player.stop failed: $e\n$st');
    }
    await _player.dispose();
    await _statusController.close();
  }
}
