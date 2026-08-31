import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';

import '../widgets/look_transform.dart';
import '../widgets/video_surface.dart';

/// One VR eye viewport: the shared video texture, anchored in the world and
/// looked around with the head. The video is a plane in front of the camera,
/// so turning the phone pans the view across it. Controls live outside this
/// widget (a gaze HUD in [VrView]), so they never move with the gyroscope.
class EyePane extends StatelessWidget {
  final Offset look;
  final double ipdSign;
  final ValueListenable<int?> textureId;

  const EyePane({
    super.key,
    required this.look,
    required this.ipdSign,
    required this.textureId,
  });

  Matrix4 _matrix(Offset look, double ipd) {
    return lookAroundTransform(yaw: look.dx, pitch: look.dy)
      ..translate(ipd * 0.03, 0.0, 0.0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Transform(
          alignment: Alignment.center,
          transform: _matrix(look, ipdSign),
          child: SizedBox.expand(child: VideoSurface(textureId)),
        );
      },
    );
  }
}
