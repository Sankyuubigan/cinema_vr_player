import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../../core/utils/logger.dart';
import '../../player/domain/entities/video_source.dart';

/// Persists a short list of recently opened videos in a local JSON file.
/// Maximum [maxCount] entries; oldest are evicted when the limit is exceeded.
class RecentVideosService {
  static const int maxCount = 5;
  static const _fileName = 'recent_videos.json';

  File? _file;

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/$_fileName');
    return _file!;
  }

  /// Returns the list of recent videos, most recent first.
  Future<List<VideoSource>> getAll() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];
      final raw = await file.readAsString();
      if (raw.isEmpty) return [];
      final list = (jsonDecode(raw) as List)
          .map((e) => VideoSource.fromJson(e as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => b.openedAt.compareTo(a.openedAt));
      return list;
    } catch (e, st) {
      AppLogger.e('RecentVideosService.getAll failed: $e\n$st');
      return [];
    }
  }

  /// Adds a video to the top of the recent list.
  /// If the video already exists (by uri), it is moved to the top.
  /// The list is trimmed to [maxCount] entries.
  Future<void> add(VideoSource source) async {
    try {
      final list = await getAll();
      list.removeWhere((v) => v.uri == source.uri);
      list.insert(0, source);
      if (list.length > maxCount) {
        list.removeRange(maxCount, list.length);
      }
      final file = await _getFile();
      await file.writeAsString(jsonEncode(list.map((v) => v.toJson()).toList()));
    } catch (e, st) {
      AppLogger.e('RecentVideosService.add failed: $e\n$st');
    }
  }

  /// Removes a video by its URI.
  Future<void> remove(String uri) async {
    try {
      final list = await getAll();
      list.removeWhere((v) => v.uri == uri);
      final file = await _getFile();
      await file.writeAsString(jsonEncode(list.map((v) => v.toJson()).toList()));
    } catch (e, st) {
      AppLogger.e('RecentVideosService.remove failed: $e\n$st');
    }
  }

  /// Clears all recent videos.
  Future<void> clear() async {
    try {
      final file = await _getFile();
      if (await file.exists()) await file.delete();
    } catch (e, st) {
      AppLogger.e('RecentVideosService.clear failed: $e\n$st');
    }
  }
}
