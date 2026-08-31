import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Renders the decoded video frame using the engine's Flutter texture id.
///
/// The same [textureId] is reused for both VR eye-viewports, so a single AV1
/// decode feeds the whole split-screen output. 
/// Wrapped in ClipRRect for immersive rounded corners.
class VideoSurface extends StatelessWidget {
  final ValueListenable<int?> textureId;

  const VideoSurface(this.textureId, {super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: textureId,
      builder: (context, id, _) {
        if (id == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(24.0), // Закругление для эффекта погружения
          child: SizedBox.expand(
            child: Texture(textureId: id),
          ),
        );
      },
    );
  }
}