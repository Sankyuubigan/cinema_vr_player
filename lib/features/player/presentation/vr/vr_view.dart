import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/repositories/player_repository.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import 'eye_pane.dart';
import 'gaze_menu.dart';

/// Split-screen (side-by-side) VR view for cardboard-style headsets.
///
/// The video is anchored in the world and looked around with the gyroscope.
/// Controls are a **gaze-and-dwell HUD** ([GazeMenu]) drawn on top of the video
/// — never rotated with the head — and selected by looking at a target and
/// holding the gaze (no touch needed in a headset).
class VrView extends StatelessWidget {
  final PlayerRepository repository;
  final PlayerCubit cubit;
  final GyroscopeController gyro;

  const VrView({
    super.key,
    required this.repository,
    required this.cubit,
    required this.gyro,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Offset>(
      valueListenable: gyro.look,
      builder: (context, look, _) {
        return Stack(
          children: [
            Column(
              children: [
                // Video region (world-anchored, looked around with head).
                // Reticle = gaze pointer.
                Expanded(
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: EyePane(
                              look: look,
                              ipdSign: -1,
                              textureId: repository.textureId,
                            ),
                          ),
                          Container(width: 2, color: Colors.black),
                          Expanded(
                            child: EyePane(
                              look: look,
                              ipdSign: 1,
                              textureId: repository.textureId,
                            ),
                          ),
                        ],
                      ),
                      const Center(child: _Reticle()),
                    ],
                  ),
                ),
              ],
            ),
            // Gaze-and-dwell HUD — fixed on screen, selected by looking.
            GazeMenu(gyro: gyro, cubit: cubit),
            // Progress overlay (open / buffering) — not affected by gyro.
            _ProgressOverlay(cubit: cubit),
          ],
        );
      },
    );
  }
}

/// Visible progress indicator while the engine opens the file or buffers.
/// Never leaves the user with a silently frozen screen (§2.2 / progress rule).
class _ProgressOverlay extends StatelessWidget {
  final PlayerCubit cubit;

  const _ProgressOverlay({required this.cubit});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        final s = state.status;
        if (!s.isOpening && !s.isBuffering) return const SizedBox.shrink();
        final text = s.isOpening ? 'Открытие видео…' : 'Буферизация…';
        return Container(
          color: Colors.black54,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Text(text, style: const TextStyle(color: Colors.white)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Small centre reticle as a head-orientation cue (purely visual).
class _Reticle extends StatelessWidget {
  const _Reticle();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _ReticlePainter(),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.amber
      ..strokeWidth = 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, 8, paint);
    canvas.drawLine(Offset(c.dx - 12, c.dy), Offset(c.dx + 12, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - 12), Offset(c.dx, c.dy + 12), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
