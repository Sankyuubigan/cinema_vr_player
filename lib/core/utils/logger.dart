import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A single log record routed to stderr, the on-disk session file and the UI.
class LogEntry {
  final DateTime time;
  final String level;
  final String message;

  const LogEntry(this.time, this.level, this.message);

  String get line {
    final ts =
        '${time.year.toString().padLeft(4, '0')}-'
        '${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    return '[$ts] [$level] $message';
  }
}

/// Broadcast stream + ring buffer of log entries for the in-app "Logs" tab (§2.5).
class LogService {
  static const int _maxHistory = 500;
  static final List<LogEntry> _history = [];
  static final StreamController<LogEntry> _controller =
      StreamController<LogEntry>.broadcast();

  static List<LogEntry> get history => List.unmodifiable(_history);

  static Stream<LogEntry> get stream => _controller.stream;

  static void emit(LogEntry entry) {
    _history.add(entry);
    if (_history.length > _maxHistory) {
      _history.removeAt(0);
    }
    if (!_controller.isClosed) _controller.add(entry);
  }
}

/// Custom logger. Writes every message to stderr, to [test/last_logs] and to
/// [LogService] so warnings/errors are never silently dropped (§2.2, §2.5.1).
class AppLogger {
  static File? _file;

  static Future<void> init() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final testDir = Directory('${dir.path}/test');
      await testDir.create(recursive: true);
      _file = File('${testDir.path}/last_logs');
      // Truncate at session start (§2.5.1).
      await _file!.writeAsString('');
      AppLogger.i('Logger initialised. Log file: ${_file!.path}');
    } catch (e, st) {
      // Best effort: logging must not crash the app.
      debugPrint('Logger init failed: $e\n$st');
    }
  }

  static void _write(String level, String message) {
    final entry = LogEntry(DateTime.now(), level, message);
    // stderr for debugging.
    debugPrint(entry.line);
    // Session file.
    try {
      _file?.writeAsBytesSync(
        utf8.encode('${entry.line}\n'),
        mode: FileMode.append,
      );
    } catch (_) {
      // Ignore file write failures.
    }
    LogService.emit(entry);
  }

  static void i(String message) => _write('INFO', message);
  static void w(String message) => _write('WARN', message);
  static void e(String message) => _write('ERROR', message);
  static void d(String message) => _write('DEBUG', message);
}