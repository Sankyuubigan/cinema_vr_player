import 'dart:typed_data';

import '../../../player/domain/entities/player_status.dart';
import '../../domain/entities/cut_models.dart';

class VideoCutterState {
  final String filePath;
  final String uri;
  final String title;
  final bool loadingMetadata;
  final String? metadataError;
  final VideoCutMetadata? metadata;
  final PlayerStatus playerStatus;

  final int markerAUs;
  final int markerBUs;
  final CutterMarkerKind activeMarker;
  final bool isDraggingMarker;

  final Uint8List? thumbA;
  final Uint8List? thumbB;
  final bool loadingThumbA;
  final bool loadingThumbB;

  final List<CutRange> cuts;
  final bool canUndo;
  final bool skipDeletedOnPlay;
  final bool includeAudioOnExport;

  final bool isExporting;
  final double exportProgress;
  final String exportStage;
  final String? noticeMessage;

  const VideoCutterState({
    required this.filePath,
    required this.uri,
    required this.title,
    this.loadingMetadata = true,
    this.metadataError,
    this.metadata,
    this.playerStatus = const PlayerStatus(),
    this.markerAUs = 0,
    this.markerBUs = 0,
    this.activeMarker = CutterMarkerKind.a,
    this.isDraggingMarker = false,
    this.thumbA,
    this.thumbB,
    this.loadingThumbA = false,
    this.loadingThumbB = false,
    this.cuts = const [],
    this.canUndo = false,
    this.skipDeletedOnPlay = true,
    this.includeAudioOnExport = true,
    this.isExporting = false,
    this.exportProgress = 0.0,
    this.exportStage = '',
    this.noticeMessage,
  });

  int get totalDurationUs => metadata?.durationUs ?? 0;

  int get deletedDurationUs =>
      cuts.fold<int>(0, (sum, c) => sum + c.durationUs);

  int get keptDurationUs =>
      (totalDurationUs - deletedDurationUs).clamp(0, totalDurationUs);

  int get selectedSpanUs => (markerBUs - markerAUs).clamp(0, totalDurationUs);

  List<KeepSegment> get keepSegments =>
      CutRange.computeKeepSegments(cuts, totalDurationUs);

  bool get canSave =>
      !loadingMetadata &&
      !isExporting &&
      metadata != null &&
      metadata!.canLosslessCut &&
      cuts.isNotEmpty &&
      keepSegments.isNotEmpty &&
      keptDurationUs >= 100000;

  VideoCutterState copyWith({
    String? filePath,
    String? uri,
    String? title,
    bool? loadingMetadata,
    String? metadataError,
    bool clearMetadataError = false,
    VideoCutMetadata? metadata,
    bool clearMetadata = false,
    PlayerStatus? playerStatus,
    int? markerAUs,
    int? markerBUs,
    CutterMarkerKind? activeMarker,
    bool? isDraggingMarker,
    Uint8List? thumbA,
    bool clearThumbA = false,
    Uint8List? thumbB,
    bool clearThumbB = false,
    bool? loadingThumbA,
    bool? loadingThumbB,
    List<CutRange>? cuts,
    bool? canUndo,
    bool? skipDeletedOnPlay,
    bool? includeAudioOnExport,
    bool? isExporting,
    double? exportProgress,
    String? exportStage,
    String? noticeMessage,
    bool clearNotice = false,
  }) {
    return VideoCutterState(
      filePath: filePath ?? this.filePath,
      uri: uri ?? this.uri,
      title: title ?? this.title,
      loadingMetadata: loadingMetadata ?? this.loadingMetadata,
      metadataError:
          clearMetadataError ? null : (metadataError ?? this.metadataError),
      metadata: clearMetadata ? null : (metadata ?? this.metadata),
      playerStatus: playerStatus ?? this.playerStatus,
      markerAUs: markerAUs ?? this.markerAUs,
      markerBUs: markerBUs ?? this.markerBUs,
      activeMarker: activeMarker ?? this.activeMarker,
      isDraggingMarker: isDraggingMarker ?? this.isDraggingMarker,
      thumbA: clearThumbA ? null : (thumbA ?? this.thumbA),
      thumbB: clearThumbB ? null : (thumbB ?? this.thumbB),
      loadingThumbA: loadingThumbA ?? this.loadingThumbA,
      loadingThumbB: loadingThumbB ?? this.loadingThumbB,
      cuts: cuts ?? this.cuts,
      canUndo: canUndo ?? this.canUndo,
      skipDeletedOnPlay: skipDeletedOnPlay ?? this.skipDeletedOnPlay,
      includeAudioOnExport: includeAudioOnExport ?? this.includeAudioOnExport,
      isExporting: isExporting ?? this.isExporting,
      exportProgress: exportProgress ?? this.exportProgress,
      exportStage: exportStage ?? this.exportStage,
      noticeMessage:
          clearNotice ? null : (noticeMessage ?? this.noticeMessage),
    );
  }
}