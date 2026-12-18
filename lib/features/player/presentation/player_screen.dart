import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/di.dart';
import '../../../core/utils/logger.dart';
import '../../media_library/domain/entities/media_library_models.dart';
import '../../media_library/domain/repositories/media_library_repository.dart';
import '../../media_library/presentation/cubit/vr_browser_cubit.dart';
import '../../recent/data/playback_progress_service.dart';
import '../../recent/data/recent_videos_service.dart';
import '../data/datasources/native_video_picker.dart';
import '../domain/entities/view_mode.dart';
import '../domain/repositories/player_repository.dart';
import 'cinema/cinema_view.dart';
import 'cinema/gyroscope_controller.dart';
import 'cubit/player_cubit.dart';
import 'cubit/player_state.dart';
import 'vr/vr_view.dart';

/// Hosts the player: picks the normal or VR view based on [PlayerState].
/// Can also launch straight into VR mode without a video pre-selected so the
/// user can browse folders and switch videos inside the headset.
class PlayerScreen extends StatefulWidget {
  final String? filePath;
  final ViewMode initialViewMode;
  final String? initialUri;
  final String? initialTitle;
  final String? initialFolderTitle;
  final List<MediaVideoEntry> initialPlaylist;
  final int initialIndex;
  final MediaFolderEntry? initialFolder;

  const PlayerScreen({
    super.key,
    this.filePath,
    this.initialViewMode = ViewMode.normal,
    this.initialUri,
    this.initialTitle,
    this.initialFolderTitle,
    this.initialPlaylist = const [],
    this.initialIndex = -1,
    this.initialFolder,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final PlayerCubit _cubit;
  late final VrBrowserCubit _browserCubit;
  late final GyroscopeController _gyro;
  // Get a FRESH instance from the factory every time the screen is created.
  final PlayerRepository _repository = sl<PlayerRepository>();
  bool _released = false;

  @override
  void initState() {
    super.initState();
    _cubit = PlayerCubit(
      _repository,
      sl<NativeVideoPicker>(),
      sl<RecentVideosService>(),
      sl<PlaybackProgressService>(),
      sl<MediaLibraryRepository>(),
      widget.filePath,
      initialViewMode: widget.initialViewMode,
      initialUri: widget.initialUri,
      initialTitle: widget.initialTitle,
      initialFolderTitle: widget.initialFolderTitle,
      initialPlaylist: widget.initialPlaylist,
      initialIndex: widget.initialIndex,
      initialVrBrowserOpen:
          widget.initialViewMode == ViewMode.vr && widget.filePath == null,
    );
    _browserCubit = VrBrowserCubit(
      sl<MediaLibraryRepository>(),
      sl<RecentVideosService>(),
    )..init(initialFolder: widget.initialFolder);
    _gyro = GyroscopeController();
    _gyro.start();
    sl<NativeVideoPicker>().setKeepScreenOn(true);
    _cubit.load();
  }

  /// Stop playback, free the engine, and only then close the active file
  /// descriptor and release keep-screen-on.
  Future<void> _releasePlayer(String? activePath) async {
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
    if (activePath != null) {
      try {
        await sl<NativeVideoPicker>().releasePath(activePath);
      } catch (e, st) {
        AppLogger.e('release video fd on exit failed: $e\n$st');
      }
    }
    try {
      await sl<NativeVideoPicker>().setKeepScreenOn(false);
    } catch (e, st) {
      AppLogger.e('clear keepScreenOn failed: $e\n$st');
    }
  }

  @override
  void dispose() {
    final activePath = _cubit.state.filePath;
    unawaited(_cubit.saveCurrentProgress(flush: true));
    _gyro.dispose();
    unawaited(_releasePlayer(activePath));
    _browserCubit.close();
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocBuilder<PlayerCubit, PlayerState>(
        bloc: _cubit,
        builder: (context, state) {
          if (state.viewMode == ViewMode.vr) {
            return VrView(
              repository: _repository,
              cubit: _cubit,
              browserCubit: _browserCubit,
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