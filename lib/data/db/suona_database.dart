import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../core/models/media_item.dart';
import '../../core/models/playback.dart';
import '../../playback/playback_service.dart';

/// 本地 SQLite 数据库（sqlite3 FFI）：队列快照、播放进度/历史、播放列表与媒体库表。
class SuonaDatabase {
  SuonaDatabase._(this._db);

  final Database _db;
  Database get raw => _db;

  static SuonaDatabase open(String path) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    final instance = SuonaDatabase._(db);
    instance._init();
    return instance;
  }

  static SuonaDatabase openInMemory() {
    final instance = SuonaDatabase._(sqlite3.openInMemory());
    instance._init();
    return instance;
  }

  void _init() {
    try {
      _db.execute('PRAGMA journal_mode=WAL;');
    } catch (_) {
      // 内存库不支持 WAL。
    }
    _migrate();
  }

  int get schemaVersion {
    final row = _db.select('PRAGMA user_version;').first;
    final value = row.values.first;
    return value is int ? value : (value is num ? value.toInt() : 0);
  }

  void _migrate() {
    var version = schemaVersion;
    if (version < 1) {
      _db.execute('BEGIN IMMEDIATE;');
      try {
        _db.execute('''
CREATE TABLE IF NOT EXISTS library_roots (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  uri TEXT NOT NULL,
  display_name TEXT NOT NULL,
  recursive INTEGER NOT NULL DEFAULT 1,
  added_at_ms INTEGER NOT NULL,
  last_scan_ms INTEGER
);
CREATE TABLE IF NOT EXISTS media_items (
  id TEXT PRIMARY KEY,
  root_id TEXT,
  uri TEXT NOT NULL UNIQUE,
  type TEXT NOT NULL,
  title TEXT NOT NULL,
  file_name TEXT NOT NULL,
  mime TEXT,
  size_bytes INTEGER,
  duration_ms INTEGER,
  width INTEGER,
  height INTEGER,
  date_added_ms INTEGER,
  date_modified_ms INTEGER,
  bucket_id TEXT,
  bucket_name TEXT,
  thumb_key TEXT,
  meta_json TEXT
);
CREATE INDEX IF NOT EXISTS idx_media_type_date ON media_items(type, date_added_ms DESC);
CREATE INDEX IF NOT EXISTS idx_media_root ON media_items(root_id);
CREATE TABLE IF NOT EXISTS playlists (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS playlist_items (
  playlist_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  uri TEXT NOT NULL,
  media_key TEXT NOT NULL,
  title TEXT NOT NULL,
  type TEXT NOT NULL,
  duration_ms INTEGER,
  size_bytes INTEGER,
  added_at_ms INTEGER NOT NULL,
  PRIMARY KEY (playlist_id, position)
);
CREATE TABLE IF NOT EXISTS playback_progress (
  media_key TEXT PRIMARY KEY,
  item_json TEXT NOT NULL,
  position_ms INTEGER NOT NULL DEFAULT 0,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  played_at_ms INTEGER NOT NULL,
  completed INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_progress_played ON playback_progress(played_at_ms DESC);
CREATE TABLE IF NOT EXISTS queue_state (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  json TEXT NOT NULL,
  updated_at_ms INTEGER NOT NULL
);
''');
        _db.execute('PRAGMA user_version = 1;');
        _db.execute('COMMIT;');
        version = 1;
      } catch (_) {
        _db.execute('ROLLBACK;');
        rethrow;
      }
    }
    // 未来：if (version < 2) { ...; PRAGMA user_version = 2; }
  }

  void close() {
    _db.dispose();
  }
}

/// 队列快照存储（单行 JSON）。
class SqliteQueueStore implements QueueStore {
  SqliteQueueStore(this._db);

  final SuonaDatabase _db;

  @override
  Future<QueueState?> load() async {
    try {
      final rows = _db.raw.select('SELECT json FROM queue_state WHERE id = 1');
      if (rows.isEmpty) return null;
      final decoded = jsonDecode(rows.first['json'] as String);
      if (decoded is! Map) return null;
      return QueueState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(QueueState state) async {
    _db.raw.execute(
      'INSERT INTO queue_state(id, json, updated_at_ms) VALUES(1, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET json = excluded.json, updated_at_ms = excluded.updated_at_ms',
      <Object?>[
        jsonEncode(state.toJson()),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }
}

/// 播放进度/历史存储（playback_progress 表，每个媒体一条最新记录）。
class SqlitePlaybackProgressStore implements PlaybackProgressStore {
  SqlitePlaybackProgressStore(this._db);

  final SuonaDatabase _db;
  final StreamController<List<HistoryEntry>> _controller =
      StreamController<List<HistoryEntry>>.broadcast();

  List<HistoryEntry> get snapshot {
    final rows = _db.raw.select(
      'SELECT item_json, position_ms, duration_ms, played_at_ms, completed '
      'FROM playback_progress ORDER BY played_at_ms DESC',
    );
    final out = <HistoryEntry>[];
    for (final row in rows) {
      try {
        final item = MediaItem.fromJson(
          Map<String, dynamic>.from(
            jsonDecode(row['item_json'] as String) as Map,
          ),
        );
        out.add(
          HistoryEntry(
            item: item,
            position: Duration(
              milliseconds: (row['position_ms'] as num).toInt(),
            ),
            duration: Duration(
              milliseconds: (row['duration_ms'] as num).toInt(),
            ),
            playedAt: DateTime.fromMillisecondsSinceEpoch(
              (row['played_at_ms'] as num).toInt(),
            ),
            completed: ((row['completed'] as num).toInt()) != 0,
          ),
        );
      } catch (_) {
        // 跳过损坏行。
      }
    }
    return List<HistoryEntry>.unmodifiable(out);
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(snapshot);
  }

  @override
  Future<PlaybackProgress?> progressFor(MediaItem item) async {
    final rows = _db.raw.select(
      'SELECT position_ms, duration_ms, played_at_ms, completed FROM playback_progress WHERE media_key = ?',
      <Object?>[item.id],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PlaybackProgress(
      position: Duration(milliseconds: (row['position_ms'] as num).toInt()),
      duration: Duration(milliseconds: (row['duration_ms'] as num).toInt()),
      completed: ((row['completed'] as num).toInt()) != 0,
      playedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['played_at_ms'] as num).toInt(),
      ),
    );
  }

  @override
  Future<void> touchPlayed(MediaItem item, {required DateTime playedAt}) async {
    final rows = _db.raw.select(
      'SELECT position_ms, duration_ms, completed FROM playback_progress WHERE media_key = ?',
      <Object?>[item.id],
    );
    var positionMs = 0;
    var durationMs = item.durationMs ?? 0;
    var completed = 0;
    if (rows.isNotEmpty) {
      final row = rows.first;
      final oldCompleted = ((row['completed'] as num).toInt()) != 0;
      final oldPos = (row['position_ms'] as num).toInt();
      positionMs = oldCompleted ? 0 : oldPos;
      if (durationMs <= 0) durationMs = (row['duration_ms'] as num).toInt();
      completed = 0;
    }
    final snapshotItem = item.copyWith(
      durationMs: durationMs > 0 ? durationMs : item.durationMs,
    );
    _db.raw.execute(
      'INSERT INTO playback_progress(media_key, item_json, position_ms, duration_ms, played_at_ms, completed) '
      'VALUES(?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(media_key) DO UPDATE SET item_json = excluded.item_json, position_ms = excluded.position_ms, '
      'duration_ms = excluded.duration_ms, played_at_ms = excluded.played_at_ms, completed = excluded.completed',
      <Object?>[
        item.id,
        jsonEncode(snapshotItem.toJson()),
        positionMs,
        durationMs,
        playedAt.millisecondsSinceEpoch,
        completed,
      ],
    );
    _emit();
  }

  @override
  Future<void> saveProgress({
    required MediaItem item,
    required Duration position,
    required Duration duration,
    bool completed = false,
  }) async {
    final rows = _db.raw.select(
      'SELECT duration_ms, played_at_ms FROM playback_progress WHERE media_key = ?',
      <Object?>[item.id],
    );
    var durationMs = duration.inMilliseconds;
    if (durationMs <= 0 && rows.isNotEmpty) {
      durationMs = (rows.first['duration_ms'] as num).toInt();
    }
    final playedAtMs = DateTime.now().millisecondsSinceEpoch;
    final snapshotItem = item.copyWith(
      durationMs: durationMs > 0 ? durationMs : item.durationMs,
    );
    _db.raw.execute(
      'INSERT INTO playback_progress(media_key, item_json, position_ms, duration_ms, played_at_ms, completed) '
      'VALUES(?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(media_key) DO UPDATE SET item_json = excluded.item_json, position_ms = excluded.position_ms, '
      'duration_ms = excluded.duration_ms, played_at_ms = excluded.played_at_ms, completed = excluded.completed',
      <Object?>[
        item.id,
        jsonEncode(snapshotItem.toJson()),
        completed ? 0 : position.inMilliseconds,
        durationMs,
        playedAtMs,
        completed ? 1 : 0,
      ],
    );
    _emit();
  }

  @override
  Future<void> clearResumePoint(MediaItem item) async {
    _db.raw.execute(
      'UPDATE playback_progress SET position_ms = 0, completed = 0 WHERE media_key = ?',
      <Object?>[item.id],
    );
    _emit();
  }

  @override
  Future<void> removeHistoryEntries(Iterable<String> mediaKeys) async {
    final keys = mediaKeys.toSet();
    if (keys.isEmpty) return;
    for (final key in keys) {
      _db.raw.execute(
        'DELETE FROM playback_progress WHERE media_key = ?',
        <Object?>[key],
      );
    }
    _emit();
  }

  @override
  Future<void> clearAll() async {
    _db.raw.execute('DELETE FROM playback_progress');
    _emit();
  }

  @override
  Stream<List<HistoryEntry>> watchHistory() async* {
    yield snapshot;
    yield* _controller.stream;
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// 占位路径工具：统一应用数据目录下的数据库文件路径。
String databasePathIn(String appSupportDir) =>
    p.join(appSupportDir, 'suona.db');
