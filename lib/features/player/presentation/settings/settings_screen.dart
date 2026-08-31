import 'package:flutter/material.dart';

import '../../../../app/di.dart';
import '../../domain/entities/resolution_mode.dart';

/// Output-resolution setting (Part 4). Affects the next opened video and can be
/// changed live from the touch player (see [CinemaView]).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final settings = sl<PlaybackSettings>();
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        children: [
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
