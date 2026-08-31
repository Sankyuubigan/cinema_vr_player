/// A local video file selected by the user.
class VideoSource {
  final String path;
  final String name;
  final String uri;
  final DateTime openedAt;

  VideoSource(this.path, this.name, {required this.uri, DateTime? openedAt})
      : openedAt = openedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'uri': uri,
        'openedAt': openedAt.toIso8601String(),
      };

  factory VideoSource.fromJson(Map<String, dynamic> json) => VideoSource(
        json['path'] as String,
        json['name'] as String,
        uri: json['uri'] as String,
        openedAt: DateTime.parse(json['openedAt'] as String),
      );

  VideoSource copyWith({String? path, String? name, String? uri, DateTime? openedAt}) =>
      VideoSource(path ?? this.path, name ?? this.name, uri: uri ?? this.uri, openedAt: openedAt ?? this.openedAt);
}
