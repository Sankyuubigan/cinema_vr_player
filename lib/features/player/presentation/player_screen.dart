import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/di.dart';
import '../../../core/utils/logger.dart';
import '../data/datasources/native_video_picker.dart';
import '../domain/entities/view_mode.dart';
import '../domain/repositories/player_repository.dart';
import 'cinema/cinema_view.dart';
import 'cinema/gyroscope_controller.dart';
import 'cubit/player_cubit.dart';
import 'cubit/player_state.dart';
import 'vr/vr_view.dart';

/// Hosts the player: picks the normal or VR view based on [PlayerState].
class PlayerScreen extends StatefulWidget {
  final String filePath;

  const PlayerScreen({super.key, required this.filePath});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final PlayerCubit _cubit;
  late final GyroscopeController _gyro;
  final PlayerRepository _repository = sl<PlayerRepository>();
  bool _released = false;

  @override
  void initState() {
    super.initState();
    _cubit = PlayerCubit(_repository, widget.filePath);
    _gyro = GyroscopeController();
    _gyro.start();
    _cubit.load();
  }

  /// Stop playback and free the engine. The engine is a DI singleton, so after
  /// disposal we also reset the singleton — otherwise the next opened file would
  /// reuse a disposed player and the current one would keep playing silently in
  /// the background (the reported "stuck in memory" bug). Every failure is
  /// logged (§2.2), never swallowed.
  Future<void> _releasePlayer() async {
    if (_released) return;
    _released = true;
    try {
      await _repository.pause();
    } catch (e, st) {
      AppLogger.e('pause on exit failed: $e\n$st');
    }
    try {
      await _repository.dispose();
    } catch (e, st) {
      AppLogger.e('dispose on exit failed: $e\n$st');
    }
    try {
      sl.resetLazySingleton<PlayerRepository>();
    } catch (e, st) {
      AppLogger.e('reset singleton on exit failed: $e\n$st');
    }
    try {
      await sl<NativeVideoPicker>().releaseLast();
    } catch (e, st) {
      AppLogger.e('release video fd on exit failed: $e\n$st');
    }
  }

  @override
  void dispose() {
    _gyro.dispose();
    // Ensure the engine is released even if the screen is removed without a pop.
    unawaited(_releasePlayer());
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // dispose() releases the engine (pause + dispose + reset singleton), so a
    // back press stops playback instead of leaving it stuck in the background.
    return Scaffold(
      body: BlocBuilder<PlayerCubit, PlayerState>(
        bloc: _cubit,
        builder: (context, state) {
          if (state.viewMode == ViewMode.vr) {
            return VrView(
              repository: _repository,
              cubit: _cubit,
              gyro: _gyro,
            );
          }
          return CinemaView(
            repository: _repository,
            cubit: _cubit,
            gyro: _gyro,
          );
        },
      ),
    );
  }
}
