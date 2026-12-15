/// Output resolution mode for the video engine.
enum ResolutionMode {
  /// Render at the source resolution (no downscale). Requires a working
  /// hardware decoder + Surface on the device for 4K to be smooth.
  native,

  /// Downscale output render scale — lighter for weak devices.
  p1080,

  /// Minimal render scale for heavy files.
  p720,
}

/// In-memory playback settings. Default is [ResolutionMode.native].
class PlaybackSettings {
  ResolutionMode mode;

  PlaybackSettings([this.mode = ResolutionMode.native]);

  double get scale {
    switch (mode) {
      case ResolutionMode.p1080:
        return 0.5;
      case ResolutionMode.p720:
        return 0.35;
      case ResolutionMode.native:
        return 1.0;
    }
  }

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