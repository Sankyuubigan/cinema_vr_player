import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../domain/entities/player_status.dart';
import '../../domain/entities/resolution_mode.dart';
import '../../domain/entities/view_mode.dart';
import '../../domain/repositories/player_repository.dart';
import 'player_state.dart';

/// Drives playback + view-mode state from the [PlayerRepository] port.
class PlayerCubit extends Cubit<PlayerState> {
  final PlayerRepository _repository;
  StreamSubscription<PlayerStatus>? _subscription;

  PlayerCubit(this._repository, String? filePath)
      : super(PlayerState.initial(filePath)) {
    _subscription = _repository.status.listen((status) {
      emit(state.copyWith(status: status));
    });
  }

  Future<void> load() async {
    if (state.filePath == null) {
      // Reported honestly: no source means nothing to play.
      return;
    }
    await _repository.open(state.filePath!);
  }

  Future<void> togglePlay() async {
    if (state.status.error != null) return;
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
    final next = state.viewMode == ViewMode.normal
        ? ViewMode.vr
        : ViewMode.normal;
    emit(state.copyWith(viewMode: next));
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    // The engine is a singleton in DI and reused across files, so we do NOT
    // dispose it here (only cancel the subscription).
    await super.close();
  }
}
