/// Output resolution mode for the video engine.
enum ResolutionMode {
  /// Render at the source resolution (no downscale). Requires a working
  /// hardware decoder + Surface on the device for 4K to be smooth.
  native,

  /// Downscale output to 1080p — much lighter for weak devices / when the
  /// MediaCodec Surface path is unavailable (frame-by-frame fallback).
  p1080,

  /// Downscale output to 720p — minimal load.
  p720,
}

/// In-memory playback settings. Default is [ResolutionMode.native].
class PlaybackSettings {
  ResolutionMode mode;

  PlaybackSettings([this.mode = ResolutionMode.native]);

  int? get width {
    switch (mode) {
      case ResolutionMode.p1080:
        return 1920;
      case ResolutionMode.p720:
        return 1280;
      case ResolutionMode.native:
        return null;
    }
  }

  int? get height {
    switch (mode) {
      case ResolutionMode.p1080:
        return 1080;
      case ResolutionMode.p720:
        return 720;
      case ResolutionMode.native:
        return null;
    }
  }
}
