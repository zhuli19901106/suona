import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:path/path.dart' as p;
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/audio_effects.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/playback/playback_backend.dart';
import 'package:suona/playback/playback_service.dart';

class FakeBackend implements PlaybackBackend {
  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();
  final List<String> opened = <String>[];
  final List<({String uri, String? title})> externalSubtitles =
      <({String uri, String? title})>[];
  final List<Duration> seeks = <Duration>[];
  final List<double> rates = <double>[];
  final List<double> volumes = <double>[];
  final Map<String, String> properties = <String, String>{};
  final Set<String> failingUris = <String>{};
  final Map<String, Duration> durations = <String, Duration>{};
  int ensureVideoControllerCalls = 0;
  bool playing = false;
  bool stopCalled = false;
  bool hasVideo = false;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(minutes: 10);
  double _rate = 1.0;

  @override
  Stream<BackendEvent> get events => _events.stream;

  @override
  Duration get currentDuration => _duration;

  @override
  Duration get currentPosition => _position;

  @override
  Duration get currentBuffered => Duration.zero;

  @override
  bool get currentBuffering => false;

  @override
  bool get currentPlaying => playing;

  @override
  double get currentRate => _rate;

  void emit(BackendEvent e) => _events.add(e);

  Duration _dur(String uri) => durations[uri] ?? const Duration(minutes: 10);

  @override
  Future<void> ensureVideoController({
    required bool hardwareAcceleration,
  }) async {
    ensureVideoControllerCalls++;
  }

  @override
  mkv.VideoController? get videoController => null;

  @override
  Future<void> open(String uri, {bool play = false}) async {
    opened.add(uri);
    if (failingUris.contains(uri)) {
      emit(const BackendError('decode failed'));
      throw BackendException('decode failed');
    }
    emit(BackendDuration(_dur(uri)));
    _position = Duration.zero;
    _duration = _dur(uri);
    emit(
      BackendTracksChanged(const <TrackInfo>[
        TrackInfo(id: '1', kind: TrackKind.audio, title: '音轨 1'),
      ], const SelectedTracks(audioId: '1')),
    );
    if (hasVideo) emit(const BackendVideoChanged(width: 1280, height: 720));
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }

  @override
  Future<void> play() async {
    playing = true;
    emit(const BackendPlayingChanged(true));
  }

  @override
  Future<void> pause() async {
    playing = false;
    emit(const BackendPlayingChanged(false));
  }

  @override
  Future<void> stop() async {
    playing = false;
    stopCalled = true;
    emit(const BackendPlayingChanged(false));
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _position = position;
    emit(BackendPosition(position));
  }

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
    _rate = rate;
    emit(BackendRateChanged(rate));
  }

  @override
  Future<void> selectAudioTrack(String? id) async {}

  @override
  Future<void> selectSubtitleTrack(String? id) async {}

  @override
  Future<void> addExternalSubtitle(String uri, {String? title}) async {
    externalSubtitles.add((uri: uri, title: title));
  }

  @override
  Future<void> setProperty(String name, String value) async {
    properties[name] = value;
  }

  @override
  Future<void> resetPlaybackProperties() async {}

  @override
  Future<Uint8List?> screenshot({String format = 'image/png'}) async =>
      Uint8List(0);

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

MediaItem media(String name, {MediaType type = MediaType.audio}) {
  return MediaItem.fromSource('D:/media/$name', type: type);
}

Future<void> settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('PlaybackService core', () {
    late FakeBackend backend;
    late InMemoryPlaybackProgressStore progress;
    late InMemoryQueueStore queueStore;
    late PlaybackService service;

    setUp(() {
      backend = FakeBackend();
      progress = InMemoryPlaybackProgressStore();
      queueStore = InMemoryQueueStore();
      service = PlaybackService(
        backend: backend,
        progressStore: progress,
        queueStore: queueStore,
      );
    });

    tearDown(() async {
      service.dispose();
    });

    test('playQueue opens first item, plays and records history', () async {
      await service.init();
      final items = [
        media('a.mp3'),
        media('b.mp3'),
        media('c.mp4', type: MediaType.video),
      ];
      await service.playQueue(items);
      await settle();

      expect(backend.opened, [items[0].uri]);
      expect(service.state.status, PlaybackStatus.playing);
      expect(service.state.current?.title, 'a');
      expect(service.state.duration, const Duration(minutes: 10));
      expect(service.state.queue.length, 3);
      expect(service.state.tracks.length, 1);
      final history = await progress.watchHistory().first;
      expect(history.single.item.title, 'a');
      expect(
        history.single.playedAt.difference(DateTime.now()).inSeconds.abs(),
        lessThan(5),
      );
    });

    test(
      'switching source stops previous playback even when new item fails or is unsupported',
      () async {
        final a = media('a.mp3');
        final b = media('b.mp3');
        final fail = media('fail.mp3');
        backend.failingUris.add(fail.uri);

        await service.playQueue(<MediaItem>[a]);
        await settle();
        expect(backend.playing, isTrue);
        expect(service.state.current?.id, a.id);

        // 切换队列：旧播放必须先停止，新条目再独占播放。
        backend.stopCalled = false;
        await service.playQueue(<MediaItem>[b]);
        await settle();
        expect(backend.stopCalled, isTrue);
        expect(backend.opened.last, b.uri);
        expect(backend.playing, isTrue);
        expect(service.state.current?.id, b.id);

        // 新条目打开失败：旧播放不能继续在后台响。
        await service.playQueue(<MediaItem>[fail]);
        await settle();
        expect(service.state.status, PlaybackStatus.error);
        expect(backend.playing, isFalse);

        // 新队列是不支持格式：同样必须先停掉旧播放。
        await service.playQueue(<MediaItem>[a]);
        await settle();
        expect(backend.playing, isTrue);
        await service.playQueue(<MediaItem>[media('bad.kgm')]);
        await settle();
        expect(service.state.status, PlaybackStatus.error);
        expect(backend.playing, isFalse);

        // 切到纯图片队列时也停止旧音频。
        await service.playQueue(<MediaItem>[a]);
        await settle();
        expect(backend.playing, isTrue);
        final img = MediaItem.fromSource(
          'D:/media/pic.png',
          type: MediaType.image,
        );
        await service.playQueue(<MediaItem>[img]);
        await settle();
        expect(backend.playing, isFalse);
      },
    );

    test(
      'resume seeks to saved position and exposes resumeAvailable',
      () async {
        final a = media('a.mp3');
        await progress.saveProgress(
          item: a,
          position: const Duration(minutes: 2),
          duration: const Duration(minutes: 10),
        );
        await service.init();
        await service.playQueue([a]);
        await settle();

        expect(backend.seeks, contains(const Duration(minutes: 2)));
        expect(service.state.position, const Duration(minutes: 2));
        expect(service.state.resumeAvailable, isTrue);
        expect(service.state.resumedFrom, const Duration(minutes: 2));
      },
    );

    test('restartCurrent clears resume point and plays from zero', () async {
      final a = media('a.mp3');
      await progress.saveProgress(
        item: a,
        position: const Duration(minutes: 2),
        duration: const Duration(minutes: 10),
      );
      await service.playQueue([a]);
      await settle();
      expect(service.state.resumedFrom, const Duration(minutes: 2));

      await service.restartCurrent();
      await settle();

      expect(backend.seeks.last, Duration.zero);
      expect(service.state.position, Duration.zero);
      expect(service.state.resumeAvailable, isFalse);
      expect(service.state.resumedFrom, isNull);
      expect(service.state.isPlaying, isTrue);
      final saved = await progress.progressFor(a);
      expect(saved?.position ?? Duration.zero, Duration.zero);
    });

    test('restartCurrent opens restored paused media from zero instead of resuming', () async {
      final video = MediaItem.fromSource(
        'D:/media/clip.mp4',
        type: MediaType.video,
      );
      await queueStore.save(
        QueueState(
          entries: <QueueEntry>[QueueEntry(item: video)],
          currentIndex: 0,
          mode: PlayMode.sequentialLoop,
        ),
      );
      await progress.saveProgress(
        item: video,
        position: const Duration(seconds: 42),
        duration: const Duration(minutes: 2),
      );
      final backend2 = FakeBackend()..hasVideo = true;
      backend2.durations[video.uri] = const Duration(minutes: 2);
      final svc = PlaybackService(
        backend: backend2,
        progressStore: progress,
        queueStore: queueStore,
      );
      await svc.init();
      expect(svc.state.status, PlaybackStatus.paused);
      expect(svc.state.resumedFrom, const Duration(seconds: 42));

      await svc.restartCurrent();
      await settle();

      expect(backend2.opened, [video.uri]);
      expect(backend2.playing, isTrue);
      expect(backend2.seeks, contains(Duration.zero));
      expect(svc.state.position, Duration.zero);
      expect(svc.state.resumeAvailable, isFalse);
      expect(svc.state.resumedFrom, isNull);
      expect(svc.state.isPlaying, isTrue);
      final saved = await progress.progressFor(video);
      expect(saved?.position ?? Duration.zero, Duration.zero);
      svc.dispose();
    });

    test('completed progress is not resumed', () async {
      final a = media('a.mp3');
      await progress.saveProgress(
        item: a,
        position: const Duration(minutes: 2),
        duration: const Duration(minutes: 10),
        completed: true,
      );
      await service.playQueue([a]);
      await settle();
      expect(backend.seeks, isEmpty);
      expect(service.state.resumeAvailable, isFalse);
    });

    test('sequentialLoop auto-advances and wraps after completion', () async {
      final items = [media('a.mp3'), media('b.mp3')];
      await service.playQueue(items, mode: PlayMode.sequentialLoop);
      await settle();
      backend.emit(const BackendCompleted());
      await settle(40);
      expect(service.state.current?.title, 'b');
      expect(backend.opened.last, items[1].uri);
      backend.emit(const BackendCompleted());
      await settle(40);
      expect(service.state.current?.title, 'a');
      expect(service.state.status, PlaybackStatus.playing);
    });

    test('sequential stops with completed at end', () async {
      final items = [media('a.mp3')];
      await service.playQueue(items, mode: PlayMode.sequential);
      await settle();
      backend.emit(const BackendCompleted());
      await settle(40);
      expect(service.state.status, PlaybackStatus.completed);
      expect(service.state.position, service.state.duration);
      expect(backend.stopCalled, isTrue);
      final p = await progress.progressFor(items[0]);
      expect(p?.completed, isTrue);
    });

    test(
      'single stops after completion while singleLoop replays same item',
      () async {
        final a = media('a.mp3');
        final items = [a, media('b.mp3')];
        await service.playQueue(items, mode: PlayMode.single);
        await settle();
        backend.emit(const BackendCompleted());
        await settle(40);
        expect(service.state.status, PlaybackStatus.completed);
        expect(service.state.current?.title, 'a');

        await service.setMode(PlayMode.singleLoop);
        await service.jumpTo(0);
        await settle(40);
        final openedBefore = backend.opened.length;
        backend.emit(const BackendCompleted());
        await settle(40);
        expect(backend.opened.length, openedBefore + 1);
        expect(service.state.current?.title, 'a');
        expect(service.state.status, PlaybackStatus.playing);
      },
    );

    test('shuffle completion advances along shuffled order without repeating current', () async {
      final items = [for (var i = 0; i < 5; i++) media('s$i.mp3')];
      await service.playQueue(items, mode: PlayMode.shuffle);
      await settle();
      final seen = <String>{service.state.current!.title};
      for (var i = 0; i < 4; i++) {
        backend.emit(const BackendCompleted());
        await settle(40);
        expect(seen.add(service.state.current!.title), isTrue);
      }
      final last = service.state.current!.title;
      backend.emit(const BackendCompleted());
      await settle(40);
      expect(service.state.current!.title, isNot(last));
      expect(service.state.status, PlaybackStatus.playing);
    });

    test(
      'invalid file is skipped automatically when auto-playing queue',
      () async {
        final bad = media('bad.mp4', type: MediaType.video);
        final good = media('good.mp4', type: MediaType.video);
        backend.failingUris.add(bad.uri);
        await service.playQueue([bad, good]);
        await settle(250);
        expect(service.state.current?.title, 'good');
        expect(service.state.status, PlaybackStatus.playing);
        expect(service.state.errorMessage, isNull);
        expect(backend.opened, [bad.uri, good.uri]);
      },
    );

    test('queue with only invalid file ends in error state', () async {
      final bad = media('bad.mp3');
      backend.failingUris.add(bad.uri);
      await service.playQueue([bad]);
      await settle(60);
      expect(service.state.status, PlaybackStatus.error);
      expect(service.state.errorMessage, contains('bad'));
    });

    test(
      'all invalid queue in sequentialLoop tries each item once and stops',
      () async {
        final bads = <MediaItem>[
          media('bad1.mp3'),
          media('bad2.mp3'),
          media('bad3.mp3'),
        ];
        for (final b in bads) {
          backend.failingUris.add(b.uri);
        }
        await service.playQueue(bads, mode: PlayMode.sequentialLoop);
        await settle(900);
        expect(backend.opened, hasLength(bads.length));
        expect(backend.opened.toSet(), bads.map((e) => e.uri).toSet());
        expect(service.state.status, PlaybackStatus.error);
      },
    );

    test(
      'unsupported encrypted extension is skipped without opening backend',
      () async {
        final kgm = MediaItem.fromSource(
          'D:/media/secret.kgm',
          type: MediaType.audio,
        );
        final good = media('good.mp3');
        await service.playQueue([kgm, good], mode: PlayMode.sequentialLoop);
        await settle(250);
        expect(service.state.current?.title, 'good');
        expect(service.state.status, PlaybackStatus.playing);
        expect(backend.opened, [good.uri]);
      },
    );

    test('audio playback does not attach video controller', () async {
      await service.playQueue([media('a.mp3')]);
      await settle();
      expect(backend.ensureVideoControllerCalls, 0);
      await service.playQueue([media('v.mp4', type: MediaType.video)]);
      await settle();
      expect(backend.ensureVideoControllerCalls, 1);
    });

    test('manual next/previous and seek behavior', () async {
      final items = [media('a.mp3'), media('b.mp3'), media('c.mp3')];
      await service.playQueue(items, mode: PlayMode.sequential);
      await settle();
      await service.next();
      await settle(30);
      expect(service.state.current?.title, 'b');
      expect(service.state.status, PlaybackStatus.playing);

      // position > 5s: previous restarts the current item instead of changing track
      await service.seek(const Duration(seconds: 30));
      await settle(10);
      await service.previous();
      await settle(20);
      expect(service.state.current?.title, 'b');
      expect(service.state.position, Duration.zero);

      await service.previous();
      await settle(30);
      expect(service.state.current?.title, 'a');

      // sequential at last: next at end does nothing
      await service.jumpTo(2);
      await settle(30);
      expect(service.state.current?.title, 'c');
      await service.next();
      await settle(20);
      expect(service.state.current?.title, 'c');
    });

    test(
      'pause saves progress; stop clears resume point; play restarts from zero',
      () async {
        final a = media('a.mp3');
        final items = [a, media('b.mp3')];
        await service.playQueue(items);
        await settle();
        await service.seek(const Duration(minutes: 3));
        await service.pause();
        await settle(10);
        expect(service.state.status, PlaybackStatus.paused);
        final saved = await progress.progressFor(a);
        expect(saved?.position, const Duration(minutes: 3));

        await service.stop();
        await settle(10);
        expect(service.state.status, PlaybackStatus.stopped);
        expect(service.state.position, Duration.zero);
        final afterStop = await progress.progressFor(a);
        expect(afterStop?.position, Duration.zero);
        expect(backend.stopCalled, isTrue);
      },
    );

    test('rate resets on type change but kept within same type when rememberSpeed on', () async {
      final vid = media('v.mp4', type: MediaType.video);
      final vid2 = media('v2.mp4', type: MediaType.video);
      final aud = media('a.mp3');
      service.dispose();
      service = PlaybackService(
        backend: backend,
        progressStore: progress,
        queueStore: queueStore,
        rememberSpeed: true,
      );
      await service.init();
      await service.playQueue([vid, vid2], mode: PlayMode.sequentialLoop);
      await settle();
      await service.setRate(1.5);
      await settle(10);
      expect(service.state.rate, 1.5);

      await service.next();
      await settle(40);
      expect(service.state.rate, 1.5);

      // switching type resets to 1.0
      await service.playQueue([
        aud,
        media('b.mp3'),
      ], mode: PlayMode.sequentialLoop);
      await settle(40);
      expect(service.state.rate, 1.0);
    });

    test('queue edits: remove current, move, clear', () async {
      final items = [media('a.mp3'), media('b.mp3'), media('c.mp3')];
      await service.playQueue(items);
      await settle();
      await service.next();
      await settle(30);
      expect(service.state.current?.title, 'b');

      await service.removeQueueItem(0);
      await settle(10);
      expect(service.state.queue.length, 2);
      expect(service.state.current?.title, 'b');

      await service.moveQueueItem(1, 0);
      await settle(10);
      expect(service.state.queue.entries.first.item.title, 'c');
      expect(service.state.current?.title, 'b');

      await service.clearQueue();
      await settle(10);
      expect(service.state.queue.isEmpty, isTrue);
      expect(service.state.status, PlaybackStatus.idle);
      expect(service.state.current, isNull);
    });

    test(
      'init restores queue as paused; play opens restored item with resume',
      () async {
        final items = [media('a.mp3'), media('b.mp3')];
        await service.playQueue(items);
        await settle();
        await service.next();
        await settle(30);
        await service.seek(const Duration(minutes: 4));
        await service.pause();
        await settle(10);

        // 新服务实例加载同一存储
        final backend2 = FakeBackend();
        final service2 = PlaybackService(
          backend: backend2,
          progressStore: progress,
          queueStore: queueStore,
        );
        await service2.init();
        expect(service2.state.current?.title, 'b');
        expect(service2.state.status, PlaybackStatus.paused);
        expect(service2.state.position, const Duration(minutes: 4));
        expect(backend2.opened, isEmpty);

        await service2.play();
        await settle(40);
        expect(backend2.opened, [items[1].uri]);
        expect(backend2.seeks, contains(const Duration(minutes: 4)));
        expect(service2.state.status, PlaybackStatus.playing);
        service2.dispose();
      },
    );

    test('prepareCurrent opens restored paused video at resume point without autoplay', () async {
      final video = MediaItem.fromSource(
        'D:/media/clip.mp4',
        type: MediaType.video,
      );
      await queueStore.save(
        QueueState(
          entries: <QueueEntry>[QueueEntry(item: video)],
          currentIndex: 0,
          mode: PlayMode.sequentialLoop,
        ),
      );
      await progress.saveProgress(
        item: video,
        position: const Duration(seconds: 42),
        duration: const Duration(minutes: 2),
      );
      final backend2 = FakeBackend()..hasVideo = true;
      backend2.durations[video.uri] = const Duration(minutes: 2);
      final svc = PlaybackService(
        backend: backend2,
        progressStore: progress,
        queueStore: queueStore,
      );
      await svc.init();
      expect(svc.state.status, PlaybackStatus.paused);
      expect(svc.state.position, const Duration(seconds: 42));
      expect(backend2.opened, isEmpty);

      await svc.prepareCurrent();
      expect(backend2.opened, [video.uri]);
      expect(backend2.playing, isFalse);
      expect(backend2.seeks, contains(const Duration(seconds: 42)));
      expect(svc.state.status, PlaybackStatus.paused);
      expect(svc.state.position, const Duration(seconds: 42));
      expect(svc.state.duration, const Duration(minutes: 2));
      expect(svc.state.hasVideo, isTrue);
      expect(svc.state.errorMessage, isNull);

      // 之后按播放直接复用已准备好的后端，不会再次 open。
      await svc.play();
      expect(backend2.opened.length, 1);
      expect(svc.state.status, PlaybackStatus.playing);
      svc.dispose();

      // 音频恢复暂停时不做预热（音频区不需要画面管线）。
      final audio = media('a.mp3');
      await queueStore.save(
        QueueState(
          entries: <QueueEntry>[QueueEntry(item: audio)],
          currentIndex: 0,
          mode: PlayMode.sequentialLoop,
        ),
      );
      final backend3 = FakeBackend();
      final svc3 = PlaybackService(
        backend: backend3,
        progressStore: progress,
        queueStore: queueStore,
      );
      await svc3.init();
      await svc3.prepareCurrent();
      expect(backend3.opened, isEmpty);
      expect(svc3.state.status, PlaybackStatus.paused);
      svc3.dispose();
    });

    test('setVolume/toggleMute adjust backend volume and state', () async {
      await service.playQueue([media('a.mp3')]);
      await settle();
      await service.setVolume(35);
      expect(service.state.volume, 35);
      expect(backend.volumes.last, 35);
      await service.toggleMute();
      expect(service.state.muted, isTrue);
      expect(backend.volumes.last, 0);
      await service.setVolume(60);
      expect(service.state.volume, 60);
      expect(backend.volumes.last, 0); // muted keeps engine at 0
      await service.toggleMute();
      expect(backend.volumes.last, 60);
    });

    test('global gain scales backend volume 10%-500% and clamps', () async {
      await service.playQueue([media('a.mp3')]);
      await settle();
      await service.setVolume(50);
      await service.setGainPercent(200);
      expect(service.gainPercent, 200);
      expect(backend.volumes.last, 100);
      await service.setGainPercent(500);
      expect(backend.volumes.last, 250);
      await service.setGainPercent(5);
      expect(service.gainPercent, 10);
      expect(backend.volumes.last, closeTo(5, 0.001));
      await service.setGainPercent(9999);
      expect(service.gainPercent, 500);
      await service.toggleMute();
      expect(backend.volumes.last, 0);
      await service.toggleMute();
      expect(backend.volumes.last, 250);
    });

    test('equalizer and reverb presets update mpv af filter chain', () async {
      await service.playQueue([media('a.mp3')]);
      await settle();
      expect(backend.properties['af'], '');
      await service.setEqualizerPreset(EqualizerPreset.rock);
      expect(backend.properties['af'], contains('equalizer=f=100'));
      expect(backend.properties['af'], contains('lavfi=['));
      await service.setReverbPreset(ReverbPreset.hall);
      expect(backend.properties['af'], contains('aecho='));
      expect(backend.properties['af'], contains('equalizer=f=100'));
      await service.setEqualizerPreset(EqualizerPreset.off);
      await service.setReverbPreset(ReverbPreset.off);
      expect(backend.properties['af'], '');
    });

    test('flush stores progress and queue', () async {
      await service.playQueue([media('a.mp3')]);
      await settle();
      await service.seek(const Duration(minutes: 1));
      await service.flush();
      final saved = await progress.progressFor(media('a.mp3'));
      expect(saved?.position, const Duration(minutes: 1));
      final q = await queueStore.load();
      expect(q?.entries.length, 1);
    });

    test('uriResolver maps queue items to local sources lazily, keeping content uri in queue', () async {
      final b = FakeBackend();
      final p = InMemoryPlaybackProgressStore();
      final q = InMemoryQueueStore();
      final resolved = <String>[];
      final svc = PlaybackService(
        backend: b,
        progressStore: p,
        queueStore: q,
        uriResolver: (item) async {
          resolved.add(item.title);
          return 'local://${item.title}';
        },
      );
      const uriA = 'content://media/external/audio/media/1';
      const uriB = 'content://media/external/audio/media/2';
      final a = MediaItem.fromSource(
        uriA,
        id: mediaKeyForUri(uriA),
        fileName: 'a.mp3',
        type: MediaType.audio,
        title: 'A',
      );
      final bb = MediaItem.fromSource(
        uriB,
        id: mediaKeyForUri(uriB),
        fileName: 'b.mp3',
        type: MediaType.audio,
        title: 'B',
      );
      await svc.playQueue([a, bb]);
      await settle();
      expect(b.opened, ['local://A']);
      expect(svc.state.current?.uri, uriA);
      expect(svc.state.queue.entries.map((e) => e.item.uri).toList(), [
        uriA,
        uriB,
      ]);
      await svc.next();
      await settle(40);
      expect(b.opened, ['local://A', 'local://B']);
      expect(resolved, ['A', 'B']);
      // 历史保存的是原始 content:// URI，而不是解析后的本地路径
      final history = await p.watchHistory().first;
      expect(history.map((e) => e.item.uri).toSet(), <String>{uriA, uriB});
      expect(history.any((e) => e.item.uri.startsWith('local://')), isFalse);
      svc.dispose();
    });

    test('restoreLastSession=false starts with an empty queue even if a saved queue exists', () async {
      final a = media('a.mp3');
      await queueStore.save(
        QueueState(
          entries: <QueueEntry>[QueueEntry(item: a)],
          currentIndex: 0,
          mode: PlayMode.sequentialLoop,
        ),
      );
      await progress.saveProgress(
        item: a,
        position: const Duration(minutes: 1),
        duration: const Duration(minutes: 10),
      );
      final fresh = PlaybackService(
        backend: FakeBackend(),
        progressStore: progress,
        queueStore: queueStore,
        restoreLastSession: false,
      );
      await fresh.init();
      expect(fresh.state.queue.isEmpty, isTrue);
      expect(fresh.state.current, isNull);
      expect(fresh.state.status, PlaybackStatus.idle);
      // 记忆中保存的队列没有被覆盖，只是本次启动不恢复
      expect((await queueStore.load())?.entries.length, 1);
      fresh.dispose();

      final restored = PlaybackService(
        backend: FakeBackend(),
        progressStore: progress,
        queueStore: queueStore,
        restoreLastSession: true,
      );
      await restored.init();
      expect(restored.state.current?.title, 'a');
      expect(restored.state.status, PlaybackStatus.paused);
      restored.dispose();
    });

    test('autoLoadSiblingSubtitles picks a matching subtitle next to the local video', () async {
      final dir = Directory.systemTemp.createTempSync('suona_sub_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final video = File(p.join(dir.path, 'clip.mp4'))
        ..writeAsBytesSync(<int>[0]);
      File(p.join(dir.path, 'clip.en.srt')).writeAsStringSync('x');
      File(p.join(dir.path, 'clip.zh.srt')).writeAsStringSync('x');
      File(p.join(dir.path, 'other.srt')).writeAsStringSync('x');
      final videoItem = MediaItem.fromSource(video.path, type: MediaType.video);

      final enabledBackend = FakeBackend();
      final enabled = PlaybackService(
        backend: enabledBackend,
        progressStore: InMemoryPlaybackProgressStore(),
        queueStore: InMemoryQueueStore(),
      );
      await enabled.playQueue(<MediaItem>[videoItem]);
      await settle(80);
      expect(enabledBackend.externalSubtitles, hasLength(1));
      // 同名中文优先于其他语言
      expect(enabledBackend.externalSubtitles.single.title, 'clip.zh.srt');
      expect(
        enabledBackend.externalSubtitles.single.uri,
        endsWith('clip.zh.srt'),
      );
      enabled.dispose();

      final disabledBackend = FakeBackend();
      final disabled = PlaybackService(
        backend: disabledBackend,
        progressStore: InMemoryPlaybackProgressStore(),
        queueStore: InMemoryQueueStore(),
        autoLoadSiblingSubtitles: false,
      );
      await disabled.playQueue(<MediaItem>[videoItem]);
      await settle(80);
      expect(disabledBackend.externalSubtitles, isEmpty);
      disabled.dispose();
    });

    test('removeQueueItems removes multiple entries and keeps playback state consistent', () async {
      await service.init();
      final a = media('a.mp3');
      final b = media('b.mp3');
      final c = media('c.mp3');
      final d = media('d.mp3');
      await service.playQueue(<MediaItem>[a, b, c, d]);
      await service.jumpTo(1); // b 正在播放
      await service.removeQueueItems(<int>{0, 2});
      expect(service.state.queue.entries.map((e) => e.item.title).toList(), [
        'b',
        'd',
      ]);
      expect(service.state.current?.id, b.id);
      expect(service.state.status, PlaybackStatus.playing);

      await service.removeQueueItems(<int>{0, 1});
      expect(service.state.queue.entries, isEmpty);
      expect(service.state.status, PlaybackStatus.idle);
    });

    test(
      'mixed queue keeps images but skips them for playback and navigation',
      () async {
        await service.init();
        final img1 = media('1.jpg', type: MediaType.image);
        final audio = media('a.mp3');
        final img2 = media('2.jpg', type: MediaType.image);
        final video = media('b.mp4', type: MediaType.video);
        await service.playQueue(<MediaItem>[
          img1,
          audio,
          img2,
          video,
        ], mode: PlayMode.sequentialLoop);
        expect(service.state.current?.id, audio.id);
        expect(backend.opened, <String>[audio.uri]);

        await service.next();
        expect(service.state.current?.id, video.id);
        expect(backend.opened.last, video.uri);

        await service.next();
        expect(service.state.current?.id, audio.id);

        await service.previous();
        expect(service.state.current?.id, video.id);

        await service.playQueue(<MediaItem>[img1, img2]);
        expect(service.state.status, PlaybackStatus.idle);
        expect(service.state.queue.entries.length, 2);
      },
    );
  });
}
