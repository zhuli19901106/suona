import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

import '../core/models/playback.dart';

class BackendException implements Exception {
  BackendException(this.message);
  final String message;
  @override
  String toString() => message;
}

sealed class BackendEvent {
  const BackendEvent();
}

class BackendPlayingChanged extends BackendEvent {
  const BackendPlayingChanged(this.playing);
  final bool playing;
}

class BackendPosition extends BackendEvent {
  const BackendPosition(this.position);
  final Duration position;
}

class BackendDuration extends BackendEvent {
  const BackendDuration(this.duration);
  final Duration duration;
}

class BackendBuffered extends BackendEvent {
  const BackendBuffered(this.buffered);
  final Duration buffered;
}

class BackendBuffering extends BackendEvent {
  const BackendBuffering(this.buffering);
  final bool buffering;
}

class BackendCompleted extends BackendEvent {
  const BackendCompleted();
}

class BackendTracksChanged extends BackendEvent {
  const BackendTracksChanged(this.tracks, this.selected);
  final List<TrackInfo> tracks;
  final SelectedTracks selected;
}

class BackendVideoChanged extends BackendEvent {
  const BackendVideoChanged({this.width, this.height});
  final int? width;
  final int? height;
  bool get hasVideo => (width ?? 0) > 0 && (height ?? 0) > 0;
}

class BackendError extends BackendEvent {
  const BackendError(this.message);
  final String message;
}

class BackendRateChanged extends BackendEvent {
  const BackendRateChanged(this.rate);
  final double rate;
}

/// 播放引擎抽象：只封装 libmpv/media_kit 能力，不包含队列/历史/模式逻辑。
abstract interface class PlaybackBackend {
  Stream<BackendEvent> get events;

  Duration get currentDuration;
  Duration get currentPosition;
  Duration get currentBuffered;
  bool get currentBuffering;
  bool get currentPlaying;
  double get currentRate;

  /// 打开单个本地文件/URI，等待时长可用（最长 10 秒）。失败抛出 [BackendException]。
  Future<void> open(String uri, {bool play = false});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);

  Future<void> selectAudioTrack(String? id);
  Future<void> selectSubtitleTrack(String? id);
  Future<void> addExternalSubtitle(String uri, {String? title});

  /// mpv 属性透传：brightness/contrast/saturation/gamma/hue/video-rotate/
  /// video-aspect-override/panscan/sub-delay/audio-delay 等。
  Future<void> setProperty(String name, String value);
  Future<void> resetPlaybackProperties();

  Future<Uint8List?> screenshot({String format = 'image/png'});

  Future<void> ensureVideoController({required bool hardwareAcceleration});
  mkv.VideoController? get videoController;

  Future<void> dispose();
}

/// 基于 media_kit（libmpv）的播放后端。
class MediaKitBackend implements PlaybackBackend {
  MediaKitBackend();

  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();
  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];

  mk.Player? _player;
  mkv.VideoController? _videoController;
  bool? _videoHwAccel;

  mk.Tracks? _tracks;
  mk.Track? _selectedTrack;
  String? _lastError;
  int _errorSeq = 0;
  int _openSeq = 0;
  bool _disposed = false;

  mk.Player get player => _ensurePlayer();
  @override
  mkv.VideoController? get videoController => _videoController;
  Duration get currentDuration => _player?.state.duration ?? Duration.zero;
  Duration get currentPosition => _player?.state.position ?? Duration.zero;
  Duration get currentBuffered => _player?.state.buffer ?? Duration.zero;
  bool get currentBuffering => _player?.state.buffering ?? false;
  bool get currentPlaying => _player?.state.playing ?? false;
  double get currentRate => _player?.state.rate ?? 1.0;

  mk.Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final p = mk.Player(
      configuration: const mk.PlayerConfiguration(
        title: 'Suona',
        // 不使用 media_kit 的独立音高变换（它会占用 mpv 的 `af` 滤镜链），
        // 倍速改由 mpv 的 speed + 默认音高校正处理，把 `af` 留给均衡器/混响。
        pitch: false,
        logLevel: mk.MPVLogLevel.info,
      ),
    );
    _player = p;
    _subs.add(p.stream.playing.listen((v) => _add(BackendPlayingChanged(v))));
    _subs.add(p.stream.position.listen((v) => _add(BackendPosition(v))));
    _subs.add(p.stream.duration.listen((v) => _add(BackendDuration(v))));
    _subs.add(p.stream.buffer.listen((v) => _add(BackendBuffered(v))));
    _subs.add(p.stream.buffering.listen((v) => _add(BackendBuffering(v))));
    _subs.add(p.stream.rate.listen((v) => _add(BackendRateChanged(v))));
    _subs.add(
      p.stream.completed.listen((v) {
        if (v) _add(const BackendCompleted());
      }),
    );
    _subs.add(
      p.stream.error.listen((message) {
        _lastError = message.isEmpty ? '解码失败' : message;
        _errorSeq++;
        _add(BackendError(_lastError!));
      }),
    );
    _subs.add(
      p.stream.tracks.listen((t) {
        _tracks = t;
        _emitTracks();
      }),
    );
    _subs.add(
      p.stream.track.listen((t) {
        _selectedTrack = t;
        _emitTracks();
      }),
    );
    _subs.add(
      p.stream.videoParams.listen((v) {
        _add(BackendVideoChanged(width: v.w, height: v.h));
      }),
    );
    _subs.add(
      p.stream.width.listen((w) {
        _add(BackendVideoChanged(width: w, height: p.state.height));
      }),
    );
    _subs.add(
      p.stream.height.listen((h) {
        _add(BackendVideoChanged(width: p.state.width, height: h));
      }),
    );
    return p;
  }

  void _add(BackendEvent event) {
    if (_disposed || _events.isClosed) return;
    _events.add(event);
  }

  void _emitTracks() {
    final tracks = _tracks;
    final selected = _selectedTrack;
    final infos = <TrackInfo>[];
    if (tracks != null) {
      for (final v in tracks.video) {
        if (_isSpecialId(v.id)) continue;
        infos.add(
          TrackInfo(
            id: v.id,
            kind: TrackKind.video,
            title: v.title,
            language: v.language,
            codec: v.codec,
            isDefault: v.isDefault ?? false,
          ),
        );
      }
      for (final a in tracks.audio) {
        if (_isSpecialId(a.id)) continue;
        infos.add(
          TrackInfo(
            id: a.id,
            kind: TrackKind.audio,
            title: a.title,
            language: a.language,
            codec: a.codec,
            isDefault: a.isDefault ?? false,
          ),
        );
      }
      for (final s in tracks.subtitle) {
        if (_isSpecialId(s.id)) continue;
        infos.add(
          TrackInfo(
            id: s.id,
            kind: TrackKind.subtitle,
            title: s.title,
            language: s.language,
            codec: s.codec,
            isExternal: s.uri,
            isDefault: s.isDefault ?? false,
          ),
        );
      }
    }
    final selectedTracks = SelectedTracks(
      videoId: _realId(selected?.video.id),
      audioId: _realId(selected?.audio.id),
      subtitleId: _realId(selected?.subtitle.id),
    );
    _add(
      BackendTracksChanged(List<TrackInfo>.unmodifiable(infos), selectedTracks),
    );
  }

  static bool _isSpecialId(String id) => id == 'no' || id == 'auto';
  static String? _realId(String? id) =>
      (id == null || _isSpecialId(id)) ? null : id;

  @override
  Stream<BackendEvent> get events => _events.stream;

  @override
  Future<void> open(String uri, {bool play = false}) async {
    final p = _ensurePlayer();
    final seq = ++_openSeq;
    _lastError = null;
    final startErrorSeq = _errorSeq;
    // 清空上一次可能残留的轨道/错误状态。
    _tracks = null;
    _selectedTrack = null;
    // 同一 Player 上先显式停掉旧播放，再加载新来源，避免旧音频继续出声。
    try {
      await p.stop();
    } catch (_) {}
    if (seq != _openSeq) return;
    // 允许 100% 音量叠加到 500% 全局增益。
    try {
      await setProperty('volume-max', '500');
    } catch (_) {}
    if (seq != _openSeq) return;
    await p.open(mk.Media(uri), play: false);
    if (seq != _openSeq) return;

    final sw = Stopwatch()..start();
    while (seq == _openSeq && sw.elapsed < const Duration(seconds: 10)) {
      if (_errorSeq != startErrorSeq) {
        throw BackendException(_lastError ?? '无法打开媒体');
      }
      if (p.state.duration > Duration.zero) break;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    if (seq != _openSeq) return;
    if (_errorSeq != startErrorSeq) {
      throw BackendException(_lastError ?? '无法打开媒体');
    }
    if (p.state.duration <= Duration.zero) {
      throw BackendException('打开超时：无法读取媒体信息');
    }
    if (play) await p.play();
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() async {
    // 让仍在等待时长/加载中的旧 open 立即失效。
    _openSeq++;
    try {
      await player.stop();
    } catch (_) {
      // Player 已释放或初始化失败时忽略停止错误。
    }
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      player.setVolume(volume.clamp(0.0, 500.0).toDouble());

  @override
  Future<void> setRate(double rate) =>
      player.setRate(rate.clamp(0.25, 4.0).toDouble());

  @override
  Future<void> selectAudioTrack(String? id) async {
    final p = _ensurePlayer();
    if (id == null) {
      await p.setAudioTrack(mk.AudioTrack.auto());
      return;
    }
    final list = _tracks?.audio ?? const <mk.AudioTrack>[];
    for (final t in list) {
      if (t.id == id) {
        await p.setAudioTrack(t);
        return;
      }
    }
  }

  @override
  Future<void> selectSubtitleTrack(String? id) async {
    final p = _ensurePlayer();
    if (id == null) {
      await p.setSubtitleTrack(mk.SubtitleTrack.no());
      return;
    }
    final list = _tracks?.subtitle ?? const <mk.SubtitleTrack>[];
    for (final t in list) {
      if (t.id == id) {
        if (t.uri) {
          // media_kit 对带 uri 标记的轨道（mpv 报告的外挂字幕）调用 setSubtitleTrack 会再次
          // 执行 sub-add 而不是切换 sid；这里直接设置 mpv 的 sid 属性切到已有外挂轨道。
          await setProperty('sid', id);
        } else {
          await p.setSubtitleTrack(t);
        }
        return;
      }
    }
    // 外部字幕（id 为 URI）或列表尚未刷新时，直接按 URI 构造。
    await p.setSubtitleTrack(mk.SubtitleTrack.uri(id));
  }

  @override
  Future<void> addExternalSubtitle(String uri, {String? title}) async {
    final p = _ensurePlayer();
    await p.setSubtitleTrack(mk.SubtitleTrack.uri(uri, title: title));
  }

  @override
  Future<void> setProperty(String name, String value) async {
    final p = player;
    try {
      // media_kit 的高层 API 未暴露全部 mpv 属性；NativePlayer 提供 setProperty 透传。
      // ignore: avoid_dynamic_calls
      await (p.platform as dynamic).setProperty(name, value);
    } catch (e) {
      throw BackendException('设置播放属性 $name=$value 失败：$e');
    }
  }

  @override
  Future<void> resetPlaybackProperties() async {
    const defaults = <String, String>{
      'brightness': '0',
      'contrast': '0',
      'saturation': '0',
      'gamma': '0',
      'hue': '0',
      'video-rotate': '0',
      'video-aspect-override': '-1',
      'panscan': '0',
      'sub-delay': '0',
      'audio-delay': '0',
    };
    for (final entry in defaults.entries) {
      await setProperty(entry.key, entry.value);
    }
    await setRate(1.0);
  }

  @override
  Future<Uint8List?> screenshot({String format = 'image/png'}) {
    return player.screenshot(format: format);
  }

  Future<void> _disposePlayer() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    final old = _player;
    _player = null;
    _videoController = null;
    _videoHwAccel = null;
    _tracks = null;
    _selectedTrack = null;
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
  }

  @override
  Future<void> ensureVideoController({
    required bool hardwareAcceleration,
  }) async {
    if (_player != null &&
        _videoHwAccel != null &&
        _videoHwAccel != hardwareAcceleration) {
      // media_kit 对同一个 Player 只保留首次创建的原生 VideoController，配置不会随新实例改变；
      // 因此切换硬件加速（GPU 渲染 / 软件渲染）时重建 Player，下次打开视频生效。
      await _disposePlayer();
    }
    final p = _ensurePlayer();
    if (_videoController != null && _videoHwAccel == hardwareAcceleration) {
      return;
    }
    _videoController = mkv.VideoController(
      p,
      configuration: mkv.VideoControllerConfiguration(
        enableHardwareAcceleration: hardwareAcceleration,
      ),
    );
    _videoHwAccel = hardwareAcceleration;
    // VideoController 的初始化会等待 Flutter 的下一帧回调；窗口失焦且无重绘时
    // 主动请求一帧，避免切歌 / 打开视频时卡在播放器初始化。
    try {
      SchedulerBinding.instance.scheduleFrame();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _disposePlayer();
    await _events.close();
  }
}
