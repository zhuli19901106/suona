import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/playback/call_interruption_watcher.dart';
import 'package:suona/playback/playback_backend.dart';
import 'package:suona/playback/playback_service.dart';

class _FakeBackend implements PlaybackBackend {
  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();
  bool playing = false;

  @override
  Stream<BackendEvent> get events => _events.stream;
  @override
  Duration get currentDuration => const Duration(minutes: 5);
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentBuffered => Duration.zero;
  @override
  bool get currentBuffering => false;
  @override
  bool get currentPlaying => playing;
  @override
  double get currentRate => 1.0;
  @override
  mkv.VideoController? get videoController => null;

  @override
  Future<void> ensureVideoController({
    required bool hardwareAcceleration,
  }) async {}
  @override
  Future<void> open(String uri, {bool play = false}) async {
    _events.add(
      const BackendDuration(Duration(minutes: 5)),
    );
  }

  @override
  Future<void> play() async {
    playing = true;
    _events.add(const BackendPlayingChanged(true));
  }

  @override
  Future<void> pause() async {
    playing = false;
    _events.add(const BackendPlayingChanged(false));
  }

  @override
  Future<void> stop() async {
    playing = false;
    _events.add(const BackendPlayingChanged(false));
  }

  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> selectAudioTrack(String? id) async {}
  @override
  Future<void> selectSubtitleTrack(String? id) async {}
  @override
  Future<void> addExternalSubtitle(String uri, {String? title}) async {}
  @override
  Future<void> setProperty(String name, String value) async {}
  @override
  Future<void> resetPlaybackProperties() async {}
  @override
  Future<Uint8List?> screenshot({String format = 'image/png'}) async => null;
  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

MediaItem _media(String name) =>
    MediaItem.fromSource('D:/media/$name', type: MediaType.audio);

Future<void> _settle([int ms = 40]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('identifies Android call/communication audio modes', () {
    expect(CallInterruptionWatcher.isCallAudioMode(0), isFalse);
    expect(CallInterruptionWatcher.isCallAudioMode(1), isFalse);
    expect(CallInterruptionWatcher.isCallAudioMode(2), isTrue); // in call
    expect(CallInterruptionWatcher.isCallAudioMode(3), isTrue); // comm
    expect(CallInterruptionWatcher.isCallAudioMode(4), isTrue); // screening
    expect(CallInterruptionWatcher.isCallAudioMode(null), isFalse);
  });

  test('pauses on call/communication mode and resumes when mode ends', () async {
    final backend = _FakeBackend();
    final service = PlaybackService(backend: backend);
    await service.playQueue([_media('a.mp3')]);
    await _settle();
    expect(service.state.isPlaying, isTrue);

    var mode = 0;
    final watcher = CallInterruptionWatcher(
      playback: service,
      shouldResume: () => true,
      readAudioMode: () async => mode,
      pollInterval: const Duration(milliseconds: 10),
    );
    watcher.start();
    addTearDown(() {
      watcher.dispose();
      service.dispose();
    });

    mode = 3; // MODE_IN_COMMUNICATION（语音/视频通话、会议）
    await _settle(60);
    expect(service.state.status, PlaybackStatus.paused);

    mode = 0;
    await _settle(60);
    expect(service.state.status, PlaybackStatus.playing);
  });

  test('honors resume setting and audio-focus interruption events', () async {
    final backend = _FakeBackend();
    final service = PlaybackService(backend: backend);
    await service.playQueue([_media('a.mp3')]);
    await _settle();

    var resume = false;
    final watcher = CallInterruptionWatcher(
      playback: service,
      shouldResume: () => resume,
      readAudioMode: () async => 0,
      pollInterval: const Duration(milliseconds: 10),
    );
    addTearDown(() {
      watcher.dispose();
      service.dispose();
    });

    await watcher.onFocusInterruption(true);
    await _settle();
    expect(service.state.status, PlaybackStatus.paused);

    await watcher.onFocusInterruption(false);
    await _settle();
    expect(service.state.status, PlaybackStatus.paused);

    resume = true;
    await service.play();
    await _settle();
    expect(service.state.status, PlaybackStatus.playing);
    await watcher.onFocusInterruption(true);
    await _settle();
    expect(service.state.status, PlaybackStatus.paused);
    await watcher.onFocusInterruption(false);
    await _settle();
    expect(service.state.status, PlaybackStatus.playing);
  });
}
