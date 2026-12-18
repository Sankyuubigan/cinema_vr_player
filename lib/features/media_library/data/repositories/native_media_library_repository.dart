import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/media_library_models.dart';
import '../../domain/repositories/media_library_repository.dart';

class NativeMediaLibraryRepository implements MediaLibraryRepository {
  static const MethodChannel _channel = MethodChannel('com.vrplayer/library');
  static const String _savedFoldersFile = 'saved_folders.json';

  File? _file;

  Future<File> _getFoldersFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/$_savedFoldersFile');
    return _file!;
  }

  @override
  Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } on PlatformException catch (e) {
      AppLogger.w('hasPermission failed: ${e.message}');
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException catch (e) {
      AppLogger.e('requestPermission failed: ${e.message}');
      return false;
    }
  }

  @override
  Future<List<MediaFolderEntry>> listDeviceVideoFolders() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listVideoFolders');
      if (raw == null) return const [];
      return raw.whereType<Map<dynamic, dynamic>>().map((m) {
        final count = (m['videoCount'] as num?)?.toInt() ?? 0;
        final rel = (m['subtitle'] as String? ?? '').trim();
        final sub = rel.isNotEmpty ? '$rel • $count видео' : '$count видео';
        return MediaFolderEntry(
          id: m['id'] as String? ?? '__default__',
          name: m['name'] as String? ?? 'Видео',
          subtitle: sub,
          kind: MediaFolderKind.mediaStore,
          videoCount: count,
        );
      }).toList();
    } on PlatformException catch (e) {
      AppLogger.e('listDeviceVideoFolders failed: ${e.message}');
      throw Failure('Не удалось получить папки с видео: ${e.message}');
    }
  }

  @override
  Future<List<MediaVideoEntry>> listVideosInDeviceFolder(
    String folderId,
    String folderName,
  ) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'listVideosInFolder',
        {'folderId': folderId},
      );
      if (raw == null) return const [];
      return raw.whereType<Map<dynamic, dynamic>>().map((m) {
        return MediaVideoEntry(
          uri: m['uri'] as String? ?? '',
          name: m['name'] as String? ?? 'video',
          durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
          sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
          folderName: folderName,
        );
      }).where((e) => e.uri.isNotEmpty).toList();
    } on PlatformException catch (e) {
      AppLogger.e('listVideosInDeviceFolder($folderId) failed: ${e.message}');
      throw Failure('Не удалось открыть папку «$folderName»: ${e.message}');
    }
  }

  @override
  Future<MediaFolderEntry?> pickSafFolder() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('pickTreeFolder');
      if (raw == null) return null;
      final treeUri = raw['treeUri'] as String?;
      final docId = raw['documentId'] as String?;
      final name = raw['name'] as String? ?? 'Папка';
      if (treeUri == null || treeUri.isEmpty) return null;

      final entry = MediaFolderEntry(
        id: treeUri,
        name: name,
        subtitle: 'Вложенная папка (SAF)',
        kind: MediaFolderKind.safTree,
        treeUri: treeUri,
        documentId: docId,
      );
      await _saveSafFolder(entry);
      AppLogger.i('Added SAF folder: $name ($treeUri)');
      return entry;
    } on PlatformException catch (e) {
      AppLogger.e('pickSafFolder failed: ${e.message}');
      throw Failure('Не удалось выбрать папку: ${e.message}');
    }
  }

  @override
  Future<List<MediaFolderEntry>> getSavedSafFolders() async {
    try {
      final file = await _getFoldersFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(MediaFolderEntry.fromJson)
          .toList();
    } catch (e, st) {
      AppLogger.e('getSavedSafFolders failed: $e\n$st');
      return const [];
    }
  }

  Future<void> _saveSafFolder(MediaFolderEntry folder) async {
    try {
      final list = List<MediaFolderEntry>.of(await getSavedSafFolders());
      list.removeWhere((e) => e.treeUri == folder.treeUri);
      list.insert(0, folder);
      final file = await _getFoldersFile();
      await file.writeAsString(
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (e, st) {
      AppLogger.e('_saveSafFolder failed: $e\n$st');
    }
  }

  @override
  Future<void> removeSafFolder(String treeUri) async {
    try {
      final list = List<MediaFolderEntry>.of(await getSavedSafFolders());
      list.removeWhere((e) => e.treeUri == treeUri);
      final file = await _getFoldersFile();
      await file.writeAsString(
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
      await _channel.invokeMethod<void>('releaseSafFolder', {'treeUri': treeUri});
    } catch (e, st) {
      AppLogger.e('removeSafFolder failed: $e\n$st');
    }
  }

  @override
  Future<MediaDirectoryListing> listSafDirectory(
    String treeUri, {
    String? documentId,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'listSafChildren',
        {'treeUri': treeUri, 'documentId': documentId},
      );
      if (raw == null) return const MediaDirectoryListing();

      final rawFolders = raw['folders'] as List<dynamic>? ?? const [];
      final rawVideos = raw['videos'] as List<dynamic>? ?? const [];

      final folders = rawFolders.whereType<Map<dynamic, dynamic>>().map((m) {
        return MediaFolderEntry(
          id: m['id'] as String? ?? '',
          name: m['name'] as String? ?? 'Папка',
          subtitle: 'Подпапка',
          kind: MediaFolderKind.safTree,
          treeUri: m['treeUri'] as String? ?? treeUri,
          documentId: m['documentId'] as String?,
        );
      }).toList();

      final videos = rawVideos.whereType<Map<dynamic, dynamic>>().map((m) {
        return MediaVideoEntry(
          uri: m['uri'] as String? ?? '',
          name: m['name'] as String? ?? 'video',
          durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
          sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        );
      }).where((e) => e.uri.isNotEmpty).toList();

      return MediaDirectoryListing(folders: folders, videos: videos);
    } on PlatformException catch (e) {
      AppLogger.e('listSafDirectory failed: ${e.message}');
      throw Failure('Нет доступа к папке (возможно, она перемещена): ${e.message}');
    }
  }

  @override
  Future<bool> deleteVideo(String uri) async {
    try {
      final deleted =
          await _channel.invokeMethod<bool>('deleteVideo', {'uri': uri});
      return deleted ?? false;
    } on PlatformException catch (e) {
      AppLogger.e('deleteVideo($uri) failed: ${e.code} ${e.message}');
      throw Failure(e.message ?? 'Не удалось удалить видеофайл');
    }
  }
}