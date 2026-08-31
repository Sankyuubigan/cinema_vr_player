import 'package:get_it/get_it.dart';

import '../features/player/data/datasources/decoder_capabilities_native.dart';
import '../features/player/data/datasources/native_video_picker.dart';
import '../features/player/data/repositories/media_kit_player_repository.dart';
import '../features/player/domain/entities/resolution_mode.dart';
import '../features/player/domain/repositories/decoder_repository.dart';
import '../features/player/domain/repositories/player_repository.dart';
import '../features/recent/data/recent_videos_service.dart';

/// Service locator (DI).
/// PlayerRepository is now a FACTORY, not a singleton. This ensures every new
/// PlayerScreen gets a fresh, undisposed media_kit engine. The previous
/// singleton caused "nothing happens" bugs because the engine was disposed
/// on screen exit but the same dead instance was reused next time.
final sl = GetIt.instance;

void configureDependencies() {
  sl.registerLazySingleton<PlaybackSettings>(() => PlaybackSettings());
  
  // FACTORY instead of LazySingleton!
  sl.registerFactory<PlayerRepository>(
    () => MediaKitPlayerRepository(sl<PlaybackSettings>()),
  );
  
  sl.registerLazySingleton<DecoderRepository>(() => DecoderCapabilitiesNative());
  sl.registerLazySingleton<NativeVideoPicker>(() => NativeVideoPicker());
  sl.registerLazySingleton<RecentVideosService>(() => RecentVideosService());
}