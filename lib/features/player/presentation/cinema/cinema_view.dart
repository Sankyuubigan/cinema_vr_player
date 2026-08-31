import 'package:flutter/material.dart';

import '../../../../app/di.dart';
import '../../domain/entities/resolution_mode.dart';
import '../../domain/repositories/player_repository.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../settings/settings_screen.dart';
import '../widgets/controls_overlay.dart';
import '../widgets/look_transform.dart';
import '../widgets/video_surface.dart';

/// Immersive single-screen "cinema" view with world-anchored look-around and
/// touch controls. A button switches to VR (split-screen) mode.
class CinemaView extends StatelessWidget {
  final PlayerRepository repository;
  final PlayerCubit cubit;
  final GyroscopeController gyro;

  const CinemaView({
    super.key,
    required this.repository,
    required this.cubit,
    required this.gyro,
  });

  Matrix4 _parallax(Offset look) {
    return lookAroundTransform(yaw: look.dx, pitch: look.dy);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ValueListenableBuilder<Offset>(
          valueListenable: gyro.look,
          builder: (context, look, _) {
            return Transform(
              alignment: Alignment.center,
              transform: _parallax(look),
              child: VideoSurface(repository.textureId),
            );
          },
        ),
        ControlsOverlay(cubit),
        Positioned(
          top: 16,
          right: 16,
          child: FloatingActionButton(
            heroTag: 'vr-toggle',
            backgroundColor: Colors.black54,
            child: const Icon(Icons.visibility, color: Colors.white),
            onPressed: () {
              cubit.toggleViewMode();
            },
          ),
        ),
        Positioned(
          top: 16,
          left: 16,
          child: FloatingActionButton(
            heroTag: 'settings-toggle',
            backgroundColor: Colors.black54,
            child: const Icon(Icons.settings, color: Colors.white),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
              cubit.setResolution(sl<PlaybackSettings>().mode);
            },
          ),
        ),
      ],
    );
  }
}
