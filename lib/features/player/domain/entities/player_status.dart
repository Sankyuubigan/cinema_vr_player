/// Immutable snapshot of the playback engine state (domain entity).
class PlayerStatus {
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final bool isBuffering;
  final bool isOpening;
  final double volume; // 0.0 - 1.0
  final int? width;
  final int? height;
  final String? error;

  /// Active video codec (e.g. "av01", "h264", "hevc"), if known.
  final String? codec;

  /// True when the frame is decoded by a hardware (MediaCodec/GPU) path.
  /// False means media_kit fell back to slow software decoding — playback of
  /// high-resolution/AV1 content will stutter. Surfaced honestly to the UI (§2.2).
  final bool hardwareAccelerated;

  /// Non-null when decoding is degraded (software fallback / codec open failed).
  /// Shown to the user so they understand why FPS is low.
  final String? decodeWarning;

  const PlayerStatus({
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isBuffering = false,
    this.isOpening = false,
    this.volume = 1.0,
    this.width,
    this.height,
    this.error,
    this.codec,
    this.hardwareAccelerated = true,
    this.decodeWarning,
  });

  factory PlayerStatus.initial() => const PlayerStatus();

  PlayerStatus copyWith({
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    bool? isBuffering,
    bool? isOpening,
    double? volume,
    int? width,
    int? height,
    String? error,
    String? codec,
    bool? hardwareAccelerated,
    String? decodeWarning,
  }) {
    return PlayerStatus(
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isBuffering: isBuffering ?? this.isBuffering,
      isOpening: isOpening ?? this.isOpening,
      volume: volume ?? this.volume,
      width: width ?? this.width,
      height: height ?? this.height,
      error: error ?? this.error,
      codec: codec ?? this.codec,
      hardwareAccelerated: hardwareAccelerated ?? this.hardwareAccelerated,
      decodeWarning: decodeWarning ?? this.decodeWarning,
    );
  }
}
