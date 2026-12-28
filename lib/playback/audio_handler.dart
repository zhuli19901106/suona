import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../core/media/media_classifier.dart';
import '../core/models/media_item.dart' as core;
import '../core/models/playback.dart' show PlaybackStatus;
import 'playback_service.dart';

/// Android 媒体会话桥：把 PlaybackService 镜像到 audio_service（通知卡片、锁屏、耳机按键），
/// 并把系统控制回调转发回 PlaybackService。仅当前媒体为音频时激活。
class SuonaAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  SuonaAudioHandler(this._playback) {
    _playback.addListener(_onPlaybackChanged);
    _onPlaybackChanged();
  }

  final PlaybackService _playback;
  String _lastSignature = '';

  void _onPlaybackChanged() {
    final s = _playback.state;
    final item = s.current;
    final isAudio = item != null && item.type == MediaType.audio;
    if (!isAudio) {
      if (_lastSignature != 'inactive') {
        _lastSignature = 'inactive';
        mediaItem.add(null);
        queue.add(const <MediaItem>[]);
        playbackState.add(
          PlaybackState(
            processingState: AudioProcessingState.idle,
            playing: false,
            controls: const <MediaControl>[],
          ),
        );
      }
      return;
    }
    final effectiveDuration = s.duration > Duration.zero
        ? s.duration
        : (item.duration ?? Duration.zero);
    final signature =
        '${item.id}|${s.status.name}|${effectiveDuration.inMilliseconds}|${s.rate}|${s.queue.length}|${s.queue.currentIndex}|${s.position.inMilliseconds ~/ 500}|${s.buffered.inMilliseconds ~/ 500}';
    if (signature == _lastSignature) return;
    _lastSignature = signature;

    final audioEntries = s.queue.entries
        .where((e) => e.item.type == MediaType.audio)
        .toList(growable: false);
    final audioIndex = audioEntries.indexWhere((e) => e.item.id == item.id);
    MediaItem toMedia(core.MediaItem media, {Duration? durationOverride}) {
      final d = durationOverride != null && durationOverride > Duration.zero
          ? durationOverride
          : media.duration;
      return MediaItem(
        id: media.id,
        title: media.title,
        artist: media.artist ?? '未知艺术家',
        album: media.album ?? '未知专辑',
        duration: d,
      );
    }

    queue.add(
      audioEntries.map((e) => toMedia(e.item)).toList(growable: false),
    );
    mediaItem.add(toMedia(item, durationOverride: effectiveDuration));

    final processing = switch (s.status) {
      PlaybackStatus.idle ||
      PlaybackStatus.stopped => AudioProcessingState.idle,
      PlaybackStatus.loading => AudioProcessingState.loading,
      PlaybackStatus.buffering => AudioProcessingState.buffering,
      PlaybackStatus.error => AudioProcessingState.error,
      PlaybackStatus.completed => AudioProcessingState.completed,
      _ => AudioProcessingState.ready,
    };
    final playing = s.status == PlaybackStatus.playing;
    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const <MediaAction>{MediaAction.seek},
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: processing,
        playing: playing,
        updatePosition: s.position,
        bufferedPosition: s.buffered,
        speed: playing ? s.rate : 0.0,
        queueIndex: audioIndex >= 0 ? audioIndex : 0,
      ),
    );
  }

  @override
  Future<void> play() => _playback.play();

  @override
  Future<void> pause() => _playback.pause();

  @override
  Future<void> stop() => _playback.stop();

  @override
  Future<void> seek(Duration position) => _playback.seek(position);

  @override
  Future<void> skipToNext() => _playback.next();

  @override
  Future<void> skipToPrevious() => _playback.previous();

  @override
  Future<void> setSpeed(double speed) => _playback.setRate(speed);

  void disposeHandler() {
    _playback.removeListener(_onPlaybackChanged);
  }
}

/// 初始化 Android 媒体会话与音频焦点（仅 Android 调用）。
Future<SuonaAudioHandler?> initAndroidAudioSession(
  PlaybackService playback,
) async {
  final handler = await AudioService.init(
    builder: () => SuonaAudioHandler(playback),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.suona.player.audio',
      androidNotificationChannelName: '音频播放',
      androidNotificationIcon: 'drawable/ic_stat_suona',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
    ),
  );
  return handler as SuonaAudioHandler?;
}
