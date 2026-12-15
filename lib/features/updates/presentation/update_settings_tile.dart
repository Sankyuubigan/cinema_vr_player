import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/utils/logger.dart';
import '../data/apk_installer.dart';
import '../data/update_checker.dart';
import '../domain/update_models.dart';

/// GitHub-канал обновлений (Primary: latest.json в корне репозитория,
/// Fallback: GitHub Releases) — как в plugin-about-updates.
const _updateRepo = 'Sankyuubigan/cinema_vr_player';
const _latestJsonUrl =
    'https://raw.githubusercontent.com/Sankyuubigan/cinema_vr_player/main/latest.json';

/// Сервис проверки и установки обновлений по кнопке в настройках.
class AppUpdater {
  final _checker = const UpdateChecker(
    repo: _updateRepo,
    latestJsonUrl: _latestJsonUrl,
  );
  final _installer = ApkInstaller();

  /// Текущая версия приложения (имя из pubspec → PackageInfo).
  Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Проверить обновления: null — версия актуальна.
  Future<UpdateCandidate?> check() async {
    final current = await currentVersion();
    final candidate = await _checker.checkForUpdate(current);
    AppLogger.i('Update check: current=$current candidate=${candidate?.version}');
    return candidate;
  }

  /// Скачать APK и открыть системный установщик.
  Future<String> downloadAndInstall(
    UpdateCandidate candidate, {
    void Function(double fraction)? onProgress,
  }) {
    return _installer.downloadAndInstall(
      candidate.downloadUrl,
      candidate.version,
      onProgress: onProgress,
    );
  }
}

/// Кнопка проверки обновлений для экрана «Настройки» (§2.5: долгие операции —
/// с видимым прогрессом; §2.2: ошибки — не молча).
class UpdateCheckTile extends StatefulWidget {
  const UpdateCheckTile({super.key});

  @override
  State<UpdateCheckTile> createState() => _UpdateCheckTileState();
}

class _UpdateCheckTileState extends State<UpdateCheckTile> {
  final AppUpdater _updater = AppUpdater();
  String? _currentVersion;
  bool _checking = false;
  bool _installing = false;
  double _installProgress = 0;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final v = await _updater.currentVersion();
      if (mounted) setState(() => _currentVersion = v);
    } catch (e, st) {
      AppLogger.e('Update: cannot read current version: $e\n$st');
    }
  }

  Future<void> _onCheckPressed() async {
    if (_checking || _installing) return;
    setState(() => _checking = true);
    UpdateCandidate? candidate;
    try {
      candidate = await _updater.check();
    } catch (e, st) {
      AppLogger.e('Update check failed: $e\n$st');
      if (mounted) setState(() => _checking = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось проверить обновления: $e')),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (candidate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Установлена актуальная версия.')),
      );
      return;
    }
    await _showUpdateDialog(candidate);
  }

  Future<void> _showUpdateDialog(UpdateCandidate candidate) async {
    final notes = candidate.notes?.trim();
    final accept = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Доступна версия ${candidate.version}'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Текущая версия: ${_currentVersion ?? '—'}',
                  style: Theme.of(dialogCtx).textTheme.bodySmall,
                ),
                if (notes != null && notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(notes),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Позже'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Скачать и установить'),
          ),
        ],
      ),
    );
    if (accept != true || !mounted) return;
    await _install(candidate);
  }

  Future<void> _install(UpdateCandidate candidate) async {
    setState(() {
      _installing = true;
      _installProgress = 0;
    });
    try {
      final name = await _updater.downloadAndInstall(
        candidate,
        onProgress: (f) {
          if (mounted) setState(() => _installProgress = f);
        },
      );
      AppLogger.i('Update APK handed to system installer: $name');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Файл $name передан установщику.')),
      );
    } catch (e, st) {
      AppLogger.e('Update install failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось установить обновление: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _installing = false;
          _installProgress = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.system_update_outlined),
          title: const Text('Обновления'),
          subtitle: Text(
            _currentVersion == null
                ? 'Проверка доступности новых версий'
                : 'Текущая версия $_currentVersion • проверка с GitHub',
          ),
          trailing: _checking || _installing
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Icons.chevron_right),
          onTap: (_checking || _installing) ? null : _onCheckPressed,
        ),
        if (_installing)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
            child: Column(
              children: [
                LinearProgressIndicator(value: _installProgress),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Скачивание ${(_installProgress * 100).round()}%',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
