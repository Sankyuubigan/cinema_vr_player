import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/utils/logger.dart';
import '../../../media_library/domain/entities/media_library_models.dart';
import '../../../recent/data/recent_videos_service.dart';
import '../../data/datasources/native_video_picker.dart';
import '../../domain/entities/player_status.dart';
import '../../domain/entities/resolution_mode.dart';
import '../../domain/entities/video_source.dart';
import '../../domain/entities/view_mode.dart';
import '../../domain/repositories/player_repository.dart';
import 'player_state.dart';

/// Drives playback + view-mode + in-VR playlist switching from [PlayerRepository].
class PlayerCubit extends Cubit<PlayerState> {
  final PlayerRepository _repository;
  final NativeVideoPicker _picker;
  final RecentVideosService _recentService;
  StreamSubscription<PlayerStatus>? _subscription;

  PlayerCubit(
    this._repository,
    this._picker,
    this._recentService,
    String? filePath, {
    ViewMode initialViewMode = ViewMode.normal,
    String? initialUri,
    String? initialTitle,
    String? initialFolderTitle,
    List<MediaVideoEntry> initialPlaylist = const [],
    int initialIndex = -1,
    bool? initialVrBrowserOpen,
  }) : super(
          PlayerState.initial(
            filePath,
            viewMode: initialViewMode,
            currentUri: initialUri,
            currentTitle: initialTitle,
            currentFolderTitle: initialFolderTitle,
            playlist: initialPlaylist,
            currentIndex: initialIndex,
            vrBrowserOpen: initialVrBrowserOpen ?? (filePath == null),
          ),
        ) {
    _subscription = _repository.status.listen((status) {
      if (!isClosed) {
        emit(state.copyWith(status: status));
      }
    });
  }

  Future<void> load() async {
    if (state.filePath == null) return;
    await _repository.open(state.filePath!);
  }

  Future<void> openFromLibrary(
    MediaVideoEntry entry, {
    List<MediaVideoEntry>? playlist,
    String? folderTitle,
  }) async {
    if (state.isSwitchingVideo) return;

    final nextList = playlist != null && playlist.isNotEmpty
        ? playlist
        : (state.playlist.isNotEmpty ? state.playlist : [entry]);
    var nextIndex = nextList.indexWhere((e) => e.uri == entry.uri);
    if (nextIndex < 0) nextIndex = 0;

    final oldPath = state.filePath;
    emit(
      state.copyWith(
        isSwitchingVideo: true,
        vrBrowserOpen: false,
        currentUri: entry.uri,
        currentTitle: entry.name,
        currentFolderTitle: folderTitle ?? entry.folderName ?? state.currentFolderTitle,
        playlist: nextList,
        currentIndex: nextIndex,
      ),
    );

    try {
      final fdUrl = await _picker.openFromUri(entry.uri);
      if (isClosed) return;
      if (fdUrl == null) {
        AppLogger.e('openFromLibrary failed to open fd for ${entry.uri}');
        emit(
          state.copyWith(
            isSwitchingVideo: false,
            status: state.status.copyWith(
              error: 'Не удалось открыть «${entry.name}».',
              isOpening: false,
              clearOpeningStage: true,
            ),
          ),
        );
        return;
      }

      await _recentService.add(
        VideoSource(fdUrl, entry.name, uri: entry.uri),
      );
      if (isClosed) return;

      emit(state.copyWith(filePath: fdUrl));
      await _repository.open(fdUrl);

      if (oldPath != null && oldPath != fdUrl) {
        await _picker.releasePath(oldPath);
      }
    } catch (e, st) {
      AppLogger.e('openFromLibrary failed: $e\n$st');
    } finally {
      if (!isClosed) {
        emit(state.copyWith(isSwitchingVideo: false));
      }
    }
  }

  Future<void> playNext() async {
    if (!state.hasNext) return;
    final next = state.playlist[state.currentIndex + 1];
    await openFromLibrary(next);
  }

  Future<void> playPrevious() async {
    if (!state.hasPrevious) return;
    final prev = state.playlist[state.currentIndex - 1];
    await openFromLibrary(prev);
  }

  void openVrBrowser() {
    if (state.filePath != null && state.status.isPlaying) {
      _repository.pause();
    }
    emit(state.copyWith(vrBrowserOpen: true));
  }

  void closeVrBrowser() {
    if (state.filePath == null) return;
    emit(state.copyWith(vrBrowserOpen: false));
  }

  void toggleVrBrowser() {
    if (state.vrBrowserOpen) {
      closeVrBrowser();
    } else {
      openVrBrowser();
    }
  }

  Future<void> togglePlay() async {
    if (state.filePath == null || state.status.error != null) return;
    await _repository.playOrPause();
  }

  Future<void> play() => _repository.play();

  Future<void> pause() => _repository.pause();

  Future<void> seek(Duration position) => _repository.seek(position);

  Future<void> seekBy(Duration delta) =>
      _repository.seek(state.status.position + delta);

  Future<void> setVolume(double volume) => _repository.setVolume(volume);

  Future<void> setResolution(ResolutionMode mode) =>
      _repository.setResolution(mode);

  void toggleViewMode() {
    final next =
        state.viewMode == ViewMode.normal ? ViewMode.vr : ViewMode.normal;
    emit(
      state.copyWith(
        viewMode: next,
        vrBrowserOpen: next == ViewMode.vr ? (state.filePath == null) : false,
      ),
    );
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    await super.close();
  }
}