import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../../domain/repositories/vr_calibration_repository.dart';
import '../datasources/vr_builtin_presets.dart';

class VrCalibrationRepositoryImpl implements VrCalibrationRepository {
  static const MethodChannel _displayChannel =
      MethodChannel('com.vrplayer/display');
  static const String _fileName = 'vr_calibration.json';

  File? _file;

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/$_fileName');
    return _file!;
  }

  @override
  Future<ScreenMetrics> fetchScreenMetrics() async {
    try {
      final raw =
          await _displayChannel.invokeMapMethod<String, dynamic>('getScreenMetrics');
      if (raw != null) {
        final metrics = ScreenMetrics(
          widthPx: (raw['widthPx'] as num?)?.toInt() ?? 1920,
          heightPx: (raw['heightPx'] as num?)?.toInt() ?? 1080,
          xdpi: (raw['xdpi'] as num?)?.toDouble() ?? 400.0,
          ydpi: (raw['ydpi'] as num?)?.toDouble() ?? 400.0,
          devicePixelRatio: (raw['density'] as num?)?.toDouble() ?? 2.5,
        );
        AppLogger.i(
          'ScreenMetrics: ${metrics.widthPx}x${metrics.heightPx} '
          'xdpi=${metrics.xdpi.toStringAsFixed(1)} '
          'ydpi=${metrics.ydpi.toStringAsFixed(1)} '
          'dpr=${metrics.devicePixelRatio}',
        );
        return metrics;
      }
    } on PlatformException catch (e) {
      AppLogger.w('getScreenMetrics failed, using fallback: ${e.message}');
    } catch (e) {
      AppLogger.w('getScreenMetrics error, using fallback: $e');
    }

    final views = PlatformDispatcher.instance.views;
    if (views.isNotEmpty) {
      final view = views.first;
      return ScreenMetrics(
        widthPx: view.physicalSize.width.round(),
        heightPx: view.physicalSize.height.round(),
        xdpi: view.devicePixelRatio * 160.0,
        ydpi: view.devicePixelRatio * 160.0,
        devicePixelRatio: view.devicePixelRatio,
      );
    }
    return const ScreenMetrics();
  }

  @override
  Future<VrCalibrationState?> loadState(ScreenMetrics metrics) async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;

      final map = jsonDecode(raw) as Map<String, dynamic>;
      final calibratedPpi = (map['calibratedPpi'] as num?)?.toDouble();

      final customDraft = map['customDraftProfile'] is Map<String, dynamic>
          ? VrViewerProfile.fromJson(
              map['customDraftProfile'] as Map<String, dynamic>,
            )
          : const VrViewerProfile(
              id: 'custom',
              name: 'Свой профиль',
              vendor: 'Custom',
              category: VrViewerCategory.custom,
            );

      final savedList = (map['savedCustomProfiles'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(VrViewerProfile.fromJson)
          .toList();

      final importedList = (map['importedQrProfiles'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(VrViewerProfile.fromJson)
          .toList();

      final activeId = map['activeProfileId'] as String?;
      VrViewerProfile? active;
      if (activeId == customDraft.id) {
        active = customDraft;
      }
      active ??= savedList.where((p) => p.id == activeId).firstOrNull;
      active ??= importedList.where((p) => p.id == activeId).firstOrNull;
      if (active == null && activeId != null) {
        active = VrBuiltinPresets.byId(activeId);
      }
      active ??= VrBuiltinPresets.defaultPreset;

      return VrCalibrationState(
        activeProfile: active,
        customDraftProfile: customDraft,
        savedCustomProfiles: savedList,
        importedQrProfiles: importedList,
        screenMetrics: metrics.copyWith(
          calibratedPpi: calibratedPpi,
          clearCalibratedPpi: calibratedPpi == null,
        ),
        loaded: true,
      );
    } catch (e, st) {
      AppLogger.e('VrCalibrationRepository.loadState failed: $e\n$st');
      return null;
    }
  }

  @override
  Future<void> saveState(VrCalibrationState state) async {
    try {
      final file = await _getFile();
      final payload = {
        'activeProfileId': state.activeProfile.id,
        'calibratedPpi': state.screenMetrics.calibratedPpi,
        'customDraftProfile': state.customDraftProfile.toJson(),
        'savedCustomProfiles':
            state.savedCustomProfiles.map((p) => p.toJson()).toList(),
        'importedQrProfiles':
            state.importedQrProfiles.map((p) => p.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (e, st) {
      AppLogger.e('VrCalibrationRepository.saveState failed: $e\n$st');
    }
  }
}