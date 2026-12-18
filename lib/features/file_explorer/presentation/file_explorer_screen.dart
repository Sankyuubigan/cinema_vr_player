import 'package:flutter/material.dart';

import '../../../app/di.dart';
import '../../../core/utils/logger.dart';
import '../../media_library/domain/entities/media_library_models.dart';
import '../../media_library/domain/repositories/media_library_repository.dart';
import '../../player/data/datasources/native_video_picker.dart';
import '../../player/domain/entities/video_source.dart';
import '../../player/domain/entities/view_mode.dart';
import '../../player/presentation/decoder_info_screen.dart';
import '../../player/presentation/player_screen.dart';
import '../../player/presentation/settings/settings_screen.dart';
import '../../recent/data/recent_videos_service.dart';
import '../../video_cutter/presentation/video_cutter_screen.dart';

/// Entry screen: pick a local video file or reopen a recent one.
class FileExplorerScreen extends StatefulWidget {
  const FileExplorerScreen({super.key});

  @override
  State<FileExplorerScreen> createState() => _FileExplorerScreenState();
}

class _FileExplorerScreenState extends State<FileExplorerScreen> {
  final _recentService = sl<RecentVideosService>();
  final _libraryRepo = sl<MediaLibraryRepository>();
  List<VideoSource> _recent = [];
  List<MediaFolderEntry> _savedFolders = [];
  bool _loadingRecent = true;
  bool _opening = false;
  String _openingMessage = '';

  @override
  void initState() {
    super.initState();
    _loadLibraryData();
  }

  Future<void> _loadLibraryData() async {
    final list = await _recentService.getAll();
    final folders = await _libraryRepo.getSavedSafFolders();
    if (mounted) {
      setState(() {
        _recent = list;
        _savedFolders = folders;
        _loadingRecent = false;
      });
    }
  }

  Future<void> _enterVrMode(
    BuildContext context, {
    MediaFolderEntry? initialFolder,
  }) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _openingMessage = 'Подготовка VR-режима…';
    });
    try {
      var hasPerm = await _libraryRepo.hasPermission();
      if (!hasPerm) {
        hasPerm = await _libraryRepo.requestPermission();
        if (!hasPerm && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Доступ ко всем папкам не выдан — в VR доступны недавние и добавленные папки.',
              ),
            ),
          );
        }
      }
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            initialViewMode: ViewMode.vr,
            initialFolder: initialFolder,
          ),
        ),
      );
      await _loadLibraryData();
    } catch (e, st) {
      AppLogger.e('Enter VR mode failed: $e\n$st');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось запустить VR-режим: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _addFolder(BuildContext context) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _openingMessage = 'Выбор папки…';
    });
    try {
      final folder = await _libraryRepo.pickSafFolder();
      if (!context.mounted) return;
      if (folder == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Папка не выбрана.')),
        );
        return;
      }
      await _loadLibraryData();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Добавлена папка «${folder.name}»')),
      );
    } catch (e, st) {
      AppLogger.e('Add folder failed: $e\n$st');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка добавления папки: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _removeFolder(MediaFolderEntry folder) async {
    if (folder.treeUri == null) return;
    await _libraryRepo.removeSafFolder(folder.treeUri!);
    await _loadLibraryData();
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
          builder: (_) => PlayerScreen(
            filePath: source.path,
            initialUri: source.uri,
            initialTitle: source.name,
          ),
        ),
      ).then((_) => _loadLibraryData());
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

  Future<void> _openRecent(
    BuildContext context,
    VideoSource source, {
    ViewMode viewMode = ViewMode.normal,
  }) async {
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
        await _loadLibraryData();
        return;
      }
      await _recentService.add(source.copyWith(path: fdUrl));
      if (!context.mounted) return;

      final playlist = _recent
          .map(
            (r) => MediaVideoEntry(
              uri: r.uri,
              name: r.name,
              folderName: 'Недавние',
            ),
          )
          .toList();
      final idx = playlist.indexWhere((e) => e.uri == source.uri);

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            filePath: fdUrl,
            initialViewMode: viewMode,
            initialUri: source.uri,
            initialTitle: source.name,
            initialFolderTitle: 'Недавние',
            initialPlaylist: playlist,
            initialIndex: idx,
          ),
        ),
      ).then((_) => _loadLibraryData());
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

  Future<void> _openCutterPicker(BuildContext context) async {
    if (_opening) return;
    final picker = sl<NativeVideoPicker>();
    setState(() {
      _opening = true;
      _openingMessage = 'Выбор видео для обрезки…';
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
      setState(() => _openingMessage = 'Открытие обрезчика для «${source.name}»…');
      await _recentService.add(source);
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoCutterScreen(
            filePath: source.path,
            uri: source.uri,
            title: source.name,
          ),
        ),
      );
      await _loadLibraryData();
    } catch (e, st) {
      AppLogger.e('Open cutter picker failed: $e\n$st');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка открытия обрезчика: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openCutterForRecent(
    BuildContext context,
    VideoSource source,
  ) async {
    if (_opening) return;
    final picker = sl<NativeVideoPicker>();
    setState(() {
      _opening = true;
      _openingMessage = 'Открытие «${source.name}» в обрезчике…';
    });
    try {
      final fdUrl = await picker.openFromUri(source.uri);
      if (!context.mounted) return;
      if (fdUrl == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть файл. Возможно, доступ истёк.'),
          ),
        );
        await _recentService.remove(source.uri);
        await _loadLibraryData();
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoCutterScreen(
            filePath: fdUrl,
            uri: source.uri,
            title: source.name,
          ),
        ),
      );
      await _loadLibraryData();
    } catch (e, st) {
      AppLogger.e('Open cutter recent failed: $e\n$st');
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
    await _loadLibraryData();
  }

  Future<void> _showRecentContextMenu(
    BuildContext context,
    VideoSource source,
  ) async {
    final action = await showModalBottomSheet<String>(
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
              leading: const Icon(Icons.content_cut, color: Colors.amberAccent),
              title: const Text('Обрезать без перекодирования'),
              onTap: () => Navigator.pop(sheetCtx, 'cut'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Удалить из недавних'),
              onTap: () => Navigator.pop(sheetCtx, 'remove'),
            ),
            ListTile(
              leading: const Icon(Icons.cancel_outlined),
              title: const Text('Отмена'),
              onTap: () => Navigator.pop(sheetCtx, 'cancel'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (action == 'cut') {
      await _openCutterForRecent(context, source);
    } else if (action == 'remove') {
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
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.amber,
                          foregroundColor: Colors.black,
                        ),
                        icon: const Icon(Icons.vrpano),
                        label: const Text(
                          'Войти в VR-режим (выбор папок и видео)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed: _opening ? null : () => _enterVrMode(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.video_file_outlined),
                            label: const Text('Выбрать видео'),
                            onPressed: _opening ? null : () => _pick(context),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.content_cut),
                          label: const Text('Обрезчик'),
                          onPressed:
                              _opening ? null : () => _openCutterPicker(context),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: const Text('+ Папка'),
                          onPressed: _opening ? null : () => _addFolder(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_loadingRecent)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                )
              else
                Expanded(
                  child: ListView(
                    children: [
                      if (_savedFolders.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text(
                            'Добавленные папки (доступны в VR)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final f in _savedFolders)
                          ListTile(
                            leading: const Icon(
                              Icons.folder,
                              color: Colors.amberAccent,
                            ),
                            title: Text(
                              f.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: const Text('Открыть сразу в VR'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Убрать папку',
                              onPressed: () => _removeFolder(f),
                            ),
                            onTap: () => _enterVrMode(context, initialFolder: f),
                          ),
                      ],
                      if (_recent.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text(
                            'Последние',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final v in _recent)
                          ListTile(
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
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.content_cut),
                                  tooltip: 'Обрезать видео',
                                  onPressed: _opening
                                      ? null
                                      : () => _openCutterForRecent(context, v),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.vrpano_outlined,
                                    color: Colors.amberAccent,
                                  ),
                                  tooltip: 'Открыть сразу в VR',
                                  onPressed: () => _openRecent(
                                    context,
                                    v,
                                    viewMode: ViewMode.vr,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => _openRecent(context, v),
                            onLongPress: () =>
                                _showRecentContextMenu(context, v),
                          ),
                      ],
                    ],
                  ),
                ),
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