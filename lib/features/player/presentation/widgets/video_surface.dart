import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Renders the decoded video frame using the engine's Flutter texture id.
///
/// The same [textureId] is reused for both VR eye-viewports so a single decode
/// feeds the whole split-screen output. Preserves the video's aspect ratio
/// without per-frame offscreen rounded-corner clipping.
class VideoSurface extends StatelessWidget {
  final ValueListenable<int?> textureId;
  final double aspectRatio;

  const VideoSurface(
    this.textureId, {
    super.key,
    this.aspectRatio = 16 / 9,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: textureId,
      builder: (context, id, _) {
        if (id == null) {
          return const ColoredBox(color: Colors.black);
        }
        return ColoredBox(
          color: Colors.black,
          child: Center(
            child: AspectRatio(
              aspectRatio: aspectRatio > 0 ? aspectRatio : 16 / 9,
              child: Texture(textureId: id),
            ),
          ),
        );
      },
    );
  }
}