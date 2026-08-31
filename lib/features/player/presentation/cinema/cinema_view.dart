import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/listenables.dart';
import '../../domain/repositories/player_repository.dart';
import '../cubit/player_cubit.dart';
import '../widgets/controls_overlay.dart';
import '../widgets/look_transform.dart';
import '../widgets/video_surface.dart';
import 'gyroscope_controller.dart';

/// Immersive single-screen "cinema" view with world-anchored look-around and
/// touch controls.
class CinemaView extends StatefulWidget {
  final PlayerRepository repository;
  final PlayerCubit cubit;
  final GyroscopeController gyro;

  const CinemaView({
    super.key,
    required this.repository,
    required this.cubit,
    required this.gyro,
  });

  @override
  State<CinemaView> createState() => _CinemaViewState();
}

class _CinemaViewState extends State<CinemaView> {
  final ValueNotifier<double> _zoom = ValueNotifier(AppConstants.defaultPlaneScale);

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ValueListenableBuilder2<Offset, double>(
          firstListenable: widget.gyro.look,
          secondListenable: _zoom,
          builder: (context, look, zoom, _) {
            return Transform(
              alignment: Alignment.center,
              transform: lookAroundTransform(yaw: look.dx, pitch: look.dy, planeScale: zoom),
              child: VideoSurface(widget.repository.textureId),
            );
          },
        ),
        ControlsOverlay(
          cubit: widget.cubit,
          gyro: widget.gyro,
          zoom: _zoom,
        ),
      ],
    );
  }
}