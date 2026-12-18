import 'dart:typed_data';

import '../entities/cut_models.dart';

/// Port (Clean Architecture) for keyframe inspection, thumbnail extraction,
/// and lossless stream-copy video cutting.
abstract class VideoCutterRepository {
  Future<VideoCutMetadata> openSession(String uri);

  Future<Uint8List?> getThumbnail(
    int sessionId,
    int timeUs, {
    int maxWidth = 360,
    int maxHeight = 202,
  });

  Future<void> closeSession(int sessionId);

  Future<SaveUriResult?> pickSaveUri({
    required String suggestedName,
    required String mimeType,
  });

  Stream<ExportProgress> get exportProgress;

  Future<int> exportCutVideo({
    required String sourceUri,
    required String outputUri,
    required List<KeepSegment> keepSegments,
    required bool includeAudio,
  });

  Future<void> cancelExport();
}