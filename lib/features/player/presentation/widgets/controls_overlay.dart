import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../vr_calibration/presentation/screens/viewer_settings_screen.dart';
import '../../domain/entities/resolution_mode.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import '../settings/settings_screen.dart';

/// Touch controls overlay for normal (non-VR) mode.
/// Contains all playback, zoom, recenter, and navigation buttons.
class ControlsOverlay extends StatefulWidget {
  final PlayerCubit cubit;
  final GyroscopeController gyro;
  final ValueNotifier<double> zoom;

  const ControlsOverlay({
    super.key,
    required this.cubit,
    required this.gyro,
    required this.zoom,
  });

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
      _hideTimer = Timer(const Duration(seconds: 4), () {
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
    return Stack(
      children: [
        GestureDetector(
          onTap: _onTap,
          behavior: HitTestBehavior.opaque,
          child: const SizedBox.expand(),
        ),
        if (_visible) ...[
          // Top Bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withOpacity(0.8), Colors.transparent],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          tooltip: 'Назад',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.settings, color: Colors.white),
                          tooltip: 'Настройки',
                          onPressed: () async {
                            _hideTimer?.cancel();
                            await Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const SettingsScreen()),
                            );
                            widget.cubit.setResolution(sl<PlaybackSettings>().mode);
                            _scheduleHide();
                          },
                        ),
                      ],
                    ),
                    Expanded(
                      child: BlocSelector<PlayerCubit, PlayerState, String?>(
                        bloc: widget.cubit,
                        selector: (s) => s.currentTitle,
                        builder: (context, title) {
                          if (title == null || title.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.tune, color: Colors.white),
                          tooltip: 'Калибровка VR',
                          onPressed: () async {
                            _hideTimer?.cancel();
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ViewerSettingsScreen(),
                              ),
                            );
                            _scheduleHide();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.visibility, color: Colors.white),
                          tooltip: 'VR Режим',
                          onPressed: () => widget.cubit.toggleViewMode(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Bottom Bar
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
                      Colors.black.withOpacity(0.95),
                      Colors.black.withOpacity(0.6),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _ExtraControls(gyro: widget.gyro, zoom: widget.zoom),
                        const SizedBox(height: 12),
                        _ProgressAndButtons(
                          cubit: widget.cubit,
                          format: _format,
                          onInteraction: _scheduleHide,
                        ),
                        const SizedBox(height: 12),
                        _VolumeRow(cubit: widget.cubit),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]
      ],
    );
  }
}

class _ExtraControls extends StatelessWidget {
  final GyroscopeController gyro;
  final ValueNotifier<double> zoom;

  const _ExtraControls({required this.gyro, required this.zoom});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          icon: const Icon(Icons.zoom_out, color: Colors.white),
          tooltip: 'Уменьшить экран',
          onPressed: () {
            zoom.value = (zoom.value - AppConstants.zoomStep)
                .clamp(AppConstants.minPlaneScale, AppConstants.maxPlaneScale);
          },
        ),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.center_focus_strong, color: Colors.white),
          tooltip: 'Центрировать',
          onPressed: () => gyro.recenter(),
        ),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.zoom_in, color: Colors.white),
          tooltip: 'Увеличить экран',
          onPressed: () {
            zoom.value = (zoom.value + AppConstants.zoomStep)
                .clamp(AppConstants.minPlaneScale, AppConstants.maxPlaneScale);
          },
        ),
      ],
    );
  }
}

class _ProgressAndButtons extends StatefulWidget {
  final PlayerCubit cubit;
  final String Function(Duration) format;
  final VoidCallback onInteraction;

  const _ProgressAndButtons({
    required this.cubit,
    required this.format,
    required this.onInteraction,
  });

  @override
  State<_ProgressAndButtons> createState() => _ProgressAndButtonsState();
}

class _ProgressAndButtonsState extends State<_ProgressAndButtons> {
  double? _dragSeconds;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: widget.cubit,
      builder: (context, state) {
        final status = state.status;
        final maxSec = status.duration.inSeconds > 0
            ? status.duration.inSeconds.toDouble()
            : 1.0;
        final currentSec = (_dragSeconds ??
                (status.duration.inSeconds > 0
                    ? status.position.inSeconds
                        .clamp(0, status.duration.inSeconds)
                        .toDouble()
                    : 0.0))
            .clamp(0.0, maxSec);

        return Column(
          children: [
            Row(
              children: [
                Text(
                  widget.format(Duration(seconds: currentSec.round())),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Slider(
                    value: currentSec,
                    max: maxSec,
                    onChangeStart: (v) {
                      widget.onInteraction();
                      setState(() => _dragSeconds = v);
                    },
                    onChanged: (v) {
                      widget.onInteraction();
                      setState(() => _dragSeconds = v);
                    },
                    onChangeEnd: (v) {
                      setState(() => _dragSeconds = null);
                      widget.cubit.seek(Duration(seconds: v.round()));
                      widget.onInteraction();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  widget.format(status.duration),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (state.playlist.length > 1)
                  IconButton(
                    icon: const Icon(Icons.skip_previous),
                    color: state.hasPrevious ? Colors.white : Colors.white30,
                    iconSize: 36,
                    tooltip: 'Предыдущее видео',
                    onPressed: state.hasPrevious
                        ? () {
                            widget.onInteraction();
                            widget.cubit.playPrevious();
                          }
                        : null,
                  ),
                IconButton(
                  icon: const Icon(Icons.replay_10),
                  color: Colors.white,
                  iconSize: 40,
                  onPressed: () {
                    widget.onInteraction();
                    widget.cubit.seekBy(const Duration(seconds: -10));
                  },
                ),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: Icon(
                      status.isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    iconSize: 56,
                    onPressed: () {
                      widget.onInteraction();
                      widget.cubit.togglePlay();
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.forward_10),
                  color: Colors.white,
                  iconSize: 40,
                  onPressed: () {
                    widget.onInteraction();
                    widget.cubit.seekBy(const Duration(seconds: 10));
                  },
                ),
                if (state.playlist.length > 1)
                  IconButton(
                    icon: const Icon(Icons.skip_next),
                    color: state.hasNext ? Colors.white : Colors.white30,
                    iconSize: 36,
                    tooltip: 'Следующее видео',
                    onPressed: state.hasNext
                        ? () {
                            widget.onInteraction();
                            widget.cubit.playNext();
                          }
                        : null,
                  ),
              ],
            ),
            if (status.decodeWarning != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  '⚠ ${status.decodeWarning}',
                  style: const TextStyle(color: Colors.amber),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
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
        return Row(
          children: [
            const Icon(Icons.volume_down, color: Colors.white70),
            Expanded(
              child: Slider(
                value: volume,
                onChanged: (v) => cubit.setVolume(v),
              ),
            ),
            const Icon(Icons.volume_up, color: Colors.white70),
          ],
        );
      },
    );
  }
}