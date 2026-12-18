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
  final List<StreamSubscription<dynamic>> _subs = [];
  VoidCallback? _textureListener;
  String? _currentPath;

  final StreamController<PlayerStatus> _statusController =
      StreamController<PlayerStatus>.broadcast();

  PlayerStatus _current = PlayerStatus.initial();

  DateTime? _openStart;
  bool _firstFrameLogged = false;
  bool _firstFrameSignaled = false;
  bool _firstFrameShown = false;
  bool _disposed = false;
  Duration? _pendingResumePosition;
  bool _resumeSeekIssued = false;
  Timer? _resumeFallbackTimer;

  String _sinceOpen() {
    if (_openStart == null) return '?';
    return DateTime.now().difference(_openStart!).inMilliseconds.toString();
  }

  MediaKitPlayerRepository(this._settings) {
    _buildEngine();
  }

  /// (Re)create the player + video controller using [PlaybackSettings.scale].
  ///
  /// `hwdec` is forced to the zero-copy MediaCodec path on Android: mpv 0.36's
  /// `auto-safe` never selects it (the `mediacodec` entry is not whitelisted)
  /// and falls back to `mediacodec-copy`, which decodes in hardware but then
  /// copies every frame through system memory. On Snapdragon 835 that caps
  /// 4K@30/60 at ~5–25 fps, while zero-copy plays the same files in realtime.
  void _buildEngine() {
    _player = Player(
      configuration: const PlayerConfiguration(
        logLevel: MPVLogLevel.warn,
        bufferSize: 16 * 1024 * 1024,
        protocolWhitelist: [
          'udp',
          'rtp',
          'tcp',
          'tls',
          'data',
          'file',
          'http',
          'https',
          'crypto',
          'fd',
        ],
      ),
    );
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        hwdec: Platform.isAndroid ? 'mediacodec,mediacodec-copy' : null,
        scale: _settings.scale,
      ),
    );
    _textureListener = () {
      _textureNotifier.value = _controller.id.value;
    };
    _controller.id.addListener(_textureListener!);
    _textureNotifier.value = _controller.id.value;
    _wire();
    AppLogger.i(
      'MediaKitPlayerRepository engine built '
      '(resolution=${_settings.mode}, scale=${_settings.scale}).',
    );
  }

  Future<void> _disposeEngine() async {
    _resumeFallbackTimer?.cancel();
    _resumeFallbackTimer = null;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    if (_textureListener != null) {
      _controller.id.removeListener(_textureListener!);
      _textureListener = null;
    }
    _textureNotifier.value = null;
    try {
      await _player.stop();
    } catch (e, st) {
      AppLogger.e('player.stop failed: $e\n$st');
    }
    try {
      await _player.dispose();
    } catch (e, st) {
      AppLogger.e('player.dispose failed: $e\n$st');
    }
  }

  void _markFirstFrame() {
    if (_firstFrameShown || _disposed) return;
    _firstFrameShown = true;
    AppLogger.i('MILESTONE first frame visible at +${_sinceOpen()} ms');
    _emit(
      hasFirstFrame: true,
      isOpening: false,
      clearOpeningStage: true,
    );
    if (_pendingResumePosition != null && !_resumeSeekIssued) {
      _resumeFallbackTimer?.cancel();
      _resumeFallbackTimer = Timer(
        const Duration(milliseconds: 550),
        _maybeApplyFallbackResume,
      );
    }
  }

  void _maybeApplyFallbackResume() {
    final target = _pendingResumePosition;
    if (target == null || _disposed || _resumeSeekIssued) return;
    final dur = _current.duration;
    if (dur <= Duration.zero) return;
    if (target >= dur - const Duration(seconds: 2)) {
      _pendingResumePosition = null;
      return;
    }
    final pos = _current.position;
    if ((pos - target).abs() <= const Duration(seconds: 3)) {
      _pendingResumePosition = null;
      return;
    }
    if (_firstFrameShown &&
        (pos > const Duration(milliseconds: 250) ||
            (_openStart != null &&
                DateTime.now().difference(_openStart!) >
                    const Duration(milliseconds: 1000)))) {
      _resumeSeekIssued = true;
      _pendingResumePosition = null;
      _resumeFallbackTimer?.cancel();
      _resumeFallbackTimer = null;
      AppLogger.i('Applying fallback resume seek to ${target.inSeconds}s');
      unawaited(
        _player.seek(target).catchError((Object e, StackTrace st) {
          AppLogger.w('Fallback resume seek warning: $e');
        }),
      );
    }
  }

  void _wire() {
    _subs.add(
      _player.stream.playing.listen((v) {
        _emit(isPlaying: v);
        if (v) AppLogger.i('MILESTONE playing=true at +${_sinceOpen()} ms');
      }),
    );
    _subs.add(
      _player.stream.position.listen((v) {
        _emit(position: v);
        if (!_firstFrameLogged && v.inMilliseconds > 0) {
          _firstFrameLogged = true;
          AppLogger.i('MILESTONE position advancing at +${_sinceOpen()} ms');
        }
        if (!_firstFrameShown &&
            v.inMilliseconds > 0 &&
            ((_current.width != null && _current.width! > 0) ||
                v.inMilliseconds >= 400)) {
          _markFirstFrame();
        }
        if (_pendingResumePosition != null) {
          _maybeApplyFallbackResume();
        }
      }),
    );
    _subs.add(
      _player.stream.duration.listen((v) {
        _emit(duration: v);
        if (v > Duration.zero && _pendingResumePosition != null) {
          _maybeApplyFallbackResume();
        }
      }),
    );
    _subs.add(
      _player.stream.buffering.listen((v) {
        _emit(isBuffering: v);
        AppLogger.i('MILESTONE buffering=$v at +${_sinceOpen()} ms');
      }),
    );
    _subs.add(_player.stream.volume.listen((v) => _emit(volume: v / 100.0)));
    _subs.add(
      _player.stream.width.listen((v) {
        _emit(width: v);
        if (v != null && v > 0) {
          AppLogger.i('MILESTONE width=$v at +${_sinceOpen()} ms');
          if (_current.isOpening) {
            _emit(openingStage: 'Декодирование первого кадра…');
          }
          if (_firstFrameSignaled && !_firstFrameShown) {
            _markFirstFrame();
          }
        }
      }),
    );
    _subs.add(
      _player.stream.height.listen((v) {
        _emit(height: v);
        if (v != null && v > 0) {
          AppLogger.i('MILESTONE height=$v at +${_sinceOpen()} ms');
        }
      }),
    );
    _subs.add(
      _player.stream.track.listen((t) {
        final c = t.video.codec;
        if (c != null && c.isNotEmpty) _emit(codec: c);
      }),
    );
    _subs.add(_player.stream.log.listen(_handleLog));
    _subs.add(
      _player.stream.error.listen((e) {
        if (e.isNotEmpty) {
          AppLogger.e('Playback error: $e');
          _emit(error: e, isOpening: false, clearOpeningStage: true);
          _maybeFlagSoftwareDecode(e);
        }
      }),
    );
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
    final codecFailed = lower.contains('could not open codec') ||
        lower.contains('software decod') ||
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
    bool? isOpening,
    bool? hasFirstFrame,
    String? openingStage,
    double? volume,
    int? width,
    int? height,
    String? error,
    String? codec,
    bool? hardwareAccelerated,
    String? decodeWarning,
    bool clearOpeningStage = false,
    bool clearError = false,
    bool clearDecodeWarning = false,
    bool clearVideoMeta = false,
  }) {
    _current = _current.copyWith(
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      isBuffering: isBuffering,
      isOpening: isOpening,
      hasFirstFrame: hasFirstFrame,
      openingStage: openingStage,
      volume: volume,
      width: width,
      height: height,
      error: error,
      codec: codec,
      hardwareAccelerated: hardwareAccelerated,
      decodeWarning: decodeWarning,
      clearOpeningStage: clearOpeningStage,
      clearError: clearError,
      clearDecodeWarning: clearDecodeWarning,
      clearVideoMeta: clearVideoMeta,
    );
    if (!_statusController.isClosed) _statusController.add(_current);
  }

  @override
  ValueListenable<int?> get textureId => _textureNotifier;

  @override
  Stream<PlayerStatus> get status => _statusController.stream;

  @override
  Future<void> open(String path, {Duration? startPosition}) async {
    final hadMedia = _currentPath != null;
    _resumeFallbackTimer?.cancel();
    _resumeFallbackTimer = null;
    if (hadMedia) {
      try {
        await _player.stop();
      } catch (e) {
        AppLogger.w('player.stop before switch warning: $e');
      }
      if (_disposed) return;
    }

    _currentPath = path;
    _openStart = DateTime.now();
    _firstFrameLogged = false;
    _firstFrameSignaled = false;
    _firstFrameShown = false;
    _resumeSeekIssued = false;
    _pendingResumePosition =
        (startPosition != null && startPosition >= const Duration(seconds: 2))
            ? startPosition
            : null;
    _emit(
      isPlaying: false,
      position: Duration.zero,
      duration: Duration.zero,
      isBuffering: false,
      isOpening: true,
      hasFirstFrame: false,
      hardwareAccelerated: true,
      openingStage: 'Инициализация видеовыхода…',
      clearError: true,
      clearDecodeWarning: true,
      clearVideoMeta: true,
    );

    final sw = Stopwatch()..start();
    AppLogger.i('OPEN start: $path');
    if (path.startsWith('fd://')) {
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
      // Ensure VideoController finishes attaching vo/hwdec before opening media.
      try {
        await _controller.platform.future.timeout(const Duration(seconds: 2));
      } catch (e) {
        AppLogger.w('VideoController initialization wait warning: $e');
      }
      if (_disposed) return;

      final platform = _player.platform;
      if (platform is NativePlayer) {
        try {
          await platform.setProperty('sub-auto', 'no');
          await platform.setProperty('audio-file-auto', 'no');
          await platform.setProperty('cache-pause-initial', 'no');
          await platform.setProperty('cache-pause', 'no');
          await platform.setProperty('framedrop', 'vo');
        } catch (e) {
          AppLogger.w('NativePlayer fast-start tuning failed: $e');
        }
      }
      if (_disposed) return;

      unawaited(
        _controller.waitUntilFirstFrameRendered.then((_) {
          if (_disposed) return;
          _firstFrameSignaled = true;
          AppLogger.i(
            'MILESTONE waitUntilFirstFrameRendered at +${_sinceOpen()} ms',
          );
          if ((_current.width != null && _current.width! > 0) ||
              _current.position > Duration.zero) {
            _markFirstFrame();
          }
        }).catchError((Object e) {
          AppLogger.w('waitUntilFirstFrameRendered warning: $e');
        }),
      );

      _emit(openingStage: 'Открытие файла…');
      await _player.open(Media(path, start: _pendingResumePosition));
      AppLogger.i(
        'OPEN player.open() returned in ${sw.elapsedMilliseconds} ms'
        '${_pendingResumePosition != null ? ' (start=${_pendingResumePosition!.inSeconds}s)' : ''}',
      );
      if (!_disposed && !_firstFrameShown && _current.isOpening) {
        _emit(openingStage: 'Подготовка декодера…');
      }
    } catch (e, st) {
      AppLogger.e(
        'OPEN player.open() FAILED after ${sw.elapsedMilliseconds} ms: $e\n$st',
      );
      _emit(error: '$e', isOpening: false, clearOpeningStage: true);
      rethrow;
    }
  }

  @override
  Future<void> setResolution(ResolutionMode mode) async {
    if (_settings.mode == mode) return;
    _settings.mode = mode;
    final path = _currentPath;
    final resumePosition = _current.position;
    final wasPlaying = _current.isPlaying;
    final savedVolume = _current.volume;
    AppLogger.i('Resolution change -> ${mode.name}; recreating engine.');

    await _disposeEngine();
    if (_disposed) return;
    _buildEngine();

    if (path != null) {
      try {
        await open(
          path,
          startPosition:
              resumePosition >= const Duration(seconds: 2) ? resumePosition : null,
        );
        await setVolume(savedVolume);
        if (!wasPlaying) {
          await pause();
        }
        AppLogger.i('Reopened after resolution change: $path');
      } catch (e, st) {
        AppLogger.e('Reopen after res change FAILED: $e\n$st');
      }
    }
  }

  @override
  Future<void> stop() async {
    _resumeFallbackTimer?.cancel();
    _resumeFallbackTimer = null;
    _pendingResumePosition = null;
    _resumeSeekIssued = false;
    _currentPath = null;
    try {
      await _player.stop();
    } catch (e, st) {
      AppLogger.w('player.stop failed: $e\n$st');
    }
    if (!_disposed) {
      _emit(
        isPlaying: false,
        position: Duration.zero,
        duration: Duration.zero,
        isBuffering: false,
        isOpening: false,
        hasFirstFrame: false,
        clearOpeningStage: true,
        clearError: true,
        clearDecodeWarning: true,
        clearVideoMeta: true,
      );
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> seek(Duration position) {
    _resumeFallbackTimer?.cancel();
    _resumeFallbackTimer = null;
    _pendingResumePosition = null;
    _resumeSeekIssued = true;
    return _player.seek(position);
  }

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume((volume.clamp(0.0, 1.0) * 100.0));

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    AppLogger.i('Disposing player engine.');
    await _disposeEngine();
    _textureNotifier.dispose();
    await _statusController.close();
  }
}