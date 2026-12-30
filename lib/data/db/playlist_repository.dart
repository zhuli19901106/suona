import 'dart:math';

import 'package:uuid/uuid.dart';

import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';
import '../../core/models/playback.dart';
import '../../core/utils/natural_compare.dart';
import '../../features/playlists/m3u.dart';
import '../../features/playlists/playlist_rules.dart';
import 'suona_database.dart';

class PlaylistException implements Exception {
  const PlaylistException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PlaylistSummary {
  const PlaylistSummary({
    required this.id,
    required this.name,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.itemCount,
    required this.totalDurationMs,
  });

  final String id;
  final String name;
  final int createdAtMs;
  final int updatedAtMs;
  final int itemCount;
  final int totalDurationMs;
}

class PlaylistEntry {
  const PlaylistEntry({
    required this.uri,
    required this.mediaKey,
    required this.title,
    required this.type,
    this.durationMs,
    this.sizeBytes,
    required this.addedAtMs,
  });

  final String uri;
  final String mediaKey;
  final String title;
  final MediaType type;
  final int? durationMs;
  final int? sizeBytes;
  final int addedAtMs;

  MediaItem toMediaItem() => MediaItem.fromSource(
    uri,
    id: mediaKey,
    type: type,
    title: title,
    durationMs: durationMs,
    sizeBytes: sizeBytes,
  );
}

class PlaylistImportResult {
  const PlaylistImportResult({
    required this.playlist,
    required this.added,
    required this.skippedUnsupported,
    required this.skippedRemote,
    required this.skippedInvalid,
    required this.skippedDuplicate,
  });

  final PlaylistSummary playlist;
  final int added;
  final int skippedUnsupported;
  final int skippedRemote;
  final int skippedInvalid;
  final int skippedDuplicate;
}

class PlaylistRepository {
  PlaylistRepository(this._db);

  final SuonaDatabase _db;

  static const _uuid = Uuid();

  List<PlaylistSummary> list() {
    final rows = _db.raw.select('''
SELECT p.id, p.name, p.created_at_ms, p.updated_at_ms,
       COUNT(i.position) AS item_count, COALESCE(SUM(i.duration_ms), 0) AS total_duration
FROM playlists p LEFT JOIN playlist_items i ON i.playlist_id = p.id
GROUP BY p.id
ORDER BY p.updated_at_ms DESC, p.name COLLATE NOCASE ASC
''');
    return rows.map(_summaryFromRow).toList(growable: false);
  }

  PlaylistSummary? find(String id) {
    final row = _db.raw.select(
      '''
SELECT p.id, p.name, p.created_at_ms, p.updated_at_ms,
       COUNT(i.position) AS item_count, COALESCE(SUM(i.duration_ms), 0) AS total_duration
FROM playlists p LEFT JOIN playlist_items i ON i.playlist_id = p.id
WHERE p.id = ?
GROUP BY p.id
''',
      <Object?>[id],
    );
    if (row.isEmpty) return null;
    return _summaryFromRow(row.first);
  }

  PlaylistSummary _summaryFromRow(dynamic row) => PlaylistSummary(
    id: row['id'] as String,
    name: row['name'] as String,
    createdAtMs: (row['created_at_ms'] as num).toInt(),
    updatedAtMs: (row['updated_at_ms'] as num).toInt(),
    itemCount: (row['item_count'] as num).toInt(),
    totalDurationMs: (row['total_duration'] as num).toInt(),
  );

  List<PlaylistEntry> items(String playlistId) {
    final rows = _db.raw.select(
      'SELECT uri, media_key, title, type, duration_ms, size_bytes, added_at_ms FROM playlist_items '
      'WHERE playlist_id = ? ORDER BY position ASC',
      <Object?>[playlistId],
    );
    final out = <PlaylistEntry>[];
    for (final r in rows) {
      final type = MediaTypeX.fromStorageName(r['type']) ?? MediaType.audio;
      out.add(
        PlaylistEntry(
          uri: r['uri'] as String,
          mediaKey: r['media_key'] as String,
          title: r['title'] as String,
          type: type,
          durationMs: (r['duration_ms'] as num?)?.toInt(),
          sizeBytes: (r['size_bytes'] as num?)?.toInt(),
          addedAtMs: (r['added_at_ms'] as num).toInt(),
        ),
      );
    }
    return List<PlaylistEntry>.unmodifiable(out);
  }

  List<String> _otherNames({String? excludeId}) {
    final rows = excludeId == null
        ? _db.raw.select('SELECT name FROM playlists')
        : _db.raw.select('SELECT name FROM playlists WHERE id != ?', <Object?>[
            excludeId,
          ]);
    return rows.map((r) => r['name'] as String).toList(growable: false);
  }

  String _validName(String rawName, {String? excludeId}) {
    final name = rawName.trim();
    final err = validatePlaylistName(
      name,
      otherNames: _otherNames(excludeId: excludeId),
    );
    if (err != null) throw PlaylistException(playlistNameErrorText(err));
    return name;
  }

  String _uniqueName(String base) {
    final existing = _otherNames().map((e) => e.trim().toLowerCase()).toSet();
    var candidate = base.trim().isEmpty ? '播放列表' : base.trim();
    if (!existing.contains(candidate.toLowerCase())) return candidate;
    var n = 2;
    while (existing.contains('$candidate ($n)'.toLowerCase())) {
      n++;
    }
    return '$candidate ($n)';
  }

  String create(String name) {
    final valid = _validName(name);
    final id = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.raw.execute(
      'INSERT INTO playlists(id, name, created_at_ms, updated_at_ms) VALUES(?, ?, ?, ?)',
      <Object?>[id, valid, now, now],
    );
    return id;
  }

  void rename(String id, String name) {
    final valid = _validName(name, excludeId: id);
    _db.raw.execute(
      'UPDATE playlists SET name = ?, updated_at_ms = ? WHERE id = ?',
      <Object?>[valid, DateTime.now().millisecondsSinceEpoch, id],
    );
  }

  void delete(String id) {
    _db.raw.execute('BEGIN IMMEDIATE');
    try {
      _db.raw.execute(
        'DELETE FROM playlist_items WHERE playlist_id = ?',
        <Object?>[id],
      );
      _db.raw.execute('DELETE FROM playlists WHERE id = ?', <Object?>[id]);
      _db.raw.execute('COMMIT');
    } catch (_) {
      _db.raw.execute('ROLLBACK');
      rethrow;
    }
  }

  void _touch(String id) {
    _db.raw.execute(
      'UPDATE playlists SET updated_at_ms = ? WHERE id = ?',
      <Object?>[DateTime.now().millisecondsSinceEpoch, id],
    );
  }

  void _rewrite(String playlistId, List<PlaylistEntry> entries) {
    _db.raw.execute('BEGIN IMMEDIATE');
    try {
      _db.raw.execute(
        'DELETE FROM playlist_items WHERE playlist_id = ?',
        <Object?>[playlistId],
      );
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        _db.raw.execute(
          'INSERT INTO playlist_items(playlist_id, position, uri, media_key, title, type, duration_ms, size_bytes, added_at_ms) '
          'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)',
          <Object?>[
            playlistId,
            i,
            e.uri,
            e.mediaKey,
            e.title,
            e.type.storageName,
            e.durationMs,
            e.sizeBytes,
            e.addedAtMs,
          ],
        );
      }
      _touch(playlistId);
      _db.raw.execute('COMMIT');
    } catch (_) {
      _db.raw.execute('ROLLBACK');
      rethrow;
    }
  }

  /// 追加（或 [prepend] 时插到最前）条目；自动去重（按规范化媒体键）；返回新增数量。
  int addItems(
    String playlistId,
    Iterable<PlaylistEntry> drafts, {
    bool prepend = false,
  }) {
    final existing = items(playlistId);
    final keys = existing.map((e) => e.mediaKey).toSet();
    final toAdd = <PlaylistEntry>[];
    for (final d in drafts) {
      if (keys.add(d.mediaKey)) toAdd.add(d);
    }
    if (toAdd.isEmpty) return 0;
    if (prepend && existing.isNotEmpty) {
      _rewrite(playlistId, <PlaylistEntry>[...toAdd, ...existing]);
      return toAdd.length;
    }
    _db.raw.execute('BEGIN IMMEDIATE');
    try {
      var pos = existing.length;
      for (final e in toAdd) {
        _db.raw.execute(
          'INSERT INTO playlist_items(playlist_id, position, uri, media_key, title, type, duration_ms, size_bytes, added_at_ms) '
          'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)',
          <Object?>[
            playlistId,
            pos++,
            e.uri,
            e.mediaKey,
            e.title,
            e.type.storageName,
            e.durationMs,
            e.sizeBytes,
            e.addedAtMs,
          ],
        );
      }
      _touch(playlistId);
      _db.raw.execute('COMMIT');
    } catch (_) {
      _db.raw.execute('ROLLBACK');
      rethrow;
    }
    return toAdd.length;
  }

  /// 播放列表中已包含的可播放媒体类型（音频 / 视频）；图片条目不计入。
  /// 用于 UI 保证音频和视频不会混入同一个播放列表。
  Set<MediaType> playableTypes(String playlistId) {
    final rows = _db.raw.select(
      "SELECT DISTINCT type FROM playlist_items WHERE playlist_id = ? AND type IN ('audio', 'video')",
      <Object?>[playlistId],
    );
    return rows
        .map((r) => MediaTypeX.fromStorageName(r['type']))
        .whereType<MediaType>()
        .toSet();
  }

  PlaylistEntry draftFromMediaItem(MediaItem item) => PlaylistEntry(
    uri: item.uri,
    mediaKey: item.id,
    title: item.title,
    type: item.type,
    durationMs: item.durationMs,
    sizeBytes: item.sizeBytes,
    addedAtMs: DateTime.now().millisecondsSinceEpoch,
  );

  void removeAt(String playlistId, int index) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    if (index < 0 || index >= list.length) return;
    list.removeAt(index);
    _rewrite(playlistId, list);
  }

  /// 批量移除多个位置的条目（只重写一次数据库），返回实际移除数量。
  int removeIndices(String playlistId, Iterable<int> indices) {
    final remove = indices.toSet();
    if (remove.isEmpty) return 0;
    final list = List<PlaylistEntry>.of(items(playlistId));
    final kept = <PlaylistEntry>[];
    for (var i = 0; i < list.length; i++) {
      if (!remove.contains(i)) kept.add(list[i]);
    }
    if (kept.length == list.length) return 0;
    _rewrite(playlistId, kept);
    return list.length - kept.length;
  }

  void move(String playlistId, int from, int to) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    if (from < 0 ||
        from >= list.length ||
        to < 0 ||
        to >= list.length ||
        from == to)
      return;
    final e = list.removeAt(from);
    list.insert(to, e);
    _rewrite(playlistId, list);
  }

  void sort(String playlistId, PlaylistSortField field, bool ascending) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    int opt(num? a, num? b) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      final c = a.compareTo(b);
      return ascending ? c : -c;
    }

    final indexed = List<int>.generate(list.length, (i) => i);
    indexed.sort((ia, ib) {
      final a = list[ia], b = list[ib];
      int c;
      switch (field) {
        case PlaylistSortField.name:
          c = compareByNaturalName(a.title, b.title, ascending: ascending);
        case PlaylistSortField.addedAt:
          c = ascending
              ? a.addedAtMs.compareTo(b.addedAtMs)
              : b.addedAtMs.compareTo(a.addedAtMs);
        case PlaylistSortField.duration:
          c = opt(a.durationMs, b.durationMs);
        case PlaylistSortField.size:
          c = opt(a.sizeBytes, b.sizeBytes);
      }
      return c != 0 ? c : ia.compareTo(ib);
    });
    _rewrite(playlistId, <PlaylistEntry>[for (final i in indexed) list[i]]);
  }

  /// 就地随机打乱列表顺序并写回数据库（Fisher–Yates）；条目数量/内容不变。
  void shuffle(String playlistId, {Random? random}) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    if (list.length < 2) return;
    final rnd = random ?? Random();
    for (var i = list.length - 1; i > 0; i--) {
      final j = rnd.nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
    _rewrite(playlistId, list);
  }

  int dedupe(String playlistId) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    final seen = <String>{};
    final kept = <PlaylistEntry>[];
    for (final e in list) {
      if (seen.add(e.mediaKey)) kept.add(e);
    }
    if (kept.length == list.length) return 0;
    _rewrite(playlistId, kept);
    return list.length - kept.length;
  }

  int removeWhere(String playlistId, bool Function(PlaylistEntry) test) {
    final list = List<PlaylistEntry>.of(items(playlistId));
    final kept = list.where((e) => !test(e)).toList();
    if (kept.length == list.length) return 0;
    _rewrite(playlistId, kept);
    return list.length - kept.length;
  }

  String exportM3u8(String playlistId) {
    return M3uWriter.write(
      items(playlistId).map(
        (e) => M3uEntry(
          uri: e.uri,
          title: e.title,
          type: e.type,
          durationMs: e.durationMs,
        ),
      ),
    );
  }

  PlaylistImportResult importM3u8(
    String text, {
    String? baseDir,
    String? name,
  }) {
    final parsed = M3uParser.parse(text, baseDir: baseDir);
    final baseName = (name == null || name.trim().isEmpty)
        ? '导入的播放列表'
        : name.trim();
    final error = validatePlaylistName(baseName, otherNames: _otherNames());
    final finalName = error == null ? baseName : _uniqueName(baseName);
    final id = create(finalName);
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = items(id);
    final keys = existing.map((e) => e.mediaKey).toSet();
    final toAdd = <PlaylistEntry>[];
    var duplicates = 0;
    for (final e in parsed.entries) {
      final key = mediaKeyForUri(e.uri);
      if (!keys.add(key)) {
        duplicates++;
        continue;
      }
      toAdd.add(
        PlaylistEntry(
          uri: e.uri,
          mediaKey: key,
          title: e.title,
          type: e.type,
          durationMs: e.durationMs,
          addedAtMs: now,
        ),
      );
    }
    addItems(id, toAdd);
    return PlaylistImportResult(
      playlist: find(id)!,
      added: toAdd.length,
      skippedUnsupported: parsed.skippedUnsupported,
      skippedRemote: parsed.skippedRemote,
      skippedInvalid: parsed.skippedInvalid,
      skippedDuplicate: duplicates,
    );
  }

  PlaylistSummary saveQueueAsPlaylist(String rawName, List<QueueEntry> queue) {
    final name = _uniqueName(rawName);
    final id = create(name);
    final now = DateTime.now().millisecondsSinceEpoch;
    addItems(
      id,
      queue.map(
        (e) => PlaylistEntry(
          uri: e.item.uri,
          mediaKey: e.item.id,
          title: e.item.title,
          type: e.item.type,
          durationMs: e.item.durationMs,
          sizeBytes: e.item.sizeBytes,
          addedAtMs: now,
        ),
      ),
    );
    return find(id)!;
  }
}
