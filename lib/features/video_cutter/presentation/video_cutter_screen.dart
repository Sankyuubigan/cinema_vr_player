import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/di.dart';
import '../../../core/utils/logger.dart';
import '../../player/data/datasources/native_video_picker.dart';
import '../../player/domain/entities/view_mode.dart';
import '../../player/domain/repositories/player_repository.dart';
import '../../player/presentation/player_screen.dart';
import '../../player/presentation/widgets/video_surface.dart';
import '../../recent/data/recent_videos_service.dart';
import '../domain/entities/cut_models.dart';
import '../domain/repositories/video_cutter_repository.dart';
import 'cubit/video_cutter_cubit.dart';
import 'cubit/video_cutter_state.dart';
import 'widgets/cutter_timeline_bar.dart';
import 'widgets/marker_preview_card.dart';

class VideoCutterScreen extends StatefulWidget {
  final String filePath;
  final String uri;
  final String title;

  const VideoCutterScreen({
    super.key,
    required this.filePath,
    required this.uri,
    required this.title,
  });

  @override
  State<VideoCutterScreen> createState() => _VideoCutterScreenState();
}

class _VideoCutterScreenState extends State<VideoCutterScreen> {
  final PlayerRepository _playerRepository = sl<PlayerRepository>();
  late final VideoCutterCubit _cubit;
  bool _switchingFile = false;

  @override
  void initState() {
    super.initState();
    _cubit = VideoCutterCubit(
      _playerRepository,
      sl<VideoCutterRepository>(),
      sl<NativeVideoPicker>(),
      sl<RecentVideosService>(),
      filePath: widget.filePath,
      uri: widget.uri,
      title: widget.title,
    )..init();
  }

  @override
  void dispose() {
    unawaited(_cubit.close());
    super.dispose();
  }

  Future<void> _pickAnotherVideo() async {
    if (_switchingFile || _cubit.state.isExporting) return;
    setState(() => _switchingFile = true);
    try {
      final picker = sl<NativeVideoPicker>();
      final source = await picker.pick();
      if (!mounted || source == null) return;
      await sl<RecentVideosService>().add(source);
      await _cubit.switchVideo(source);
    } catch (e, st) {
      AppLogger.e('VideoCutterScreen._pickAnotherVideo failed: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось открыть видео: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingFile = false);
    }
  }

  Future<void> _onSavePressed() async {
    final result = await _cubit.exportVideo();
    if (!mounted || result == null) return;
    await _showExportDoneDialog(result);
  }

  Future<void> _showExportDoneDialog(SaveUriResult saved) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.greenAccent),
            SizedBox(width: 8),
            Expanded(child: Text('Видео сохранено')),
          ],
        ),
        content: Text(
          'Файл «${saved.name}» сохранён без перекодирования.\n'
          'Он также добавлен в «Последние» на главном экране.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'stay'),
            child: const Text('Остаться'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: const Text('Открыть в плеере'),
            onPressed: () => Navigator.pop(dialogCtx, 'play'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.amber,
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.vrpano),
            label: const Text('Открыть в VR'),
            onPressed: () => Navigator.pop(dialogCtx, 'vr'),
          ),
        ],
      ),
    );

    if (!mounted || action == null || action == 'stay') return;

    final fdUrl = await sl<NativeVideoPicker>().openFromUri(saved.uri);
    if (!mounted) return;
    if (fdUrl == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть сохранённый файл.')),
      );
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          filePath: fdUrl,
          initialViewMode: action == 'vr' ? ViewMode.vr : ViewMode.normal,
          initialUri: saved.uri,
          initialTitle: saved.name,
        ),
      ),
    );
  }

  Future<bool> _confirmPopIfDirty() async {
    if (_cubit.state.isExporting) {
      _cubit.showNotice('Идёт сохранение — дождитесь завершения или нажмите «Отмена»');
      return false;
    }
    if (_cubit.state.cuts.isEmpty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из обрезчика?'),
        content: Text(
          'Есть несохранённые вырезы (${_cubit.state.cuts.length}). Выйти без сохранения?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Остаться'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Выйти',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VideoCutterCubit, VideoCutterState>(
      bloc: _cubit,
      builder: (context, state) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final ok = await _confirmPopIfDirty();
            if (ok && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF0E1218),
            body: SafeArea(
              child: Stack(
                children: [
                  Column(
                    children: [
                      _buildTopBar(context, state),
                      const Divider(height: 1, color: Colors.white12),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            if (constraints.maxWidth < 640) {
                              return _buildCompactColumn(state);
                            }
                            return Row(
                              children: [
                                Expanded(
                                  flex: 57,
                                  child: _buildPlayerAndTimelinePane(state),
                                ),
                                const VerticalDivider(
                                  width: 1,
                                  color: Colors.white12,
                                ),
                                Expanded(
                                  flex: 43,
                                  child: _buildMarkersAndActionsPane(state),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (state.isExporting) _buildExportOverlay(state),
                  if (_switchingFile)
                    const ColoredBox(
                      color: Colors.black54,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12),
                            Text('Открытие нового видео…'),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context, VideoCutterState state) {
    final meta = state.metadata;
    final subtitleParts = <String>[];
    if (meta != null) {
      subtitleParts.add(meta.shortVideoCodec);
      if (meta.width > 0 && meta.height > 0) {
        subtitleParts.add('${meta.width}×${meta.height}');
      }
      subtitleParts.add('ключей: ${meta.keyframesUs.length}');
      if (state.cuts.isNotEmpty) {
        subtitleParts.add(
          'итог: ${_fmtUs(state.keptDurationUs)} (−${_fmtUs(state.deletedDurationUs)})',
        );
      }
    }

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      color: const Color(0xFF141923),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, size: 20),
            tooltip: 'Назад',
            onPressed: () async {
              final ok = await _confirmPopIfDirty();
              if (ok && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitleParts.isNotEmpty)
                  Text(
                    subtitleParts.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Colors.white60,
                    ),
                  ),
              ],
            ),
          ),
          if (meta != null && meta.audioMime != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: meta.audioSupported
                    ? 'Включить аудиодорожку в сохранённый файл'
                    : (meta.audioUnsupportedReason ?? 'Аудио не поддерживается'),
                child: ActionChip(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  avatar: Icon(
                    state.includeAudioOnExport && meta.audioSupported
                        ? Icons.volume_up
                        : Icons.volume_off,
                    size: 15,
                    color: meta.audioSupported
                        ? (state.includeAudioOnExport
                            ? Colors.greenAccent
                            : Colors.white54)
                        : Colors.amber,
                  ),
                  label: Text(
                    meta.audioSupported
                        ? (state.includeAudioOnExport ? 'Звук' : 'Без звука')
                        : 'Без звука',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: _cubit.toggleIncludeAudioOnExport,
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.folder_open_outlined, size: 20),
            tooltip: 'Выбрать другое видео',
            onPressed: _pickAnotherVideo,
          ),
          IconButton(
            icon: const Icon(Icons.undo, size: 20),
            tooltip: 'Отменить последний вырез',
            onPressed: state.canUndo ? _cubit.undoLastCut : null,
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: state.canSave ? Colors.green : Colors.white12,
              foregroundColor: state.canSave ? Colors.white : Colors.white38,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.save_alt, size: 17),
            label: Text(
              state.cuts.isEmpty ? 'Сохранить' : 'Сохранить (${state.cuts.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            onPressed: state.canSave ? _onSavePressed : null,
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerAndTimelinePane(VideoCutterState state) {
    final pStatus = state.playerStatus;
    final meta = state.metadata;
    double aspectRatio = 16 / 9;
    if (pStatus.width != null &&
        pStatus.height != null &&
        pStatus.width! > 0 &&
        pStatus.height! > 0) {
      aspectRatio = pStatus.width! / pStatus.height!;
    } else if (meta != null && meta.width > 0 && meta.height > 0) {
      final swapped =
          meta.rotationDegrees == 90 || meta.rotationDegrees == 270;
      aspectRatio = swapped
          ? meta.height / meta.width
          : meta.width / meta.height;
    }

    final playheadUs = pStatus.position.inMicroseconds;
    final durationUs = state.totalDurationUs > 0
        ? state.totalDurationUs
        : pStatus.duration.inMicroseconds;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _cubit.togglePlay,
                      child: VideoSurface(
                        _playerRepository.textureId,
                        aspectRatio: aspectRatio,
                      ),
                    ),
                  ),
                  if (pStatus.isOpening || !pStatus.hasFirstFrame)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black54,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 26,
                                  height: 26,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  state.loadingMetadata
                                      ? 'Индексация ключевых кадров…'
                                      : (pStatus.openingStage ??
                                          'Открытие превью…'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (pStatus.error != null || state.metadataError != null)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black87,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: Colors.redAccent,
                                  size: 28,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  state.metadataError ?? pStatus.error!,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_fmtUs(playheadUs)} / ${_fmtUs(durationUs)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (state.cuts.isNotEmpty)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.72),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.greenAccent.withOpacity(0.5),
                            ),
                          ),
                          child: Text(
                            'Останется: ${_fmtUs(state.keptDurationUs)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.greenAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (state.noticeMessage != null)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 8,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.84),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.amberAccent.withOpacity(0.7),
                              ),
                            ),
                            child: Text(
                              state.noticeMessage!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Colors.amberAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _buildTransportRow(state),
          const SizedBox(height: 4),
          CutterTimelineBar(
            durationUs: durationUs,
            playheadUs: playheadUs,
            markerAUs: state.markerAUs,
            markerBUs: state.markerBUs,
            activeMarker: state.activeMarker,
            keyframesUs: meta?.keyframesUs ?? const [0],
            cuts: state.cuts,
            onMarkerDragStart: _cubit.beginMarkerDrag,
            onMarkerAChanged: _cubit.updateMarkerA,
            onMarkerBChanged: _cubit.updateMarkerB,
            onMarkerDragEnd: _cubit.endMarkerDrag,
            onPlayheadChanged: _cubit.seekPlayerToUs,
          ),
          const SizedBox(height: 4),
          _buildCutsBar(state),
        ],
      ),
    );
  }

  Widget _buildTransportRow(VideoCutterState state) {
    final isPlaying = state.playerStatus.isPlaying;
    return Row(
      children: [
        _CompactIconButton(
          icon: Icons.replay_5,
          tooltip: '−5 секунд',
          onPressed: () =>
              _cubit.seekPlayerBy(const Duration(seconds: -5)),
        ),
        const SizedBox(width: 4),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white12,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: _cubit.togglePlay,
          child: Icon(
            isPlaying ? Icons.pause : Icons.play_arrow,
            size: 20,
          ),
        ),
        const SizedBox(width: 4),
        _CompactIconButton(
          icon: Icons.forward_5,
          tooltip: '+5 секунд',
          onPressed: () =>
              _cubit.seekPlayerBy(const Duration(seconds: 5)),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            side: const BorderSide(color: Colors.white24),
            foregroundColor: Colors.amberAccent,
            textStyle: const TextStyle(fontSize: 11),
          ),
          icon: const Icon(Icons.skip_next, size: 15),
          label: const Text('Стык А→Б'),
          onPressed: state.markerBUs > state.markerAUs
              ? _cubit.previewSpliceAB
              : null,
        ),
        const Spacer(),
        Tooltip(
          message: 'При проигрывании автоматически перепрыгивать удалённые куски',
          child: FilterChip(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            selected: state.skipDeletedOnPlay,
            label: const Text(
              'Пропуск вырезов',
              style: TextStyle(fontSize: 11),
            ),
            onSelected: (_) => _cubit.toggleSkipDeletedOnPlay(),
          ),
        ),
      ],
    );
  }

  Widget _buildCutsBar(VideoCutterState state) {
    if (state.cuts.isEmpty) {
      return const SizedBox(
        height: 28,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Верх шкалы — позиция плеера • Низ — метки А и Б (по ключевым кадрам)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.white54),
          ),
        ),
      );
    }

    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: state.cuts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final c = state.cuts[index];
                return Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFD9383A).withOpacity(0.22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFD9383A).withOpacity(0.7),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(14),
                        ),
                        onTap: () => _cubit.focusCutRange(c),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: Text(
                            '✂ ${_fmtShortUs(c.startUs)}–${_fmtShortUs(c.endUs)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(14),
                        ),
                        onTap: () => _cubit.removeCutAt(index),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            Icons.close,
                            size: 14,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (state.cuts.length > 1)
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _cubit.resetAllCuts,
              child: const Text('Сбросить', style: TextStyle(fontSize: 11)),
            ),
        ],
      ),
    );
  }

  Widget _buildMarkersAndActionsPane(VideoCutterState state) {
    final meta = state.metadata;
    final keyIdxA = _cubit.keyframeIndexA();
    final keyIdxB = _cubit.keyframeIndexB();
    final totalA = math.max(1, _cubit.totalSnapPointsA);
    final totalB = math.max(1, _cubit.totalSnapPointsB);

    final canDelete = !state.loadingMetadata &&
        meta != null &&
        meta.keyframesUs.length >= 2 &&
        state.markerBUs > state.markerAUs;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: [
          if (meta != null && !meta.canLosslessCut)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.amberAccent),
              ),
              child: Text(
                meta.unsupportedReason ??
                    'Формат не поддерживается для обрезки без перекодирования.',
                style: const TextStyle(fontSize: 11, color: Colors.amberAccent),
              ),
            ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: MarkerPreviewCard(
                    badge: 'А',
                    title: 'Начало выреза',
                    accentColor: const Color(0xFF00D2FF),
                    timestampText: _fmtUs(state.markerAUs),
                    keyframeNumber: keyIdxA + 1,
                    totalKeyframes: totalA,
                    thumbnailBytes: state.thumbA,
                    loadingThumbnail: state.loadingThumbA,
                    isActive: state.activeMarker == CutterMarkerKind.a,
                    canStepBack: keyIdxA > 0,
                    canStepForward: keyIdxA + 1 < totalA,
                    onSelect: () =>
                        _cubit.selectActiveMarker(CutterMarkerKind.a),
                    onStepBack: () => _cubit.stepMarkerA(-1),
                    onStepForward: () => _cubit.stepMarkerA(1),
                    onSetFromPlayer: _cubit.setMarkerAFromPlayer,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MarkerPreviewCard(
                    badge: 'Б',
                    title: 'Конец выреза',
                    accentColor: const Color(0xFFFF7A2F),
                    timestampText: _fmtUs(state.markerBUs),
                    keyframeNumber: keyIdxB + 1,
                    totalKeyframes: totalB,
                    thumbnailBytes: state.thumbB,
                    loadingThumbnail: state.loadingThumbB,
                    isActive: state.activeMarker == CutterMarkerKind.b,
                    canStepBack: keyIdxB > 0,
                    canStepForward: keyIdxB + 1 < totalB,
                    onSelect: () =>
                        _cubit.selectActiveMarker(CutterMarkerKind.b),
                    onStepBack: () => _cubit.stepMarkerB(-1),
                    onStepForward: () => _cubit.stepMarkerB(1),
                    onSetFromPlayer: _cubit.setMarkerBFromPlayer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor:
                    canDelete ? const Color(0xFFD9383A) : Colors.white12,
                foregroundColor: canDelete ? Colors.white : Colors.white38,
              ),
              icon: const Icon(Icons.content_cut, size: 19),
              label: Text(
                'Удалить отрезок А–Б (${_fmtUs(state.selectedSpanUs)})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: canDelete ? _cubit.deleteSelectedRange : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactColumn(VideoCutterState state) {
    return Column(
      children: [
        Expanded(
          flex: 52,
          child: _buildPlayerAndTimelinePane(state),
        ),
        const Divider(height: 1, color: Colors.white12),
        Expanded(
          flex: 48,
          child: _buildMarkersAndActionsPane(state),
        ),
      ],
    );
  }

  Widget _buildExportOverlay(VideoCutterState state) {
    final pct = (state.exportProgress * 100).round().clamp(0, 100);
    return ColoredBox(
      color: Colors.black87,
      child: Center(
        child: Card(
          color: const Color(0xFF18202C),
          child: Container(
            width: 320,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Colors.amber),
                const SizedBox(height: 14),
                Text(
                  'Сохранение без перекодирования ($pct%)',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  state.exportStage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: state.exportProgress > 0 ? state.exportProgress : null,
                  color: Colors.amber,
                ),
                const SizedBox(height: 14),
                TextButton(
                  onPressed: _cubit.cancelExport,
                  child: const Text(
                    'Отменить',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _fmtUs(int us) {
    if (us <= 0) return '00:00.0';
    final totalTenths = (us / 100000).round();
    final tenths = totalTenths % 10;
    final totalSec = totalTenths ~/ 10;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    final totalMin = totalSec ~/ 60;
    final m = (totalMin % 60).toString().padLeft(2, '0');
    final h = totalMin ~/ 60;
    return h > 0 ? '$h:$m:$s.$tenths' : '$m:$s.$tenths';
  }

  static String _fmtShortUs(int us) {
    if (us <= 0) return '00:00';
    final totalSec = (us / 1000000).round();
    final s = (totalSec % 60).toString().padLeft(2, '0');
    final totalMin = totalSec ~/ 60;
    final m = (totalMin % 60).toString().padLeft(2, '0');
    final h = totalMin ~/ 60;
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

class _CompactIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _CompactIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 20),
      tooltip: tooltip,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      onPressed: onPressed,
    );
  }
}