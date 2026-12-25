import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';
import '../../core/utils/natural_compare.dart';

enum PlaylistNameError { empty, tooLong, duplicate }

const int kPlaylistNameMaxLength = 100;

/// 校验播放列表名称。`otherNames` 不包含正在重命名的列表自身。
/// 规则：去首尾空白；非空；Unicode 字符数 ≤ 100；与已有名称忽略大小写不重复。
PlaylistNameError? validatePlaylistName(
  String rawName, {
  Iterable<String> otherNames = const [],
}) {
  final name = rawName.trim();
  if (name.isEmpty) return PlaylistNameError.empty;
  if (name.runes.length > kPlaylistNameMaxLength)
    return PlaylistNameError.tooLong;
  final lower = name.toLowerCase();
  for (final other in otherNames) {
    if (other.trim().toLowerCase() == lower) return PlaylistNameError.duplicate;
  }
  return null;
}

String playlistNameErrorText(PlaylistNameError error) => switch (error) {
  PlaylistNameError.empty => '名称不能为空',
  PlaylistNameError.tooLong => '名称不能超过 $kPlaylistNameMaxLength 个字符',
  PlaylistNameError.duplicate => '已存在同名播放列表',
};

enum PlaylistSortField { name, addedAt, duration, size }

class PlaylistSortableItem {
  const PlaylistSortableItem({
    required this.uri,
    required this.title,
    required this.type,
    this.durationMs,
    this.sizeBytes,
    required this.addedAtMs,
  });

  final String uri;
  final String title;
  final MediaType type;
  final int? durationMs;
  final int? sizeBytes;
  final int addedAtMs;

  String get normalizedUri => normalizeMediaUri(uri);
}

/// 按指定字段排序（不修改原列表）。缺失值（null）始终排在最后，与升降序无关。
List<PlaylistSortableItem> sortPlaylistItems(
  List<PlaylistSortableItem> items,
  PlaylistSortField field, {
  bool ascending = true,
}) {
  final indexed = List<int>.generate(items.length, (i) => i);
  int compareOptional(num? a, num? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    final cmp = a.compareTo(b);
    return ascending ? cmp : -cmp;
  }

  indexed.sort((ia, ib) {
    final a = items[ia];
    final b = items[ib];
    int cmp;
    switch (field) {
      case PlaylistSortField.name:
        cmp = compareByNaturalName(a.title, b.title, ascending: ascending);
      case PlaylistSortField.addedAt:
        cmp = ascending
            ? a.addedAtMs.compareTo(b.addedAtMs)
            : b.addedAtMs.compareTo(a.addedAtMs);
      case PlaylistSortField.duration:
        cmp = compareOptional(a.durationMs, b.durationMs);
      case PlaylistSortField.size:
        cmp = compareOptional(a.sizeBytes, b.sizeBytes);
    }
    if (cmp != 0) return cmp;
    // 稳定兜底：保持原有相对顺序。
    return ia.compareTo(ib);
  });
  return [for (final i in indexed) items[i]];
}

/// 按规范化媒体键（Windows 路径忽略大小写）去重，保留第一次出现的条目。
List<PlaylistSortableItem> dedupePlaylistItems(
  Iterable<PlaylistSortableItem> items,
) {
  final seen = <String>{};
  final result = <PlaylistSortableItem>[];
  for (final item in items) {
    if (seen.add(mediaKeyForUri(item.uri))) result.add(item);
  }
  return result;
}
