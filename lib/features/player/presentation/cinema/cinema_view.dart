import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/listenables.dart';
import '../../domain/repositories/player_repository.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import '../widgets/controls_overlay.dart';
import '../widgets/look_transform.dart';
import '../widgets/player_loading_overlay.dart';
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
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        children: [
          BlocSelector<PlayerCubit, PlayerState, double>(
            bloc: widget.cubit,
            selector: (state) {
              final w = state.status.width;
              final h = state.status.height;
              if (w != null && h != null && w > 0 && h > 0) {
                return w / h;
              }
              return 16 / 9;
            },
            builder: (context, aspectRatio) {
              return ValueListenableBuilder2<Offset, double>(
                firstListenable: widget.gyro.look,
                secondListenable: _zoom,
                child: RepaintBoundary(
                  child: VideoSurface(
                    widget.repository.textureId,
                    aspectRatio: aspectRatio,
                  ),
                ),
                builder: (context, look, zoom, child) {
                  return Transform(
                    alignment: Alignment.center,
                    transform: lookAroundTransform(
                      yaw: look.dx,
                      pitch: look.dy,
                      planeScale: zoom,
                    ),
                    child: child,
                  );
                },
              );
            },
          ),
          ControlsOverlay(
            cubit: widget.cubit,
            gyro: widget.gyro,
            zoom: _zoom,
          ),
          PlayerLoadingOverlay(
            cubit: widget.cubit,
            showBackButton: true,
          ),
        ],
      ),
    );
  }
}