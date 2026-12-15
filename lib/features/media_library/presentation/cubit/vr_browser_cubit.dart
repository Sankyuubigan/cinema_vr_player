import 'package:bloc/bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/logger.dart';
import '../../../recent/data/recent_videos_service.dart';
import '../../domain/entities/media_library_models.dart';
import '../../domain/repositories/media_library_repository.dart';

enum VrBrowserItemType {
  requestPermission,
  recentRoot,
  deviceFolder,
  safFolder,
  video,
}

class VrBrowserItem {
  final VrBrowserItemType type;
  final String title;
  final String subtitle;
  final MediaFolderEntry? folder;
  final MediaVideoEntry? video;

  const VrBrowserItem({
    required this.type,
    required this.title,
    this.subtitle = '',
    this.folder,
    this.video,
  });
}

enum _NodeKind { root, recent, deviceFolder, safDir }

class _BrowserNode {
  final _NodeKind kind;
  final String title;
  final MediaFolderEntry? folder;
  final String? treeUri;
  final String? documentId;

  const _BrowserNode({
    required this.kind,
    required this.title,
    this.folder,
    this.treeUri,
    this.documentId,
  });
}

class VrBrowserState {
  final String currentTitle;
  final bool isRoot;
  final bool canGoBack;
  final bool loading;
  final bool hasPermission;
  final String? errorMessage;
  final List<VrBrowserItem> items;
  final List<MediaVideoEntry> currentVideos;
  final int page;

  const VrBrowserState({
    this.currentTitle = 'Библиотека',
    this.isRoot = true,
    this.canGoBack = false,
    this.loading = false,
    this.hasPermission = false,
    this.errorMessage,
    this.items = const [],
    this.currentVideos = const [],
    this.page = 0,
  });

  int get pageSize => AppConstants.vrBrowserPageSize;

  int get totalPages =>
      items.isEmpty ? 1 : ((items.length - 1) ~/ pageSize) + 1;

  int get safePage => page.clamp(0, totalPages - 1);

  List<VrBrowserItem> get pageItems {
    if (items.isEmpty) return const [];
    final start = safePage * pageSize;
    final end = (start + pageSize).clamp(0, items.length);
    return items.sublist(start, end);
  }

  VrBrowserState copyWith({
    String? currentTitle,
    bool? isRoot,
    bool? canGoBack,
    bool? loading,
    bool? hasPermission,
    String? errorMessage,
    bool clearError = false,
    List<VrBrowserItem>? items,
    List<MediaVideoEntry>? currentVideos,
    int? page,
  }) {
    return VrBrowserState(
      currentTitle: currentTitle ?? this.currentTitle,
      isRoot: isRoot ?? this.isRoot,
      canGoBack: canGoBack ?? this.canGoBack,
      loading: loading ?? this.loading,
      hasPermission: hasPermission ?? this.hasPermission,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      items: items ?? this.items,
      currentVideos: currentVideos ?? this.currentVideos,
      page: page ?? this.page,
    );
  }
}

class VrBrowserCubit extends Cubit<VrBrowserState> {
  final MediaLibraryRepository _library;
  final RecentVideosService _recentService;

  final List<_BrowserNode> _stack = [
    const _BrowserNode(kind: _NodeKind.root, title: 'Библиотека'),
  ];

  VrBrowserCubit(this._library, this._recentService)
      : super(const VrBrowserState());

  Future<void> init({MediaFolderEntry? initialFolder}) async {
    _stack
      ..clear()
      ..add(const _BrowserNode(kind: _NodeKind.root, title: 'Библиотека'));
    if (initialFolder != null) {
      if (initialFolder.kind == MediaFolderKind.safTree &&
          initialFolder.treeUri != null) {
        _stack.add(
          _BrowserNode(
            kind: _NodeKind.safDir,
            title: initialFolder.name,
            treeUri: initialFolder.treeUri,
            documentId: initialFolder.documentId,
          ),
        );
      } else {
        _stack.add(
          _BrowserNode(
            kind: _NodeKind.deviceFolder,
            title: initialFolder.name,
            folder: initialFolder,
          ),
        );
      }
    }
    await _loadCurrentNode();
  }

  Future<void> refresh() => _loadCurrentNode(keepPage: true);

  Future<void> goHome() async {
    _stack
      ..clear()
      ..add(const _BrowserNode(kind: _NodeKind.root, title: 'Библиотека'));
    await _loadCurrentNode();
  }

  Future<void> navigateUp() async {
    if (_stack.length <= 1) return;
    _stack.removeLast();
    await _loadCurrentNode();
  }

  Future<void> openRecent() async {
    _stack.add(const _BrowserNode(kind: _NodeKind.recent, title: 'Недавние'));
    await _loadCurrentNode();
  }

  Future<void> openDeviceFolder(MediaFolderEntry folder) async {
    _stack.add(
      _BrowserNode(
        kind: _NodeKind.deviceFolder,
        title: folder.name,
        folder: folder,
      ),
    );
    await _loadCurrentNode();
  }

  Future<void> openSafFolder(MediaFolderEntry folder) async {
    final treeUri = folder.treeUri;
    if (treeUri == null || treeUri.isEmpty) return;
    _stack.add(
      _BrowserNode(
        kind: _NodeKind.safDir,
        title: folder.name,
        treeUri: treeUri,
        documentId: folder.documentId,
      ),
    );
    await _loadCurrentNode();
  }

  Future<void> requestAccess() async {
    emit(state.copyWith(loading: true, clearError: true));
    final granted = await _library.requestPermission();
    if (!granted) {
      emit(
        state.copyWith(
          loading: false,
          hasPermission: false,
          errorMessage: 'Доступ к медиафайлам отклонён. '
              'Можно выбрать папку через «+ Папка» на главном экране.',
        ),
      );
      return;
    }
    await _loadCurrentNode();
  }

  void nextPage() {
    if (state.safePage + 1 >= state.totalPages) return;
    emit(state.copyWith(page: state.safePage + 1));
  }

  void prevPage() {
    if (state.safePage <= 0) return;
    emit(state.copyWith(page: state.safePage - 1));
  }

  Future<void> _loadCurrentNode({bool keepPage = false}) async {
    final node = _stack.last;
    final breadcrumb = _stack.map((n) => n.title).join(' › ');
    final nextPage = keepPage ? state.safePage : 0;

    emit(
      state.copyWith(
        currentTitle: breadcrumb,
        isRoot: _stack.length == 1,
        canGoBack: _stack.length > 1,
        loading: true,
        clearError: true,
        page: nextPage,
      ),
    );

    try {
      switch (node.kind) {
        case _NodeKind.root:
          await _loadRoot(nextPage);
        case _NodeKind.recent:
          await _loadRecent(nextPage);
        case _NodeKind.deviceFolder:
          await _loadDeviceFolder(node.folder!, nextPage);
        case _NodeKind.safDir:
          await _loadSafDir(node.treeUri!, node.documentId, node.title, nextPage);
      }
    } catch (e, st) {
      AppLogger.e('VrBrowserCubit._loadCurrentNode failed: $e\n$st');
      if (!isClosed) {
        emit(
          state.copyWith(
            loading: false,
            errorMessage: e.toString(),
          ),
        );
      }
    }
  }

  Future<void> _loadRoot(int page) async {
    final hasPerm = await _library.hasPermission();
    final recent = await _recentService.getAll();
    final safFolders = await _library.getSavedSafFolders();
    final deviceFolders =
        hasPerm ? await _library.listDeviceVideoFolders() : const <MediaFolderEntry>[];

    final items = <VrBrowserItem>[];
    if (!hasPerm) {
      items.add(
        const VrBrowserItem(
          type: VrBrowserItemType.requestPermission,
          title: 'Разрешить доступ к видеопапкам',
          subtitle: 'Показать все папки с видео на телефоне',
        ),
      );
    }
    if (recent.isNotEmpty) {
      items.add(
        VrBrowserItem(
          type: VrBrowserItemType.recentRoot,
          title: 'Недавние видео',
          subtitle: '${recent.length} видео',
        ),
      );
    }
    for (final f in safFolders) {
      items.add(
        VrBrowserItem(
          type: VrBrowserItemType.safFolder,
          title: f.name,
          subtitle: f.subtitle,
          folder: f,
        ),
      );
    }
    for (final f in deviceFolders) {
      items.add(
        VrBrowserItem(
          type: VrBrowserItemType.deviceFolder,
          title: f.name,
          subtitle: f.subtitle,
          folder: f,
        ),
      );
    }

    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          hasPermission: hasPerm,
          items: items,
          currentVideos: const [],
          page: page.clamp(0, items.isEmpty ? 0 : ((items.length - 1) ~/ state.pageSize)),
        ),
      );
    }
  }

  Future<void> _loadRecent(int page) async {
    final recent = await _recentService.getAll();
    final videos = recent
        .map(
          (r) => MediaVideoEntry(
            uri: r.uri,
            name: r.name,
            folderName: 'Недавние',
          ),
        )
        .toList();
    final items = videos
        .map(
          (v) => VrBrowserItem(
            type: VrBrowserItemType.video,
            title: v.name,
            subtitle: 'Недавнее видео',
            video: v,
          ),
        )
        .toList();

    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          items: items,
          currentVideos: videos,
          page: page.clamp(0, items.isEmpty ? 0 : ((items.length - 1) ~/ state.pageSize)),
        ),
      );
    }
  }

  Future<void> _loadDeviceFolder(MediaFolderEntry folder, int page) async {
    final videos =
        await _library.listVideosInDeviceFolder(folder.id, folder.name);
    final items = videos
        .map(
          (v) => VrBrowserItem(
            type: VrBrowserItemType.video,
            title: v.name,
            subtitle: v.formattedMeta,
            video: v,
          ),
        )
        .toList();

    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          items: items,
          currentVideos: videos,
          page: page.clamp(0, items.isEmpty ? 0 : ((items.length - 1) ~/ state.pageSize)),
        ),
      );
    }
  }

  Future<void> _loadSafDir(
    String treeUri,
    String? documentId,
    String folderTitle,
    int page,
  ) async {
    final listing =
        await _library.listSafDirectory(treeUri, documentId: documentId);
    final videos = listing.videos
        .map(
          (v) => MediaVideoEntry(
            uri: v.uri,
            name: v.name,
            durationMs: v.durationMs,
            sizeBytes: v.sizeBytes,
            folderName: folderTitle,
          ),
        )
        .toList();

    final items = <VrBrowserItem>[
      for (final f in listing.folders)
        VrBrowserItem(
          type: VrBrowserItemType.safFolder,
          title: f.name,
          subtitle: 'Подпапка',
          folder: f,
        ),
      for (final v in videos)
        VrBrowserItem(
          type: VrBrowserItemType.video,
          title: v.name,
          subtitle: v.formattedMeta,
          video: v,
        ),
    ];

    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          items: items,
          currentVideos: videos,
          page: page.clamp(0, items.isEmpty ? 0 : ((items.length - 1) ~/ state.pageSize)),
        ),
      );
    }
  }
}