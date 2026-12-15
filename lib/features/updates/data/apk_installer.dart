import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/update_models.dart';

/// Нативный установщик APK: скачивание в кэш приложения + ACTION_VIEW на
/// `application/vnd.android.package-archive` (системный установщик) —
/// тот же приём, что `android_install_update` в king_orch_3
/// (`src-tauri/src/api/updater_android.rs`), только на Flutter-канале.
///
/// Подпись APK проверяет сама ОС при установке (иначе
/// INSTALL_FAILED_UPDATE_INCOMPATIBLE) — второй контур для APK не нужен.
class ApkInstaller {
  static const _channel = MethodChannel('com.vrplayer/installer');

  /// Скачать APK с [url] (прогресс — [onProgress] долей 0..1) и открыть
  /// системный установщик. Возвращает имя файла APK.
  Future<String> downloadAndInstall(
    String url,
    String version, {
    void Function(double fraction)? onProgress,
  }) async {
    // Имя — из URL ассета (версионный контракт latest.json/GitHub),
    // расширение .apk обязательно, иначе установщик пакет не распознает.
    var name = url.split('/').where((s) => s.isNotEmpty).lastOrNull ??
        'update.apk';
    name = Uri.decodeComponent(name);
    if (!name.toLowerCase().endsWith('.apk')) {
      name = 'vr_video_player_$version.apk';
    }

    final cacheDir = await getApplicationCacheDirectory();
    final dir = Directory('${cacheDir.path}/apk_update');
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/$name');
    // Старый файл того же имени удаляем: иначе частичная загрузка прошлого
    // раза может сойти за готовую.
    if (await file.exists()) await file.delete();

    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateCheckException(
          'Скачивание обновления: HTTP ${response.statusCode}',
        );
      }
      final total = response.contentLength;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }

    // APK меньше 1 МБ — точно не пакет (HTML-заглушка/ошибка).
    final len = await file.length();
    if (len < 1024 * 1024) {
      throw UpdateCheckException(
        'Скачанный файл слишком мал ($len байт) — вероятно, ошибка сети',
      );
    }
    onProgress?.call(1.0);

    // Системный установщик: FileProvider отдаёт content:// URI на кэш.
    await _channel.invokeMethod<void>('installApk', {'path': file.path});
    return name;
  }
}
