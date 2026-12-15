import '../../../media_library/domain/entities/media_library_models.dart';
import '../../domain/entities/player_status.dart';
import '../../domain/entities/view_mode.dart';

/// UI state for the player screen.
class PlayerState {
  final ViewMode viewMode;
  final PlayerStatus status;
  final String? filePath;
  final String? currentUri;
  final String? currentTitle;
  final String? currentFolderTitle;
  final List<MediaVideoEntry> playlist;
  final int currentIndex;
  final bool isSwitchingVideo;
  final bool vrBrowserOpen;

  const PlayerState({
    this.viewMode = ViewMode.normal,
    this.status = const PlayerStatus(),
    this.filePath,
    this.currentUri,
    this.currentTitle,
    this.currentFolderTitle,
    this.playlist = const [],
    this.currentIndex = -1,
    this.isSwitchingVideo = false,
    this.vrBrowserOpen = false,
  });

  factory PlayerState.initial(
    String? filePath, {
    ViewMode viewMode = ViewMode.normal,
    String? currentUri,
    String? currentTitle,
    String? currentFolderTitle,
    List<MediaVideoEntry> playlist = const [],
    int currentIndex = -1,
    bool vrBrowserOpen = false,
  }) =>
      PlayerState(
        viewMode: viewMode,
        filePath: filePath,
        currentUri: currentUri,
        currentTitle: currentTitle,
        currentFolderTitle: currentFolderTitle,
        playlist: playlist,
        currentIndex: currentIndex,
        vrBrowserOpen: vrBrowserOpen,
      );

  bool get hasNext =>
      playlist.length > 1 &&
      currentIndex >= 0 &&
      currentIndex + 1 < playlist.length;

  bool get hasPrevious => playlist.length > 1 && currentIndex > 0;

  PlayerState copyWith({
    ViewMode? viewMode,
    PlayerStatus? status,
    String? filePath,
    bool clearFilePath = false,
    String? currentUri,
    String? currentTitle,
    String? currentFolderTitle,
    List<MediaVideoEntry>? playlist,
    int? currentIndex,
    bool? isSwitchingVideo,
    bool? vrBrowserOpen,
  }) {
    return PlayerState(
      viewMode: viewMode ?? this.viewMode,
      status: status ?? this.status,
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      currentUri: currentUri ?? this.currentUri,
      currentTitle: currentTitle ?? this.currentTitle,
      currentFolderTitle: currentFolderTitle ?? this.currentFolderTitle,
      playlist: playlist ?? this.playlist,
      currentIndex: currentIndex ?? this.currentIndex,
      isSwitchingVideo: isSwitchingVideo ?? this.isSwitchingVideo,
      vrBrowserOpen: vrBrowserOpen ?? this.vrBrowserOpen,
    );
  }
}