import 'media_item.dart';

/// 五种播放模式（与 Gee Player 参考一致）。
enum PlayMode { single, singleLoop, sequential, sequentialLoop, shuffle }

extension PlayModeX on PlayMode {
  String get storageName => name;

  String get label => switch (this) {
    PlayMode.single => '单个播放',
    PlayMode.singleLoop => '单个循环',
    PlayMode.sequential => '顺序播放',
    PlayMode.sequentialLoop => '顺序循环',
    PlayMode.shuffle => '随机播放',
  };

  static PlayMode fromStorageName(Object? value) {
    return switch (value) {
      'single' => PlayMode.single,
      'singleLoop' => PlayMode.singleLoop,
      'sequential' => PlayMode.sequential,
      'sequentialLoop' => PlayMode.sequentialLoop,
      'shuffle' => PlayMode.shuffle,
      _ => PlayMode.sequentialLoop,
    };
  }
}

enum PlaybackStatus {
  idle,
  loading,
  buffering,
  ready,
  playing,
  paused,
  stopped,
  completed,
  error,
}

class QueueEntry {
  const QueueEntry({required this.item, this.originPlaylistId});

  final MediaItem item;
  final String? originPlaylistId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'item': item.toJson(),
    'originPlaylistId': originPlaylistId,
  };

  factory QueueEntry.fromJson(Map<String, dynamic> json) {
    return QueueEntry(
      item: MediaItem.fromJson(json['item'] as Map<String, dynamic>),
      originPlaylistId: json['originPlaylistId'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is QueueEntry &&
      other.item == item &&
      other.originPlaylistId == originPlaylistId;

  @override
  int get hashCode => Object.hash(item, originPlaylistId);
}

const Object _unset = Object();

class QueueState {
  const QueueState({
    required this.entries,
    required this.currentIndex,
    required this.mode,
    this.shuffleOrder,
    this.shuffleCursor,
    this.sourceKind,
    this.sourceId,
  });

  static const QueueState empty = QueueState(
    entries: <QueueEntry>[],
    currentIndex: -1,
    mode: PlayMode.sequentialLoop,
  );

  final List<QueueEntry> entries;
  final int currentIndex;
  final PlayMode mode;

  /// 随机模式下 entries 索引的排列；非随机模式为 null。
  final List<int>? shuffleOrder;
  final int? shuffleCursor;

  /// files / folder / playlist / history / single 等。
  final String? sourceKind;
  final String? sourceId;

  bool get isEmpty => entries.isEmpty;
  int get length => entries.length;

  bool get hasValidCurrent =>
      currentIndex >= 0 && currentIndex < entries.length;

  QueueEntry? get currentEntry =>
      hasValidCurrent ? entries[currentIndex] : null;
  MediaItem? get current => currentEntry?.item;

  QueueState copyWith({
    List<QueueEntry>? entries,
    int? currentIndex,
    PlayMode? mode,
    Object? shuffleOrder = _unset,
    Object? shuffleCursor = _unset,
    Object? sourceKind = _unset,
    Object? sourceId = _unset,
  }) {
    return QueueState(
      entries: entries ?? this.entries,
      currentIndex: currentIndex ?? this.currentIndex,
      mode: mode ?? this.mode,
      shuffleOrder: identical(shuffleOrder, _unset)
          ? this.shuffleOrder
          : shuffleOrder as List<int>?,
      shuffleCursor: identical(shuffleCursor, _unset)
          ? this.shuffleCursor
          : shuffleCursor as int?,
      sourceKind: identical(sourceKind, _unset)
          ? this.sourceKind
          : sourceKind as String?,
      sourceId: identical(sourceId, _unset)
          ? this.sourceId
          : sourceId as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'entries': entries.map((e) => e.toJson()).toList(growable: false),
    'currentIndex': currentIndex,
    'mode': mode.storageName,
    'shuffleOrder': shuffleOrder,
    'shuffleCursor': shuffleCursor,
    'sourceKind': sourceKind,
    'sourceId': sourceId,
  };

  factory QueueState.fromJson(Map<String, dynamic> json) {
    final entries = <QueueEntry>[];
    final rawEntries = json['entries'];
    if (rawEntries is List) {
      for (final raw in rawEntries) {
        if (raw is Map) {
          try {
            entries.add(QueueEntry.fromJson(Map<String, dynamic>.from(raw)));
          } catch (_) {
            // 跳过损坏条目，不让整份队列失效。
          }
        }
      }
    }
    var currentIndex = (json['currentIndex'] as num?)?.toInt() ?? -1;
    if (entries.isEmpty) {
      currentIndex = -1;
    } else {
      currentIndex = currentIndex.clamp(0, entries.length - 1);
    }
    final mode = PlayModeX.fromStorageName(json['mode']);
    List<int>? order;
    int? cursor;
    final rawOrder = json['shuffleOrder'];
    if (mode == PlayMode.shuffle && rawOrder is List && entries.isNotEmpty) {
      final candidate = rawOrder
          .whereType<num>()
          .map((e) => e.toInt())
          .toList();
      if (_isValidPermutation(candidate, entries.length)) {
        order = List<int>.unmodifiable(candidate);
        final rawCursor = (json['shuffleCursor'] as num?)?.toInt() ?? 0;
        cursor = rawCursor.clamp(0, entries.length - 1);
      } else if (currentIndex >= 0) {
        order = List<int>.unmodifiable(<int>[
          currentIndex,
          for (var i = 0; i < entries.length; i++)
            if (i != currentIndex) i,
        ]);
        cursor = 0;
      }
    }
    return QueueState(
      entries: List<QueueEntry>.unmodifiable(entries),
      currentIndex: currentIndex,
      mode: mode,
      shuffleOrder: order,
      shuffleCursor: cursor,
      sourceKind: json['sourceKind'] as String?,
      sourceId: json['sourceId'] as String?,
    );
  }

  static bool _isValidPermutation(List<int> candidate, int length) {
    if (candidate.length != length) return false;
    final seen = List<bool>.filled(length, false);
    for (final value in candidate) {
      if (value < 0 || value >= length || seen[value]) return false;
      seen[value] = true;
    }
    return true;
  }
}

enum TrackKind { video, audio, subtitle }

class TrackInfo {
  const TrackInfo({
    required this.id,
    required this.kind,
    this.title,
    this.language,
    this.codec,
    this.isExternal = false,
    this.isDefault = false,
  });

  final String id;
  final TrackKind kind;
  final String? title;
  final String? language;
  final String? codec;
  final bool isExternal;
  final bool isDefault;

  String get displayLabel {
    final parts = <String>[];
    if (title != null && title!.trim().isNotEmpty) parts.add(title!.trim());
    if (language != null && language!.trim().isNotEmpty)
      parts.add(language!.trim());
    if (parts.isEmpty) {
      parts.add(switch (kind) {
        TrackKind.video => '视频轨',
        TrackKind.audio => '音轨',
        TrackKind.subtitle => '字幕',
      });
    }
    return parts.join(' · ');
  }
}

class SelectedTracks {
  const SelectedTracks({this.videoId, this.audioId, this.subtitleId});

  final String? videoId;
  final String? audioId;
  final String? subtitleId;

  static const SelectedTracks auto = SelectedTracks();

  SelectedTracks copyWith({
    Object? videoId = _unset,
    Object? audioId = _unset,
    Object? subtitleId = _unset,
  }) {
    return SelectedTracks(
      videoId: identical(videoId, _unset) ? this.videoId : videoId as String?,
      audioId: identical(audioId, _unset) ? this.audioId : audioId as String?,
      subtitleId: identical(subtitleId, _unset)
          ? this.subtitleId
          : subtitleId as String?,
    );
  }
}

class PlaybackState {
  const PlaybackState({
    required this.queue,
    required this.status,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 80,
    this.muted = false,
    this.rate = 1.0,
    this.hasVideo = false,
    this.errorMessage,
    this.tracks = const <TrackInfo>[],
    this.selectedTracks = SelectedTracks.auto,
    this.resumeAvailable = false,
    this.resumedFrom,
    this.sleepTimerDeadline,
  });

  static const PlaybackState initial = PlaybackState(
    queue: QueueState.empty,
    status: PlaybackStatus.idle,
  );

  final QueueState queue;
  final PlaybackStatus status;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume;
  final bool muted;
  final double rate;

  /// 当前媒体是否包含视频画面（视频页/截图按钮据此显示）。
  final bool hasVideo;
  final String? errorMessage;
  final List<TrackInfo> tracks;
  final SelectedTracks selectedTracks;
  final bool resumeAvailable;
  final Duration? resumedFrom;
  final DateTime? sleepTimerDeadline;

  MediaItem? get current => queue.current;
  bool get isPlaying => status == PlaybackStatus.playing;
  bool get isActive =>
      status != PlaybackStatus.idle && status != PlaybackStatus.stopped;

  List<TrackInfo> tracksOf(TrackKind kind) =>
      tracks.where((t) => t.kind == kind).toList(growable: false);

  PlaybackState copyWith({
    QueueState? queue,
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? volume,
    bool? muted,
    double? rate,
    bool? hasVideo,
    Object? errorMessage = _unset,
    List<TrackInfo>? tracks,
    SelectedTracks? selectedTracks,
    bool? resumeAvailable,
    Object? resumedFrom = _unset,
    Object? sleepTimerDeadline = _unset,
  }) {
    return PlaybackState(
      queue: queue ?? this.queue,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
      rate: rate ?? this.rate,
      hasVideo: hasVideo ?? this.hasVideo,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      tracks: tracks ?? this.tracks,
      selectedTracks: selectedTracks ?? this.selectedTracks,
      resumeAvailable: resumeAvailable ?? this.resumeAvailable,
      resumedFrom: identical(resumedFrom, _unset)
          ? this.resumedFrom
          : resumedFrom as Duration?,
      sleepTimerDeadline: identical(sleepTimerDeadline, _unset)
          ? this.sleepTimerDeadline
          : sleepTimerDeadline as DateTime?,
    );
  }
}
