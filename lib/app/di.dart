import 'package:get_it/get_it.dart';

import '../features/media_library/data/repositories/native_media_library_repository.dart';
import '../features/media_library/domain/repositories/media_library_repository.dart';
import '../features/player/data/datasources/decoder_capabilities_native.dart';
import '../features/player/data/datasources/native_video_picker.dart';
import '../features/player/data/repositories/media_kit_player_repository.dart';
import '../features/player/domain/entities/resolution_mode.dart';
import '../features/player/domain/repositories/decoder_repository.dart';
import '../features/player/domain/repositories/player_repository.dart';
import '../features/recent/data/playback_progress_service.dart';
import '../features/recent/data/recent_videos_service.dart';
import '../features/video_cutter/data/repositories/native_video_cutter_repository.dart';
import '../features/video_cutter/domain/repositories/video_cutter_repository.dart';
import '../features/vr_calibration/data/repositories/vr_calibration_repository_impl.dart';
import '../features/vr_calibration/domain/repositories/vr_calibration_repository.dart';
import '../features/vr_calibration/presentation/cubit/vr_calibration_cubit.dart';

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
  sl.registerLazySingleton<PlaybackProgressService>(
    () => PlaybackProgressService(),
  );
  sl.registerLazySingleton<MediaLibraryRepository>(
    () => NativeMediaLibraryRepository(),
  );
  sl.registerLazySingleton<VrCalibrationRepository>(
    () => VrCalibrationRepositoryImpl(),
  );
  sl.registerLazySingleton<VrCalibrationCubit>(
    () => VrCalibrationCubit(sl<VrCalibrationRepository>()),
  );
  sl.registerLazySingleton<VideoCutterRepository>(
    () => NativeVideoCutterRepository(),
  );
}