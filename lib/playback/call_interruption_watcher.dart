import 'dart:async';

import '../core/models/playback.dart';
import 'playback_service.dart';

/// 通话 / 语音视频 / 会议场景检测：暂停播放，并在结束后自动恢复。
///
/// 两个来源：
/// 1. 音频焦点打断事件（电话、其他媒体/会议应用请求音频焦点）；
/// 2. Android [AudioManager.mode] 轮询（电话、VoIP、会议等常把系统音频模式切到
///    MODE_IN_CALL / MODE_IN_COMMUNICATION，即使对方没有申请音频焦点也能识别）。
class CallInterruptionWatcher {
  CallInterruptionWatcher({
    required this.playback,
    required this.shouldResume,
    required this.readAudioMode,
    this.pollInterval = const Duration(milliseconds: 800),
  });

  final PlaybackService playback;
  final bool Function() shouldResume;
  final Future<int?> Function() readAudioMode;
  final Duration pollInterval;

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  bool _focusInterrupted = false;
  bool _inCallMode = false;
  bool _pausedByWatcher = false;

  /// AudioManager.mode 中代表通话/通信场景的值：
  /// MODE_IN_CALL=2、MODE_IN_COMMUNICATION=3、MODE_CALL_SCREENING=4。
  static const Set<int> callAudioModes = <int>{2, 3, 4};

  static bool isCallAudioMode(int? mode) =>
      mode != null && callAudioModes.contains(mode);

  bool get isInterrupted => _focusInterrupted || _inCallMode;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _timer = Timer.periodic(pollInterval, (_) => unawaited(_poll()));
    unawaited(_poll());
  }

  Future<void> onFocusInterruption(bool begin) async {
    if (_focusInterrupted == begin) return;
    _focusInterrupted = begin;
    await _reconcile();
  }

  Future<void> _poll() async {
    if (_disposed) return;
    int? mode;
    try {
      mode = await readAudioMode();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    final inCall = isCallAudioMode(mode);
    if (inCall != _inCallMode) {
      _inCallMode = inCall;
      await _reconcile();
    }
  }

  Future<void> _reconcile() async {
    if (_disposed) return;
    if (isInterrupted) {
      if (playback.state.isPlaying) {
        _pausedByWatcher = true;
        await playback.pause();
      }
      return;
    }
    if (!_pausedByWatcher) return;
    _pausedByWatcher = false;
    if (shouldResume() && playback.state.status == PlaybackStatus.paused) {
      await playback.play();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
