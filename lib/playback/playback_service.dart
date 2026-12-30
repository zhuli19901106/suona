import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:path/path.dart' as p;

import '../core/media/media_classifier.dart';
import '../core/models/audio_effects.dart';
import '../core/models/media_item.dart';
import '../core/models/playback.dart';
import '../features/video_player/subtitle_finder.dart';
import 'playback_backend.dart';
import 'queue_controller.dart';
import 'resume_policy.dart';

class PlaybackProgress {
  const PlaybackProgress({
    required this.position,
    required this.duration,
    required this.completed,
    required this.playedAt,
  });

  final Duration position;
  final Duration duration;
  final bool completed;
  final DateTime playedAt;
}

class HistoryEntry {
  const HistoryEntry({
    required this.item,
    required this.position,
    required this.duration,
    required this.playedAt,
    required this.completed,
  });

  final MediaItem item;
  final Duration position;
  final Duration duration;
  final DateTime playedAt;
  final bool completed;
}

abstract interface class PlaybackProgressStore {
  Future<PlaybackProgress?> progressFor(MediaItem item);
  Future<void> touchPlayed(MediaItem item, {required DateTime playedAt});
  Future<void> saveProgress({
    required MediaItem item,
    required Duration position,
    required Duration duration,
    bool completed = false,
  });
  Future<void> clearResumePoint(MediaItem item);
  /// 仅从播放历史中移除给定媒体键，不触碰本地文件。
  Future<void> removeHistoryEntries(Iterable<String> mediaKeys);
  Future<void> clearAll();
  Stream<List<HistoryEntry>> watchHistory();
  Future<void> dispose();
}

class InMemoryPlaybackProgressStore implements PlaybackProgressStore {
  final Map<String, HistoryEntry> _entries = <String, HistoryEntry>{};
  final StreamController<List<HistoryEntry>> _controller =
      StreamController<List<HistoryEntry>>.broadcast();

  List<HistoryEntry> get snapshot {
    final list = _entries.values.toList()
      ..sort((a, b) => b.playedAt.compareTo(a.playedAt));
    return List<HistoryEntry>.unmodifiable(list);
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(snapshot);
  }

  @override
  Future<PlaybackProgress?> progressFor(MediaItem item) async {
    final e = _entries[item.id];
    if (e == null) return null;
    return PlaybackProgress(
      position: e.position,
      duration: e.duration,
      completed: e.completed,
      playedAt: e.playedAt,
    );
  }

  @override
  Future<void> touchPlayed(MediaItem item, {required DateTime playedAt}) async {
    final old = _entries[item.id];
    final keepPosition = old != null && !old.completed
        ? old.position
        : Duration.zero;
    final dur = (item.duration != null && item.duration! > Duration.zero)
        ? item.duration!
        : (old?.duration ?? Duration.zero);
    _entries[item.id] = HistoryEntry(
      item: item,
      position: keepPosition,
      duration: dur,
      playedAt: playedAt,
      completed: false,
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
    final old = _entries[item.id];
    _entries[item.id] = HistoryEntry(
      item: item,
      position: completed ? Duration.zero : position,
      duration: duration > Duration.zero
          ? duration
          : (old?.duration ?? Duration.zero),
      playedAt: DateTime.now(),
      completed: completed,
    );
    _emit();
  }

  @override
  Future<void> clearResumePoint(MediaItem item) async {
    final old = _entries[item.id];
    if (old == null) return;
    _entries[item.id] = HistoryEntry(
      item: old.item,
      position: Duration.zero,
      duration: old.duration,
      playedAt: old.playedAt,
      completed: false,
    );
    _emit();
  }

  @override
  Future<void> removeHistoryEntries(Iterable<String> mediaKeys) async {
    var changed = false;
    for (final key in mediaKeys) {
      if (_entries.remove(key) != null) changed = true;
    }
    if (changed) _emit();
  }

  @override
  Future<void> clearAll() async {
    _entries.clear();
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

abstract interface class QueueStore {
  Future<QueueState?> load();
  Future<void> save(QueueState state);
}

class InMemoryQueueStore implements QueueStore {
  QueueState? _state;

  @override
  Future<QueueState?> load() async => _state;

  @override
  Future<void> save(QueueState state) async {
    _state = state;
  }
}

/// 播放前把媒体项解析为 mpv 可直接打开的本地路径（如 Android 把 `content://` 复制到缓存）。
typedef MediaUriResolver = Future<String> Function(MediaItem item);

class PlaybackService extends ChangeNotifier {
  PlaybackService({
    required PlaybackBackend backend,
    PlaybackProgressStore? progressStore,
    QueueStore? queueStore,
    bool hardwareAcceleration = true,
    this.resumeEnabled = true,
    this.skipInvalid = true,
    this.rememberSpeed = false,
    this.uriResolver,
    this.autoLoadSiblingSubtitles = true,
    this.restoreLastSession = true,
  }) : _backend = backend,
       progress = progressStore ?? InMemoryPlaybackProgressStore(),
       _queueStore = queueStore ?? InMemoryQueueStore(),
       _hwAccel = hardwareAcceleration {
    _backendSub = _backend.events.listen(_onBackendEvent);
    _state = PlaybackState.initial.copyWith(queue: _queue.state);
  }

  final PlaybackBackend _backend;
  final PlaybackProgressStore progress;
  final QueueStore _queueStore;
  final QueueController _queue = QueueController();

  /// 可选：打开媒体前把 `item.uri` 解析成实际可播放的 URI/路径（队列与历史中仍保存原始 URI）。
  final MediaUriResolver? uriResolver;

  bool resumeEnabled;
  bool skipInvalid;
  bool rememberSpeed;

  /// 打开本地视频时自动加载同目录匹配的外挂字幕（设置：自动加载同目录字幕）。
  bool autoLoadSiblingSubtitles;

  /// 启动时是否恢复上次队列（设置：启动时恢复上次播放队列）。
  bool restoreLastSession;

  bool _hwAccel;
  int _gainPercent = kDefaultGainPercent;
  EqualizerPreset equalizerPreset = EqualizerPreset.off;
  ReverbPreset reverbPreset = ReverbPreset.off;
  final Set<int> _skipVisited = <int>{};

  PlaybackState _state = PlaybackState.initial;
  PlaybackState get state => _state;
  int get gainPercent => _gainPercent;

  StreamSubscription<BackendEvent>? _backendSub;
  Timer? _progressTimer;
  int _generation = 0;
  bool _backendHasItem = false;
  bool _processingCompleted = false;
  bool _disposed = false;
  int _consecutiveFailures = 0;
  MediaType? _lastRateType;
  int? _videoWidth;
  int? _videoHeight;
  bool _hasVideoDetected = false;

  /// 设置变化时更新（下次打开视频生效）。
  void setHardwareAcceleration(bool value) => _hwAccel = value;

  /// 队列/媒体信息工具。
  int? get videoWidth => _videoWidth;
  int? get videoHeight => _videoHeight;
  mkv.VideoController? get videoController => _backend.videoController;
  MediaItem? get current => _state.current;

  /// 初始化：监听后端事件并恢复上次队列（暂停态，不自动出声）。
  Future<void> init() async {
    _backendSub ??= _backend.events.listen(_onBackendEvent);
    // 注：构造函数已订阅；这里保留兜底以防未来替换后端。
    if (!restoreLastSession) {
      _setState(_state.copyWith(queue: _queue.state));
      return;
    }
    final restored = await _queueStore.load();
    if (restored != null && restored.entries.isNotEmpty) {
      _queue.restore(restored);
      await _restorePaused();
    } else {
      _setState(_state.copyWith(queue: _queue.state));
    }
  }

  Future<void> _restorePaused() async {
    final item = _queue.state.current;
    if (item == null) {
      _setState(
        _state.copyWith(queue: _queue.state, status: PlaybackStatus.idle),
      );
      return;
    }
    final p = await progress.progressFor(item);
    final target = ResumePolicy.targetPosition(
      saved: p?.position,
      duration: p?.duration != null && p!.duration > Duration.zero
          ? p.duration
          : item.duration,
      completed: p?.completed ?? false,
      enabled: resumeEnabled,
    );
    _backendHasItem = false;
    _lastRateType = null;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    _hasVideoDetected = false;
    _videoWidth = null;
    _videoHeight = null;
    _setState(
      _state.copyWith(
        queue: _queue.state,
        status: PlaybackStatus.paused,
        position: target ?? Duration.zero,
        duration: (p?.duration != null && p!.duration > Duration.zero)
            ? p.duration
            : (item.duration ?? Duration.zero),
        buffered: Duration.zero,
        rate: 1.0,
        hasVideo: item.type == MediaType.video,
        errorMessage: null,
        tracks: const <TrackInfo>[],
        selectedTracks: SelectedTracks.auto,
        resumeAvailable: target != null,
        resumedFrom: target,
      ),
    );
  }

  void _setState(PlaybackState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _persistQueue() async {
    try {
      await _queueStore.save(_queue.state);
    } catch (_) {
      // 持久化失败不阻塞播放。
    }
  }

  // ───────────────────────── 打开 / 播放控制 ─────────────────────────

  Future<void> playQueue(
    List<MediaItem> items, {
    int startIndex = 0,
    PlayMode? mode,
    String? sourceKind,
    String? sourceId,
  }) async {
    if (items.isEmpty) return;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    _queue.replace(
      items.map((e) => QueueEntry(item: e)).toList(growable: false),
      startIndex: startIndex,
      mode: mode ?? _queue.state.mode,
      sourceKind: sourceKind,
      sourceId: sourceId,
    );
    await _persistQueue();
    await _openCurrent(autoPlay: true, auto: true);
  }

  Future<void> playItem(
    MediaItem item, {
    List<MediaItem>? contextItems,
    String? sourceKind,
    String? sourceId,
  }) async {
    _consecutiveFailures = 0;
    _skipVisited.clear();
    final existingIndex = _queue.state.entries.indexWhere(
      (e) => e.item.id == item.id,
    );
    if (existingIndex >= 0) {
      if (existingIndex == _queue.state.currentIndex) {
        if (_backendHasItem) {
          if (_state.status == PlaybackStatus.completed ||
              _state.status == PlaybackStatus.stopped) {
            await _backend.seek(Duration.zero);
          }
          await play();
        } else {
          await _openCurrent(autoPlay: true, auto: true);
        }
      } else {
        await _saveCurrentProgress();
        _queue.restore(_queue.state.copyWith(currentIndex: existingIndex));
        await _persistQueue();
        await _openCurrent(autoPlay: true, auto: false);
      }
      return;
    }
    final context = <MediaItem>[...?contextItems];
    if (!context.any((e) => e.id == item.id)) context.add(item);
    final idx = context.indexWhere((e) => e.id == item.id);
    _queue.replace(
      context.map((e) => QueueEntry(item: e)).toList(growable: false),
      startIndex: idx < 0 ? 0 : idx,
      sourceKind: sourceKind,
      sourceId: sourceId,
    );
    await _persistQueue();
    await _openCurrent(autoPlay: true, auto: true);
  }

  Future<void> jumpTo(int index) async {
    final n = _queue.state.entries.length;
    if (index < 0 || index >= n) return;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    if (index == _queue.state.currentIndex) {
      if (_backendHasItem) {
        if (_state.status == PlaybackStatus.completed ||
            _state.status == PlaybackStatus.stopped) {
          await _backend.seek(Duration.zero);
        }
        await play();
      } else {
        await _openCurrent(autoPlay: true, auto: true);
      }
      return;
    }
    await _saveCurrentProgress();
    _queue.restore(_queue.state.copyWith(currentIndex: index));
    await _persistQueue();
    await _openCurrent(autoPlay: true, auto: false);
  }

  /// 预热当前视频（打开媒体并停在续播位置，不自动播放、不记为已播放）。
  ///
  /// 用于启动时恢复的暂停视频：让画面直接显示在续播位置，而不是一直停留在
  /// “正在准备画面…”。音频/已有后端/非暂停态调用时直接忽略。
  Future<void> prepareCurrent() async {
    if (_disposed || _backendHasItem) return;
    final item = _queue.state.current;
    if (item == null || item.type != MediaType.video) return;
    if (_state.status != PlaybackStatus.paused) return;
    await _openCurrent(autoPlay: false, auto: false, markPlayed: false);
  }

  Future<void> _openCurrent({
    required bool autoPlay,
    Duration? resumeOverride,
    bool auto = false,
    bool markPlayed = true,
  }) async {
    final gen = ++_generation;
    final item = _queue.state.current;
    _stopProgressTimer();
    // 全局单例独占：无论接下来是切歌、切队列还是打开失败，都先立即停掉旧后端，
    // 避免界面已切到新条目时旧音频仍在播放（甚至并发打开留下残余声音）。
    _backendHasItem = false;
    try {
      await _backend.stop();
    } catch (_) {}
    if (gen != _generation) return;
    if (item == null) {
      _setState(
        _state.copyWith(queue: _queue.state, status: PlaybackStatus.idle),
      );
      return;
    }
    if (item.type == MediaType.image) {
      final playable = _findPlayableNearCurrent();
      if (playable != null) {
        _queue.restore(_queue.state.copyWith(currentIndex: playable));
        await _persistQueue();
        return _openCurrent(
          autoPlay: autoPlay,
          resumeOverride: resumeOverride,
          auto: auto,
          markPlayed: markPlayed,
        );
      }
      _backendHasItem = false;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: PlaybackStatus.idle,
          position: Duration.zero,
          duration: Duration.zero,
          buffered: Duration.zero,
          hasVideo: false,
          tracks: const <TrackInfo>[],
          selectedTracks: SelectedTracks.auto,
          errorMessage: null,
          resumeAvailable: false,
          resumedFrom: null,
        ),
      );
      return;
    }
    if (_hasUnsupportedExtension(item)) {
      _backendHasItem = false;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: PlaybackStatus.error,
          errorMessage: '不支持的媒体格式：${item.fileName}',
          tracks: const <TrackInfo>[],
          selectedTracks: SelectedTracks.auto,
          resumeAvailable: false,
          resumedFrom: null,
        ),
      );
      if (auto && skipInvalid) {
        await _trySkipAfterFailure(gen);
      }
      return;
    }
    bool resetRate = !rememberSpeed || _lastRateType != item.type;
    if (resetRate) {
      _state = _state.copyWith(rate: 1.0);
    }
    _lastRateType = item.type;
    _backendHasItem = false;
    _hasVideoDetected = false;
    _videoWidth = null;
    _videoHeight = null;
    final double targetRate = _state.rate;
    _setState(
      _state.copyWith(
        queue: _queue.state,
        status: PlaybackStatus.loading,
        position: Duration.zero,
        duration: Duration.zero,
        buffered: Duration.zero,
        errorMessage: null,
        tracks: const <TrackInfo>[],
        selectedTracks: SelectedTracks.auto,
        hasVideo: item.type == MediaType.video,
        resumeAvailable: false,
        resumedFrom: null,
      ),
    );
    try {
      // 仅视频需要先创建/挂接 VideoController；纯音频不挂视频输出，既省资源，
      // 也避免媒体切换时因 VideoController 等待 Flutter 下一帧而在窗口失焦时卡住。
      if (item.type == MediaType.video) {
        await _backend.ensureVideoController(hardwareAcceleration: _hwAccel);
        if (gen != _generation) return;
      }
      // 先解析来源（Android 的 content:// 需要复制到应用缓存），再交给 mpv 打开。
      final sourceUri = uriResolver == null
          ? item.uri
          : await uriResolver!(item);
      if (gen != _generation) return;
      // 关闭 mpv 自带的自动加载字幕（sub-auto 默认 exact/fuzzy 会引入重复轨道），
      // 由下面按设置用 findSiblingSubtitles 统一挑选一份最匹配的外挂字幕。
      try {
        await _backend.setProperty('sub-auto', 'no');
      } catch (_) {}
      if (gen != _generation) return;
      await _backend.open(sourceUri, play: false);
      if (gen != _generation) return;
      ({String uri, String title})? siblingSubtitle;
      final subtitleIdsBefore = _state.tracks
          .where((t) => t.kind == TrackKind.subtitle)
          .map((t) => t.id)
          .toSet();
      if (autoLoadSiblingSubtitles && item.type == MediaType.video) {
        final found = _findSiblingSubtitle(item, sourceUri);
        if (found != null) {
          try {
            // 先登记外挂字幕（让 mpv 开始解析字幕文件），真正的“选中”放在 play() 之后，
            // 否则 mpv 起播时会把 sid 重置回内嵌默认字幕。
            await _backend.addExternalSubtitle(found.uri, title: found.title);
            siblingSubtitle = found;
          } catch (_) {
            // 外挂字幕加载失败不应影响播放。
          }
        }
        if (gen != _generation) return;
      }
      final openDuration = _backend.currentDuration;
      _backendHasItem = true;
      _consecutiveFailures = 0;
      _skipVisited.clear();
      if (markPlayed) {
        await progress.touchPlayed(item, playedAt: DateTime.now());
      }
      Duration? target = resumeOverride;
      if (target == null) {
        final p = await progress.progressFor(item);
        final knownDuration = openDuration > Duration.zero
            ? openDuration
            : (item.duration ??
                  (p?.duration != null && p!.duration > Duration.zero
                      ? p.duration
                      : null));
        target = ResumePolicy.targetPosition(
          saved: p?.position,
          duration: knownDuration,
          completed: p?.completed ?? false,
          enabled: resumeEnabled,
        );
      }
      if (gen != _generation) return;
      if (target != null) await _backend.seek(target);
      await _backend.setVolume(_effectiveBackendVolume);
      await _backend.setRate(targetRate);
      await _applyAudioFilter();
      if (gen != _generation) return;
      if (autoPlay) await _backend.play();
      if (gen != _generation) return;
      if (siblingSubtitle != null) {
        try {
          await _selectSiblingSubtitle(
            siblingSubtitle.title,
            subtitleIdsBefore,
          );
        } catch (_) {
          // 外挂字幕选中失败不应影响播放。
        }
        if (gen != _generation) return;
      }
      final duration = _backend.currentDuration > Duration.zero
          ? _backend.currentDuration
          : openDuration;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: autoPlay ? PlaybackStatus.playing : PlaybackStatus.paused,
          position: target ?? Duration.zero,
          duration: duration,
          buffered: _backend.currentBuffered,
          rate: targetRate,
          hasVideo: _hasVideoDetected || item.type == MediaType.video,
          resumeAvailable: target != null && target > Duration.zero,
          resumedFrom: target != null && target > Duration.zero ? target : null,
          errorMessage: null,
        ),
      );
      if (autoPlay) _startProgressTimer();
    } catch (e) {
      if (gen != _generation) return;
      _backendHasItem = false;
      try {
        await _backend.stop();
      } catch (_) {}
      final message = _humanizeOpenError(item, e);
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: PlaybackStatus.error,
          errorMessage: message,
          tracks: const <TrackInfo>[],
        ),
      );
      if (auto && skipInvalid) {
        await _trySkipAfterFailure(gen);
      }
    }
  }

  ({String uri, String title})? _findSiblingSubtitle(
    MediaItem item,
    String sourceUri,
  ) {
    final path = filePathFromMediaUri(sourceUri);
    if (path == null) return null;
    final dir = Directory(p.dirname(path));
    if (!dir.existsSync()) return null;
    final names = <String>[];
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File) names.add(p.basename(entity.path));
      }
    } catch (_) {
      return null;
    }
    final matches = findSiblingSubtitles(item.fileName, names);
    if (matches.isEmpty) return null;
    return (
      uri: uriFromFilePath(p.join(dir.path, matches.first)),
      title: matches.first,
    );
  }

  /// 在开始播放后选中已登记的外挂字幕。
  ///
  /// 等轨道列表出现该字幕（优先标题与字幕文件名一致的轨道）后显式 `selectSubtitleTrack`；
  /// 再隔一小段时间重复一次，防止 mpv 起播时把 sid 重置回内嵌默认字幕。
  Future<void> _selectSiblingSubtitle(
    String title,
    Set<String> beforeIds,
  ) async {
    for (var i = 0; i < 20; i++) {
      final subs = _state.tracks
          .where((t) => t.kind == TrackKind.subtitle)
          .toList(growable: false);
      TrackInfo? match;
      for (final t in subs) {
        if ((t.title ?? '').toLowerCase() == title.toLowerCase()) {
          match = t;
          break;
        }
      }
      if (match == null) {
        for (final t in subs) {
          if (!beforeIds.contains(t.id)) match = t;
        }
      }
      if (match != null) {
        await _backend.selectSubtitleTrack(match.id);
        await Future<void>.delayed(const Duration(milliseconds: 160));
        await _backend.selectSubtitleTrack(match.id);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  String _humanizeOpenError(MediaItem item, Object error) {
    return '无法播放「${item.title}」：$error';
  }

  Future<void> _trySkipAfterFailure(int gen) async {
    _consecutiveFailures++;
    final n = _queue.state.entries.length;
    final current = _queue.state.currentIndex;
    // 记录本轮自动跳过已经尝试过的条目；循环模式绕回已失败条目时立即停止，
    // 防止整队都是不支持/损坏文件时无限“下一首”。
    if (current >= 0) _skipVisited.add(current);
    if (_consecutiveFailures >= n || _skipVisited.length >= n) {
      _skipVisited.clear();
      return;
    }
    final next = _nextPlayableIndex(auto: true);
    if (next == null || next == current || _skipVisited.contains(next)) {
      _skipVisited.clear();
      return;
    }
    _queue.restore(_queue.state.copyWith(currentIndex: next));
    await _persistQueue();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (gen != _generation) return;
    await _openCurrent(autoPlay: true, auto: true);
  }

  /// 从头播放当前媒体：清空续播点，并从 0 开始播放。
  Future<void> restartCurrent() async {
    final item = _queue.state.current;
    if (item == null || item.type == MediaType.image) return;
    try {
      await progress.clearResumePoint(item);
    } catch (_) {
      // ignore
    }
    if (!_backendHasItem) {
      await _openCurrent(
        autoPlay: true,
        auto: true,
        resumeOverride: Duration.zero,
      );
      return;
    }
    final wasPlaying = _state.isPlaying;
    await _backend.seek(Duration.zero);
    _setState(
      _state.copyWith(
        position: Duration.zero,
        status: wasPlaying ? _state.status : PlaybackStatus.paused,
        resumeAvailable: false,
        resumedFrom: null,
      ),
    );
    if (!wasPlaying) await play();
  }

  Future<void> play() async {
    final item = _queue.state.current;
    if (item == null || item.type == MediaType.image) return;
    if (!_backendHasItem) {
      _consecutiveFailures = 0;
      _skipVisited.clear();
      await _openCurrent(autoPlay: true, auto: true);
      return;
    }
    if (_state.status == PlaybackStatus.completed ||
        _state.status == PlaybackStatus.stopped) {
      await _backend.seek(Duration.zero);
      _setState(
        _state.copyWith(position: Duration.zero, status: PlaybackStatus.paused),
      );
    }
    await _backend.play();
    _setState(
      _state.copyWith(status: PlaybackStatus.playing, errorMessage: null),
    );
    _startProgressTimer();
  }

  Future<void> pause() async {
    if (!_backendHasItem) return;
    await _backend.pause();
    _stopProgressTimer();
    _setState(_state.copyWith(status: PlaybackStatus.paused));
    await _saveCurrentProgress();
  }

  Future<void> togglePlayPause() async {
    if (_state.isPlaying ||
        _state.status == PlaybackStatus.loading ||
        _state.status == PlaybackStatus.buffering) {
      // loading/buffering 时也允许暂停由引擎决定；这里主要按 isPlaying 切换。
      if (_state.isPlaying) {
        await pause();
      } else if (_queue.state.current != null) {
        await play();
      }
    } else {
      await play();
    }
  }

  Future<void> stop() async {
    _generation++;
    _stopProgressTimer();
    final item = _queue.state.current;
    if (_backendHasItem) {
      try {
        await _backend.stop();
      } catch (_) {
        // ignore
      }
    }
    _backendHasItem = false;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    if (item != null) {
      try {
        await progress.clearResumePoint(item);
      } catch (_) {
        // ignore
      }
    }
    _setState(
      _state.copyWith(
        queue: _queue.state,
        status: PlaybackStatus.stopped,
        position: Duration.zero,
        buffered: Duration.zero,
        hasVideo: item?.type == MediaType.video,
        resumeAvailable: false,
        resumedFrom: null,
      ),
    );
  }

  Future<void> seek(Duration position) async {
    if (!_backendHasItem) return;
    final duration = _state.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (duration > Duration.zero && target > duration) target = duration;
    await _backend.seek(target);
    _setState(_state.copyWith(position: target));
  }

  Future<void> seekBy(Duration delta) => seek(_state.position + delta);

  /// 仅从播放历史中移除指定条目（不会删除本地文件）。
  Future<void> removeHistoryItems(Iterable<String> mediaKeys) =>
      progress.removeHistoryEntries(mediaKeys);

  Future<void> next() async {
    if (_queue.state.isEmpty) return;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    await _saveCurrentProgress();
    final cur = _queue.state.currentIndex;
    final n = _nextPlayableIndex(auto: false);
    if (n == null) return;
    if (n == cur) {
      await seek(Duration.zero);
      await play();
      return;
    }
    _queue.restore(_queue.state.copyWith(currentIndex: n));
    await _persistQueue();
    await _openCurrent(autoPlay: true, auto: false);
  }

  Future<void> previous() async {
    if (_queue.state.isEmpty) return;
    if (_state.position > const Duration(seconds: 5)) {
      await seek(Duration.zero);
      if (!_state.isPlaying) await play();
      return;
    }
    _consecutiveFailures = 0;
    _skipVisited.clear();
    await _saveCurrentProgress();
    final cur = _queue.state.currentIndex;
    final prev = _previousPlayableIndex();
    if (prev == null) return;
    if (prev == cur) {
      await seek(Duration.zero);
      await play();
      return;
    }
    _queue.restore(_queue.state.copyWith(currentIndex: prev));
    await _persistQueue();
    await _openCurrent(autoPlay: true, auto: false);
  }

  bool _hasUnsupportedExtension(MediaItem item) {
    final ext = extensionFromName(item.fileName);
    return ext != null && classifyMediaExtension(ext) == null;
  }

  bool _isPlayable(MediaItem? item) {
    if (item == null || item.type == MediaType.image) return false;
    return !_hasUnsupportedExtension(item);
  }

  /// 播放队列允许混入图片等非播放项：初始定位时找最近的音视频项。
  int? _findPlayableNearCurrent() {
    final entries = _queue.state.entries;
    final cur = _queue.state.currentIndex;
    for (var i = cur + 1; i < entries.length; i++) {
      if (_isPlayable(entries[i].item)) return i;
    }
    for (var i = cur - 1; i >= 0; i--) {
      if (_isPlayable(entries[i].item)) return i;
    }
    return null;
  }

  /// 按当前播放模式找下一首可播放项（跳过图片），不改变当前索引。
  int? _nextPlayableIndex({required bool auto}) {
    final entries = _queue.state.entries;
    final n = entries.length;
    final cur = _queue.state.currentIndex;
    if (n == 0 || cur < 0 || cur >= n) return null;
    final original = _queue.state;
    var candidate = cur;
    for (var step = 0; step <= n; step++) {
      final next = _queue.nextIndex(auto: auto);
      if (next == null) {
        _queue.restore(original);
        return null;
      }
      if (next == candidate) {
        final ok = _isPlayable(entries[next].item);
        if (!ok) _queue.restore(original);
        return ok ? next : null;
      }
      if (_isPlayable(entries[next].item)) return next;
      // 跳过图片：把游标临时推进到该条目，让 shuffle / 循环模式继续向后找。
      _queue.restore(_queue.state.copyWith(currentIndex: next));
      candidate = next;
    }
    _queue.restore(original);
    return null;
  }

  /// 按当前播放模式找上一首可播放项（跳过图片）。
  int? _previousPlayableIndex() {
    final entries = _queue.state.entries;
    final n = entries.length;
    final cur = _queue.state.currentIndex;
    if (n == 0 || cur < 0 || cur >= n) return null;
    final original = _queue.state;
    var candidate = cur;
    for (var step = 0; step <= n; step++) {
      final prev = _queue.previousIndex();
      if (prev == null) {
        _queue.restore(original);
        return null;
      }
      if (prev == candidate) {
        final ok = _isPlayable(entries[prev].item);
        if (!ok) _queue.restore(original);
        return ok ? prev : null;
      }
      if (_isPlayable(entries[prev].item)) return prev;
      _queue.restore(_queue.state.copyWith(currentIndex: prev));
      candidate = prev;
    }
    _queue.restore(original);
    return null;
  }

  // ───────────────────────── 音量 / 倍速 / 模式 ─────────────────────────

  /// 最终送入播放引擎的音量：音量百分比 × 全局增益（上限 500）。
  double get _effectiveBackendVolume {
    if (_state.muted) return 0.0;
    return (_state.volume * _gainPercent / 100.0)
        .clamp(0.0, 500.0)
        .toDouble();
  }

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 100.0).toDouble();
    _setState(_state.copyWith(volume: v));
    if (_backendHasItem) await _backend.setVolume(_effectiveBackendVolume);
  }

  Future<void> toggleMute() async {
    final muted = !_state.muted;
    _setState(_state.copyWith(muted: muted));
    if (_backendHasItem) await _backend.setVolume(_effectiveBackendVolume);
  }

  Future<void> setGainPercent(int percent) async {
    final g = clampGainPercent(percent);
    if (_gainPercent == g) return;
    _gainPercent = g;
    _notify();
    if (_backendHasItem) await _backend.setVolume(_effectiveBackendVolume);
  }

  Future<void> setEqualizerPreset(EqualizerPreset preset) async {
    if (equalizerPreset == preset) return;
    equalizerPreset = preset;
    _notify();
    if (_backendHasItem) await _applyAudioFilter();
  }

  Future<void> setReverbPreset(ReverbPreset preset) async {
    if (reverbPreset == preset) return;
    reverbPreset = preset;
    _notify();
    if (_backendHasItem) await _applyAudioFilter();
  }

  Future<void> _applyAudioFilter() async {
    final chain = buildAudioFilterChain(
      equalizer: equalizerPreset,
      reverb: reverbPreset,
    );
    try {
      await _backend.setProperty('af', chain);
    } catch (_) {
      // 某些机型/滤镜不可用时不影响播放本体。
    }
  }

  Future<void> setRate(double rate) async {
    final r = rate.clamp(0.25, 4.0).toDouble();
    _setState(_state.copyWith(rate: r));
    if (_backendHasItem) await _backend.setRate(r);
  }

  Future<void> setMode(PlayMode mode) async {
    _queue.setMode(mode);
    _setState(_state.copyWith(queue: _queue.state));
    await _persistQueue();
  }

  // ───────────────────────── 队列编辑 ─────────────────────────

  Future<void> appendToQueue(List<MediaItem> items) async {
    if (items.isEmpty) return;
    final wasEmpty = _queue.state.isEmpty;
    _queue.append(
      items.map((e) => QueueEntry(item: e)).toList(growable: false),
    );
    if (wasEmpty) {
      final firstPlayable = _queue.state.entries.indexWhere(
        (e) => _isPlayable(e.item),
      );
      if (firstPlayable > 0) {
        _queue.restore(_queue.state.copyWith(currentIndex: firstPlayable));
      }
    }
    await _persistQueue();
    if (wasEmpty) {
      final item = _queue.state.current;
      final playable = _isPlayable(item);
      _lastRateType = null;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: playable ? PlaybackStatus.paused : PlaybackStatus.idle,
          position: Duration.zero,
          duration: playable
              ? (item?.duration ?? Duration.zero)
              : Duration.zero,
          hasVideo: playable && item?.type == MediaType.video,
        ),
      );
    } else {
      _setState(_state.copyWith(queue: _queue.state));
    }
  }

  Future<void> removeQueueItem(int index) async {
    final wasCurrent = index == _queue.state.currentIndex;
    final wasPlaying = _state.isPlaying;
    final removed = _queue.removeAt(index);
    if (!removed) return;
    if (_queue.state.isEmpty) {
      _generation++;
      _stopProgressTimer();
      if (_backendHasItem) {
        try {
          await _backend.stop();
        } catch (_) {}
      }
      _backendHasItem = false;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: PlaybackStatus.idle,
          position: Duration.zero,
          duration: Duration.zero,
          buffered: Duration.zero,
          hasVideo: false,
          tracks: const <TrackInfo>[],
          selectedTracks: SelectedTracks.auto,
          errorMessage: null,
          resumeAvailable: false,
          resumedFrom: null,
        ),
      );
      await _persistQueue();
      return;
    }
    await _persistQueue();
    if (wasCurrent) {
      await _openCurrent(autoPlay: wasPlaying, auto: true);
    } else {
      _setState(_state.copyWith(queue: _queue.state));
    }
  }

  Future<void> removeQueueItems(Iterable<int> indices) async {
    final targets = indices.toSet().toList()..sort((a, b) => b.compareTo(a));
    if (targets.isEmpty) return;
    final wasPlaying = _state.isPlaying;
    final current = _queue.state.currentIndex;
    final removingCurrent = targets.contains(current);
    var removedAny = false;
    for (final index in targets) {
      if (index < 0 || index >= _queue.state.entries.length) continue;
      if (_queue.removeAt(index)) removedAny = true;
    }
    if (!removedAny) return;
    if (_queue.state.isEmpty) {
      _generation++;
      _stopProgressTimer();
      if (_backendHasItem) {
        try {
          await _backend.stop();
        } catch (_) {}
      }
      _backendHasItem = false;
      _setState(
        _state.copyWith(
          queue: _queue.state,
          status: PlaybackStatus.idle,
          position: Duration.zero,
          duration: Duration.zero,
          buffered: Duration.zero,
          hasVideo: false,
          tracks: const <TrackInfo>[],
          selectedTracks: SelectedTracks.auto,
          errorMessage: null,
          resumeAvailable: false,
          resumedFrom: null,
        ),
      );
      await _persistQueue();
      return;
    }
    await _persistQueue();
    if (removingCurrent) {
      await _openCurrent(autoPlay: wasPlaying, auto: true);
    } else {
      _setState(_state.copyWith(queue: _queue.state));
    }
  }

  Future<void> moveQueueItem(int from, int to) async {
    if (!_queue.move(from, to)) return;
    _setState(_state.copyWith(queue: _queue.state));
    await _persistQueue();
  }

  Future<void> clearQueue() async {
    _generation++;
    _stopProgressTimer();
    if (_backendHasItem) {
      try {
        await _backend.stop();
      } catch (_) {}
    }
    _backendHasItem = false;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    _queue.clear();
    await _persistQueue();
    _setState(
      _state.copyWith(
        queue: _queue.state,
        status: PlaybackStatus.idle,
        position: Duration.zero,
        duration: Duration.zero,
        buffered: Duration.zero,
        hasVideo: false,
        tracks: const <TrackInfo>[],
        selectedTracks: SelectedTracks.auto,
        errorMessage: null,
        resumeAvailable: false,
        resumedFrom: null,
      ),
    );
  }

  // ───────────────────────── 后端能力透传 ─────────────────────────

  Future<void> setProperty(String name, String value) =>
      _backend.setProperty(name, value);

  Future<void> resetPlaybackProperties() async {
    await _backend.resetPlaybackProperties();
    await _applyAudioFilter();
    _setState(_state.copyWith(rate: 1.0));
  }

  Future<Uint8List?> screenshot({String format = 'image/png'}) =>
      _backend.screenshot(format: format);

  Future<void> selectAudioTrack(String? id) => _backend.selectAudioTrack(id);

  Future<void> selectSubtitleTrack(String? id) =>
      _backend.selectSubtitleTrack(id);

  Future<void> addExternalSubtitle(String uri, {String? title}) =>
      _backend.addExternalSubtitle(uri, title: title);

  // ───────────────────────── 进度 / 事件 ─────────────────────────

  void _startProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_backendHasItem && _state.isPlaying) {
        _saveCurrentProgress();
      }
    });
  }

  void _stopProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  Future<void> _saveCurrentProgress() async {
    final item = _queue.state.current;
    if (item == null || !_backendHasItem) return;
    try {
      await progress.saveProgress(
        item: item,
        position: _state.position,
        duration: _state.duration > Duration.zero
            ? _state.duration
            : (item.duration ?? Duration.zero),
      );
    } catch (_) {
      // ignore
    }
  }

  /// 退出/关闭前刷盘：保存当前进度与队列。
  Future<void> flush() async {
    await _saveCurrentProgress();
    await _persistQueue();
  }

  void _onBackendEvent(BackendEvent event) {
    if (_disposed) return;
    switch (event) {
      case BackendPosition(:final position):
        if (_backendHasItem) {
          _state = _state.copyWith(position: position);
          _notify();
        }
      case BackendDuration(:final duration):
        if (_backendHasItem &&
            duration > Duration.zero &&
            duration != _state.duration) {
          _state = _state.copyWith(duration: duration);
          _notify();
        }
      case BackendBuffered(:final buffered):
        if (_backendHasItem && buffered != _state.buffered) {
          _state = _state.copyWith(buffered: buffered);
          _notify();
        }
      case BackendBuffering(:final buffering):
        if (!_backendHasItem) return;
        if (buffering) {
          if (_state.status == PlaybackStatus.playing) {
            _setState(_state.copyWith(status: PlaybackStatus.buffering));
          }
        } else if (_state.status == PlaybackStatus.buffering) {
          _setState(_state.copyWith(status: PlaybackStatus.playing));
        }
      case BackendPlayingChanged(:final playing):
        if (!_backendHasItem) return;
        if (playing) {
          if (_state.status != PlaybackStatus.playing) {
            _setState(_state.copyWith(status: PlaybackStatus.playing));
            if (_progressTimer == null) _startProgressTimer();
          }
        } else if (_state.status == PlaybackStatus.playing ||
            _state.status == PlaybackStatus.buffering) {
          _setState(_state.copyWith(status: PlaybackStatus.paused));
          _stopProgressTimer();
        }
      case BackendCompleted():
        if (_backendHasItem) unawaited(_onCompleted());
      case BackendTracksChanged(tracks: final tracks, selected: final selected):
        _setState(_state.copyWith(tracks: tracks, selectedTracks: selected));
      case BackendVideoChanged(:final width, :final height):
        if (width != null && width > 0 && height != null && height > 0) {
          _videoWidth = width;
          _videoHeight = height;
          final changed = !_hasVideoDetected || !_state.hasVideo;
          _hasVideoDetected = true;
          if (changed) {
            _setState(_state.copyWith(hasVideo: true));
          } else {
            _notify();
          }
        }
      case BackendRateChanged(:final rate):
        if ((_state.rate - rate).abs() > 1e-9) {
          _state = _state.copyWith(rate: rate);
          _notify();
        }
      case BackendError(:final message):
        if (!_backendHasItem) return;
        _stopProgressTimer();
        _setState(
          _state.copyWith(
            status: PlaybackStatus.error,
            errorMessage: '播放出错：$message',
          ),
        );
    }
  }

  Future<void> _onCompleted() async {
    if (_processingCompleted) return;
    _processingCompleted = true;
    _consecutiveFailures = 0;
    _skipVisited.clear();
    try {
      final item = _queue.state.current;
      if (item == null || !_backendHasItem) return;
      _stopProgressTimer();
      await progress.saveProgress(
        item: item,
        position: _state.position,
        duration: _state.duration > Duration.zero
            ? _state.duration
            : (item.duration ?? Duration.zero),
        completed: true,
      );
      final cur = _queue.state.currentIndex;
      final next = _nextPlayableIndex(auto: true);
      if (next == null) {
        // 单个播放 / 顺序播放到末尾：停住并标记完成。
        _generation++;
        _backendHasItem = false;
        try {
          await _backend.stop();
        } catch (_) {}
        _setState(
          _state.copyWith(
            queue: _queue.state,
            status: PlaybackStatus.completed,
            position: _state.duration,
            hasVideo: item.type == MediaType.video,
          ),
        );
        return;
      }
      if (next == cur) {
        // 单个循环：从头重播当前条目（不自动跳过错误：auto = false 避免损坏文件死循环）。
        await _openCurrent(
          autoPlay: true,
          resumeOverride: Duration.zero,
          auto: false,
        );
        return;
      }
      _queue.restore(_queue.state.copyWith(currentIndex: next));
      await _persistQueue();
      await _openCurrent(autoPlay: true, auto: true);
    } finally {
      _processingCompleted = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _stopProgressTimer();
    _backendSub?.cancel();
    _backend.dispose();
    progress.dispose();
    super.dispose();
  }
}
