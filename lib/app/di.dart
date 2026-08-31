import 'package:get_it/get_it.dart';

import '../features/player/data/datasources/decoder_capabilities_native.dart';
import '../features/player/data/datasources/native_video_picker.dart';
import '../features/player/data/repositories/media_kit_player_repository.dart';
import '../features/player/domain/entities/resolution_mode.dart';
import '../features/player/domain/repositories/decoder_repository.dart';
import '../features/player/domain/repositories/player_repository.dart';
import '../features/recent/data/recent_videos_service.dart';

/// Service locator (DI). The player engine is a singleton reused within a screen
/// session; it is reset on exit so a new file never reuses a disposed engine.
final sl = GetIt.instance;

void configureDependencies() {
  sl.registerLazySingleton<PlaybackSettings>(() => PlaybackSettings());
  sl.registerLazySingleton<PlayerRepository>(
    () => MediaKitPlayerRepository(sl<PlaybackSettings>()),
  );
  sl.registerLazySingleton<DecoderRepository>(() => DecoderCapabilitiesNative());
  sl.registerLazySingleton<NativeVideoPicker>(() => NativeVideoPicker());
  sl.registerLazySingleton<RecentVideosService>(() => RecentVideosService());
}
