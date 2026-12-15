/// Source kind for browsable folders inside the VR and 2D library.
enum MediaFolderKind {
  mediaStore,
  safTree,
}

/// A folder containing videos or nested subfolders.
class MediaFolderEntry {
  final String id;
  final String name;
  final String subtitle;
  final MediaFolderKind kind;
  final int videoCount;
  final String? treeUri;
  final String? documentId;

  const MediaFolderEntry({
    required this.id,
    required this.name,
    this.subtitle = '',
    required this.kind,
    this.videoCount = 0,
    this.treeUri,
    this.documentId,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'kind': kind.name,
        'videoCount': videoCount,
        'treeUri': treeUri,
        'documentId': documentId,
      };

  factory MediaFolderEntry.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String? ?? 'safTree';
    return MediaFolderEntry(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Папка',
      subtitle: json['subtitle'] as String? ?? '',
      kind: MediaFolderKind.values.firstWhere(
        (e) => e.name == kindName,
        orElse: () => MediaFolderKind.safTree,
      ),
      videoCount: (json['videoCount'] as num?)?.toInt() ?? 0,
      treeUri: json['treeUri'] as String?,
      documentId: json['documentId'] as String?,
    );
  }
}

/// A playable local video item discovered inside a folder.
class MediaVideoEntry {
  final String uri;
  final String name;
  final int durationMs;
  final int sizeBytes;
  final String? folderName;

  const MediaVideoEntry({
    required this.uri,
    required this.name,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.folderName,
  });

  String get formattedMeta {
    final parts = <String>[];
    if (durationMs > 0) {
      final d = Duration(milliseconds: durationMs);
      final h = d.inHours;
      final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
      final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
      parts.add(h > 0 ? '$h:$m:$s' : '$m:$s');
    }
    if (sizeBytes > 0) {
      final mb = sizeBytes / (1024 * 1024);
      if (mb >= 1024) {
        parts.add('${(mb / 1024).toStringAsFixed(1)} ГБ');
      } else {
        parts.add('${mb.round()} МБ');
      }
    }
    return parts.join(' • ');
  }
}

/// Combined folder + video contents of a SAF directory.
class MediaDirectoryListing {
  final List<MediaFolderEntry> folders;
  final List<MediaVideoEntry> videos;

  const MediaDirectoryListing({
    this.folders = const [],
    this.videos = const [],
  });
}