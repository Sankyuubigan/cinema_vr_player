import 'dart:async';

import 'package:flutter/services.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/cut_models.dart';
import '../../domain/repositories/video_cutter_repository.dart';

class NativeVideoCutterRepository implements VideoCutterRepository {
  static const MethodChannel _channel = MethodChannel('com.vrplayer/cutter');
  static const EventChannel _progressChannel =
      EventChannel('com.vrplayer/cutter_progress');

  Stream<ExportProgress>? _progressStream;

  @override
  Stream<ExportProgress> get exportProgress {
    return _progressStream ??= _progressChannel
        .receiveBroadcastStream()
        .map((dynamic event) {
          if (event is Map) {
            return ExportProgress(
              progress: ((event['progress'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, 1.0),
              stage: event['stage'] as String? ?? 'Сохранение…',
            );
          }
          return const ExportProgress(progress: 0.0, stage: 'Сохранение…');
        });
  }

  @override
  Future<VideoCutMetadata> openSession(String uri) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'openSession',
        {'uri': uri},
      );
      if (raw == null) {
        throw const Failure('Пустой ответ при анализе видео.');
      }
      final rawKeys = raw['keyframesUs'] as List<dynamic>? ?? const [];
      final keyframes = rawKeys
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(growable: false);

      return VideoCutMetadata(
        sessionId: (raw['sessionId'] as num).toInt(),
        durationUs: (raw['durationUs'] as num).toInt(),
        width: (raw['width'] as num?)?.toInt() ?? 0,
        height: (raw['height'] as num?)?.toInt() ?? 0,
        rotationDegrees: (raw['rotationDegrees'] as num?)?.toInt() ?? 0,
        videoMime: raw['videoMime'] as String? ?? '',
        audioMime: raw['audioMime'] as String?,
        outputExtension: raw['outputExtension'] as String? ?? 'mp4',
        outputMimeType: raw['outputMimeType'] as String? ?? 'video/mp4',
        canLosslessCut: raw['canLosslessCut'] as bool? ?? false,
        unsupportedReason: raw['unsupportedReason'] as String?,
        audioSupported: raw['audioSupported'] as bool? ?? false,
        audioUnsupportedReason: raw['audioUnsupportedReason'] as String?,
        keyframesUs: keyframes.isNotEmpty ? keyframes : const [0],
      );
    } on PlatformException catch (e) {
      AppLogger.e('openSession($uri) failed: ${e.code} ${e.message}');
      throw Failure(e.message ?? 'Не удалось проанализировать видео');
    }
  }

  @override
  Future<Uint8List?> getThumbnail(
    int sessionId,
    int timeUs, {
    int maxWidth = 360,
    int maxHeight = 202,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'getThumbnail',
        {
          'sessionId': sessionId,
          'timeUs': timeUs,
          'maxWidth': maxWidth,
          'maxHeight': maxHeight,
        },
      );
    } on PlatformException catch (e) {
      AppLogger.w('getThumbnail($sessionId, $timeUs) failed: ${e.message}');
      return null;
    }
  }

  @override
  Future<void> closeSession(int sessionId) async {
    try {
      await _channel.invokeMethod<void>('closeSession', {'sessionId': sessionId});
    } catch (_) {
    }
  }

  @override
  Future<SaveUriResult?> pickSaveUri({
    required String suggestedName,
    required String mimeType,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickSaveUri',
        {'suggestedName': suggestedName, 'mimeType': mimeType},
      );
      if (raw == null) return null;
      final uri = raw['uri'] as String?;
      if (uri == null || uri.isEmpty) return null;
      final name = raw['name'] as String? ?? suggestedName;
      return SaveUriResult(uri: uri, name: name);
    } on PlatformException catch (e) {
      AppLogger.e('pickSaveUri failed: ${e.message}');
      throw Failure(e.message ?? 'Не удалось выбрать место сохранения');
    }
  }

  @override
  Future<int> exportCutVideo({
    required String sourceUri,
    required String outputUri,
    required List<KeepSegment> keepSegments,
    required bool includeAudio,
  }) async {
    try {
      final bytes = await _channel.invokeMethod<num>(
        'exportCutVideo',
        {
          'uri': sourceUri,
          'outputUri': outputUri,
          'keepSegments': keepSegments.map((s) => s.toMap()).toList(),
          'includeAudio': includeAudio,
        },
      );
      return bytes?.toInt() ?? -1;
    } on PlatformException catch (e) {
      AppLogger.e('exportCutVideo failed: ${e.code} ${e.message}');
      if (e.code == 'EXPORT_CANCELLED') {
        throw const Failure('Сохранение отменено.');
      }
      throw Failure(e.message ?? 'Ошибка при сохранении обрезанного видео');
    }
  }

  @override
  Future<void> cancelExport() async {
    try {
      await _channel.invokeMethod<void>('cancelExport');
    } catch (_) {
    }
  }
}