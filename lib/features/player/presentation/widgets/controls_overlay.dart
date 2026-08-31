import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';

/// Touch controls overlay for normal (non-VR) mode.
/// Tap anywhere to toggle visibility; auto-hides after a few seconds.
class ControlsOverlay extends StatefulWidget {
  final PlayerCubit cubit;

  const ControlsOverlay(this.cubit, {super.key});

  @override
  State<ControlsOverlay> createState() => _ControlsOverlayState();
}

class _ControlsOverlayState extends State<ControlsOverlay> {
  bool _visible = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_visible) {
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  void _onTap() {
    setState(() => _visible = !_visible);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  String _format(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours.toString().padLeft(2, '0')}:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    // A full-screen toggle layer (always present so taps are never lost after
    // auto-hide) sits behind the controls. Tapping the video area shows/hides
    // the controls; the controls panel itself absorbs taps so pressing a
    // button does not also toggle the overlay.
    return Stack(
      children: [
        GestureDetector(
          onTap: _onTap,
          behavior: HitTestBehavior.opaque,
          child: const SizedBox.expand(),
        ),
        if (_visible)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: () {},
              behavior: HitTestBehavior.opaque,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withOpacity(0.6),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _ProgressAndButtons(cubit: widget.cubit, format: _format),
                    const SizedBox(height: 8),
                    _VolumeRow(cubit: widget.cubit),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProgressAndButtons extends StatelessWidget {
  final PlayerCubit cubit;
  final String Function(Duration) format;

  const _ProgressAndButtons({required this.cubit, required this.format});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        final status = state.status;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    format(status.position),
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Slider(
                      value: status.duration.inSeconds > 0
                          ? status.position.inSeconds
                              .clamp(0, status.duration.inSeconds)
                              .toDouble()
                          : 0,
                      max: status.duration.inSeconds > 0
                          ? status.duration.inSeconds.toDouble()
                          : 1,
                      onChanged: (v) =>
                          cubit.seek(Duration(seconds: v.toInt())),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    format(status.duration),
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
              IconButton(
                icon: Icon(
                  status.isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.white,
                  size: 42,
                ),
                onPressed: () => cubit.togglePlay(),
              ),
              if (status.decodeWarning != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '⚠ ${status.decodeWarning}',
                    style: const TextStyle(color: Colors.amber),
                  ),
                ),
              if (status.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Ошибка: ${status.error}',
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _VolumeRow extends StatelessWidget {
  final PlayerCubit cubit;

  const _VolumeRow({required this.cubit});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        final volume = state.status.volume;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Icon(Icons.volume_up, color: Colors.white),
              Expanded(
                child: Slider(
                  value: volume,
                  onChanged: (v) => cubit.setVolume(v),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
