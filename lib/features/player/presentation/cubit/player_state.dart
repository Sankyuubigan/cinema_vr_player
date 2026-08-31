import '../../domain/entities/player_status.dart';
import '../../domain/entities/view_mode.dart';

/// UI state for the player screen.
class PlayerState {
  final ViewMode viewMode;
  final PlayerStatus status;
  final String? filePath;

  const PlayerState({
    this.viewMode = ViewMode.normal,
    this.status = const PlayerStatus(),
    this.filePath,
  });

  factory PlayerState.initial(String? filePath) =>
      PlayerState(filePath: filePath);

  PlayerState copyWith({
    ViewMode? viewMode,
    PlayerStatus? status,
    String? filePath,
  }) {
    return PlayerState(
      viewMode: viewMode ?? this.viewMode,
      status: status ?? this.status,
      filePath: filePath ?? this.filePath,
    );
  }
}
