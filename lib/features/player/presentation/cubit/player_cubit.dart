import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/utils/logger.dart';
import '../../../media_library/domain/entities/media_library_models.dart';
import '../../../media_library/domain/repositories/media_library_repository.dart';
import '../../../recent/data/playback_progress_service.dart';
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
  final PlaybackProgressService _progressService;
  final MediaLibraryRepository _libraryRepository;
  StreamSubscription<PlayerStatus>? _subscription;
  Timer? _noticeTimer;

  String? _lastSavedUri;
  int _lastSavedPosSeconds = -1;
  String? _pendingResumeTargetUri;
  Duration? _pendingResumeTarget;

  PlayerCubit(
    this._repository,
    this._picker,
    this._recentService,
    this._progressService,
    this._libraryRepository,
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
      if (isClosed) return;
      emit(state.copyWith(status: status));
      _maybeAutoSaveProgress(status);
    });
  }

  void _maybeAutoSaveProgress(PlayerStatus status) {
    final uri = state.currentUri;
    if (uri == null ||
        state.filePath == null ||
        state.isSwitchingVideo ||
        state.isDeletingVideo ||
        status.isOpening ||
        !status.hasFirstFrame) {
      return;
    }

    if (_pendingResumeTargetUri == uri && _pendingResumeTarget != null) {
      if ((status.position - _pendingResumeTarget!).abs() <=
          const Duration(seconds: 3)) {
        _pendingResumeTargetUri = null;
        _pendingResumeTarget = null;
      } else {
        return;
      }
    }

    final sec = status.position.inSeconds;
    if (_lastSavedUri != uri ||
        !status.isPlaying ||
        (sec - _lastSavedPosSeconds).abs() >= 3) {
      _lastSavedUri = uri;
      _lastSavedPosSeconds = sec;
      unawaited(
        _progressService.savePosition(
          uri,
          status.position,
          duration: status.duration,
        ),
      );
    }
  }

  Future<void> saveCurrentProgress({bool flush = false}) async {
    final uri = state.currentUri;
    if (uri == null ||
        state.filePath == null ||
        state.isSwitchingVideo ||
        state.isDeletingVideo) {
      return;
    }
    if (!state.status.hasFirstFrame && state.status.position <= Duration.zero) {
      return;
    }
    if (_pendingResumeTargetUri == uri &&
        _pendingResumeTarget != null &&
        (state.status.position - _pendingResumeTarget!).abs() >
            const Duration(seconds: 3) &&
        state.status.position < const Duration(seconds: 2)) {
      return;
    }
    _lastSavedUri = uri;
    _lastSavedPosSeconds = state.status.position.inSeconds;
    await _progressService.savePosition(
      uri,
      state.status.position,
      duration: state.status.duration,
      flush: flush,
    );
  }

  Future<void> load() async {
    if (state.filePath == null) return;
    Duration? resumePos;
    if (state.currentUri != null) {
      resumePos = await _progressService.getPosition(state.currentUri!);
    }
    if (isClosed) return;
    _pendingResumeTargetUri = resumePos != null ? state.currentUri : null;
    _pendingResumeTarget = resumePos;
    await _repository.open(state.filePath!, startPosition: resumePos);
  }

  Future<void> openFromLibrary(
    MediaVideoEntry entry, {
    List<MediaVideoEntry>? playlist,
    String? folderTitle,
    Duration? overrideStartPosition,
  }) async {
    if (state.isSwitchingVideo || state.isDeletingVideo) return;

    await saveCurrentProgress(flush: true);
    if (isClosed) return;

    final nextList = playlist != null && playlist.isNotEmpty
        ? playlist
        : (state.playlist.isNotEmpty ? state.playlist : [entry]);
    var nextIndex = nextList.indexWhere((e) => e.uri == entry.uri);
    if (nextIndex < 0) nextIndex = 0;

    final oldPath = state.filePath;
    _lastSavedUri = null;
    _lastSavedPosSeconds = -1;

    emit(
      state.copyWith(
        isSwitchingVideo: true,
        deleteConfirmOpen: false,
        vrBrowserOpen: false,
        currentUri: entry.uri,
        currentTitle: entry.name,
        currentFolderTitle: folderTitle ?? entry.folderName ?? state.currentFolderTitle,
        playlist: nextList,
        currentIndex: nextIndex,
      ),
    );

    try {
      final resumePos =
          overrideStartPosition ?? await _progressService.getPosition(entry.uri);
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

      _pendingResumeTargetUri = resumePos != null ? entry.uri : null;
      _pendingResumeTarget = resumePos;

      emit(state.copyWith(filePath: fdUrl));
      await _repository.open(fdUrl, startPosition: resumePos);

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
    emit(state.copyWith(vrBrowserOpen: true, deleteConfirmOpen: false));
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

  void requestDeleteCurrentVideo() {
    if (state.filePath == null ||
        state.currentUri == null ||
        state.isSwitchingVideo ||
        state.isDeletingVideo) {
      return;
    }
    if (state.status.isPlaying) {
      unawaited(_repository.pause());
    }
    emit(state.copyWith(deleteConfirmOpen: true));
  }

  void cancelDeleteCurrentVideo() {
    if (!state.deleteConfirmOpen) return;
    emit(state.copyWith(deleteConfirmOpen: false));
  }

  void showVrNotice(String message) {
    if (isClosed) return;
    _noticeTimer?.cancel();
    emit(state.copyWith(vrNoticeMessage: message));
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (!isClosed) {
        emit(state.copyWith(clearVrNotice: true));
      }
    });
  }

  Future<bool> confirmDeleteCurrentVideo() async {
    final targetUri = state.currentUri;
    final targetPath = state.filePath;
    if (state.isDeletingVideo || targetUri == null || targetPath == null) {
      return false;
    }

    final targetTitle = state.currentTitle ?? 'видео';
    final savedPos = state.status.position;
    final savedDur = state.status.duration;
    final oldIndex = state.currentIndex;
    final oldPlaylist = state.playlist;
    final folderTitle = state.currentFolderTitle;

    if (state.status.hasFirstFrame || savedPos > Duration.zero) {
      await _progressService.savePosition(
        targetUri,
        savedPos,
        duration: savedDur,
        flush: true,
      );
    }

    _pendingResumeTargetUri = null;
    _pendingResumeTarget = null;
    _lastSavedUri = null;
    _lastSavedPosSeconds = -1;

    emit(
      state.copyWith(
        deleteConfirmOpen: false,
        isDeletingVideo: true,
        clearVrNotice: true,
      ),
    );

    try {
      await _repository.stop();
      await _picker.releasePath(targetPath);
      final deleted = await _libraryRepository.deleteVideo(targetUri);
      if (isClosed) return deleted;

      if (!deleted) {
        emit(
          state.copyWith(
            isDeletingVideo: false,
            clearFilePath: true,
          ),
        );
        showVrNotice('Удаление отменено');
        await openFromLibrary(
          MediaVideoEntry(
            uri: targetUri,
            name: targetTitle,
            folderName: folderTitle,
          ),
          playlist: oldPlaylist,
          folderTitle: folderTitle,
          overrideStartPosition: savedPos,
        );
        return false;
      }

      await _recentService.remove(targetUri);
      await _progressService.remove(targetUri);
      if (isClosed) return true;

      final nextPlaylist =
          oldPlaylist.where((e) => e.uri != targetUri).toList();

      showVrNotice('Файл «$targetTitle» удалён');

      if (nextPlaylist.isNotEmpty) {
        final nextIdx = oldIndex.clamp(0, nextPlaylist.length - 1);
        final nextEntry = nextPlaylist[nextIdx];
        emit(
          state.copyWith(
            isDeletingVideo: false,
            clearFilePath: true,
            clearCurrentUri: true,
          ),
        );
        await openFromLibrary(nextEntry, playlist: nextPlaylist);
      } else {
        emit(
          state.copyWith(
            isDeletingVideo: false,
            clearFilePath: true,
            clearCurrentUri: true,
            clearCurrentTitle: true,
            playlist: const [],
            currentIndex: -1,
            vrBrowserOpen: true,
            status: PlayerStatus.initial(),
          ),
        );
      }
      return true;
    } catch (e, st) {
      AppLogger.e('confirmDeleteCurrentVideo failed: $e\n$st');
      if (isClosed) return false;
      emit(
        state.copyWith(
          isDeletingVideo: false,
          clearFilePath: true,
        ),
      );
      showVrNotice('Ошибка удаления: $e');
      await openFromLibrary(
        MediaVideoEntry(
          uri: targetUri,
          name: targetTitle,
          folderName: folderTitle,
        ),
        playlist: oldPlaylist,
        folderTitle: folderTitle,
        overrideStartPosition: savedPos,
      );
      return false;
    }
  }

  Future<void> togglePlay() async {
    if (state.filePath == null || state.status.error != null) return;
    await _repository.playOrPause();
  }

  Future<void> play() => _repository.play();

  Future<void> pause() async {
    await _repository.pause();
    await saveCurrentProgress(flush: true);
  }

  Future<void> seek(Duration position) {
    final uri = state.currentUri;
    _pendingResumeTargetUri = null;
    _pendingResumeTarget = null;
    final clamped = position < Duration.zero
        ? Duration.zero
        : (state.status.duration > Duration.zero &&
                position > state.status.duration
            ? state.status.duration
            : position);
    if (uri != null) {
      _lastSavedUri = uri;
      _lastSavedPosSeconds = clamped.inSeconds;
      unawaited(
        _progressService.savePosition(
          uri,
          clamped,
          duration: state.status.duration,
        ),
      );
    }
    return _repository.seek(clamped);
  }

  Future<void> seekBy(Duration delta) =>
      seek(state.status.position + delta);

  Future<void> setVolume(double volume) => _repository.setVolume(volume);

  Future<void> setResolution(ResolutionMode mode) =>
      _repository.setResolution(mode);

  void toggleViewMode() {
    unawaited(saveCurrentProgress(flush: true));
    final next =
        state.viewMode == ViewMode.normal ? ViewMode.vr : ViewMode.normal;
    emit(
      state.copyWith(
        viewMode: next,
        deleteConfirmOpen: false,
        vrBrowserOpen: next == ViewMode.vr ? (state.filePath == null) : false,
      ),
    );
  }

  @override
  Future<void> close() async {
    _noticeTimer?.cancel();
    await _subscription?.cancel();
    await super.close();
  }
}