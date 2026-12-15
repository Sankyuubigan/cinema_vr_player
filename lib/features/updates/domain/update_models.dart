/// Результат проверки обновлений (порт ядра about-updates-core).
class UpdateCandidate {
  final String version;
  final String? notes;
  final String? pubDate;
  final String downloadUrl;
  final String source; // 'latest.json' | 'github'

  const UpdateCandidate({
    required this.version,
    this.notes,
    this.pubDate,
    required this.downloadUrl,
    required this.source,
  });
}

/// Ошибка проверки/установки обновления: сеть, битый ответ и т.п.
/// Молча превращать сбой сети в «обновлений нет» нельзя (ложь в UI) —
/// поэтому сетевые ошибки всегда пробрасываются вызывающему.
class UpdateCheckException implements Exception {
  final String message;
  const UpdateCheckException(this.message);

  @override
  String toString() => 'UpdateCheckException: $message';
}

/// Сравнение версий релизов — порт `about-updates-core::version::compare_versions`:
/// ведущий v/V срезается, сегменты через «.» численно (недостающие = 0),
/// prerelease («-beta.1») младше стабильного той же базы; в prerelease
/// числа численно, идентификаторы лексически, число меньше идентификатора.
int compareVersions(String a, String b) {
  final pa = _parseVersion(a);
  final pb = _parseVersion(b);
  final len = pa.segments.length > pb.segments.length
      ? pa.segments.length
      : pb.segments.length;
  for (var i = 0; i < len; i++) {
    final x = i < pa.segments.length ? pa.segments[i] : 0;
    final y = i < pb.segments.length ? pb.segments[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  final preA = pa.prerelease;
  final preB = pb.prerelease;
  if (preA == null && preB == null) return 0;
  if (preA == null) return 1;
  if (preB == null) return -1;
  return _comparePrerelease(preA, preB);
}

({List<int> segments, String? prerelease}) _parseVersion(String v) {
  var s = v.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  final dash = s.indexOf('-');
  String base;
  String? pre;
  if (dash > 0) {
    base = s.substring(0, dash);
    pre = s.substring(dash + 1);
  } else {
    base = s;
  }
  final segments = base
      .split('.')
      .map((seg) => int.tryParse(seg.trim()) ?? 0)
      .toList();
  return (segments: segments, prerelease: pre);
}

int _comparePrerelease(String a, String b) {
  final xs = a.split('.');
  final ys = b.split('.');
  final len = xs.length > ys.length ? xs.length : ys.length;
  for (var i = 0; i < len; i++) {
    if (i >= xs.length) return -1;
    if (i >= ys.length) return 1;
    final x = xs[i];
    final y = ys[i];
    final xn = int.tryParse(x);
    final yn = int.tryParse(y);
    final int ord;
    if (xn != null && yn != null) {
      ord = xn.compareTo(yn);
    } else if (xn != null) {
      ord = -1;
    } else if (yn != null) {
      ord = 1;
    } else {
      ord = x.compareTo(y);
    }
    if (ord != 0) return ord;
  }
  return 0;
}
