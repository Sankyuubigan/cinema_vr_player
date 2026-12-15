import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/utils/logger.dart';
import '../domain/update_models.dart';

/// HTTP-провайдер канала обновлений — порт
/// `about_updates_core::check_for_update`: цепочка канонических каналов
/// Primary (latest.json) → Fallback (GitHub Releases) → Graceful Empty.
///
/// Честный Err: если единственный заданный канал не сработал (сеть/404/битый
/// JSON), исключение пробрасывается наверх — молча говорить «обновлений нет»
/// при мёртвом канале запрещёно (SSOT ядра).
class UpdateChecker {
  /// GitHub-репозиторий «owner/repo» (Fallback-канал).
  final String repo;

  /// URL latest.json (Primary-канал). null — только Fallback.
  final String? latestJsonUrl;

  final Duration timeout;

  const UpdateChecker({
    required this.repo,
    this.latestJsonUrl,
    this.timeout = const Duration(seconds: 20),
  });

  /// Проверить обновления. `null` — версия актуальна (или релизов нет).
  Future<UpdateCandidate?> checkForUpdate(String currentVersion) async {
    final latestUrl = latestJsonUrl;
    if (latestUrl != null && latestUrl.isNotEmpty) {
      try {
        final candidate = await _fromLatestJson(latestUrl, currentVersion);
        return candidate;
      } on UpdateCheckException catch (e) {
        if (repo.trim().isEmpty) rethrow;
        // Primary не сработал, есть фолбэк — падаем в GitHub-канал.
        AppLogger.w('[updates] Primary latest.json failed, '
            'falling back to GitHub: ${e.message}');
      }
    }
    return _fromGitHubLatest(currentVersion);
  }

  Future<UpdateCandidate?> _fromLatestJson(
    String url,
    String currentVersion,
  ) async {
    final Map<String, dynamic> parsed;
    try {
      parsed = await _getJson(url);
    } catch (e) {
      throw UpdateCheckException('latest.json $url недоступен: $e');
    }
    final version = parsed['version']?.toString();
    final platforms = parsed['platforms'];
    if (version == null || platforms is! Map) {
      throw UpdateCheckException('Некорректный latest.json: $url');
    }
    final art = platforms['android-aarch64'];
    if (art is! Map || art['url'] == null) {
      throw UpdateCheckException(
        'в latest.json нет артефакта для платформы android-aarch64',
      );
    }
    if (compareVersions(version, currentVersion) <= 0) return null;
    return UpdateCandidate(
      version: version,
      notes: parsed['notes']?.toString(),
      pubDate: parsed['pub_date']?.toString(),
      downloadUrl: art['url'].toString(),
      source: 'latest.json',
    );
  }

  /// Fallback: последний релиз GitHub; ассет — `.apk` (не `.sig`), как в
  /// `history::is_platform_asset_for(name, is_android)`.
  Future<UpdateCandidate?> _fromGitHubLatest(String currentVersion) async {
    if (repo.trim().isEmpty) return null;
    final url = 'https://api.github.com/repos/$repo/releases/latest';
    final Map<String, dynamic> rel;
    try {
      rel = await _getJson(url, headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'about-updates-core',
      });
    } catch (e) {
      throw UpdateCheckException('GitHub Releases $url недоступен: $e');
    }
    final tag = rel['tag_name']?.toString();
    if (tag == null) return null;
    final version = tag.startsWith('v') || tag.startsWith('V')
        ? tag.substring(1)
        : tag;
    if (compareVersions(version, currentVersion) <= 0) return null;
    final assets = rel['assets'];
    String? apkUrl;
    if (assets is List) {
      for (final a in assets) {
        if (a is Map) {
          final name = a['name']?.toString().toLowerCase() ?? '';
          if (name.endsWith('.apk') && !name.endsWith('.sig')) {
            apkUrl = a['browser_download_url']?.toString();
            break;
          }
        }
      }
    }
    if (apkUrl == null) return null;
    return UpdateCandidate(
      version: version,
      notes: rel['body']?.toString(),
      pubDate: rel['published_at']?.toString(),
      downloadUrl: apkUrl,
      source: 'github',
    );
  }

  Future<Map<String, dynamic>> _getJson(
    String url, {
    Map<String, String>? headers,
  }) async {
    final http.Response resp;
    try {
      resp = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(timeout);
    } catch (e) {
      throw UpdateCheckException('$url: $e');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw UpdateCheckException('$url: HTTP ${resp.statusCode}');
    }
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException('не объект');
    } catch (e) {
      throw UpdateCheckException('$url не разобран: $e');
    }
  }
}
