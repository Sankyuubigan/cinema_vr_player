import 'package:flutter/material.dart';

import '../../../app/di.dart';
import '../../../core/utils/logger.dart';
import '../../player/data/datasources/native_video_picker.dart';
import '../../player/domain/entities/video_source.dart';
import '../../player/presentation/decoder_info_screen.dart';
import '../../player/presentation/player_screen.dart';
import '../../player/presentation/settings/settings_screen.dart';
import '../../recent/data/recent_videos_service.dart';

/// Entry screen: pick a local video file or reopen a recent one.
class FileExplorerScreen extends StatefulWidget {
  const FileExplorerScreen({super.key});

  @override
  State<FileExplorerScreen> createState() => _FileExplorerScreenState();
}

class _FileExplorerScreenState extends State<FileExplorerScreen> {
  final _recentService = sl<RecentVideosService>();
  List<VideoSource> _recent = [];
  bool _loadingRecent = true;
  bool _opening = false;
  String _openingMessage = '';

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    final list = await _recentService.getAll();
    if (mounted) setState(() { _recent = list; _loadingRecent = false; });
  }

  Future<void> _pick(BuildContext context) async {
    if (_opening) return;
    final picker = sl<NativeVideoPicker>();
    setState(() {
      _opening = true;
      _openingMessage = 'Выбор видео…';
    });
    try {
      final source = await picker.pick();
      if (!context.mounted) return;
      if (source == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Файл не выбран или нет доступа.')),
        );
        return;
      }
      setState(() => _openingMessage = 'Подготовка «${source.name}»…');
      await _recentService.add(source);
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(filePath: source.path),
        ),
      ).then((_) => _loadRecent());
    } catch (e, st) {
      AppLogger.e('File pick failed: $e\n$st');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка выбора файла: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openRecent(BuildContext context, VideoSource source) async {
    if (_opening) return;
    final picker = sl<NativeVideoPicker>();
    setState(() {
      _opening = true;
      _openingMessage = 'Открытие «${source.name}»…';
    });
    try {
      final fdUrl = await picker.openFromUri(source.uri);
      if (!context.mounted) return;
      if (fdUrl == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть файл. Возможно, доступ истёк.')),
        );
        await _recentService.remove(source.uri);
        await _loadRecent();
        return;
      }
      await _recentService.add(source.copyWith(path: fdUrl));
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PlayerScreen(filePath: fdUrl)),
      ).then((_) => _loadRecent());
    } catch (e, st) {
      AppLogger.e('Open recent failed: $e\n$st');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка открытия файла: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _removeRecent(VideoSource source) async {
    await _recentService.remove(source.uri);
    await _loadRecent();
  }

  Future<void> _showRecentContextMenu(
    BuildContext context,
    VideoSource source,
  ) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.play_circle_outline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(sheetCtx).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Удалить из недавних'),
              onTap: () => Navigator.pop(sheetCtx, true),
            ),
            ListTile(
              leading: const Icon(Icons.cancel_outlined),
              title: const Text('Отмена'),
              onTap: () => Navigator.pop(sheetCtx, false),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await _removeRecent(source);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('VR Video Player'),
        actions: [
          IconButton(
            icon: const Icon(Icons.memory),
            tooltip: 'Кодеки устройства',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DecoderInfoScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.bug_report),
            tooltip: 'Логи',
            onPressed: () => Navigator.pushNamed(context, '/logs'),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Настройки',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Выбрать видео'),
                    onPressed: _opening ? null : () => _pick(context),
                  ),
                ),
              ),
              if (_loadingRecent)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                )
              else if (_recent.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Последние',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _recent.length,
                    itemBuilder: (context, i) {
                      final v = _recent[i];
                      return ListTile(
                        key: ValueKey(v.uri),
                        leading: const Icon(Icons.play_circle_outline),
                        title: Text(
                          v.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          _formatDate(v.openedAt),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        onTap: () => _openRecent(context, v),
                        onLongPress: () =>
                            _showRecentContextMenu(context, v),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          if (_opening)
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(_openingMessage, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        const SizedBox(width: 180, child: LinearProgressIndicator()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d.$m.$y $h:$min';
  }
}