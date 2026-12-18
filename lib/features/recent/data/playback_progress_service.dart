import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../../core/utils/logger.dart';

class _ProgressEntry {
  final int positionMs;
  final DateTime updatedAt;

  const _ProgressEntry({
    required this.positionMs,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'positionMs': positionMs,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory _ProgressEntry.fromJson(Map<String, dynamic> json) => _ProgressEntry(
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Persists per-video playback positions so switching videos and returning
/// later resumes from where the user left off.
class PlaybackProgressService {
  static const int maxCount = 200;
  static const String _fileName = 'playback_progress.json';

  File? _file;
  final Map<String, _ProgressEntry> _entries = {};
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future.value();
  Timer? _debounce;

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/$_fileName');
    return _file!;
  }

  Future<void> _ensureLoaded() {
    return _loadFuture ??= _loadFromDisk();
  }

  Future<void> _loadFromDisk() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          final parsed =
              _ProgressEntry.fromJson(entry.value as Map<String, dynamic>);
          if (parsed.positionMs >= 2000) {
            _entries[entry.key] = parsed;
          }
        }
      }
    } catch (e, st) {
      AppLogger.e('PlaybackProgressService._loadFromDisk failed: $e\n$st');
    }
  }

  Future<Duration?> getPosition(String uri) async {
    await _ensureLoaded();
    final item = _entries[uri];
    if (item == null || item.positionMs < 2000) return null;
    return Duration(milliseconds: item.positionMs);
  }

  Future<void> savePosition(
    String uri,
    Duration position, {
    Duration? duration,
    bool flush = false,
  }) async {
    await _ensureLoaded();
    final nearStart = position < const Duration(seconds: 2);
    final nearEnd = duration != null &&
        duration > const Duration(seconds: 10) &&
        position >= duration - const Duration(seconds: 3);

    bool changed = false;
    if (nearStart || nearEnd) {
      changed = _entries.remove(uri) != null;
    } else {
      _entries[uri] = _ProgressEntry(
        positionMs: position.inMilliseconds,
        updatedAt: DateTime.now(),
      );
      changed = true;
      if (_entries.length > maxCount) {
        final sorted = _entries.entries.toList()
          ..sort((a, b) => a.value.updatedAt.compareTo(b.value.updatedAt));
        final removeCount = _entries.length - maxCount;
        for (int i = 0; i < removeCount; i++) {
          _entries.remove(sorted[i].key);
        }
      }
    }

    if (!changed) return;
    if (flush) {
      _debounce?.cancel();
      _debounce = null;
      await _enqueueWrite();
    } else {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 1500), () {
        unawaited(_enqueueWrite());
      });
    }
  }

  Future<void> remove(String uri) async {
    await _ensureLoaded();
    if (_entries.remove(uri) != null) {
      _debounce?.cancel();
      _debounce = null;
      await _enqueueWrite();
    }
  }

  Future<void> _enqueueWrite() {
    final snapshot = <String, dynamic>{
      for (final e in _entries.entries) e.key: e.value.toJson(),
    };
    _writeChain = _writeChain.then((_) async {
      try {
        final file = await _getFile();
        await file.writeAsString(jsonEncode(snapshot));
      } catch (e, st) {
        AppLogger.e('PlaybackProgressService write failed: $e\n$st');
      }
    });
    return _writeChain;
  }
}