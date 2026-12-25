import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:path/path.dart' as p;

import '../app/theme/suona_theme.dart';
import '../core/models/media_item.dart';
import '../core/models/playback.dart';
import '../core/media/media_classifier.dart';
import '../core/utils/formatters.dart';
import '../playback/playback_backend.dart';

/// M0 技术验证台：直接在真实 UI 里驱动 MediaKitBackend，
/// 验证播放、画面属性透传、音轨/字幕、外挂字幕、截图等能力。
///
/// 正式外壳与 PlaybackService 完成后，本页面会从产品入口移除。
class M0PlaygroundPage extends StatefulWidget {
  const M0PlaygroundPage({super.key, this.initialPath});

  /// 供命令行/自动化验证直接指定要打开的文件。
  final String? initialPath;

  @override
  State<M0PlaygroundPage> createState() => _M0PlaygroundPageState();
}

class _M0PlaygroundPageState extends State<M0PlaygroundPage> {
  final MediaKitBackend _backend = MediaKitBackend();
  final List<String> _log = <String>[];
  StreamSubscription<BackendEvent>? _sub;
  StreamSubscription<dynamic>? _mpvLogSub;

  String _title = '';
  String _status = '空闲';
  String? _error;
  PlaybackStatus _playbackStatus = PlaybackStatus.idle;
  bool _playing = false;
  bool _buffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  int? _dragMs;

  double _volume = 80;
  double _rate = 1.0;
  bool _muted = false;
  bool _hwAccel = true;
  bool _hasVideo = false;
  int? _videoW;
  int? _videoH;
  mkv.VideoController? _videoController;

  List<TrackInfo> _tracks = const <TrackInfo>[];
  SelectedTracks _selected = SelectedTracks.auto;

  // 画面调整（会话级）
  double _brightness = 0;
  double _contrast = 0;
  double _saturation = 0;
  double _gamma = 0;
  double _hue = 0;

  late final File _logFile;
  int _lastLoggedPosBucket = -1;

  String? _lastShotPath;
  Uint8List? _lastShotBytes;

  @override
  void initState() {
    super.initState();
    _logFile = File(p.join(Directory.systemTemp.path, 'suona_m0.log'));
    try {
      _logFile.writeAsStringSync(
        '=== Suona M0 log ${DateTime.now().toIso8601String()} ===\n',
      );
    } catch (_) {
      // 写日志失败不影响运行。
    }
    _sub = _backend.events.listen(_onEvent);
    _mpvLogSub = _backend.player.stream.log.listen((e) {
      final text = e.text.trim();
      if (text.isEmpty) return;
      final level = e.level.toLowerCase();
      try {
        _logFile.writeAsStringSync(
          'mpv[${e.prefix}]($level) $text\n',
          mode: FileMode.append,
        );
      } catch (_) {
        // ignore
      }
      if (level.contains('error') ||
          level.contains('fatal') ||
          level.contains('warn')) {
        _addLog('mpv(${e.prefix})[$level]: $text');
      }
    });
    if (Platform.environment['SUONA_M0_HW'] == '0') {
      _hwAccel = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final path = widget.initialPath;
      if (path != null && path.trim().isNotEmpty) {
        _openPath(path.trim());
      }
    });
  }

  @override
  void dispose() {
    _mpvLogSub?.cancel();
    _sub?.cancel();
    _backend.dispose();
    super.dispose();
  }

  void _addLog(String message) {
    final now = DateTime.now();
    final t =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    _log.insert(0, '$t  $message');
    if (_log.length > 40) _log.removeRange(40, _log.length);
    try {
      _logFile.writeAsStringSync('$t  $message\n', mode: FileMode.append);
    } catch (_) {
      // ignore
    }
  }

  void _onEvent(BackendEvent event) {
    if (!mounted) return;
    if (event is BackendPosition) {
      final bucket = event.position.inSeconds ~/ 2;
      if (bucket != _lastLoggedPosBucket) {
        _lastLoggedPosBucket = bucket;
        _addLog(
          'pos=${formatDuration(event.position)} / ${formatDuration(_duration)}',
        );
      }
      setState(() => _position = event.position);
      return;
    }
    if (event is BackendBuffered) {
      setState(() => _buffered = event.buffered);
      return;
    }
    setState(() {
      switch (event) {
        case BackendPlayingChanged(:final playing):
          _playing = playing;
          if (playing) {
            _playbackStatus = PlaybackStatus.playing;
            _error = null;
          } else if (_playbackStatus == PlaybackStatus.playing) {
            _playbackStatus =
                _position >= _duration && _duration > Duration.zero
                ? PlaybackStatus.completed
                : PlaybackStatus.paused;
          }
          _addLog('playing=$playing');
        case BackendDuration(:final duration):
          _duration = duration;
        case BackendBuffering(:final buffering):
          _buffering = buffering;
          if (!buffering && _playbackStatus == PlaybackStatus.loading) {
            _playbackStatus = PlaybackStatus.ready;
          }
          _addLog('buffering=$buffering');
        case BackendCompleted():
          _playbackStatus = PlaybackStatus.completed;
          _addLog('completed');
        case BackendTracksChanged(
          tracks: final tracks,
          selected: final selected,
        ):
          _tracks = tracks;
          _selected = selected;
          _addLog(
            'tracks: ${tracks.length} (audio ${tracks.where((t) => t.kind == TrackKind.audio).length}, '
            'sub ${tracks.where((t) => t.kind == TrackKind.subtitle).length})',
          );
        case BackendVideoChanged(:final width, :final height):
          if (width != null && width > 0 && height != null && height > 0) {
            _videoW = width;
            _videoH = height;
            _hasVideo = true;
            _addLog('video: ${width}x$height');
          }
        case BackendRateChanged(:final rate):
          _rate = rate;
        case BackendError(:final message):
          _error = message;
          _playbackStatus = PlaybackStatus.error;
          _status = '播放错误';
          _addLog('ERROR: $message');
        default:
          break;
      }
    });
  }

  static final List<XTypeGroup> _mediaTypes = <XTypeGroup>[
    XTypeGroup(
      label: '音频 / 视频',
      extensions: <String>[
        ...videoExtensions.toList()..sort(),
        ...audioExtensions.toList()..sort(),
      ],
    ),
  ];

  Future<void> _pickAndOpen() async {
    try {
      final XFile? file = await openFile(acceptedTypeGroups: _mediaTypes);
      if (file == null) return;
      await _openPath(file.path);
    } catch (e) {
      setState(() {
        _error = '文件选择失败：$e';
        _status = '错误';
      });
    }
  }

  Future<void> _openPath(String path) async {
    final uri = normalizeMediaUri(path);
    setState(() {
      _title = titleFromFileName(baseNameOf(path));
      _status = '打开中…';
      _error = null;
      _playbackStatus = PlaybackStatus.loading;
      _tracks = const <TrackInfo>[];
      _selected = SelectedTracks.auto;
      _hasVideo = false;
      _videoW = null;
      _videoH = null;
      _duration = Duration.zero;
      _position = Duration.zero;
      _buffered = Duration.zero;
      _dragMs = null;
      _resetAdjustmentFields();
      _hasVideo = classifyMediaName(baseNameOf(path)) == MediaType.video;
      _log.insert(0, 'open: $uri');
    });
    try {
      final sw = Stopwatch()..start();
      // 关键顺序：VideoController 必须在 player.open 之前创建并完成挂接，
      // 否则 mpv 的 vo=libmpv 会因没有 render context 而初始化失败。
      await _backend.ensureVideoController(hardwareAcceleration: _hwAccel);
      await _backend.open(uri, play: true);
      await _backend.setVolume(_volume);
      await _backend.setRate(_rate);
      if (!mounted) return;
      final state = _backend.player.state;
      final stateW = state.width;
      final stateH = state.height;
      setState(() {
        _videoController = _backend.videoController;
        _status = '已打开（${sw.elapsedMilliseconds} ms）';
        _playbackStatus = PlaybackStatus.playing;
        if (stateW != null && stateH != null && stateW > 0 && stateH > 0) {
          _videoW = stateW;
          _videoH = stateH;
          _hasVideo = true;
        }
      });
      _addLog('opened in ${sw.elapsedMilliseconds} ms');
      _addLog(
        'state: w=${stateW ?? '-'} h=${stateH ?? '-'} hasVideo=$_hasVideo '
        'tracks=${state.tracks.video.length}v/${state.tracks.audio.length}a/${state.tracks.subtitle.length}s',
      );
      if (Platform.environment['SUONA_M0_PROBE'] == '1') {
        unawaited(_runProbe());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _status = '打开失败';
        _playbackStatus = PlaybackStatus.error;
      });
      _addLog('OPEN FAILED: $e');
    }
  }

  /// 环境变量 SUONA_M0_PROBE=1 时自动验证画面属性透传、截图、重置与倍速。
  Future<void> _runProbe() async {
    _addLog('PROBE: start');
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    const props = <String, String>{
      'brightness': '30',
      'contrast': '15',
      'saturation': '25',
      'gamma': '10',
      'hue': '15',
      'video-rotate': '90',
      'video-aspect-override': '16:9',
      'panscan': '0.2',
      'sub-delay': '0.2',
      'audio-delay': '0.1',
    };
    for (final entry in props.entries) {
      try {
        await _backend.setProperty(entry.key, entry.value);
        _addLog('PROBE: set ${entry.key}=${entry.value} ok');
      } catch (e) {
        _addLog('PROBE: set ${entry.key}=${entry.value} FAILED $e');
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _takeScreenshot();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      await _backend.setRate(1.25);
      _addLog('PROBE: rate=1.25 ok');
    } catch (e) {
      _addLog('PROBE: rate FAILED $e');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await _backend.setRate(1.0);
    try {
      await _resetAdjustments();
      _addLog('PROBE: reset ok');
    } catch (e) {
      _addLog('PROBE: reset FAILED $e');
    }
    _addLog('PROBE: done');
  }

  void _resetAdjustmentFields() {
    _brightness = 0;
    _contrast = 0;
    _saturation = 0;
    _gamma = 0;
    _hue = 0;
  }

  Future<void> _togglePlay() async {
    if (_title.isEmpty) return;
    if (_playing) {
      await _backend.pause();
    } else {
      if (_playbackStatus == PlaybackStatus.completed) {
        await _backend.seek(Duration.zero);
      }
      await _backend.play();
    }
  }

  Future<void> _setProperty(String name, double value) async {
    try {
      await _backend.setProperty(name, value.round().toString());
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _resetAdjustments() async {
    try {
      await _backend.resetPlaybackProperties();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (!mounted) return;
    setState(() {
      _resetAdjustmentFields();
      _rate = 1.0;
    });
    await _backend.setRate(1.0);
  }

  Future<void> _pickSubtitle() async {
    if (_title.isEmpty) return;
    try {
      final file = await openFile(
        acceptedTypeGroups: <XTypeGroup>[
          XTypeGroup(
            label: '字幕文件',
            extensions: subtitleExtensions.toList()..sort(),
          ),
        ],
      );
      if (file == null) return;
      await _backend.addExternalSubtitle(
        normalizeMediaUri(file.path),
        title: p.basename(file.path),
      );
      _addLog('external subtitle: ${p.basename(file.path)}');
    } catch (e) {
      setState(() => _error = '加载字幕失败：$e');
    }
  }

  Future<void> _selectSubtitle(String? id) async {
    try {
      await _backend.selectSubtitleTrack(id);
    } catch (e) {
      setState(() => _error = '切换字幕失败：$e');
    }
  }

  Future<void> _selectAudio(String? id) async {
    try {
      await _backend.selectAudioTrack(id);
    } catch (e) {
      setState(() => _error = '切换音轨失败：$e');
    }
  }

  Future<void> _takeScreenshot() async {
    try {
      _addLog('screenshot: requesting...');
      final ext = 'png';
      final bytes = await _backend.screenshot(format: 'image/$ext');
      if (bytes == null || bytes.isEmpty) {
        _addLog('screenshot failed: no frame (bytes=${bytes?.length ?? 0})');
        setState(() => _error = '截图失败：当前没有画面');
        return;
      }
      final dir = Directory(
        p.join(Directory.systemTemp.path, 'suona_screenshots'),
      );
      await dir.create(recursive: true);
      final name = 'shot_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final file = File(p.join(dir.path, name));
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      setState(() {
        _lastShotPath = file.path;
        _lastShotBytes = bytes;
      });
      _addLog('screenshot saved: ${file.path} (${bytes.length} bytes)');
    } catch (e) {
      setState(() => _error = '截图失败：$e');
    }
  }

  String get _statusLabel => switch (_playbackStatus) {
    PlaybackStatus.idle => '空闲',
    PlaybackStatus.loading => '加载中',
    PlaybackStatus.buffering => _buffering ? '缓冲中' : '就绪',
    PlaybackStatus.ready => '就绪',
    PlaybackStatus.playing => '播放中',
    PlaybackStatus.paused => '已暂停',
    PlaybackStatus.stopped => '已停止',
    PlaybackStatus.completed => '已播完',
    PlaybackStatus.error => '错误',
  };

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return Scaffold(
      body: Column(
        children: [
          _buildTopBar(c),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: _buildStage(c)),
                      _buildTransport(c),
                    ],
                  ),
                ),
                SizedBox(width: 400, child: _buildSidePanel(c)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(SuonaColors c) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/branding/suona_glyph_512.png',
            width: 26,
            height: 26,
          ),
          const SizedBox(width: 10),
          Text(
            'Suona',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.accentContainer,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'M0 验证台',
              style: TextStyle(
                color: c.accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Spacer(),
          if (_title.isNotEmpty) ...[
            Flexible(
              child: Text(
                _title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            ),
            const SizedBox(width: 16),
          ],
          Row(
            children: [
              Text(
                '硬件加速',
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
              Switch(
                value: _hwAccel,
                onChanged: (v) => setState(() {
                  _hwAccel = v;
                  _addLog('hwAccel(下次打开生效)=$v');
                }),
              ),
            ],
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: _pickAndOpen,
            icon: const Icon(Icons.folder_open_rounded, size: 18),
            label: const Text('打开媒体'),
          ),
        ],
      ),
    );
  }

  Widget _buildStage(SuonaColors c) {
    final hasPicture = _videoController != null && _hasVideo;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasPicture)
            mkv.Video(
              controller: _videoController!,
              controls: mkv.NoVideoControls,
              fit: BoxFit.contain,
              wakelock: false,
              pauseUponEnteringBackgroundMode: false,
              fill: Colors.black,
            )
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/branding/suona_glyph_512.png',
                    width: 84,
                    height: 84,
                    opacity: const AlwaysStoppedAnimation<double>(0.55),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _title.isEmpty
                        ? '选择本地音频或视频文件开始验证'
                        : (_hasVideo ? '' : '音频播放中（无画面）'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 14,
                    ),
                  ),
                  if (_title.isEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'M0：验证 libmpv 解码、画面属性透传、音轨/字幕与截图',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.35),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (_error != null)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _banner(c.danger, '错误：$_error'),
            ),
          if (_status != '空闲' && _error == null)
            Positioned(
              left: 16,
              top: 16,
              child: _banner(
                Colors.black.withValues(alpha: 0.55),
                '$_status · ${formatResolution(_videoW, _videoH)}',
              ),
            ),
          if (_lastShotBytes != null)
            Positioned(
              right: 16,
              bottom: 16,
              child: Container(
                width: 168,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.memory(
                        _lastShotBytes!,
                        height: 88,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '最近截图',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _banner(Color bg, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }

  Widget _buildTransport(SuonaColors c) {
    final durationMs = _duration.inMilliseconds;
    final valueMs = (_dragMs ?? _position.inMilliseconds)
        .clamp(0, durationMs <= 0 ? 1 : durationMs)
        .toDouble();
    final shownPosition = Duration(milliseconds: valueMs.round());
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(formatDuration(shownPosition), style: _timeStyle(c)),
              Expanded(
                child: Slider(
                  value: valueMs,
                  max: durationMs <= 0 ? 1 : durationMs.toDouble(),
                  onChanged: durationMs <= 0
                      ? null
                      : (v) => setState(() => _dragMs = v.round()),
                  onChangeEnd: durationMs <= 0
                      ? null
                      : (v) async {
                          setState(() => _dragMs = null);
                          await _backend.seek(
                            Duration(milliseconds: v.round()),
                          );
                        },
                ),
              ),
              Text(formatDuration(_duration), style: _timeStyle(c)),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: '播放 / 暂停 (Space)',
                onPressed: _title.isEmpty ? null : _togglePlay,
                icon: Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 34,
                  color: c.accent,
                ),
              ),
              IconButton(
                tooltip: '停止',
                onPressed: _title.isEmpty
                    ? null
                    : () async {
                        await _backend.stop();
                        await _backend.seek(Duration.zero);
                      },
                icon: const Icon(Icons.stop_rounded),
              ),
              const SizedBox(width: 8),
              Text(
                '倍速',
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
              const SizedBox(width: 6),
              DropdownButton<double>(
                value: _rate,
                dropdownColor: c.surfaceElevated,
                style: TextStyle(color: c.textPrimary, fontSize: 13),
                underline: const SizedBox.shrink(),
                items: const <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                    .map(
                      (r) => DropdownMenuItem<double>(
                        value: r,
                        child: Text(formatSpeed(r)),
                      ),
                    )
                    .toList(),
                onChanged: (r) async {
                  if (r == null) return;
                  await _backend.setRate(r);
                  if (mounted) setState(() => _rate = r);
                },
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: '静音',
                onPressed: () async {
                  final next = !_muted;
                  setState(() => _muted = next);
                  await _backend.setVolume(next ? 0 : _volume);
                },
                icon: Icon(
                  _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                ),
              ),
              SizedBox(
                width: 110,
                child: Slider(
                  value: _volume,
                  max: 100,
                  onChanged: (v) {
                    setState(() {
                      _volume = v;
                      _muted = false;
                    });
                    _backend.setVolume(v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Text('${_volume.round()}', style: _timeStyle(c)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _hasVideo ? _takeScreenshot : null,
                icon: const Icon(Icons.screenshot_rounded, size: 18),
                label: const Text('截图'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  TextStyle _timeStyle(SuonaColors c) => TextStyle(
    color: c.textSecondary,
    fontSize: 12,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  Widget _buildSidePanel(SuonaColors c) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(left: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _sectionTitle('状态', c),
                _kv(c, '状态', _statusLabel),
                _kv(c, '文件', _title.isEmpty ? '—' : _title),
                _kv(
                  c,
                  '进度',
                  '${formatDuration(_position)} / ${formatDuration(_duration)}',
                ),
                _kv(c, '分辨率', formatResolution(_videoW, _videoH)),
                _kv(
                  c,
                  '体积 / 缓冲',
                  formatBytes(
                    _buffered.inMilliseconds > 0
                        ? _buffered.inMilliseconds * 1024
                        : null,
                  ),
                ),
                if (_lastShotPath != null)
                  _kv(
                    c,
                    '截图',
                    _lastShotPath!.split(Platform.pathSeparator).last,
                  ),
                const SizedBox(height: 12),
                _sectionTitle('画面调整（mpv 属性透传）', c),
                _propSlider(c, 'brightness 亮度', _brightness, -100, 100, (v) {
                  setState(() => _brightness = v);
                  _setProperty('brightness', v);
                }),
                _propSlider(c, 'contrast 对比度', _contrast, -100, 100, (v) {
                  setState(() => _contrast = v);
                  _setProperty('contrast', v);
                }),
                _propSlider(c, 'saturation 饱和度', _saturation, -100, 100, (v) {
                  setState(() => _saturation = v);
                  _setProperty('saturation', v);
                }),
                _propSlider(c, 'gamma 伽马', _gamma, -100, 100, (v) {
                  setState(() => _gamma = v);
                  _setProperty('gamma', v);
                }),
                _propSlider(c, 'hue 色相', _hue, -180, 180, (v) {
                  setState(() => _hue = v);
                  _setProperty('hue', v);
                }),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _resetAdjustments,
                    child: const Text('重置画面属性'),
                  ),
                ),
                const SizedBox(height: 8),
                _sectionTitle('音轨', c),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _trackChip(
                      c,
                      '自动',
                      selected: _selected.audioId == null,
                      onTap: () => _selectAudio(null),
                    ),
                    for (final t in _tracks.where(
                      (t) => t.kind == TrackKind.audio,
                    ))
                      _trackChip(
                        c,
                        t.displayLabel,
                        selected: _selected.audioId == t.id,
                        onTap: () => _selectAudio(t.id),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _sectionTitle('字幕', c)),
                    TextButton(
                      onPressed: _pickSubtitle,
                      child: const Text(
                        '加载外挂字幕…',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _trackChip(
                      c,
                      '关闭',
                      selected: _selected.subtitleId == null,
                      onTap: () => _selectSubtitle(null),
                    ),
                    for (final t in _tracks.where(
                      (t) => t.kind == TrackKind.subtitle,
                    ))
                      _trackChip(
                        c,
                        '${t.displayLabel}${t.isExternal ? ' (外挂)' : ''}',
                        selected: _selected.subtitleId == t.id,
                        onTap: () => _selectSubtitle(t.id),
                      ),
                    if (_tracks
                        .where((t) => t.kind == TrackKind.subtitle)
                        .isEmpty)
                      Text(
                        '（无内嵌字幕）',
                        style: TextStyle(color: c.textTertiary, fontSize: 12),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          // 底部日志区独立滚动
          Container(
            height: 150,
            decoration: BoxDecoration(
              color: c.bg,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _log.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Text(
                  _log[index],
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 11,
                    fontFamily: 'Consolas',
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, SuonaColors c) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: c.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    ),
  );

  Widget _kv(SuonaColors c, String key, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 74,
          child: Text(
            key,
            style: TextStyle(color: c.textTertiary, fontSize: 12),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(color: c.textPrimary, fontSize: 12, height: 1.35),
          ),
        ),
      ],
    ),
  );

  Widget _propSlider(
    SuonaColors c,
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          SizedBox(
            width: 122,
            child: Text(
              label,
              style: TextStyle(color: c.textSecondary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 36,
            child: Text(
              value.round().toString(),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 12,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trackChip(
    SuonaColors c,
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? c.accentContainer : c.surfaceVariant,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? c.accent : c.textSecondary,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
