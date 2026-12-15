import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../../updates/presentation/update_settings_tile.dart';
import '../../../vr_calibration/domain/entities/vr_calibration_settings.dart';
import '../../../vr_calibration/presentation/cubit/vr_calibration_cubit.dart';
import '../../../vr_calibration/presentation/screens/viewer_settings_screen.dart';
import '../../../vr_calibration/presentation/screens/vr_viewer_list_screen.dart';
import '../../domain/entities/resolution_mode.dart';

/// Output-resolution and VR headset calibration settings.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final settings = sl<PlaybackSettings>();
    final vrCubit = sl<VrCalibrationCubit>();
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'VR-очки и калибровка',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
            bloc: vrCubit,
            builder: (context, vrState) {
              final p = vrState.activeProfile;
              return Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.vrpano_outlined, color: Colors.amber),
                    title: const Text('Выбор VR-шлема / QR-профили'),
                    subtitle: Text(
                      'Активен: ${p.name} • '
                      'линзы ${p.lensSeparationMm.toStringAsFixed(1)} мм • '
                      'FOV ${p.fovDeg.round()}°',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const VrViewerListScreen(),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: const Text('Калибровка очков и тест-комната'),
                    subtitle: const Text(
                      'Размер экрана, межлинзовое расстояние, центр, дисторсия, FOV',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ViewerSettingsScreen(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Обновления приложения',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          const UpdateCheckTile(),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Разрешение вывода',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          for (final m in ResolutionMode.values)
            RadioListTile<ResolutionMode>(
              title: Text(_label(m)),
              subtitle: Text(_sub(m)),
              value: m,
              groupValue: settings.mode,
              onChanged: (v) {
                if (v != null) {
                  settings.mode = v;
                  setState(() {});
                }
              },
            ),
        ],
      ),
    );
  }

  String _label(ResolutionMode m) => switch (m) {
        ResolutionMode.native => 'Родное (без даунскейла)',
        ResolutionMode.p1080 => '1080p',
        ResolutionMode.p720 => '720p',
      };

  String _sub(ResolutionMode m) => switch (m) {
        ResolutionMode.native =>
          'Оригинал; требует HW-декодера с Surface (плавно на 4K)',
        ResolutionMode.p1080 => 'Легче для слабых устройств',
        ResolutionMode.p720 => 'Минимум нагрузки',
      };
}