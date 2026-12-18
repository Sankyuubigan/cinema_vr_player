import 'dart:math' as math;

enum CutterMarkerKind { a, b }

/// A deleted interval `[startUs, endUs]` in microseconds on the original timeline.
class CutRange {
  final int startUs;
  final int endUs;

  const CutRange({
    required this.startUs,
    required this.endUs,
  });

  int get durationUs => math.max(0, endUs - startUs);

  bool contains(int timeUs) => timeUs >= startUs && timeUs < endUs;

  /// Merges overlapping or touching cut intervals into a sorted minimal list.
  static List<CutRange> merge(List<CutRange> input) {
    if (input.isEmpty) return const [];
    final sorted = List<CutRange>.of(input)
      ..sort((a, b) {
        final c = a.startUs.compareTo(b.startUs);
        return c != 0 ? c : a.endUs.compareTo(b.endUs);
      });

    final merged = <CutRange>[sorted.first];
    for (int i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      final last = merged.last;
      if (cur.startUs <= last.endUs) {
        merged[merged.length - 1] = CutRange(
          startUs: last.startUs,
          endUs: math.max(last.endUs, cur.endUs),
        );
      } else {
        merged.add(cur);
      }
    }
    return List.unmodifiable(merged);
  }

  static bool listEquals(List<CutRange> a, List<CutRange> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].startUs != b[i].startUs || a[i].endUs != b[i].endUs) {
        return false;
      }
    }
    return true;
  }

  /// Computes the complement of [cuts] over `[0, totalDurationUs]`.
  static List<KeepSegment> computeKeepSegments(
    List<CutRange> cuts,
    int totalDurationUs,
  ) {
    if (totalDurationUs <= 0) return const [];
    final merged = merge(cuts);
    final result = <KeepSegment>[];
    int cursor = 0;

    for (final cut in merged) {
      final cStart = cut.startUs.clamp(0, totalDurationUs);
      final cEnd = cut.endUs.clamp(0, totalDurationUs);
      if (cStart > cursor) {
        result.add(
          KeepSegment(
            startUs: cursor,
            endUs: cStart,
            isToEnd: false,
          ),
        );
      }
      if (cEnd > cursor) {
        cursor = cEnd;
      }
    }

    if (cursor < totalDurationUs) {
      result.add(
        KeepSegment(
          startUs: cursor,
          endUs: totalDurationUs,
          isToEnd: true,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CutRange &&
          startUs == other.startUs &&
          endUs == other.endUs;

  @override
  int get hashCode => Object.hash(startUs, endUs);
}

/// A kept segment `[startUs, endUs)` that will be written to the output file.
class KeepSegment {
  final int startUs;
  final int endUs;
  final bool isToEnd;

  const KeepSegment({
    required this.startUs,
    required this.endUs,
    required this.isToEnd,
  });

  int get durationUs => math.max(0, endUs - startUs);

  Map<String, dynamic> toMap() => {
        'startUs': startUs,
        'endUs': endUs,
        'isToEnd': isToEnd,
      };
}

class VideoCutMetadata {
  final int sessionId;
  final int durationUs;
  final int width;
  final int height;
  final int rotationDegrees;
  final String videoMime;
  final String? audioMime;
  final String outputExtension;
  final String outputMimeType;
  final bool canLosslessCut;
  final String? unsupportedReason;
  final bool audioSupported;
  final String? audioUnsupportedReason;
  final List<int> keyframesUs;

  const VideoCutMetadata({
    required this.sessionId,
    required this.durationUs,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.videoMime,
    this.audioMime,
    required this.outputExtension,
    required this.outputMimeType,
    required this.canLosslessCut,
    this.unsupportedReason,
    required this.audioSupported,
    this.audioUnsupportedReason,
    required this.keyframesUs,
  });

  String get shortVideoCodec {
    switch (videoMime.toLowerCase()) {
      case 'video/avc':
        return 'H.264';
      case 'video/hevc':
        return 'H.265/HEVC';
      case 'video/x-vnd.on2.vp9':
        return 'VP9';
      case 'video/x-vnd.on2.vp8':
        return 'VP8';
      case 'video/av01':
        return 'AV1';
      case 'video/mp4v-es':
        return 'MPEG-4';
      default:
        return videoMime;
    }
  }
}

class SaveUriResult {
  final String uri;
  final String name;

  const SaveUriResult({required this.uri, required this.name});
}

class ExportProgress {
  final double progress;
  final String stage;

  const ExportProgress({required this.progress, required this.stage});
}