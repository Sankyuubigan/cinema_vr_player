import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'core/utils/logger.dart';
import 'features/file_explorer/presentation/file_explorer_screen.dart';
import 'features/logs/presentation/logs_screen.dart';
import 'features/vr_calibration/presentation/cubit/vr_calibration_cubit.dart';
import 'app/di.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Required before any media_kit usage.
  MediaKit.ensureInitialized();
  await AppLogger.init();
  configureDependencies();
  await sl<VrCalibrationCubit>().init();

  // Immersive fullscreen, landscape (VR headset / cinema).
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VR Video Player',
      debugShowCheckedModeBanner: false, // Убрали дебаг-баннер
      theme: ThemeData.dark(),
      home: const FileExplorerScreen(),
      routes: {
        '/logs': (_) => const LogsScreen(),
      },
    );
  }
}