import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bloc/bloc.dart';

import '../../../../core/utils/logger.dart';
import '../../../player/data/datasources/native_video_picker.dart';
import '../../../player/domain/entities/player_status.dart';
import '../../../player/domain/entities/video_source.dart';
import '../../../player/domain/repositories/player_repository.dart';
import '../../../recent/data/recent_videos_service.dart';
import '../../domain/entities/cut_models.dart';
import '../../domain/repositories/video_cutter_repository.dart';
import 'video_cutter_state.dart';

class VideoCutterCubit extends Cubit<VideoCutterState> {
  final PlayerRepository _playerRepository;
  final VideoCutterRepository _cutterRepository;
  final NativeVideoPicker _picker;
  final RecentVideosService _recentService;

  StreamSubscription<PlayerStatus>? _playerSub;
  StreamSubscription<ExportProgress>? _exportProgressSub;
  Timer? _playerSeekDebounce;
  Timer? _noticeTimer;

  final List<List<CutRange>> _undoStack = [];
  final LinkedHashMap<int, Uint8List> _thumbCache = LinkedHashMap();
  static const int _maxThumbCache = 48;

  bool _awaitingInitialPause = false;
  DateTime _lastAutoSkipAt = DateTime.fromMillisecondsSinceEpoch(0);
  CutRange? _splicePreviewRange;

  bool _fetchingThumbA = false;
  int? _queuedThumbUsA;
  int _requestedThumbUsA = -1;

  bool _fetchingThumbB = false;
  int? _queuedThumbUsB;
  int _requestedThumbUsB = -1;

  int? _activeSessionId;
  bool _disposed = false;

  VideoCutterCubit(
    this._playerRepository,
    this._cutterRepository,
    this._picker,
    this._recentService, {
    required String filePath,
    required String uri,
    required String title,
  }) : super(
          VideoCutterState(
            filePath: filePath,
            uri: uri,
            title: title,
          ),
        ) {
    _playerSub = _playerRepository.status.listen(_onPlayerStatus);
    _exportProgressSub = _cutterRepository.exportProgress.listen((p) {
      if (isClosed || !state.isExporting) return;
      emit(
        state.copyWith(
          exportProgress: p.progress,
          exportStage: p.stage,
        ),
      );
    });
  }

  List<int> get _snapPointsA => state.metadata?.keyframesUs ?? const [0];

  List<int> get _snapPointsB {
    final meta = state.metadata;
    if (meta == null) return const [0];
    final keys = meta.keyframesUs;
    if (keys.isEmpty) return [meta.durationUs];
    if (meta.durationUs > keys.last + 10000) {
      return [...keys, meta.durationUs];
    }
    return keys;
  }

  int keyframeIndexA() => _nearestIndex(_snapPointsA, state.markerAUs);

  int keyframeIndexB() => _nearestIndex(_snapPointsB, state.markerBUs);

  int get totalSnapPointsA => _snapPointsA.length;

  int get totalSnapPointsB => _snapPointsB.length;

  Future<void> init() async {
    await _openCurrentMedia();
  }

  Future<void> switchVideo(VideoSource source) async {
    if (state.isExporting) return;
    final oldPath = state.filePath;
    final oldSessionId = _activeSessionId;
    _activeSessionId = null;

    _playerSeekDebounce?.cancel();
    _splicePreviewRange = null;
    _undoStack.clear();
    _thumbCache.clear();
    _queuedThumbUsA = null;
    _queuedThumbUsB = null;
    _requestedThumbUsA = -1;
    _requestedThumbUsB = -1;

    emit(
      VideoCutterState(
        filePath: source.path,
        uri: source.uri,
        title: source.name,
        loadingMetadata: true,
      ),
    );

    await _playerRepository.stop();
    if (oldSessionId != null) {
      unawaited(_cutterRepository.closeSession(oldSessionId));
    }
    if (oldPath != source.path) {
      unawaited(_picker.releasePath(oldPath));
    }
    if (isClosed) return;
    await _openCurrentMedia();
  }

  Future<void> _openCurrentMedia() async {
    final uri = state.uri;
    final filePath = state.filePath;
    _awaitingInitialPause = true;

    try {
      await _playerRepository.setVolume(0.0);
    } catch (_) {
    }

    unawaited(
      _playerRepository.open(filePath).catchError((Object e, StackTrace st) {
        AppLogger.w('Cutter player open warning: $e');
      }),
    );

    try {
      final meta = await _cutterRepository.openSession(uri);
      if (isClosed || _disposed) {
        await _cutterRepository.closeSession(meta.sessionId);
        return;
      }
      _activeSessionId = meta.sessionId;

      final keys = meta.keyframesUs;
      final pointsB = (meta.durationUs > keys.last + 10000)
          ? [...keys, meta.durationUs]
          : keys;

      final initA = keys.first;
      int initB;
      if (pointsB.length <= 1) {
        initB = meta.durationUs;
      } else {
        final targetUs = (meta.durationUs * 0.25).round();
        final idx = _nearestIndex(pointsB, targetUs).clamp(1, pointsB.length - 1);
        initB = pointsB[idx];
      }

      emit(
        state.copyWith(
          loadingMetadata: false,
          clearMetadataError: true,
          metadata: meta,
          markerAUs: initA,
          markerBUs: initB,
          includeAudioOnExport: meta.audioSupported,
        ),
      );

      _requestThumbA(initA);
      _requestThumbB(initB);

      if (keys.length < 2) {
        showNotice(
          'В файле найден только 1 ключевой кадр — для точной обрезки без перекодирования нужно минимум 2 ключевых кадра.',
        );
      }
    } catch (e, st) {
      AppLogger.e('VideoCutterCubit.openSession failed: $e\n$st');
      if (!isClosed) {
        emit(
          state.copyWith(
            loadingMetadata: false,
            metadataError: e.toString(),
          ),
        );
      }
    }
  }

  void _onPlayerStatus(PlayerStatus status) {
    if (isClosed) return;

    if (_awaitingInitialPause) {
      if (status.error != null) {
        _awaitingInitialPause = false;
        unawaited(_playerRepository.setVolume(1.0));
      } else if (status.hasFirstFrame) {
        _awaitingInitialPause = false;
        unawaited(_pauseAtStartAndUnmute());
      }
    }

    emit(state.copyWith(playerStatus: status));

    if (!status.isPlaying || state.isDraggingMarker || state.isExporting) {
      return;
    }

    final posUs = status.position.inMicroseconds;
    final now = DateTime.now();
    if (now.difference(_lastAutoSkipAt) < const Duration(milliseconds: 350)) {
      return;
    }

    final splice = _splicePreviewRange;
    if (splice != null) {
      if (posUs >= splice.startUs - 60000 && posUs < splice.endUs - 60000) {
        _lastAutoSkipAt = now;
        _splicePreviewRange = null;
        if (splice.endUs >= state.totalDurationUs - 50000) {
          unawaited(_playerRepository.pause());
        } else {
          unawaited(
            _playerRepository.seek(Duration(microseconds: splice.endUs)),
          );
        }
        return;
      } else if (posUs >= splice.endUs) {
        _splicePreviewRange = null;
      }
    }

    if (state.skipDeletedOnPlay && state.cuts.isNotEmpty) {
      for (final cut in state.cuts) {
        if (posUs >= cut.startUs - 40000 && posUs < cut.endUs - 60000) {
          _lastAutoSkipAt = now;
          if (cut.endUs >= state.totalDurationUs - 50000) {
            unawaited(_playerRepository.pause());
          } else {
            unawaited(
              _playerRepository.seek(Duration(microseconds: cut.endUs)),
            );
          }
          break;
        }
      }
    }
  }

  Future<void> _pauseAtStartAndUnmute() async {
    try {
      await _playerRepository.pause();
      await _playerRepository.seek(Duration.zero);
      await _playerRepository.setVolume(1.0);
    } catch (_) {
    }
  }

  void beginMarkerDrag(CutterMarkerKind kind) {
    _splicePreviewRange = null;
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    emit(
      state.copyWith(
        activeMarker: kind,
        isDraggingMarker: true,
      ),
    );
  }

  void endMarkerDrag() {
    if (!state.isDraggingMarker) return;
    emit(state.copyWith(isDraggingMarker: false));
    final targetUs =
        state.activeMarker == CutterMarkerKind.a ? state.markerAUs : state.markerBUs;
    _seekPlayerImmediate(targetUs);
  }

  void selectActiveMarker(CutterMarkerKind kind, {bool seekPlayer = true}) {
    emit(state.copyWith(activeMarker: kind));
    if (seekPlayer) {
      if (state.playerStatus.isPlaying) {
        unawaited(_playerRepository.pause());
      }
      final targetUs = kind == CutterMarkerKind.a ? state.markerAUs : state.markerBUs;
      _seekPlayerImmediate(targetUs);
    }
  }

  void updateMarkerA(int rawTimeUs, {bool immediatePlayerSeek = false}) {
    final ptsA = _snapPointsA;
    if (ptsA.isEmpty) return;

    int idx = _nearestIndex(ptsA, rawTimeUs);
    while (idx > 0 && ptsA[idx] >= state.markerBUs) {
      idx--;
    }
    if (ptsA[idx] >= state.markerBUs && ptsA.length > 1) return;

    final snapped = ptsA[idx];
    if (snapped != state.markerAUs || state.activeMarker != CutterMarkerKind.a) {
      emit(
        state.copyWith(
          markerAUs: snapped,
          activeMarker: CutterMarkerKind.a,
        ),
      );
      _requestThumbA(snapped);
      if (immediatePlayerSeek) {
        _seekPlayerImmediate(snapped);
      } else {
        _seekPlayerDebounced(snapped);
      }
    }
  }

  void updateMarkerB(int rawTimeUs, {bool immediatePlayerSeek = false}) {
    final ptsB = _snapPointsB;
    if (ptsB.isEmpty) return;

    int idx = _nearestIndex(ptsB, rawTimeUs);
    while (idx < ptsB.length - 1 && ptsB[idx] <= state.markerAUs) {
      idx++;
    }
    if (ptsB[idx] <= state.markerAUs && ptsB.length > 1) return;

    final snapped = ptsB[idx];
    if (snapped != state.markerBUs || state.activeMarker != CutterMarkerKind.b) {
      emit(
        state.copyWith(
          markerBUs: snapped,
          activeMarker: CutterMarkerKind.b,
        ),
      );
      _requestThumbB(snapped);
      if (immediatePlayerSeek) {
        _seekPlayerImmediate(snapped);
      } else {
        _seekPlayerDebounced(snapped);
      }
    }
  }

  void stepMarkerA(int delta) {
    final ptsA = _snapPointsA;
    if (ptsA.length <= 1) return;
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    final cur = _nearestIndex(ptsA, state.markerAUs);
    final next = (cur + delta).clamp(0, ptsA.length - 1);
    if (ptsA[next] >= state.markerBUs) {
      showNotice('Метка А должна быть раньше метки Б');
      return;
    }
    updateMarkerA(ptsA[next], immediatePlayerSeek: true);
  }

  void stepMarkerB(int delta) {
    final ptsB = _snapPointsB;
    if (ptsB.length <= 1) return;
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    final cur = _nearestIndex(ptsB, state.markerBUs);
    final next = (cur + delta).clamp(0, ptsB.length - 1);
    if (ptsB[next] <= state.markerAUs) {
      showNotice('Метка Б должна быть позже метки А');
      return;
    }
    updateMarkerB(ptsB[next], immediatePlayerSeek: true);
  }

  void setMarkerAFromPlayer() {
    final posUs = state.playerStatus.position.inMicroseconds;
    final ptsA = _snapPointsA;
    if (ptsA.isEmpty) return;
    int idx = _nearestIndex(ptsA, posUs);
    while (idx > 0 && ptsA[idx] >= state.markerBUs) {
      idx--;
    }
    if (ptsA[idx] >= state.markerBUs) {
      showNotice('Сдвиньте метку Б правее текущей позиции');
      return;
    }
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    updateMarkerA(ptsA[idx], immediatePlayerSeek: true);
  }

  void setMarkerBFromPlayer() {
    final posUs = state.playerStatus.position.inMicroseconds;
    final ptsB = _snapPointsB;
    if (ptsB.isEmpty) return;
    int idx = _nearestIndex(ptsB, posUs);
    while (idx < ptsB.length - 1 && ptsB[idx] <= state.markerAUs) {
      idx++;
    }
    if (ptsB[idx] <= state.markerAUs) {
      showNotice('Сдвиньте метку А левее текущей позиции');
      return;
    }
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    updateMarkerB(ptsB[idx], immediatePlayerSeek: true);
  }

  Future<void> togglePlay() async {
    _splicePreviewRange = null;
    await _playerRepository.playOrPause();
  }

  Future<void> pausePlayer() async {
    _splicePreviewRange = null;
    await _playerRepository.pause();
  }

  Future<void> seekPlayerToUs(int timeUs) async {
    _splicePreviewRange = null;
    final clamped = timeUs.clamp(0, math.max(0, state.totalDurationUs)).toInt();
    await _playerRepository.seek(Duration(microseconds: clamped));
  }

  Future<void> seekPlayerBy(Duration delta) async {
    final nextUs = state.playerStatus.position.inMicroseconds + delta.inMicroseconds;
    await seekPlayerToUs(nextUs);
  }

  Future<void> previewSpliceAB() async {
    if (state.markerBUs <= state.markerAUs) return;
    _splicePreviewRange = CutRange(
      startUs: state.markerAUs,
      endUs: state.markerBUs,
    );
    final preRollUs = math.max(0, state.markerAUs - 2500000);
    _lastAutoSkipAt = DateTime.fromMillisecondsSinceEpoch(0);
    await _playerRepository.seek(Duration(microseconds: preRollUs));
    await _playerRepository.play();
    showNotice('Просмотр стыка А → Б (пропуск выделенного отрезка)');
  }

  void toggleSkipDeletedOnPlay() {
    emit(state.copyWith(skipDeletedOnPlay: !state.skipDeletedOnPlay));
  }

  void toggleIncludeAudioOnExport() {
    final meta = state.metadata;
    if (meta != null && !meta.audioSupported) {
      showNotice(
        meta.audioUnsupportedReason ??
            'Аудиокодек этого файла не поддерживается без перекодирования.',
      );
      return;
    }
    emit(state.copyWith(includeAudioOnExport: !state.includeAudioOnExport));
  }

  void deleteSelectedRange() {
    final meta = state.metadata;
    if (meta == null) return;
    if (state.markerBUs <= state.markerAUs) {
      showNotice('Сначала разведите метки А и Б');
      return;
    }

    final proposed = CutRange.merge([
      ...state.cuts,
      CutRange(startUs: state.markerAUs, endUs: state.markerBUs),
    ]);

    if (CutRange.listEquals(proposed, state.cuts)) {
      showNotice('Этот отрезок уже входит в вырезанную область');
      return;
    }

    final keep = CutRange.computeKeepSegments(proposed, meta.durationUs);
    final totalKept = keep.fold<int>(0, (sum, k) => sum + k.durationUs);
    if (keep.isEmpty || totalKept < 100000) {
      showNotice('Нельзя удалить всё видео целиком — должен остаться хотя бы один фрагмент');
      return;
    }

    _undoStack.add(state.cuts);
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }

    KeepSegment targetSeg = keep.first;
    for (final k in keep) {
      if (k.startUs >= state.markerBUs) {
        targetSeg = k;
        break;
      }
      if (k.durationUs > targetSeg.durationUs) {
        targetSeg = k;
      }
    }

    final ptsA = _snapPointsA;
    final ptsB = _snapPointsB;
    int nextAIdx = _lowerBoundIndex(ptsA, targetSeg.startUs);
    if (nextAIdx >= ptsA.length) nextAIdx = ptsA.length - 1;
    if (ptsA[nextAIdx] >= targetSeg.endUs && nextAIdx > 0) {
      nextAIdx--;
    }
    final int nextA = ptsA[nextAIdx];

    int nextBIdx = _lowerBoundIndex(ptsB, nextA + 1);
    if (nextBIdx >= ptsB.length) nextBIdx = ptsB.length - 1;
    final desiredEnd = math
        .min(
          targetSeg.endUs,
          nextA + math.max(1000000, targetSeg.durationUs ~/ 3),
        )
        .toInt();
    int candidateBIdx = _nearestIndex(ptsB, desiredEnd);
    if (ptsB[candidateBIdx] <= nextA) {
      candidateBIdx = nextBIdx;
    }
    final int nextB = ptsB[candidateBIdx];

    emit(
      state.copyWith(
        cuts: proposed,
        canUndo: _undoStack.isNotEmpty,
        markerAUs: nextA,
        markerBUs: math.max(nextA, nextB),
      ),
    );

    _requestThumbA(state.markerAUs);
    _requestThumbB(state.markerBUs);
    showNotice('Отрезок вырезан. Всего вырезов: ${proposed.length}');
  }

  void undoLastCut() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    emit(
      state.copyWith(
        cuts: prev,
        canUndo: _undoStack.isNotEmpty,
      ),
    );
    showNotice('Последний вырез отменён');
  }

  void removeCutAt(int index) {
    if (index < 0 || index >= state.cuts.length) return;
    _undoStack.add(state.cuts);
    final next = List<CutRange>.of(state.cuts)..removeAt(index);
    emit(
      state.copyWith(
        cuts: next,
        canUndo: _undoStack.isNotEmpty,
      ),
    );
  }

  void resetAllCuts() {
    if (state.cuts.isEmpty) return;
    _undoStack.add(state.cuts);
    emit(
      state.copyWith(
        cuts: const [],
        canUndo: _undoStack.isNotEmpty,
      ),
    );
    showNotice('Все вырезы сброшены');
  }

  void focusCutRange(CutRange cut) {
    if (state.playerStatus.isPlaying) {
      unawaited(_playerRepository.pause());
    }
    updateMarkerA(cut.startUs, immediatePlayerSeek: false);
    updateMarkerB(cut.endUs, immediatePlayerSeek: false);
    _seekPlayerImmediate(cut.startUs);
  }

  Future<SaveUriResult?> exportVideo() async {
    final meta = state.metadata;
    if (meta == null || !state.canSave) return null;

    if (state.playerStatus.isPlaying) {
      await _playerRepository.pause();
    }

    final suggestedName = _buildSuggestedFilename(
      state.title,
      meta.outputExtension,
    );
    final saveTarget = await _cutterRepository.pickSaveUri(
      suggestedName: suggestedName,
      mimeType: meta.outputMimeType,
    );
    if (saveTarget == null || isClosed) return null;

    emit(
      state.copyWith(
        isExporting: true,
        exportProgress: 0.0,
        exportStage: 'Запуск сохранения без перекодирования…',
      ),
    );

    try {
      await _cutterRepository.exportCutVideo(
        sourceUri: state.uri,
        outputUri: saveTarget.uri,
        keepSegments: state.keepSegments,
        includeAudio: state.includeAudioOnExport && meta.audioSupported,
      );
      if (isClosed) return null;

      await _recentService.add(
        VideoSource(
          saveTarget.uri,
          saveTarget.name,
          uri: saveTarget.uri,
        ),
      );
      emit(
        state.copyWith(
          isExporting: false,
          exportProgress: 1.0,
          exportStage: 'Готово',
        ),
      );
      return saveTarget;
    } catch (e, st) {
      AppLogger.e('VideoCutterCubit.exportVideo failed: $e\n$st');
      if (!isClosed) {
        emit(
          state.copyWith(
            isExporting: false,
            exportProgress: 0.0,
            exportStage: '',
          ),
        );
        showNotice(e.toString());
      }
      return null;
    }
  }

  Future<void> cancelExport() async {
    await _cutterRepository.cancelExport();
  }

  void showNotice(String message) {
    if (isClosed) return;
    _noticeTimer?.cancel();
    emit(state.copyWith(noticeMessage: message));
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (!isClosed) {
        emit(state.copyWith(clearNotice: true));
      }
    });
  }

  void _seekPlayerDebounced(int timeUs) {
    _playerSeekDebounce?.cancel();
    _playerSeekDebounce = Timer(const Duration(milliseconds: 110), () {
      if (!isClosed) {
        _seekPlayerImmediate(timeUs);
      }
    });
  }

  void _seekPlayerImmediate(int timeUs) {
    _playerSeekDebounce?.cancel();
    final durUs = state.totalDurationUs;
    final safeUs =
        durUs > 0 ? timeUs.clamp(0, math.max(0, durUs - 50000)).toInt() : timeUs;
    unawaited(
      _playerRepository.seek(Duration(microseconds: safeUs)).catchError((Object _) {}),
    );
  }

  void _requestThumbA(int timeUs) {
    final fetchUs = _thumbTimeFor(timeUs);
    _requestedThumbUsA = fetchUs;
    final cached = _getCachedThumb(fetchUs);
    if (cached != null) {
      emit(state.copyWith(thumbA: cached, loadingThumbA: false));
      return;
    }
    _queuedThumbUsA = fetchUs;
    emit(state.copyWith(loadingThumbA: true));
    if (!_fetchingThumbA) {
      unawaited(_drainThumbQueueA());
    }
  }

  Future<void> _drainThumbQueueA() async {
    _fetchingThumbA = true;
    try {
      while (_queuedThumbUsA != null && !isClosed && !_disposed) {
        final targetUs = _queuedThumbUsA!;
        _queuedThumbUsA = null;
        final sid = _activeSessionId;
        if (sid == null) break;
        final bytes = await _cutterRepository.getThumbnail(sid, targetUs);
        if (isClosed || _disposed || sid != _activeSessionId) break;
        if (bytes != null) {
          _putCachedThumb(targetUs, bytes);
        }
        if (targetUs == _requestedThumbUsA && _queuedThumbUsA == null) {
          emit(
            state.copyWith(
              thumbA: bytes ?? state.thumbA,
              loadingThumbA: false,
            ),
          );
        }
      }
    } finally {
      _fetchingThumbA = false;
      if (!isClosed && _queuedThumbUsA == null && state.loadingThumbA) {
        emit(state.copyWith(loadingThumbA: false));
      }
    }
  }

  void _requestThumbB(int timeUs) {
    final fetchUs = _thumbTimeFor(timeUs);
    _requestedThumbUsB = fetchUs;
    final cached = _getCachedThumb(fetchUs);
    if (cached != null) {
      emit(state.copyWith(thumbB: cached, loadingThumbB: false));
      return;
    }
    _queuedThumbUsB = fetchUs;
    emit(state.copyWith(loadingThumbB: true));
    if (!_fetchingThumbB) {
      unawaited(_drainThumbQueueB());
    }
  }

  Future<void> _drainThumbQueueB() async {
    _fetchingThumbB = true;
    try {
      while (_queuedThumbUsB != null && !isClosed && !_disposed) {
        final targetUs = _queuedThumbUsB!;
        _queuedThumbUsB = null;
        final sid = _activeSessionId;
        if (sid == null) break;
        final bytes = await _cutterRepository.getThumbnail(sid, targetUs);
        if (isClosed || _disposed || sid != _activeSessionId) break;
        if (bytes != null) {
          _putCachedThumb(targetUs, bytes);
        }
        if (targetUs == _requestedThumbUsB && _queuedThumbUsB == null) {
          emit(
            state.copyWith(
              thumbB: bytes ?? state.thumbB,
              loadingThumbB: false,
            ),
          );
        }
      }
    } finally {
      _fetchingThumbB = false;
      if (!isClosed && _queuedThumbUsB == null && state.loadingThumbB) {
        emit(state.copyWith(loadingThumbB: false));
      }
    }
  }

  int _thumbTimeFor(int rawUs) {
    final dur = state.totalDurationUs;
    if (dur <= 0) return math.max(0, rawUs);
    return rawUs.clamp(0, math.max(0, dur - 50000));
  }

  Uint8List? _getCachedThumb(int timeUs) {
    final hit = _thumbCache.remove(timeUs);
    if (hit != null) {
      _thumbCache[timeUs] = hit;
    }
    return hit;
  }

  void _putCachedThumb(int timeUs, Uint8List bytes) {
    _thumbCache.remove(timeUs);
    _thumbCache[timeUs] = bytes;
    while (_thumbCache.length > _maxThumbCache) {
      _thumbCache.remove(_thumbCache.keys.first);
    }
  }

  static String _buildSuggestedFilename(String original, String ext) {
    final clean = original.trim().isEmpty ? 'video' : original.trim();
    final dot = clean.lastIndexOf('.');
    final base = dot > 0 ? clean.substring(0, dot) : clean;
    final sanitized = base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return '${sanitized}_cut.$ext';
  }

  static int _nearestIndex(List<int> sorted, int targetUs) {
    if (sorted.isEmpty) return 0;
    if (targetUs <= sorted.first) return 0;
    if (targetUs >= sorted.last) return sorted.length - 1;
    int lo = 0;
    int hi = sorted.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = sorted[mid];
      if (v == targetUs) return mid;
      if (v < targetUs) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    final upper = lo.clamp(0, sorted.length - 1);
    final lower = (lo - 1).clamp(0, sorted.length - 1);
    return (targetUs - sorted[lower]).abs() <= (sorted[upper] - targetUs).abs()
        ? lower
        : upper;
  }

  static int _lowerBoundIndex(List<int> sorted, int targetUs) {
    int lo = 0;
    int hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid] < targetUs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  @override
  Future<void> close() async {
    _disposed = true;
    _playerSeekDebounce?.cancel();
    _noticeTimer?.cancel();
    await _playerSub?.cancel();
    await _exportProgressSub?.cancel();
    final sid = _activeSessionId;
    _activeSessionId = null;
    if (sid != null) {
      unawaited(_cutterRepository.closeSession(sid));
    }
    try {
      await _playerRepository.dispose();
    } catch (_) {
    }
    unawaited(_picker.releasePath(state.filePath));
    await super.close();
  }
}