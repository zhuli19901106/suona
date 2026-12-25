import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:path/path.dart' as p;
import 'package:tray_manager/legacy.dart'
    show Menu, MenuItem, TrayListener, trayManager;
import 'package:window_manager/legacy.dart' show windowManager;
import 'package:window_manager/window_manager.dart' as wmn;

import '../../app/theme/suona_theme.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/hotkeys.dart';
import '../../core/models/media_item.dart';
import '../../core/models/playback.dart';
import '../../core/services/media_scanner.dart';
import '../../core/utils/formatters.dart';
import '../../data/db/playlist_repository.dart';
import '../../data/db/suona_database.dart';
import '../../data/settings/settings_controller.dart';
import '../../features/history/history_grouping.dart';
import '../../features/image_editor/image_editor_page.dart';
import '../../features/image_viewer/image_viewer_page.dart';
import '../../features/playlists/playlist_name_dialog.dart';
import '../settings/desktop_settings_dialog.dart';
import 'auto_scroll_text.dart';
import 'instant_select_double_tap.dart';
import '../../features/video_player/subtitle_style.dart';
import '../../features/playlists/playlist_rules.dart';
import '../../playback/playback_service.dart';
import '../../platform/desktop/desktop_window_service.dart';
import '../../platform/desktop/global_hotkeys.dart';
import '../../platform/desktop/hotkey_keymap.dart';

/// 正式桌面外壳（M1/M2 第一版）：自绘标题栏 + 内容区 + 右侧队列/历史 + 底部播放栏。
class DesktopShell extends StatefulWidget {
  const DesktopShell({
    super.key,
    required this.playback,
    required this.settings,
    required this.database,
    this.initialPaths = const <String>[],
    this.incomingPaths,
  });

  final PlaybackService playback;
  final SettingsController settings;
  final SuonaDatabase database;
  final List<String> initialPaths;

  /// 单实例：第二个实例转发过来的参数流。
  final Stream<List<String>>? incomingPaths;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell>
    with TrayListener, WidgetsBindingObserver {
  final DesktopWindowService _window = DesktopWindowService();

  static const MethodChannel _windowChannel = MethodChannel('suona/window');

  wmn.Window? _nativeWindow;
  bool _panelVisible = true;
  int _panelTab = 0; // 0 队列 1 播放列表 2 历史
  static const double _panelResizeWidth = 6;
  late final PlaylistRepository _playlistRepo;
  List<PlaylistSummary> _playlists = const <PlaylistSummary>[];
  String? _selectedPlaylistId;
  List<PlaylistEntry> _playlistItems = const <PlaylistEntry>[];
  Set<String> _invalidUris = <String>{};
  bool _exiting = false;
  bool _settingsDialogOpen = false;
  bool _trayActive = false;
  bool _windowHidden = false;
  bool _imageViewerOpen = false;
  // 图片查看器/编辑器嵌入主窗口内容区（标题栏与最小化/最大化/关闭始终保留）。
  List<MediaItem>? _viewerItems;
  int _viewerIndex = 0;
  int _viewerReloadToken = 0;
  MediaItem? _editorItem;
  Completer<bool>? _editorCompleter;
  String? _lastTrayKey;
  StreamSubscription<List<String>>? _incomingSub;
  Map<HotkeyChord, HotkeyAction> _chordActions =
      const <HotkeyChord, HotkeyAction>{};
  final GlobalHotkeys _globalHotkeys = GlobalHotkeys();
  Set<HotkeyChord> _globalChords = const <HotkeyChord>{};
  bool _globalSyncInFlight = false;
  bool _globalSyncAgain = false;
  bool? _appliedAlwaysOnTop;
  List<HistoryEntry> _history = const <HistoryEntry>[];
  StreamSubscription<List<HistoryEntry>>? _historySub;
  String? _toast;
  Timer? _toastTimer;
  int? _dragMs;
  bool _busy = false;
  String? _dismissedResumeId;
  String? _osdText;
  IconData? _osdIcon;
  Timer? _osdTimer;
  int? _queueSelectedIndex;
  int? _playlistSelectedIndex;
  String? _historySelectedId;
  bool _appFocused = true;
  static const double _panelMinWidth = 280;
  static const double _panelMaxWidth = 520;
  double _panelWidth = 320;
  bool _resizingPanel = false;
  bool _isFullscreen = false;
  bool _hudVisible = true;
  bool _fullscreenBusy = false;
  Timer? _hudTimer;
  DateTime? _lastHudActivity;
  final ValueNotifier<Duration> _position = ValueNotifier<Duration>(
    Duration.zero,
  );
  PlaybackState? _lastPlaybackState;

  PlaybackService get _pb => widget.playback;

  @override
  void initState() {
    super.initState();
    _lastPlaybackState = _pb.state;
    _position.value = _pb.state.position;
    _panelVisible = widget.settings.settings.general.sidePanelVisible;
    _panelWidth = widget.settings.settings.general.sidePanelWidth
        .clamp(_panelMinWidth, _panelMaxWidth)
        .toDouble();
    _panelTab = switch (widget.settings.settings.general.sidePanelTab) {
      SidePanelTab.playlists => 1,
      SidePanelTab.history => 2,
      SidePanelTab.queue => 0,
    };
    _playlistRepo = PlaylistRepository(widget.database);
    _reloadPlaylists();
    _syncServiceSettings();
    _chordActions = chordActionsFromOverrides(
      widget.settings.settings.hotkeys.bindings,
    );
    widget.settings.addListener(_onSettingsChanged);
    _pb.addListener(_onPlaybackChanged);
    if (DesktopWindowService.isDesktop) {
      // 系统级关闭由 windows/runner 的 WM_CLOSE 钩子经 suona/window 通道通知 Dart，
      // 再由 Dart 决定隐藏到托盘还是真正退出（原生窗口的 close 事件在兼容层不可靠）。
      _nativeWindow = wmn.WindowManager.instance.getCurrent();
      WidgetsBinding.instance.addObserver(this);
      _windowChannel.setMethodCallHandler((call) async {
        if (call.method == 'closeRequested') {
          _trace('closeRequested(native)');
          await _requestWindowClose();
        }
        return null;
      });
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      unawaited(_syncGlobalHotkeys());
      unawaited(_syncTray());
      unawaited(_applyWindowOptions());
      _incomingSub = widget.incomingPaths?.listen((paths) {
        if (paths.isEmpty) return;
        unawaited(_showWindow());
        _openPaths(paths);
      });
      unawaited(_syncInitialFullscreen());
    }
    _historySub = _pb.progress.watchHistory().listen((entries) {
      if (!mounted) return;
      setState(() {
        _history = entries;
        if (_historySelectedId != null &&
            !entries.any((e) => e.item.id == _historySelectedId)) {
          _historySelectedId = null;
        }
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialPaths.isNotEmpty) {
        _openPaths(widget.initialPaths);
        return;
      }
      // 启动后的准备工作必须放在首帧之后：在 runApp 之前调用 play()/open 会等待
      // media_kit_video 的纹理/画面管线初始化而卡住，界面永远不渲染。
      final st = _pb.state;
      final cur = st.current;
      if (cur == null || st.status != PlaybackStatus.paused) return;
      if (widget.settings.settings.general.startupAutoPlay) {
        unawaited(_pb.play());
      } else if (cur.type == MediaType.video) {
        // 恢复的视频默认是暂停态：补建画面管线并停在续播位置，直接出首帧，
        // 不再让视频区一直显示“正在准备画面…”。
        unawaited(_pb.prepareCurrent());
      }
    });
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    if (_trayActive) {
      try {
        trayManager.removeListener(this);
        unawaited(trayManager.destroy());
      } catch (_) {}
      _trayActive = false;
    }
    if (DesktopWindowService.isDesktop) {
      _windowChannel.setMethodCallHandler(null);
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
      WidgetsBinding.instance.removeObserver(this);
      unawaited(_globalHotkeys.dispose());
    }
    widget.settings.removeListener(_onSettingsChanged);
    _pb.removeListener(_onPlaybackChanged);
    _historySub?.cancel();
    _toastTimer?.cancel();
    _osdTimer?.cancel();
    _hudTimer?.cancel();
    _position.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appFocused = state == AppLifecycleState.resumed;
  }

  void _trace(String message) {
    try {
      final f = File(
        p.join(Directory.systemTemp.path, 'suona_shell_trace.log'),
      );
      f.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  }

  void _onPlaybackChanged() {
    final st = _pb.state;
    final prev = _lastPlaybackState;
    _lastPlaybackState = st;
    final key = '${st.current?.id}:${st.isPlaying}';
    if (key != _lastTrayKey) {
      _lastTrayKey = key;
      if (_trayActive) unawaited(_refreshTrayMenu());
    }
    // 播放进度每秒会更新多次：只刷新进度条和队列当前项，避免整壳重建拖慢所有点击。
    if (prev != null && _sameExceptPosition(prev, st)) {
      if (st.position != _position.value) _position.value = st.position;
      return;
    }
    _clampSelections();
    if (mounted) setState(() {});
  }

  bool _sameExceptPosition(PlaybackState a, PlaybackState b) {
    if (!identical(a.queue, b.queue) ||
        a.status != b.status ||
        a.duration != b.duration ||
        a.volume != b.volume ||
        a.muted != b.muted ||
        a.rate != b.rate ||
        a.hasVideo != b.hasVideo ||
        a.errorMessage != b.errorMessage ||
        a.resumeAvailable != b.resumeAvailable ||
        a.resumedFrom != b.resumedFrom ||
        a.sleepTimerDeadline != b.sleepTimerDeadline ||
        a.tracks.length != b.tracks.length ||
        a.selectedTracks.videoId != b.selectedTracks.videoId ||
        a.selectedTracks.audioId != b.selectedTracks.audioId ||
        a.selectedTracks.subtitleId != b.selectedTracks.subtitleId) {
      return false;
    }
    for (var i = 0; i < a.tracks.length; i++) {
      final x = a.tracks[i];
      final y = b.tracks[i];
      if (x.id != y.id ||
          x.kind != y.kind ||
          x.title != y.title ||
          x.language != y.language ||
          x.codec != y.codec ||
          x.isExternal != y.isExternal ||
          x.isDefault != y.isDefault) {
        return false;
      }
    }
    return true;
  }

  /// 队列/列表条目增删或切换后，清掉越界的选中索引。
  void _clampSelections() {
    final qLen = _pb.state.queue.entries.length;
    if (_queueSelectedIndex != null &&
        (_queueSelectedIndex! < 0 || _queueSelectedIndex! >= qLen)) {
      _queueSelectedIndex = null;
    }
    if (_playlistSelectedIndex != null &&
        (_playlistSelectedIndex! < 0 ||
            _playlistSelectedIndex! >= _playlistItems.length)) {
      _playlistSelectedIndex = null;
    }
  }

  void _onSettingsChanged() {
    _syncServiceSettings();
    _chordActions = chordActionsFromOverrides(
      widget.settings.settings.hotkeys.bindings,
    );
    if (!_resizingPanel) {
      _panelWidth = widget.settings.settings.general.sidePanelWidth
          .clamp(_panelMinWidth, _panelMaxWidth)
          .toDouble();
    }
    if (DesktopWindowService.isDesktop) {
      unawaited(_syncGlobalHotkeys());
      unawaited(_syncTray());
      unawaited(_applyWindowOptions());
    }
    if (mounted) setState(() {});
  }

  /// 把设置里的全局快捷键同步到系统注册（仅在全局开关开启且校验通过时）。
  Future<void> _syncGlobalHotkeys() async {
    if (!DesktopWindowService.isDesktop) return;
    if (_globalSyncInFlight) {
      _globalSyncAgain = true;
      return;
    }
    _globalSyncInFlight = true;
    try {
      while (true) {
        _globalSyncAgain = false;
        final hk = widget.settings.settings.hotkeys;
        final failures = await _globalHotkeys.sync(
          enabled: hk.globalEnabled,
          overrides: hk.globalBindings,
          onAction: (action) {
            if (!mounted) return;
            // 正在输入文字/弹窗/焦点在应用内文本框时，系统级热键也不要抢占按键。
            if (_appFocused &&
                (_settingsDialogOpen ||
                    _imageViewerOpen ||
                    _isEditingText() ||
                    !(ModalRoute.of(context)?.isCurrent ?? true))) {
              return;
            }
            unawaited(_executeHotkey(action));
          },
        );
        if (!mounted) return;
        _globalChords = _globalHotkeys.activeChords;
        if (failures.isNotEmpty) {
          final names = failures.keys
              .map((a) => hotkeySpecFor(a).label)
              .join('、');
          _trace(
            'global hotkey failures: ${failures.entries.map((e) => '${e.key.name}=${e.value}').join('; ')}',
          );
          _showToast('全局快捷键注册失败（可能被其他程序占用）：$names');
        }
        if (!_globalSyncAgain) break;
      }
    } finally {
      _globalSyncInFlight = false;
    }
  }

  // ───────────────────────── 托盘 / 单实例 ─────────────────────────

  Future<void> _syncTray() async {
    if (!DesktopWindowService.isDesktop) return;
    final enabled = widget.settings.settings.general.trayEnabled;
    try {
      if (enabled && !_trayActive) {
        trayManager.addListener(this);
        try {
          // 使用 Flutter asset 相对路径（tray_manager 通过 ImageAsset.fromAsset 解析）。
          await trayManager.setIcon('assets/branding/suona_tray.png');
          _trayActive = true;
          await _refreshTrayMenu();
        } catch (e) {
          trayManager.removeListener(this);
          _trayActive = false;
          _trace('tray setIcon failed: $e');
          rethrow;
        }
      } else if (!enabled && _trayActive) {
        trayManager.removeListener(this);
        await trayManager.destroy();
        _trayActive = false;
      } else if (enabled && _trayActive) {
        await _refreshTrayMenu();
      }
    } catch (e) {
      _trayActive = false;
      _trace('syncTray error: $e');
    }
  }

  Future<void> _refreshTrayMenu() async {
    if (!_trayActive) return;
    final st = _pb.state;
    final title = st.current?.title;
    try {
      await trayManager.setContextMenu(
        Menu(
          items: <MenuItem>[
            MenuItem(
              key: 'toggle_window',
              label: _windowHidden ? '显示 Suona' : '隐藏 Suona',
            ),
            MenuItem(key: 'play_pause', label: st.isPlaying ? '暂停' : '播放'),
            MenuItem(key: 'prev', label: '上一首'),
            MenuItem(key: 'next', label: '下一首'),
            MenuItem(key: 'quit', label: '退出 Suona'),
          ],
        ),
      );
      await trayManager.setToolTip(title == null ? 'Suona' : 'Suona - $title');
    } catch (_) {
      // 忽略托盘刷新失败
    }
  }

  Future<void> _showWindow() async {
    try {
      _nativeWindow?.show();
      _nativeWindow?.focus();
    } catch (_) {}
    _windowHidden = false;
    if (_trayActive) unawaited(_refreshTrayMenu());
  }

  @override
  void onTrayIconMouseDown() {
    if (_windowHidden) {
      unawaited(_showWindow());
    } else {
      _windowHidden = true;
      try {
        _nativeWindow?.hide();
      } catch (_) {}
      if (_trayActive) unawaited(_refreshTrayMenu());
    }
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'toggle_window':
        onTrayIconMouseDown();
      case 'play_pause':
        unawaited(_pb.togglePlayPause());
      case 'prev':
        unawaited(_pb.previous());
      case 'next':
        unawaited(_pb.next());
      case 'quit':
        unawaited(_exitApp());
    }
  }

  /// 把设置里的播放相关项同步到 PlaybackService。
  void _syncServiceSettings() {
    final s = widget.settings.settings;
    _pb.skipInvalid = s.playback.skipInvalid;
    _pb.resumeEnabled = s.playback.resumeEnabled;
    _pb.rememberSpeed = s.playback.rememberSpeed;
    _pb.autoLoadSiblingSubtitles = s.video.autoLoadSiblingSubtitles;
    _pb.setHardwareAcceleration(s.video.hwAccel);
  }

  /// 按“总在最前”设置应用窗口置顶状态（默认关闭；变化时才调用窗口管理器）。
  Future<void> _applyWindowOptions() async {
    if (!DesktopWindowService.isDesktop) return;
    final value = widget.settings.settings.general.alwaysOnTop;
    if (_appliedAlwaysOnTop == value) return;
    _appliedAlwaysOnTop = value;
    try {
      await _window.setAlwaysOnTop(value);
      _trace('alwaysOnTop=$value');
    } catch (_) {}
  }

  void _setPanelVisible(bool visible, {int? tab}) {
    setState(() {
      _panelVisible = visible;
      if (tab != null) _panelTab = tab;
    });
    widget.settings.update(
      (s) => s.copyWith(
        general: s.general.copyWith(
          sidePanelVisible: visible,
          sidePanelTab: switch (_panelTab) {
            1 => SidePanelTab.playlists,
            2 => SidePanelTab.history,
            _ => SidePanelTab.queue,
          },
        ),
      ),
    );
    if (visible && _panelTab == 1) _reloadPlaylists();
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  /// 播放器左上角的临时提示（音量/快进快退等），显示 2 秒后自动消失。
  void _showOsd(String text, {IconData? icon}) {
    _osdTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _osdText = text;
      _osdIcon = icon;
    });
    _osdTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _osdText = null;
        _osdIcon = null;
      });
    });
  }

  void _showVolumeOsd(double volume, {bool muted = false}) {
    final icon = muted || volume <= 0
        ? Icons.volume_off_rounded
        : (volume < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded);
    _showOsd(muted ? '已静音' : '音量 ${volume.round()}%', icon: icon);
  }

  Future<void> _seekWithOsd(Duration delta, String label, IconData icon) async {
    if (_pb.state.current == null) return;
    await _pb.seekBy(delta);
    if (!mounted) return;
    _showOsd('$label  ${formatDuration(_pb.state.position)}', icon: icon);
  }

  Future<void> _syncInitialFullscreen() async {
    if (!DesktopWindowService.isDesktop) return;
    try {
      final fs = await windowManager.isFullScreen();
      if (!mounted || !fs) return;
      setState(() {
        _isFullscreen = true;
        _hudVisible = true;
      });
      _resetHudTimer();
    } catch (_) {}
  }

  Future<void> _toggleFullscreen() async {
    if (_fullscreenBusy) return;
    _fullscreenBusy = true;
    try {
      final next = await _window.toggleFullScreen();
      if (!mounted) return;
      setState(() {
        _isFullscreen = next;
        _hudVisible = true;
      });
      _lastHudActivity = null;
      _resetHudTimer();
    } catch (_) {
    } finally {
      _fullscreenBusy = false;
    }
  }

  /// 全屏下 HUD（标题栏/播放栏/侧栏）空闲 3 秒后自动隐藏。
  void _resetHudTimer() {
    _hudTimer?.cancel();
    _hudTimer = null;
    if (!_isFullscreen) return;
    _hudTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_isFullscreen) return;
      setState(() => _hudVisible = false);
    });
  }

  /// 鼠标移动或点击时唤出全屏 HUD 并重新计时。
  void _onPointerActivity() {
    if (!_isFullscreen || _imageViewerOpen) return;
    final now = DateTime.now();
    final last = _lastHudActivity;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 200)) {
      return;
    }
    _lastHudActivity = now;
    if (!_hudVisible) setState(() => _hudVisible = true);
    _resetHudTimer();
  }

  static final List<XTypeGroup> _mediaTypes = <XTypeGroup>[
    XTypeGroup(
      label: '音频 / 视频 / 图片',
      extensions: <String>[
        ...videoExtensions,
        ...audioExtensions,
        ...imageExtensions,
      ].toList()..sort(),
    ),
  ];

  Future<void> _pickFiles() async {
    try {
      final files = await openFiles(acceptedTypeGroups: _mediaTypes);
      if (files.isEmpty) return;
      await _openPaths(files.map((e) => e.path).toList());
    } catch (e) {
      _showToast('打开文件失败：$e');
    }
  }

  Future<void> _pickFolder() async {
    try {
      final dir = await getDirectoryPath();
      if (dir == null) return;
      await _openPaths(<String>[dir]);
    } catch (e) {
      _showToast('打开文件夹失败：$e');
    }
  }

  Future<void> _openPaths(List<String> paths) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final scanned = await scanPaths(paths);
      if (!mounted) return;
      if (scanned.playable.isEmpty) {
        if (scanned.images.isNotEmpty) {
          await _openImageViewer(scanned.images);
        } else {
          _showToast('没有找到可播放的音频、视频或图片文件');
        }
        return;
      }
      if (scanned.images.isNotEmpty) {
        _showToast('已忽略 ${scanned.images.length} 张图片（可单独打开图片浏览）');
      }
      final items = scanned.playable;
      await _pb.playQueue(
        items,
        sourceKind: items.length == 1 ? 'file' : 'files',
      );
      if (mounted &&
          _pb.state.status == PlaybackStatus.error &&
          _pb.state.errorMessage != null) {
        _showToast(_pb.state.errorMessage!);
      }
    } catch (e) {
      _showToast('打开失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImageViewer(
    List<MediaItem> images, {
    int initialIndex = 0,
  }) async {
    if (images.isEmpty) return;
    final index = initialIndex < 0
        ? 0
        : (initialIndex >= images.length ? images.length - 1 : initialIndex);
    // 不再 push 全屏路由：查看器直接渲染在主窗口标题栏下方的内容区，
    // 窗口最小化/最大化/关闭与拖动始终可用。
    _imageViewerOpen = true;
    setState(() {
      _viewerItems = List<MediaItem>.unmodifiable(images);
      _viewerIndex = index;
      _viewerReloadToken = 0;
      _editorItem = null;
      _editorCompleter = null;
    });
  }

  void _closeEmbeddedViewer() {
    final pending = _editorCompleter;
    _editorCompleter = null;
    if (pending != null && !pending.isCompleted) pending.complete(false);
    setState(() {
      _viewerItems = null;
      _editorItem = null;
      _imageViewerOpen = false;
    });
  }

  Future<bool> _openEmbeddedEditor(MediaItem item) {
    final old = _editorCompleter;
    if (old != null && !old.isCompleted) old.complete(false);
    final completer = Completer<bool>();
    _editorCompleter = completer;
    setState(() => _editorItem = item);
    return completer.future;
  }

  void _handleEmbeddedEditorClosed(bool overwritten) {
    final pending = _editorCompleter;
    _editorCompleter = null;
    setState(() {
      _editorItem = null;
      if (overwritten) _viewerReloadToken++;
    });
    if (pending != null && !pending.isCompleted) pending.complete(overwritten);
  }

  Widget _buildEmbeddedViewer() {
    final bindings = effectiveHotkeyBindings(
      widget.settings.settings.hotkeys.bindings,
    );
    final editor = _editorItem;
    if (editor != null) {
      return ImageEditorPage(
        key: ObjectKey(editor),
        item: editor,
        hotkeyBindings: bindings,
        onClose: _handleEmbeddedEditorClosed,
      );
    }
    final listSettings = widget.settings.settings.list;
    return ImageViewerPage(
      key: ValueKey<int>(_viewerReloadToken),
      items: _viewerItems!,
      initialIndex: _viewerIndex,
      hotkeyBindings: bindings,
      onClose: _closeEmbeddedViewer,
      onIndexChanged: (index) => _viewerIndex = index,
      onOpenEditor: _openEmbeddedEditor,
      slideshowIntervalSeconds: listSettings.slideshowIntervalSeconds,
      slideshowTransition: listSettings.slideshowTransition,
    );
  }

  /// 关闭按钮 / 系统关闭：若开启“关闭到托盘”，隐藏到托盘并继续播放；否则真正退出。
  Future<void> _requestWindowClose() async {
    final g = widget.settings.settings.general;
    _trace(
      'requestWindowClose closeToTray=${g.closeToTray} trayEnabled=${g.trayEnabled} trayActive=$_trayActive',
    );
    if (g.closeToTray && g.trayEnabled && _trayActive) {
      _windowHidden = true;
      try {
        _nativeWindow?.hide();
      } catch (_) {}
      unawaited(_refreshTrayMenu());
      return;
    }
    await _exitApp();
  }

  /// 统一退出流程：保存播放进度/队列 → 按设置清空历史 → 写设置 → 销毁托盘与窗口。
  Future<void> _exitApp() async {
    if (_exiting) return;
    _exiting = true;
    if (_trayActive) {
      try {
        trayManager.removeListener(this);
        await trayManager.destroy();
      } catch (_) {}
      _trayActive = false;
    }
    try {
      await _pb.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      if (widget.settings.settings.general.clearHistoryOnExit) {
        await _pb.progress.clearAll();
      }
    } catch (_) {}
    try {
      if (widget.settings.settings.general.rememberWindowBounds) {
        final captured = await _window.captureBounds();
        if (captured != null) {
          widget.settings.update(
            (s) => s.copyWith(
              general: s.general.copyWith(
                windowBounds: WindowBounds(
                  x: captured.bounds.left,
                  y: captured.bounds.top,
                  width: captured.bounds.width,
                  height: captured.bounds.height,
                  maximized: captured.maximized,
                ),
              ),
            ),
          );
        }
      }
    } catch (_) {}
    try {
      final st = _pb.state;
      widget.settings.update(
        (s) => s.copyWith(
          audio: s.audio.copyWith(volume: st.volume, muted: st.muted),
        ),
      );
    } catch (_) {}
    try {
      await widget.settings.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    if (DesktopWindowService.isDesktop) {
      // 放行原生 WM_CLOSE（runner 在收到 allowClose 后不再拦截），再销毁窗口。
      try {
        await _windowChannel
            .invokeMethod<void>('allowClose')
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
      try {
        await windowManager.destroy().timeout(const Duration(seconds: 1));
      } catch (_) {}
    }
    exit(0);
  }

  /// 当前焦点是否在可编辑文本框内（含对话框里的 TextField）。
  bool _isEditingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final kb = HardwareKeyboard.instance;
    final key = event.logicalKey;
    // 标准关闭快捷键 Alt+F4：即使焦点在弹窗/查看器里也交给统一关闭流程。
    if (key == LogicalKeyboardKey.f4 &&
        kb.isAltPressed &&
        !kb.isControlPressed &&
        !kb.isShiftPressed &&
        !kb.isMetaPressed) {
      unawaited(_requestWindowClose());
      return true;
    }
    if (_settingsDialogOpen || _imageViewerOpen) return false;
    // 任意弹窗 / 菜单打开时，主窗口的快捷键让位给弹窗。
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    // 文本框输入期间暂停快捷键，避免把数字/字母当成播放控制。
    if (_isEditingText()) return false;
    // 标准按键：Alt+Enter 全屏切换。
    if (key == LogicalKeyboardKey.enter &&
        kb.isAltPressed &&
        !kb.isControlPressed &&
        !kb.isShiftPressed &&
        !kb.isMetaPressed) {
      unawaited(_toggleFullscreen());
      return true;
    }
    final noModifiers =
        !kb.isControlPressed &&
        !kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed;
    if (noModifiers) {
      // 全屏下按 Esc 退出全屏。
      if (key == LogicalKeyboardKey.escape && _isFullscreen) {
        unawaited(_toggleFullscreen());
        return true;
      }
      // 标准按键：PageUp / PageDown 上一首 / 下一首。
      if (key == LogicalKeyboardKey.pageUp) {
        unawaited(_executeHotkey(HotkeyAction.previous));
        return true;
      }
      if (key == LogicalKeyboardKey.pageDown) {
        unawaited(_executeHotkey(HotkeyAction.next));
        return true;
      }
      // 标准按键：Delete 删除队列 / 播放列表中选中的条目。
      if (key == LogicalKeyboardKey.delete) {
        return _deleteSelectedEntry();
      }
    }
    final token = hotkeyTokenForLogicalKey(key);
    if (token == null) return false;
    final chord = HotkeyChord(
      token,
      ctrl: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
    final action = _chordActions[chord];
    if (action == null) return false;
    // 该和弦由系统级全局热键处理（避免应用在前台时触发两次）。
    if (_globalChords.contains(chord)) return false;
    unawaited(_executeHotkey(action));
    return true;
  }

  /// 删除当前右侧激活面板中选中的条目（队列 / 播放列表详情）。
  bool _deleteSelectedEntry() {
    if (!_panelVisible) return false;
    if (_panelTab == 0) {
      final idx = _queueSelectedIndex;
      if (idx == null || idx < 0 || idx >= _pb.state.queue.entries.length) {
        return false;
      }
      unawaited(_removeQueueAt(idx));
      return true;
    }
    if (_panelTab == 1) {
      final pl = _findPlaylist(_selectedPlaylistId);
      final idx = _playlistSelectedIndex;
      if (pl == null ||
          idx == null ||
          idx < 0 ||
          idx >= _playlistItems.length) {
        return false;
      }
      _removePlaylistEntryAt(pl, idx);
      return true;
    }
    return false;
  }

  Future<void> _executeHotkey(HotkeyAction action) async {
    final st = _pb.state;
    switch (action) {
      case HotkeyAction.openFile:
        await _pickFiles();
      case HotkeyAction.openFolder:
        await _pickFolder();
      case HotkeyAction.toggleSidePanel:
        _setPanelVisible(!_panelVisible);
      case HotkeyAction.openSettings:
        await _showSettingsDialog();
      case HotkeyAction.playPause:
        await _pb.togglePlayPause();
      case HotkeyAction.stop:
        await _pb.stop();
      case HotkeyAction.next:
        await _pb.next();
        if (_pb.state.current != null) {
          _showOsd('下一首', icon: Icons.skip_next_rounded);
        }
      case HotkeyAction.previous:
        await _pb.previous();
        if (_pb.state.current != null) {
          _showOsd('上一首', icon: Icons.skip_previous_rounded);
        }
      case HotkeyAction.seekBack5:
        await _seekWithOsd(
          const Duration(seconds: -5),
          '快退 5 秒',
          Icons.fast_rewind_rounded,
        );
      case HotkeyAction.seekForward5:
        await _seekWithOsd(
          const Duration(seconds: 5),
          '快进 5 秒',
          Icons.fast_forward_rounded,
        );
      case HotkeyAction.seekBack30:
        await _seekWithOsd(
          const Duration(seconds: -30),
          '快退 30 秒',
          Icons.fast_rewind_rounded,
        );
      case HotkeyAction.seekForward30:
        await _seekWithOsd(
          const Duration(seconds: 30),
          '快进 30 秒',
          Icons.fast_forward_rounded,
        );
      case HotkeyAction.volumeUp:
        final next = (_pb.state.volume + 5).clamp(0.0, 100.0).toDouble();
        await _pb.setVolume(next);
        _showVolumeOsd(_pb.state.volume, muted: _pb.state.muted);
      case HotkeyAction.volumeDown:
        final next = (_pb.state.volume - 5).clamp(0.0, 100.0).toDouble();
        await _pb.setVolume(next);
        _showVolumeOsd(_pb.state.volume, muted: _pb.state.muted);
      case HotkeyAction.toggleMute:
        await _pb.toggleMute();
        _showVolumeOsd(_pb.state.volume, muted: _pb.state.muted);
      case HotkeyAction.toggleFullscreen:
        await _toggleFullscreen();
      case HotkeyAction.screenshot:
        await _takeScreenshot();
      case HotkeyAction.speedDown:
        await _pb.setRate(st.rate - 0.25);
        _showOsd(
          '倍速 ${formatSpeed(_pb.state.rate)}',
          icon: Icons.slow_motion_video_rounded,
        );
      case HotkeyAction.speedUp:
        await _pb.setRate(st.rate + 0.25);
        _showOsd(
          '倍速 ${formatSpeed(_pb.state.rate)}',
          icon: Icons.speed_rounded,
        );
      default:
        final name = action.name;
        if (name.startsWith('seekPercent')) {
          final n = int.tryParse(name.substring('seekPercent'.length));
          if (n != null && st.duration > Duration.zero) {
            await _pb.seek(st.duration * (n / 10));
            _showOsd('跳到 ${n * 10}%', icon: Icons.fast_forward_rounded);
          }
        }
    }
  }

  Future<void> _takeScreenshot() async {
    final st = _pb.state;
    final current = st.current;
    if (current == null || !st.hasVideo) {
      _showToast('当前没有视频画面可截图');
      return;
    }
    try {
      final s = widget.settings.settings;
      final isPng = s.video.screenshotFormat == ScreenshotFormat.png;
      final bytes = await _pb.screenshot(
        format: isPng ? 'image/png' : 'image/jpeg',
      );
      if (bytes == null || bytes.isEmpty) {
        _showToast('截图失败：当前没有可截取的画面');
        return;
      }
      final ext = isPng ? 'png' : 'jpg';
      final dirPath = s.video.screenshotDir?.trim();
      Directory dir;
      if (dirPath != null && dirPath.isNotEmpty) {
        dir = Directory(dirPath);
      } else {
        final home =
            Platform.environment['USERPROFILE'] ??
            Platform.environment['HOME'] ??
            Directory.systemTemp.path;
        dir = Directory(p.join(home, 'Pictures', 'Suona', 'Screenshots'));
      }
      try {
        await dir.create(recursive: true);
      } catch (_) {
        dir = Directory(p.join(Directory.systemTemp.path, 'suona_screenshots'));
        await dir.create(recursive: true);
      }
      String two(int v) => v.toString().padLeft(2, '0');
      final n = DateTime.now();
      final ts =
          '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}${two(n.second)}';
      final file = File(
        p.join(dir.path, '${sanitizeFileName(current.title)}_$ts.$ext'),
      );
      await file.writeAsBytes(bytes, flush: true);
      _showToast('截图已保存：${file.path}');
    } catch (e) {
      _showToast('截图失败：$e');
    }
  }

  // ───────────────────────── 构建 ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    final viewerOpen = _viewerItems != null;
    final Widget body;
    if (_isFullscreen) {
      // 沉浸式全屏：画面/内容铺满整窗；HUD 浮层在鼠标活动时显示，空闲 3 秒后隐藏。
      final showHud = _hudVisible;
      body = Stack(
        fit: StackFit.expand,
        children: [
          viewerOpen ? _buildEmbeddedViewer() : _buildMainContent(c),
          if (showHud && !viewerOpen) ...[
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Padding(
                padding: EdgeInsets.only(
                  right: _panelVisible ? _panelWidth + 6 : 0,
                ),
                child: ValueListenableBuilder<Duration>(
                  valueListenable: _position,
                  builder: (_, __, ___) => _buildPlayerBar(c),
                ),
              ),
            ),
            if (_panelVisible) ...[
              Positioned(
                top: 40,
                right: 0,
                bottom: 0,
                width: _panelWidth + _panelResizeWidth,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPanelResizeHandle(c),
                    Expanded(child: _buildSidePanel(c)),
                  ],
                ),
              ),
              Positioned(
                top: 40,
                bottom: 0,
                right: _panelWidth + _panelResizeWidth,
                width: 18,
                child: Center(child: _buildPanelToggleTab(c, expanded: true)),
              ),
            ] else
              Positioned(
                top: 40,
                bottom: 0,
                right: 0,
                width: 18,
                child: Center(child: _buildPanelToggleTab(c, expanded: false)),
              ),
          ],
          if (showHud)
            Positioned(top: 0, left: 0, right: 0, child: _buildTitleBar(c)),
        ],
      );
    } else {
      body = Column(
        children: [
          _buildTitleBar(c),
          Expanded(
            child: viewerOpen
                ? _buildEmbeddedViewer()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(child: _buildMainContent(c)),
                                ValueListenableBuilder<Duration>(
                                  valueListenable: _position,
                                  builder: (_, __, ___) => _buildPlayerBar(c),
                                ),
                              ],
                            ),
                          ),
                          if (_panelVisible) ...[
                            _buildPanelResizeHandle(c),
                            SizedBox(
                              width: _panelWidth,
                              child: _buildSidePanel(c),
                            ),
                          ],
                        ],
                      ),
                      // 面板展开/收起共用同一个居中小三角，贴在面板边界上。
                      Positioned(
                        top: 0,
                        bottom: 0,
                        width: 18,
                        right: _panelVisible
                            ? _panelWidth + _panelResizeWidth
                            : 0,
                        child: Center(
                          child: _buildPanelToggleTab(
                            c,
                            expanded: _panelVisible,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    }
    final hideCursor = _isFullscreen && !_hudVisible;
    return DropTarget(
      enable: !_busy,
      onDragDone: (detail) {
        final paths = detail.files.map((f) => f.path).toList(growable: false);
        if (paths.isNotEmpty) _openPaths(paths);
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: MouseRegion(
          cursor: hideCursor ? SystemMouseCursors.none : MouseCursor.defer,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerHover: (_) => _onPointerActivity(),
            onPointerMove: (_) => _onPointerActivity(),
            onPointerDown: (_) => _onPointerActivity(),
            child: Stack(
              children: [
                body,
                if (_busy)
                  Positioned(
                    top: 52,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: c.accent,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                if (_osdText != null)
                  Positioned(
                    left: 16,
                    top: 54,
                    child: IgnorePointer(child: _buildOsd()),
                  ),
                if (_toast != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 100,
                    child: Center(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 520),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.border),
                          boxShadow: const <BoxShadow>[
                            BoxShadow(
                              color: Color(0x55000000),
                              blurRadius: 16,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Text(
                          _toast!,
                          style: TextStyle(color: c.textPrimary, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainContent(SuonaColors c) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _showMainContextMenu(d.globalPosition),
      child: _buildContent(c),
    );
  }

  /// 面板边界可拖拽调宽：只保留细分割线，不占整条粗边。
  Widget _buildPanelResizeHandle(SuonaColors c) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => setState(() => _resizingPanel = true),
        onHorizontalDragUpdate: (drag) {
          setState(() {
            _panelWidth = (_panelWidth - drag.delta.dx)
                .clamp(_panelMinWidth, _panelMaxWidth)
                .toDouble();
          });
        },
        onHorizontalDragEnd: (_) => _finishPanelResize(),
        onHorizontalDragCancel: _finishPanelResize,
        child: Container(
          width: _panelResizeWidth,
          color: _resizingPanel
              ? c.accent.withValues(alpha: 0.3)
              : Colors.transparent,
          alignment: Alignment.center,
          child: Container(
            width: _resizingPanel ? 2 : 1,
            height: double.infinity,
            color: _resizingPanel ? c.accent : c.border,
          ),
        ),
      ),
    );
  }

  void _finishPanelResize() {
    if (_resizingPanel) setState(() => _resizingPanel = false);
    widget.settings.update(
      (s) =>
          s.copyWith(general: s.general.copyWith(sidePanelWidth: _panelWidth)),
    );
  }

  /// 贴在面板边界中间的小三角：收起时向左（展开），展开后向右（收起）。
  Widget _buildPanelToggleTab(SuonaColors c, {required bool expanded}) {
    return Tooltip(
      message: expanded ? '收起右侧面板 (F3)' : '展开右侧面板 (F3)',
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _setPanelVisible(!expanded),
          child: SizedBox(
            width: 18,
            height: 46,
            child: Center(
              child: Transform.rotate(
                angle: expanded ? 0 : math.pi,
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 16,
                  color: c.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── 标题栏 ─────────────────────────

  Widget _buildTitleBar(SuonaColors c) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: '主菜单',
            color: c.surfaceElevated,
            position: PopupMenuPosition.under,
            padding: EdgeInsets.zero,
            onSelected: (value) => unawaited(_handleAppMenu(value)),
            itemBuilder: (_) => _appMenuItems(c),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/branding/suona_glyph_512.png',
                    width: 20,
                    height: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Suona',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          // 只有空白标题栏区域负责拖动/双击最大化，菜单按钮不参与双击手势，避免点击被延迟。
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => _window.startDragging(),
              onDoubleTap: _window.toggleMaximize,
              child: const SizedBox.expand(),
            ),
          ),
          _TitleIconButton(
            tooltip: '设置 (F2)',
            icon: Icons.settings_rounded,
            c: c,
            onPressed: _showSettingsDialog,
          ),
          _TitleIconButton(
            tooltip: '播放历史',
            icon: Icons.history_rounded,
            c: c,
            onPressed: () => _setPanelVisible(true, tab: 2),
          ),
          _TitleIconButton(
            tooltip: '队列面板 (F3)',
            icon: Icons.queue_music_rounded,
            c: c,
            onPressed: () => _setPanelVisible(!_panelVisible),
          ),
          Container(
            width: 1,
            height: 16,
            color: c.border,
            margin: const EdgeInsets.symmetric(horizontal: 4),
          ),
          _WindowButton(
            icon: Icons.remove_rounded,
            c: c,
            onTap: _window.minimize,
            tooltip: '最小化',
          ),
          _WindowButton(
            icon: Icons.crop_square_rounded,
            c: c,
            onTap: _window.toggleMaximize,
            tooltip: '最大化 / 还原',
          ),
          _WindowButton(
            icon: Icons.close_rounded,
            c: c,
            onTap: () => unawaited(_requestWindowClose()),
            danger: true,
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<String>> _appMenuItems(SuonaColors c) {
    final hk = effectiveHotkeyBindings(
      widget.settings.settings.hotkeys.bindings,
    );
    String? hint(HotkeyAction action) => hk[action]?.displayLabel;
    final st = _pb.state;
    final hasItem = st.current != null;
    return <PopupMenuEntry<String>>[
      _ctxItem(
        '打开文件…',
        'openFile',
        icon: Icons.folder_open_rounded,
        shortcut: hint(HotkeyAction.openFile),
        height: 34,
      ),
      _ctxItem(
        '打开文件夹…',
        'openFolder',
        icon: Icons.folder_copy_rounded,
        shortcut: hint(HotkeyAction.openFolder),
        height: 34,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        st.isPlaying ? '暂停' : '播放',
        'playPause',
        icon: st.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        shortcut: hint(HotkeyAction.playPause),
        enabled: hasItem,
        height: 34,
      ),
      _ctxItem(
        '上一首',
        'prev',
        icon: Icons.skip_previous_rounded,
        shortcut: hint(HotkeyAction.previous),
        enabled: hasItem,
        height: 34,
      ),
      _ctxItem(
        '下一首',
        'next',
        icon: Icons.skip_next_rounded,
        shortcut: hint(HotkeyAction.next),
        enabled: hasItem,
        height: 34,
      ),
      _ctxItem(
        '停止',
        'stop',
        icon: Icons.stop_rounded,
        shortcut: hint(HotkeyAction.stop),
        enabled: hasItem,
        height: 34,
      ),
      _ctxItem(
        '切换播放模式（${st.queue.mode.label}）',
        'mode',
        icon: _modeIcon(st.queue.mode),
        height: 34,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '全屏切换',
        'fullscreen',
        icon: Icons.fullscreen_rounded,
        shortcut: hint(HotkeyAction.toggleFullscreen),
        height: 34,
      ),
      _ctxItem(
        '视频截图',
        'screenshot',
        icon: Icons.screenshot_rounded,
        shortcut: hint(HotkeyAction.screenshot),
        enabled: hasItem && st.hasVideo,
        height: 34,
      ),
      _ctxItem(
        _panelVisible ? '隐藏右侧面板' : '显示右侧面板',
        'togglePanel',
        icon: Icons.view_sidebar_rounded,
        shortcut: hint(HotkeyAction.toggleSidePanel),
        height: 34,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '设置…',
        'settings',
        icon: Icons.settings_rounded,
        shortcut: hint(HotkeyAction.openSettings),
        height: 34,
      ),
      _ctxItem(
        '关于 Suona',
        'about',
        icon: Icons.info_outline_rounded,
        height: 34,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '退出',
        'exit',
        icon: Icons.power_settings_new_rounded,
        height: 34,
      ),
    ];
  }

  Future<void> _handleAppMenu(String value) async {
    switch (value) {
      case 'openFile':
        await _pickFiles();
      case 'openFolder':
        await _pickFolder();
      case 'playPause':
        await _pb.togglePlayPause();
      case 'prev':
        await _executeHotkey(HotkeyAction.previous);
      case 'next':
        await _executeHotkey(HotkeyAction.next);
      case 'stop':
        await _pb.stop();
      case 'mode':
        _cycleMode();
      case 'fullscreen':
        await _toggleFullscreen();
      case 'screenshot':
        await _takeScreenshot();
      case 'togglePanel':
        _setPanelVisible(!_panelVisible);
      case 'settings':
        await _showSettingsDialog();
      case 'about':
        await _showSettingsDialog(initialTab: SettingsTab.about);
      case 'exit':
        await _requestWindowClose();
    }
  }

  void _cycleMode() {
    const order = <PlayMode>[
      PlayMode.sequentialLoop,
      PlayMode.sequential,
      PlayMode.singleLoop,
      PlayMode.single,
      PlayMode.shuffle,
    ];
    final cur = _pb.state.queue.mode;
    final idx = order.indexOf(cur);
    final next = order[(idx + 1) % order.length];
    _pb.setMode(next);
    _showToast('播放模式：${next.label}');
  }

  Future<void> _showSettingsDialog({
    SettingsTab initialTab = SettingsTab.appearance,
  }) async {
    if (_settingsDialogOpen) return;
    _settingsDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => DesktopSettingsDialog(
          settings: widget.settings,
          playback: _pb,
          initialTab: initialTab,
        ),
      );
    } finally {
      _settingsDialogOpen = false;
    }
  }

  // ───────────────────────── 内容区 ─────────────────────────

  Widget _buildContent(SuonaColors c) {
    final state = _pb.state;
    final current = state.current;
    if (current == null) return _buildHome(c);
    if (current.type == MediaType.video || state.hasVideo) {
      return _buildVideoStage(c, state);
    }
    return _wrapStageGestures(_buildAudioStage(c, state, current));
  }

  /// 单击播放区切换播放/暂停，双击切换全屏（与 F11 / Alt+Enter 共用同一开关）。
  /// 只包住画面/音频背景，不包错误提示和续播条里的按钮，避免按钮被双击判定拖慢。
  Widget _wrapStageGestures(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(_pb.togglePlayPause()),
      onDoubleTap: () => unawaited(_toggleFullscreen()),
      child: child,
    );
  }

  Widget _buildHome(SuonaColors c) {
    return Container(
      color: c.bg,
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/branding/suona_glyph_512.png',
              width: 92,
              height: 92,
            ),
            const SizedBox(height: 18),
            Text(
              'Suona',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 30,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '只给自己用的本地播放器',
              style: TextStyle(color: c.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _HomeCard(
                  c: c,
                  icon: Icons.folder_open_rounded,
                  title: '打开文件',
                  subtitle: '音频 / 视频 / 图片，可多选',
                  onTap: _busy ? null : _pickFiles,
                ),
                const SizedBox(width: 14),
                _HomeCard(
                  c: c,
                  icon: Icons.folder_copy_rounded,
                  title: '打开文件夹',
                  subtitle: '递归扫描并顺序播放',
                  onTap: _busy ? null : _pickFolder,
                ),
                const SizedBox(width: 14),
                _HomeCard(
                  c: c,
                  icon: Icons.history_rounded,
                  title: '播放历史',
                  subtitle: '${_history.length} 条记录',
                  onTap: () => _setPanelVisible(true, tab: 2),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(
              '也可以把文件或文件夹直接拖进来',
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoStage(SuonaColors c, PlaybackState state) {
    final controller = _pb.videoController;
    final current = state.current;
    final w = _pb.videoWidth;
    final h = _pb.videoHeight;
    final showResume =
        state.resumeAvailable &&
        state.resumedFrom != null &&
        _dismissedResumeId != current?.id;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _wrapStageGestures(
            controller != null
                ? _buildVideoView(controller)
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '正在准备画面…',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          if (_osdText == null &&
              (state.status == PlaybackStatus.loading ||
                  state.status == PlaybackStatus.buffering))
            Positioned(
              left: 16,
              top: 14,
              child: _stageChip(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      state.status == PlaybackStatus.buffering
                          ? '缓冲中…'
                          : '加载中…',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ),
              ),
            )
          else if (_osdText == null && w != null && h != null)
            Positioned(
              left: 16,
              top: 14,
              child: _stageChip(
                Text(
                  formatResolution(w, h),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          if (state.status == PlaybackStatus.error &&
              state.errorMessage != null)
            Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: c.danger,
                      size: 34,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      state.errorMessage!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textPrimary, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: _pb.next,
                          child: const Text('下一首'),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: _pb.play,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (showResume)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '已从 ${formatDuration(state.resumedFrom)} 继续播放',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          setState(() => _dismissedResumeId = current?.id);
                          _dismissedResumeId = current?.id;
                          await _pb.seek(Duration.zero);
                          if (!_pb.state.isPlaying) await _pb.play();
                        },
                        child: const Text(
                          '从头播放',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOsd() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_osdIcon != null) ...[
            Icon(_osdIcon, size: 18, color: Colors.white),
            const SizedBox(width: 8),
          ],
          Text(
            _osdText!,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stageChip(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );

  Widget _buildAudioStage(
    SuonaColors c,
    PlaybackState state,
    MediaItem current,
  ) {
    final artist = current.artist?.trim();
    final album = current.album?.trim();
    final subtitle = <String>[
      if (artist != null && artist.isNotEmpty) artist else '未知艺术家',
      if (album != null && album.isNotEmpty) album else '未知专辑',
    ].join(' - ');
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[c.surface, c.bg],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 210,
                height: 210,
                decoration: BoxDecoration(
                  color: c.surfaceVariant,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.border),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x44000000),
                      blurRadius: 26,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Image.asset(
                  'assets/branding/suona_glyph_512.png',
                  width: 110,
                  height: 110,
                ),
              ),
              const SizedBox(height: 26),
              Text(
                current.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: TextStyle(color: c.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 30),
              Text(
                '暂无歌词',
                style: TextStyle(color: c.textTertiary, fontSize: 14),
              ),
              const SizedBox(height: 10),
              Text(
                '歌词与封面功能将在后续模块接入',
                style: TextStyle(
                  color: c.textTertiary.withValues(alpha: 0.6),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────── 底部播放栏 ─────────────────────────

  Widget _buildTrackMenuButton(SuonaColors c, PlaybackState state) {
    final audioTracks = state.tracks
        .where((t) => t.kind == TrackKind.audio)
        .toList(growable: false);
    final subTracks = state.tracks
        .where((t) => t.kind == TrackKind.subtitle)
        .toList(growable: false);
    PopupMenuItem<String> entry(
      String value,
      String label, {
      required bool selected,
      bool enabled = true,
      double height = 34,
    }) {
      return PopupMenuItem<String>(
        value: value,
        enabled: enabled,
        height: height,
        child: Row(
          children: [
            SizedBox(
              width: 18,
              child: selected
                  ? Icon(Icons.check_rounded, size: 16, color: c.accent)
                  : null,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: enabled ? 12.5 : 11.5,
                  fontWeight: enabled ? FontWeight.w400 : FontWeight.w600,
                  color: enabled ? c.textPrimary : c.accent,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: '音轨 / 字幕',
      color: c.surfaceElevated,
      icon: Icon(Icons.subtitles_rounded, size: 20, color: c.textSecondary),
      onSelected: (value) async {
        if (value == 'ext') {
          await _pickExternalSubtitle();
          return;
        }
        if (value == 'sub-off') {
          await _pb.selectSubtitleTrack(null);
          return;
        }
        if (value.startsWith('audio:')) {
          final id = value.substring(6);
          await _pb.selectAudioTrack(id.isEmpty ? null : id);
          return;
        }
        if (value.startsWith('sub:')) {
          await _pb.selectSubtitleTrack(value.substring(4));
        }
        if (mounted) setState(() {});
      },
      itemBuilder: (_) {
        final items = <PopupMenuEntry<String>>[];
        if (audioTracks.isNotEmpty) {
          items.add(
            entry('', '音轨', selected: false, enabled: false, height: 26),
          );
          items.add(
            entry(
              'audio:',
              '自动选择',
              selected: state.selectedTracks.audioId == null,
            ),
          );
          for (final t in audioTracks) {
            items.add(
              entry(
                'audio:${t.id}',
                t.displayLabel,
                selected: state.selectedTracks.audioId == t.id,
              ),
            );
          }
        }
        items.add(entry('', '字幕', selected: false, enabled: false, height: 26));
        items.add(
          entry(
            'sub-off',
            '关闭字幕',
            selected: state.selectedTracks.subtitleId == null,
          ),
        );
        for (final t in subTracks) {
          items.add(
            entry(
              'sub:${t.id}',
              t.isExternal ? '${t.displayLabel}（外挂）' : t.displayLabel,
              selected: state.selectedTracks.subtitleId == t.id,
            ),
          );
        }
        items.add(const PopupMenuDivider(height: 6));
        items.add(entry('ext', '加载外挂字幕…', selected: false));
        return items;
      },
    );
  }

  Future<void> _pickExternalSubtitle() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: <XTypeGroup>[
          const XTypeGroup(
            label: '字幕文件',
            extensions: <String>['srt', 'ass', 'ssa', 'vtt'],
          ),
        ],
      );
      if (file == null) return;
      await _pb.addExternalSubtitle(
        normalizeMediaUri(file.path),
        title: p.basename(file.path),
      );
      _showToast('已加载字幕：${p.basename(file.path)}');
    } catch (e) {
      _showToast('加载字幕失败：$e');
    }
  }

  Widget _buildVideoView(mkv.VideoController controller) {
    final s = widget.settings.settings;
    final video = mkv.Video(
      controller: controller,
      controls: mkv.NoVideoControls,
      fit: BoxFit.contain,
      fill: Colors.black,
      wakelock: false,
      pauseUponEnteringBackgroundMode: false,
      subtitleViewConfiguration: subtitleViewConfigurationFor(s.subtitle),
    );
    if (!s.video.mouseWheelVolume) return video;
    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        final delta = event.scrollDelta.dy > 0 ? -5.0 : 5.0;
        final current = _pb.state.volume;
        final next = (current + delta).clamp(0.0, 100.0).toDouble();
        if (next != current) {
          unawaited(_pb.setVolume(next));
          _showVolumeOsd(next, muted: _pb.state.muted);
        }
      },
      child: video,
    );
  }

  Widget _buildPlayerBar(SuonaColors c) {
    final state = _pb.state;
    final current = state.current;
    if (current == null) return const SizedBox.shrink();
    final durMs = state.duration.inMilliseconds;
    final valueMs = (_dragMs ?? state.position.inMilliseconds)
        .clamp(0, durMs <= 0 ? 1 : durMs)
        .toDouble();
    final shownPos = Duration(milliseconds: valueMs.round());
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 10),
              Text(formatDuration(shownPos), style: _timeStyle(c)),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                  ),
                  child: Slider(
                    value: valueMs,
                    max: durMs <= 0 ? 1 : durMs.toDouble(),
                    onChanged: durMs <= 0
                        ? null
                        : (v) => setState(() => _dragMs = v.round()),
                    onChangeEnd: durMs <= 0
                        ? null
                        : (v) async {
                            setState(() => _dragMs = null);
                            await _pb.seek(Duration(milliseconds: v.round()));
                          },
                  ),
                ),
              ),
              Text(
                formatDuration(
                  state.duration > Duration.zero
                      ? state.duration
                      : current.duration,
                ),
                style: _timeStyle(c),
              ),
              const SizedBox(width: 14),
            ],
          ),
          SizedBox(height: 54, child: _buildPlayerMainRow(c, state, current)),
        ],
      ),
    );
  }

  Widget _buildPlayerMainRow(
    SuonaColors c,
    PlaybackState state,
    MediaItem current,
  ) {
    final left = Row(
      children: [
        const SizedBox(width: 14),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: c.surfaceVariant,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(
            current.type == MediaType.video
                ? Icons.movie_rounded
                : Icons.music_note_rounded,
            size: 20,
            color: c.accent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AutoScrollText(
                current.title,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              AutoScrollText(
                current.fileName,
                style: TextStyle(color: c.textTertiary, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
    final center = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '上一首',
          iconSize: 22,
          onPressed: _pb.previous,
          icon: Icon(Icons.skip_previous_rounded, color: c.textPrimary),
        ),
        SizedBox(
          width: 40,
          height: 40,
          child: _PlayPauseButton(
            c: c,
            state: state,
            onTap: _pb.togglePlayPause,
          ),
        ),
        IconButton(
          tooltip: '下一首',
          iconSize: 22,
          onPressed: _pb.next,
          icon: Icon(Icons.skip_next_rounded, color: c.textPrimary),
        ),
        IconButton(
          tooltip: '停止',
          iconSize: 20,
          onPressed: _pb.stop,
          icon: Icon(Icons.stop_rounded, color: c.textSecondary),
        ),
        if (state.hasVideo)
          IconButton(
            tooltip: '截图 (S)',
            iconSize: 19,
            onPressed: _takeScreenshot,
            icon: Icon(Icons.screenshot_rounded, color: c.textSecondary),
          ),
      ],
    );
    final right = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildTrackMenuButton(c, state),
        IconButton(
          tooltip: state.queue.mode.label,
          iconSize: 20,
          onPressed: _cycleMode,
          icon: Icon(
            _modeIcon(state.queue.mode),
            color: state.queue.mode == PlayMode.sequentialLoop
                ? c.accent
                : c.textSecondary,
          ),
        ),
        PopupMenuButton<double>(
          tooltip: '倍速',
          color: c.surfaceElevated,
          onSelected: _pb.setRate,
          itemBuilder: (_) => const <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
              .map(
                (r) => PopupMenuItem<double>(
                  value: r,
                  height: 34,
                  child: Text(formatSpeed(r)),
                ),
              )
              .toList(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: c.surfaceVariant,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              formatSpeed(state.rate),
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: '静音',
          iconSize: 20,
          onPressed: _pb.toggleMute,
          icon: Icon(
            state.muted || state.volume <= 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            color: c.textSecondary,
          ),
        ),
        SizedBox(
          width: 96,
          child: Slider(
            value: state.volume.clamp(0, 100).toDouble(),
            max: 100,
            onChanged: (v) => _pb.setVolume(v),
          ),
        ),
        IconButton(
          tooltip: '队列面板',
          iconSize: 20,
          onPressed: () => _setPanelVisible(true, tab: 0),
          icon: Icon(Icons.playlist_play_rounded, color: c.textSecondary),
        ),
        const SizedBox(width: 8),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // 宽屏时左右对称，播放控制保持居中；窄屏时标题优先占用剩余空间，避免挤掉右侧按钮。
        if (constraints.maxWidth >= 960) {
          return Row(
            children: [
              Expanded(child: left),
              center,
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: right),
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: left),
            center,
            right,
          ],
        );
      },
    );
  }

  IconData _modeIcon(PlayMode mode) => switch (mode) {
    PlayMode.single => Icons.looks_one_rounded,
    PlayMode.singleLoop => Icons.repeat_one_rounded,
    PlayMode.sequential => Icons.playlist_play_rounded,
    PlayMode.sequentialLoop => Icons.repeat_rounded,
    PlayMode.shuffle => Icons.shuffle_rounded,
  };

  TextStyle _timeStyle(SuonaColors c) => TextStyle(
    color: c.textSecondary,
    fontSize: 11.5,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  // ───────────────────────── 播放列表操作 ─────────────────────────

  void _reloadPlaylists() {
    try {
      _playlists = _playlistRepo.list();
    } catch (_) {
      _playlists = const <PlaylistSummary>[];
    }
    _refreshPlaylistDetail();
  }

  void _refreshPlaylistDetail() {
    final id = _selectedPlaylistId;
    if (id == null || _playlistRepo.find(id) == null) {
      _selectedPlaylistId = null;
      _playlistItems = const <PlaylistEntry>[];
      _invalidUris = <String>{};
      _playlistSelectedIndex = null;
      return;
    }
    _playlistItems = _playlistRepo.items(id);
    _invalidUris = _detectInvalid(_playlistItems);
    if (_playlistSelectedIndex != null &&
        (_playlistSelectedIndex! < 0 ||
            _playlistSelectedIndex! >= _playlistItems.length)) {
      _playlistSelectedIndex = null;
    }
  }

  Set<String> _detectInvalid(List<PlaylistEntry> items) {
    final out = <String>{};
    for (final e in items) {
      final path = filePathFromMediaUri(e.uri);
      if (path != null && !File(path).existsSync()) out.add(e.uri);
    }
    return out;
  }

  void _openPlaylist(String? id) {
    setState(() {
      if (_selectedPlaylistId != id) _playlistSelectedIndex = null;
      _selectedPlaylistId = id;
      _refreshPlaylistDetail();
    });
  }

  void _playlistsChanged() {
    setState(() {
      _reloadPlaylists();
    });
  }

  Future<String?> _promptPlaylistName({
    required String title,
    String initial = '',
    String action = '确定',
  }) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) =>
          PlaylistNameDialog(title: title, initial: initial, action: action),
    );
    final trimmed = result?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _createPlaylist() async {
    final name = await _promptPlaylistName(title: '新建播放列表', action: '创建');
    if (name == null || !mounted) return;
    try {
      final id = _playlistRepo.create(name);
      setState(() {
        _selectedPlaylistId = id;
        _reloadPlaylists();
      });
    } on PlaylistException catch (e) {
      _showToast(e.message);
    } catch (e) {
      _showToast('创建播放列表失败：$e');
    }
  }

  Future<void> _renamePlaylist(PlaylistSummary pl) async {
    final name = await _promptPlaylistName(
      title: '重命名播放列表',
      initial: pl.name,
      action: '保存',
    );
    if (name == null || !mounted) return;
    try {
      _playlistRepo.rename(pl.id, name);
      _playlistsChanged();
    } on PlaylistException catch (e) {
      _showToast(e.message);
    }
  }

  Future<void> _deletePlaylist(PlaylistSummary pl) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除播放列表「${pl.name}」？'),
        content: const Text('只删除列表本身，不会删除列表里的文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SuonaColors.dark.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _playlistRepo.delete(pl.id);
    if (_selectedPlaylistId == pl.id) _selectedPlaylistId = null;
    _playlistsChanged();
    _showToast('已删除播放列表「${pl.name}」');
  }

  Future<void> _addFilesToPlaylist(PlaylistSummary pl) async {
    try {
      final files = await openFiles(acceptedTypeGroups: _mediaTypes);
      if (files.isEmpty) return;
      final drafts = <PlaylistEntry>[];
      var skippedImages = 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final f in files) {
        final name = p.basename(f.path);
        final type = classifyMediaName(name);
        if (type == null) continue;
        if (type == MediaType.image) {
          skippedImages++;
          continue;
        }
        final uri = normalizeMediaUri(f.path);
        int? size;
        try {
          size = await File(f.path).length();
        } catch (_) {}
        drafts.add(
          PlaylistEntry(
            uri: uri,
            mediaKey: mediaKeyForUri(uri),
            title: titleFromFileName(name),
            type: type,
            sizeBytes: size,
            addedAtMs: now,
          ),
        );
      }
      final added = _playlistRepo.addItems(pl.id, drafts);
      _playlistsChanged();
      final skipped = drafts.length - added;
      final parts = <String>['已添加 $added 项'];
      if (skipped > 0) parts.add('跳过 $skipped 项重复/无效');
      if (skippedImages > 0) parts.add('忽略 $skippedImages 张图片');
      _showToast(parts.join('，'));
    } catch (e) {
      _showToast('添加失败：$e');
    }
  }

  Future<void> _playPlaylistEntries({bool shuffle = false}) async {
    final id = _selectedPlaylistId;
    if (id == null || _playlistItems.isEmpty) {
      _showToast('列表是空的');
      return;
    }
    final items = _playlistItems
        .map((e) => e.toMediaItem())
        .toList(growable: false);
    try {
      if (shuffle) await _pb.setMode(PlayMode.shuffle);
      await _pb.playQueue(
        items,
        mode: shuffle ? PlayMode.shuffle : null,
        sourceKind: 'playlist',
        sourceId: id,
      );
    } catch (e) {
      _showToast('播放失败：$e');
    }
  }

  Future<void> _playPlaylistEntry(int index) async {
    final id = _selectedPlaylistId;
    if (id == null || index < 0 || index >= _playlistItems.length) return;
    final items = _playlistItems
        .map((e) => e.toMediaItem())
        .toList(growable: false);
    await _pb.playItem(
      items[index],
      contextItems: items,
      sourceKind: 'playlist',
      sourceId: id,
    );
  }

  Future<void> _saveQueueAsPlaylist() async {
    final queue = _pb.state.queue.entries;
    if (queue.isEmpty) return;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final defaultName =
        '队列 ${now.month}-${now.day} ${two(now.hour)}:${two(now.minute)}';
    final name = await _promptPlaylistName(
      title: '另存为播放列表',
      initial: defaultName,
      action: '保存',
    );
    if (name == null || !mounted) return;
    try {
      final summary = _playlistRepo.saveQueueAsPlaylist(name, queue);
      setState(() {
        _panelVisible = true;
        _panelTab = 1;
        _selectedPlaylistId = summary.id;
        _reloadPlaylists();
      });
      widget.settings.update(
        (s) => s.copyWith(
          general: s.general.copyWith(
            sidePanelVisible: true,
            sidePanelTab: SidePanelTab.playlists,
          ),
        ),
      );
      _showToast('已保存为播放列表「${summary.name}」');
    } on PlaylistException catch (e) {
      _showToast(e.message);
    }
  }

  Future<void> _importPlaylist() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: <XTypeGroup>[
          const XTypeGroup(
            label: '播放列表 (M3U/M3U8)',
            extensions: <String>['m3u', 'm3u8'],
          ),
        ],
      );
      if (file == null) return;
      final text = await File(file.path).readAsString();
      final res = _playlistRepo.importM3u8(text, baseDir: p.dirname(file.path));
      setState(() {
        _selectedPlaylistId = res.playlist.id;
        _reloadPlaylists();
      });
      final skipped =
          res.skippedUnsupported +
          res.skippedRemote +
          res.skippedInvalid +
          res.skippedDuplicate;
      _showToast(
        '已导入 ${res.added} 项到「${res.playlist.name}」${skipped > 0 ? '，跳过 $skipped 项' : ''}',
      );
    } catch (e) {
      _showToast('导入失败：$e');
    }
  }

  Future<void> _exportPlaylist(PlaylistSummary pl) async {
    try {
      final text = _playlistRepo.exportM3u8(pl.id);
      final loc = await getSaveLocation(
        suggestedName: '${sanitizeFileName(pl.name)}.m3u8',
        acceptedTypeGroups: <XTypeGroup>[
          const XTypeGroup(label: 'M3U8 播放列表', extensions: <String>['m3u8']),
        ],
      );
      if (loc == null) return;
      await File(loc.path).writeAsString(text, flush: true);
      _showToast('已导出到 ${loc.path}');
    } catch (e) {
      _showToast('导出失败：$e');
    }
  }

  void _sortPlaylist(PlaylistSummary pl, PlaylistSortField field, bool asc) {
    _playlistRepo.sort(pl.id, field, asc);
    _playlistSelectedIndex = null;
    _playlistsChanged();
    _showToast(
      '已按${switch (field) {
        PlaylistSortField.name => '名称',
        PlaylistSortField.addedAt => '添加时间',
        PlaylistSortField.duration => '时长',
        PlaylistSortField.size => '文件大小',
      }}${asc ? '正序' : '倒序'}重排',
    );
  }

  /// 直接打乱列表条目顺序（写回数据库），而不是切换播放器的随机播放模式。
  void _shufflePlaylist(PlaylistSummary pl) {
    if (_playlistItems.length < 2) {
      _showToast('列表少于 2 项，无需打乱');
      return;
    }
    _playlistRepo.shuffle(pl.id);
    _playlistSelectedIndex = null;
    _playlistsChanged();
    _showToast('已随机打乱列表顺序');
  }

  Future<void> _addFolderToPlaylist(PlaylistSummary pl) async {
    try {
      final dir = await getDirectoryPath();
      if (dir == null) return;
      final scanned = await scanPaths(<String>[dir]);
      final playable = scanned.playable;
      if (playable.isEmpty) {
        _showToast(
          scanned.images.isNotEmpty ? '文件夹里只有图片（播放列表不支持图片）' : '文件夹里没有找到可播放的音视频',
        );
        return;
      }
      final added = _playlistRepo.addItems(
        pl.id,
        playable.map(_playlistRepo.draftFromMediaItem),
      );
      _playlistsChanged();
      final skipped = playable.length - added;
      final parts = <String>['已添加 $added 项到「${pl.name}」'];
      if (skipped > 0) parts.add('跳过 $skipped 项重复');
      if (scanned.images.isNotEmpty) {
        parts.add('忽略 ${scanned.images.length} 张图片');
      }
      _showToast(parts.join('，'));
    } catch (e) {
      _showToast('添加文件夹失败：$e');
    }
  }

  Future<void> _clearPlaylist(PlaylistSummary pl) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空播放列表？'),
        content: Text('将移除「${pl.name}」中的所有条目，列表本身保留，文件不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _playlistRepo.removeWhere(pl.id, (_) => true);
    _playlistSelectedIndex = null;
    _playlistsChanged();
  }

  void _cleanInvalidPlaylist(PlaylistSummary pl) {
    final removed = _playlistRepo.removeWhere(pl.id, (e) {
      final path = filePathFromMediaUri(e.uri);
      return path != null && !File(path).existsSync();
    });
    _playlistSelectedIndex = null;
    _playlistsChanged();
    _showToast(removed == 0 ? '没有发现失效条目' : '已清理 $removed 个失效条目');
  }

  void _dedupePlaylist(PlaylistSummary pl) {
    final removed = _playlistRepo.dedupe(pl.id);
    _playlistSelectedIndex = null;
    _playlistsChanged();
    _showToast(removed == 0 ? '没有重复条目' : '已移除 $removed 个重复项');
  }

  // ───────────────────────── 选中 / 右键菜单 / 文件位置 ─────────────────────────

  /// 移除队列条目并同步选中索引。
  Future<void> _removeQueueAt(int index) async {
    final len = _pb.state.queue.entries.length;
    if (index < 0 || index >= len) return;
    final sel = _queueSelectedIndex;
    await _pb.removeQueueItem(index);
    if (!mounted) return;
    setState(() {
      if (sel == null) return;
      if (index < sel) {
        _queueSelectedIndex = sel - 1;
      } else if (index == sel) {
        _queueSelectedIndex = null;
      }
      _clampSelections();
    });
  }

  /// 从播放列表移除条目并同步选中索引。
  void _removePlaylistEntryAt(PlaylistSummary pl, int index) {
    if (index < 0 || index >= _playlistItems.length) return;
    final sel = _playlistSelectedIndex;
    _playlistRepo.removeAt(pl.id, index);
    setState(() {
      if (sel != null) {
        if (index < sel) {
          _playlistSelectedIndex = sel - 1;
        } else if (index == sel) {
          _playlistSelectedIndex = null;
        }
      }
      _reloadPlaylists();
      _clampSelections();
    });
  }

  Future<void> _appendFilesToQueue() async {
    try {
      final files = await openFiles(acceptedTypeGroups: _mediaTypes);
      if (files.isEmpty) return;
      final scanned = await scanPaths(
        files.map((f) => f.path).toList(growable: false),
      );
      final items = scanned.playable;
      if (items.isEmpty) {
        _showToast(
          scanned.images.isNotEmpty ? '图片不能加入播放队列（可单独打开浏览）' : '没有找到可播放的音视频文件',
        );
        return;
      }
      await _pb.appendToQueue(items);
      final parts = <String>['已添加 ${items.length} 项到队列'];
      if (scanned.images.isNotEmpty) {
        parts.add('忽略 ${scanned.images.length} 张图片');
      }
      _showToast(parts.join('，'));
    } catch (e) {
      _showToast('添加文件失败：$e');
    }
  }

  Future<void> _appendFolderToQueue() async {
    try {
      final dir = await getDirectoryPath();
      if (dir == null) return;
      final scanned = await scanPaths(<String>[dir]);
      final items = scanned.playable;
      if (items.isEmpty) {
        _showToast(
          scanned.images.isNotEmpty ? '文件夹里只有图片（不能加入播放队列）' : '文件夹里没有找到可播放的音视频',
        );
        return;
      }
      await _pb.appendToQueue(items);
      final parts = <String>['已添加 ${items.length} 项到队列'];
      if (scanned.images.isNotEmpty) {
        parts.add('忽略 ${scanned.images.length} 张图片');
      }
      _showToast(parts.join('，'));
    } catch (e) {
      _showToast('添加文件夹失败：$e');
    }
  }

  Future<void> _revealInExplorer(MediaItem item) async {
    final path = filePathFromMediaUri(item.uri);
    if (path == null) {
      _showToast('仅支持在资源管理器中显示本地文件');
      return;
    }
    if (!File(path).existsSync()) {
      _showToast('文件不存在：$path');
      return;
    }
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', <String>['/select,$path']);
      } else if (Platform.isMacOS) {
        await Process.start('open', <String>['-R', path]);
      } else {
        await Process.start('xdg-open', <String>[p.dirname(path)]);
      }
    } catch (e) {
      _showToast('打开所在位置失败：$e');
    }
  }

  Future<void> _showFileInfoDialog(MediaItem item) async {
    if (!mounted) return;
    final c = SuonaColors.of(context);
    final path = filePathFromMediaUri(item.uri);
    final isCurrent = _pb.state.current?.id == item.id;
    final w = _pb.videoWidth;
    final h = _pb.videoHeight;
    final rows = <(String, String)>[
      ('标题', item.title),
      ('文件名', item.fileName),
      (
        '类型',
        switch (item.type) {
          MediaType.video => '视频',
          MediaType.audio => '音频',
          MediaType.image => '图片',
        },
      ),
      if (item.durationMs != null)
        ('时长', formatDuration(Duration(milliseconds: item.durationMs!))),
      if (isCurrent && w != null && h != null) ('分辨率', formatResolution(w, h)),
      if (item.sizeBytes != null) ('大小', formatBytes(item.sizeBytes)),
      ('位置', path ?? item.uri),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('文件信息'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 56,
                          child: Text(
                            label,
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SelectableText(
                            value,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  RelativeRect _menuPosition(Offset globalPosition) {
    final overlay = Overlay.of(context).context.findRenderObject();
    final size = overlay is RenderBox && overlay.hasSize
        ? overlay.size
        : MediaQuery.of(context).size;
    final dx = globalPosition.dx.clamp(0.0, size.width).toDouble();
    final dy = globalPosition.dy.clamp(0.0, size.height).toDouble();
    return RelativeRect.fromLTRB(dx, dy, size.width - dx, size.height - dy);
  }

  Future<T?> _showContextMenu<T>(
    Offset globalPosition,
    List<PopupMenuEntry<T>> items,
  ) {
    if (!mounted) return Future<T?>.value(null);
    return showMenu<T>(
      context: context,
      position: _menuPosition(globalPosition),
      color: SuonaColors.of(context).surfaceElevated,
      items: items,
    );
  }

  PopupMenuItem<T> _ctxItem<T>(
    String label,
    T value, {
    IconData? icon,
    String? shortcut,
    bool enabled = true,
    bool checked = false,
    bool showCheck = false,
    bool danger = false,
    double height = 32,
  }) {
    final c = SuonaColors.of(context);
    final fg = enabled ? (danger ? c.danger : c.textPrimary) : c.textTertiary;
    return PopupMenuItem<T>(
      value: value,
      enabled: enabled,
      height: height,
      child: Row(
        children: [
          if (showCheck)
            SizedBox(
              width: 20,
              child: checked
                  ? Icon(Icons.check_rounded, size: 16, color: c.accent)
                  : null,
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(icon, size: 16, color: fg),
            ),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: fg),
            ),
          ),
          if (shortcut != null && shortcut.isNotEmpty) ...[
            const SizedBox(width: 18),
            Text(
              shortcut,
              style: TextStyle(color: c.textTertiary, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  PopupMenuItem<T> _ctxHeader<T>(String label) {
    final c = SuonaColors.of(context);
    return PopupMenuItem<T>(
      enabled: false,
      height: 26,
      child: Text(
        label,
        style: TextStyle(
          color: c.accent,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  /// 侧栏面板里与 OutlinedButton 同样外观的弹出菜单触发器。
  Widget _panelMenuButton(
    SuonaColors c, {
    required IconData icon,
    required String label,
  }) {
    return Container(
      height: 30,
      padding: const EdgeInsets.only(left: 8, right: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: c.textPrimary),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: c.textPrimary, fontSize: 12)),
          Icon(Icons.arrow_drop_down_rounded, size: 16, color: c.textSecondary),
        ],
      ),
    );
  }

  List<PopupMenuEntry<String>> _playlistSortMenuEntries() {
    return <PopupMenuEntry<String>>[
      _ctxHeader('按名称排序'),
      _ctxItem('名称 · 正序', 'nameAsc'),
      _ctxItem('名称 · 倒序', 'nameDesc'),
      _ctxHeader('按时间排序（添加时间）'),
      _ctxItem('时间 · 正序', 'addedAsc'),
      _ctxItem('时间 · 倒序', 'addedDesc'),
      _ctxHeader('按时长排序'),
      _ctxItem('时长 · 正序', 'durationAsc'),
      _ctxItem('时长 · 倒序', 'durationDesc'),
      const PopupMenuDivider(height: 8),
      _ctxItem('随机打乱顺序', 'shuffle', icon: Icons.shuffle_rounded),
    ];
  }

  void _handlePlaylistReorderValue(PlaylistSummary pl, String value) {
    switch (value) {
      case 'nameAsc':
        _sortPlaylist(pl, PlaylistSortField.name, true);
      case 'nameDesc':
        _sortPlaylist(pl, PlaylistSortField.name, false);
      case 'addedAsc':
        _sortPlaylist(pl, PlaylistSortField.addedAt, true);
      case 'addedDesc':
        _sortPlaylist(pl, PlaylistSortField.addedAt, false);
      case 'durationAsc':
        _sortPlaylist(pl, PlaylistSortField.duration, true);
      case 'durationDesc':
        _sortPlaylist(pl, PlaylistSortField.duration, false);
      case 'shuffle':
        _shufflePlaylist(pl);
    }
  }

  /// 主画面（视频区/音频区/首页）右键菜单。
  Future<void> _showMainContextMenu(Offset pos) async {
    final bindings = effectiveHotkeyBindings(
      widget.settings.settings.hotkeys.bindings,
    );
    String? hint(HotkeyAction a) => bindings[a]?.displayLabel;
    final st = _pb.state;
    final current = st.current;
    final hasItem = current != null;
    final items = <PopupMenuEntry<String>>[
      _ctxItem(
        '打开文件…',
        'openFile',
        icon: Icons.folder_open_rounded,
        shortcut: hint(HotkeyAction.openFile),
      ),
      _ctxItem(
        '打开文件夹…',
        'openFolder',
        icon: Icons.folder_copy_rounded,
        shortcut: hint(HotkeyAction.openFolder),
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        st.isPlaying ? '暂停' : '播放',
        'playPause',
        icon: st.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        shortcut: hint(HotkeyAction.playPause),
        enabled: hasItem,
      ),
      _ctxItem(
        '上一首',
        'prev',
        icon: Icons.skip_previous_rounded,
        shortcut: hint(HotkeyAction.previous),
        enabled: hasItem,
      ),
      _ctxItem(
        '下一首',
        'next',
        icon: Icons.skip_next_rounded,
        shortcut: hint(HotkeyAction.next),
        enabled: hasItem,
      ),
      _ctxItem(
        '停止',
        'stop',
        icon: Icons.stop_rounded,
        shortcut: hint(HotkeyAction.stop),
        enabled: hasItem,
      ),
      const PopupMenuDivider(height: 8),
      _ctxHeader('播放模式'),
      for (final m in PlayMode.values)
        _ctxItem(
          m.label,
          'mode:${m.name}',
          showCheck: true,
          checked: st.queue.mode == m,
        ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '全屏切换（Alt+Enter）',
        'fullscreen',
        icon: Icons.fullscreen_rounded,
        shortcut: hint(HotkeyAction.toggleFullscreen),
      ),
      _ctxItem(
        '重置画面调整',
        'resetProps',
        icon: Icons.restart_alt_rounded,
        enabled: hasItem,
      ),
      _ctxItem(
        '视频截图',
        'screenshot',
        icon: Icons.screenshot_rounded,
        shortcut: hint(HotkeyAction.screenshot),
        enabled: hasItem && st.hasVideo,
      ),
      _ctxItem(
        '静音切换',
        'mute',
        icon: st.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        shortcut: hint(HotkeyAction.toggleMute),
        enabled: hasItem,
      ),
    ];
    if (st.hasVideo && hasItem) {
      final subTracks = st.tracks
          .where((t) => t.kind == TrackKind.subtitle)
          .toList(growable: false);
      items.add(const PopupMenuDivider(height: 8));
      items.add(_ctxHeader('字幕'));
      items.add(
        _ctxItem(
          '关闭字幕',
          'suboff',
          showCheck: true,
          checked: st.selectedTracks.subtitleId == null,
        ),
      );
      for (final t in subTracks) {
        items.add(
          _ctxItem(
            t.isExternal ? '${t.displayLabel}（外挂）' : t.displayLabel,
            'sub:${t.id}',
            showCheck: true,
            checked: st.selectedTracks.subtitleId == t.id,
          ),
        );
      }
      items.add(_ctxItem('加载外挂字幕…', 'extsub', icon: Icons.subtitles_rounded));
    }
    items.addAll(<PopupMenuEntry<String>>[
      const PopupMenuDivider(height: 8),
      _ctxItem(
        _panelVisible ? '隐藏右侧面板' : '显示右侧面板',
        'togglePanel',
        icon: Icons.view_sidebar_rounded,
        shortcut: hint(HotkeyAction.toggleSidePanel),
      ),
      _ctxItem(
        '设置…',
        'settings',
        icon: Icons.settings_rounded,
        shortcut: hint(HotkeyAction.openSettings),
      ),
      if (hasItem)
        _ctxItem('文件信息…', 'fileInfo', icon: Icons.info_outline_rounded),
    ]);
    final value = await _showContextMenu<String>(pos, items);
    if (value == null || !mounted) return;
    if (value.startsWith('mode:')) {
      final mode = PlayMode.values.firstWhere(
        (m) => m.name == value.substring(5),
        orElse: () => _pb.state.queue.mode,
      );
      await _pb.setMode(mode);
      _showOsd('播放模式：${mode.label}', icon: _modeIcon(mode));
      return;
    }
    if (value.startsWith('sub:')) {
      await _pb.selectSubtitleTrack(value.substring(4));
      return;
    }
    switch (value) {
      case 'openFile':
        await _pickFiles();
      case 'openFolder':
        await _pickFolder();
      case 'playPause':
        await _pb.togglePlayPause();
      case 'prev':
        await _executeHotkey(HotkeyAction.previous);
      case 'next':
        await _executeHotkey(HotkeyAction.next);
      case 'stop':
        await _pb.stop();
      case 'fullscreen':
        await _toggleFullscreen();
      case 'resetProps':
        await _pb.resetPlaybackProperties();
        _showToast('已重置画面调整与倍速');
      case 'screenshot':
        await _takeScreenshot();
      case 'mute':
        await _pb.toggleMute();
        _showVolumeOsd(_pb.state.volume, muted: _pb.state.muted);
      case 'suboff':
        await _pb.selectSubtitleTrack(null);
      case 'extsub':
        await _pickExternalSubtitle();
      case 'togglePanel':
        _setPanelVisible(!_panelVisible);
      case 'settings':
        await _showSettingsDialog();
      case 'fileInfo':
        final cur = _pb.state.current;
        if (cur != null) await _showFileInfoDialog(cur);
    }
  }

  Future<void> _showQueueItemContextMenu(Offset pos, int index) async {
    final entries = _pb.state.queue.entries;
    if (index < 0 || index >= entries.length) return;
    final item = entries[index].item;
    final canReveal = filePathFromMediaUri(item.uri) != null;
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem('播放', 'play', icon: Icons.play_arrow_rounded),
      _ctxItem(
        '从队列移除',
        'remove',
        icon: Icons.delete_outline_rounded,
        shortcut: 'Del',
        danger: true,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '在文件夹中显示',
        'reveal',
        icon: Icons.folder_open_rounded,
        enabled: canReveal,
      ),
      _ctxItem('文件信息…', 'info', icon: Icons.info_outline_rounded),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'play':
        await _pb.jumpTo(index);
      case 'remove':
        await _removeQueueAt(index);
      case 'reveal':
        await _revealInExplorer(item);
      case 'info':
        await _showFileInfoDialog(item);
    }
  }

  Future<void> _showQueueBlankContextMenu(Offset pos) async {
    final hasItems = _pb.state.queue.entries.isNotEmpty;
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem('添加文件到队列…', 'addFiles', icon: Icons.playlist_add_rounded),
      _ctxItem('添加文件夹到队列…', 'addFolder', icon: Icons.create_new_folder_rounded),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '另存为播放列表…',
        'saveAs',
        icon: Icons.save_alt_rounded,
        enabled: hasItems,
      ),
      _ctxItem(
        '清空队列',
        'clear',
        icon: Icons.clear_all_rounded,
        enabled: hasItems,
        danger: true,
      ),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'addFiles':
        await _appendFilesToQueue();
      case 'addFolder':
        await _appendFolderToQueue();
      case 'saveAs':
        await _saveQueueAsPlaylist();
      case 'clear':
        _queueSelectedIndex = null;
        await _pb.clearQueue();
    }
  }

  Future<void> _showPlaylistSummaryContextMenu(
    Offset pos,
    PlaylistSummary pl,
  ) async {
    final hasItems = pl.itemCount > 0;
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem(
        '播放全部',
        'playAll',
        icon: Icons.play_arrow_rounded,
        enabled: hasItems,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem('添加文件…', 'addFiles', icon: Icons.playlist_add_rounded),
      _ctxItem('添加文件夹…', 'addFolder', icon: Icons.create_new_folder_rounded),
      const PopupMenuDivider(height: 8),
      _ctxItem('重命名', 'rename', icon: Icons.drive_file_rename_outline_rounded),
      _ctxItem('导出 M3U8', 'export', icon: Icons.ios_share_rounded),
      _ctxItem(
        '删除播放列表',
        'delete',
        icon: Icons.delete_outline_rounded,
        danger: true,
      ),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'playAll':
        _openPlaylist(pl.id);
        await _playPlaylistEntries();
      case 'addFiles':
        await _addFilesToPlaylist(pl);
      case 'addFolder':
        await _addFolderToPlaylist(pl);
      case 'rename':
        await _renamePlaylist(pl);
      case 'export':
        await _exportPlaylist(pl);
      case 'delete':
        await _deletePlaylist(pl);
    }
  }

  Future<void> _showPlaylistDirectoryBlankMenu(Offset pos) async {
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem('新建播放列表…', 'create', icon: Icons.add_rounded),
      _ctxItem('导入 M3U8…', 'import', icon: Icons.file_download_outlined),
    ]);
    if (value == null || !mounted) return;
    if (value == 'create') await _createPlaylist();
    if (value == 'import') await _importPlaylist();
  }

  Future<void> _showPlaylistDetailItemContextMenu(
    Offset pos,
    PlaylistSummary pl,
    int index,
  ) async {
    if (index < 0 || index >= _playlistItems.length) return;
    final e = _playlistItems[index];
    final invalid = _invalidUris.contains(e.uri);
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem('播放', 'play', icon: Icons.play_arrow_rounded, enabled: !invalid),
      _ctxItem(
        '从列表移除',
        'remove',
        icon: Icons.delete_outline_rounded,
        shortcut: 'Del',
        danger: true,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem(
        '在文件夹中显示',
        'reveal',
        icon: Icons.folder_open_rounded,
        enabled: !invalid,
      ),
      _ctxItem('文件信息…', 'info', icon: Icons.info_outline_rounded),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'play':
        await _playPlaylistEntry(index);
      case 'remove':
        _removePlaylistEntryAt(pl, index);
      case 'reveal':
        await _revealInExplorer(e.toMediaItem());
      case 'info':
        await _showFileInfoDialog(e.toMediaItem());
    }
  }

  Future<void> _showPlaylistDetailBlankMenu(
    Offset pos,
    PlaylistSummary pl,
  ) async {
    final hasItems = _playlistItems.isNotEmpty;
    final hasInvalid = _invalidUris.isNotEmpty;
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem(
        '播放全部',
        'playAll',
        icon: Icons.play_arrow_rounded,
        enabled: hasItems,
      ),
      const PopupMenuDivider(height: 8),
      ..._playlistSortMenuEntries(),
      const PopupMenuDivider(height: 8),
      _ctxItem('添加文件…', 'addFiles', icon: Icons.playlist_add_rounded),
      _ctxItem('添加文件夹…', 'addFolder', icon: Icons.create_new_folder_rounded),
      _ctxItem('去重', 'dedupe', icon: Icons.cleaning_services_rounded),
      _ctxItem(
        '清理失效条目',
        'clean',
        icon: Icons.link_off_rounded,
        enabled: hasInvalid,
      ),
      _ctxItem(
        '清空列表',
        'clear',
        icon: Icons.clear_all_rounded,
        enabled: hasItems,
        danger: true,
      ),
      const PopupMenuDivider(height: 8),
      _ctxItem('重命名', 'rename', icon: Icons.drive_file_rename_outline_rounded),
      _ctxItem('导出 M3U8', 'export', icon: Icons.ios_share_rounded),
      _ctxItem(
        '删除播放列表',
        'delete',
        icon: Icons.delete_outline_rounded,
        danger: true,
      ),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'playAll':
        await _playPlaylistEntries();
      case 'addFiles':
        await _addFilesToPlaylist(pl);
      case 'addFolder':
        await _addFolderToPlaylist(pl);
      case 'dedupe':
        _dedupePlaylist(pl);
      case 'clean':
        _cleanInvalidPlaylist(pl);
      case 'clear':
        await _clearPlaylist(pl);
      case 'rename':
        await _renamePlaylist(pl);
      case 'export':
        await _exportPlaylist(pl);
      case 'delete':
        await _deletePlaylist(pl);
      case 'nameAsc':
      case 'nameDesc':
      case 'addedAsc':
      case 'addedDesc':
      case 'durationAsc':
      case 'durationDesc':
      case 'shuffle':
        _handlePlaylistReorderValue(pl, value);
    }
  }

  Future<void> _showHistoryItemContextMenu(Offset pos, HistoryEntry e) async {
    final canReveal = filePathFromMediaUri(e.item.uri) != null;
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem('播放', 'play', icon: Icons.play_arrow_rounded),
      _ctxItem(
        '在文件夹中显示',
        'reveal',
        icon: Icons.folder_open_rounded,
        enabled: canReveal,
      ),
      _ctxItem('文件信息…', 'info', icon: Icons.info_outline_rounded),
    ]);
    if (value == null || !mounted) return;
    switch (value) {
      case 'play':
        await _playHistoryEntry(e);
      case 'reveal':
        await _revealInExplorer(e.item);
      case 'info':
        await _showFileInfoDialog(e.item);
    }
  }

  Future<void> _showHistoryBlankContextMenu(Offset pos) async {
    final value = await _showContextMenu<String>(pos, <PopupMenuEntry<String>>[
      _ctxItem(
        '清空播放记录',
        'clear',
        icon: Icons.clear_all_rounded,
        enabled: _history.isNotEmpty,
        danger: true,
      ),
    ]);
    if (value == null || !mounted) return;
    if (value == 'clear') {
      await _pb.progress.clearAll();
      _showToast('已清空播放记录与续播进度');
    }
  }

  // ───────────────────────── 右侧面板 ─────────────────────────

  Widget _buildSidePanel(SuonaColors c) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(left: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                _panelTabButton(c, '队列', 0, Icons.queue_music_rounded),
                const SizedBox(width: 2),
                _panelTabButton(c, '列表', 1, Icons.playlist_play_rounded),
                const SizedBox(width: 2),
                _panelTabButton(c, '历史', 2, Icons.history_rounded),
                const Spacer(),
                IconButton(
                  tooltip: '收起面板 (F3)',
                  iconSize: 18,
                  onPressed: () => _setPanelVisible(false),
                  icon: Icon(Icons.play_arrow_rounded, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Expanded(
            child: _panelTab == 0
                ? _buildQueuePanel(c)
                : _panelTab == 1
                ? _buildPlaylistsPanel(c)
                : _buildHistoryPanel(c),
          ),
        ],
      ),
    );
  }

  Widget _panelTabButton(SuonaColors c, String label, int tab, IconData icon) {
    final selected = _panelTab == tab;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _setPanelVisible(true, tab: tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? c.accentContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: selected ? c.accent : c.textSecondary),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: selected ? c.accent : c.textSecondary,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueuePanel(SuonaColors c) {
    final state = _pb.state;
    final entries = state.queue.entries;
    if (entries.isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) => _showQueueBlankContextMenu(d.globalPosition),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.queue_music_rounded, size: 42, color: c.textTertiary),
              const SizedBox(height: 10),
              Text(
                '队列是空的',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                '打开文件或文件夹开始播放',
                style: TextStyle(color: c.textTertiary, fontSize: 12),
              ),
              const SizedBox(height: 2),
              Text(
                '右键空白处可添加文件 / 文件夹',
                style: TextStyle(color: c.textTertiary, fontSize: 11),
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _showQueueBlankContextMenu(d.globalPosition),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            child: Row(
              children: [
                Text(
                  '共 ${entries.length} 项',
                  style: TextStyle(color: c.textTertiary, fontSize: 12),
                ),
                const Spacer(),
                TextButton(
                  onPressed: entries.isEmpty ? null : _saveQueueAsPlaylist,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('另存为列表', style: TextStyle(fontSize: 12)),
                ),
                TextButton(
                  onPressed: entries.isEmpty ? null : _pb.clearQueue,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('清空', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: entries.length,
              onReorder: (oldIndex, newIndex) {
                var target = newIndex;
                if (target > oldIndex) target -= 1;
                _queueSelectedIndex = null;
                _pb.moveQueueItem(oldIndex, target);
              },
              itemBuilder: (context, index) {
                final entry = entries[index];
                final current = index == state.queue.currentIndex;
                final selected = _queueSelectedIndex == index;
                return GestureDetector(
                  key: ValueKey<String>('queue-$index-${entry.item.id}'),
                  behavior: HitTestBehavior.opaque,
                  onSecondaryTapDown: (d) {
                    setState(() => _queueSelectedIndex = index);
                    _showQueueItemContextMenu(d.globalPosition, index);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: current
                          ? c.accentContainer.withValues(alpha: 0.55)
                          : (selected ? c.surfaceVariant : Colors.transparent),
                      border: Border(
                        left: BorderSide(
                          color: selected ? c.accent : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.only(left: 4, right: 4),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              size: 16,
                              color: c.textTertiary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: InstantSelectDoubleTap(
                            onSelect: () {
                              if (_queueSelectedIndex != index) {
                                setState(() => _queueSelectedIndex = index);
                              }
                            },
                            onDoubleTap: () => _pb.jumpTo(index),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 4,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: current ? c.accent : c.textPrimary,
                                      fontSize: 13,
                                      fontWeight: current
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  if (current)
                                    ValueListenableBuilder<Duration>(
                                      valueListenable: _position,
                                      builder: (_, __, ___) {
                                        final st = _pb.state;
                                        return Text(
                                          st.duration > Duration.zero
                                              ? '${formatDuration(st.position)} / ${formatDuration(st.duration)}'
                                              : (entry.item.duration != null
                                                    ? formatDuration(
                                                        entry.item.duration,
                                                      )
                                                    : entry.item.fileName),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: c.textTertiary,
                                            fontSize: 11,
                                          ),
                                        );
                                      },
                                    )
                                  else
                                    Text(
                                      entry.item.duration != null
                                          ? formatDuration(entry.item.duration)
                                          : entry.item.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.textTertiary,
                                        fontSize: 11,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '从队列移除 (Del)',
                          iconSize: 16,
                          onPressed: () => _removeQueueAt(index),
                          icon: Icon(
                            Icons.close_rounded,
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  PlaylistSummary? _findPlaylist(String? id) {
    if (id == null) return null;
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  Widget _buildPlaylistsPanel(SuonaColors c) {
    final selected = _findPlaylist(_selectedPlaylistId);
    if (selected == null) return _playlistsDirectory(c);
    return _playlistDetail(c, selected);
  }

  Widget _playlistsDirectory(SuonaColors c) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) =>
          _showPlaylistDirectoryBlankMenu(d.globalPosition),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
            child: Row(
              children: [
                Text(
                  '${_playlists.length} 个播放列表',
                  style: TextStyle(color: c.textTertiary, fontSize: 12),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _createPlaylist,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('新建', style: TextStyle(fontSize: 12)),
                ),
                TextButton(
                  onPressed: _importPlaylist,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('导入 M3U8', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: _playlists.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.playlist_play_rounded,
                          size: 42,
                          color: c.textTertiary,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '还没有播放列表',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '点击“新建”，或在队列里“另存为列表”',
                          style: TextStyle(color: c.textTertiary, fontSize: 12),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '右键空白处可新建 / 导入 M3U8',
                          style: TextStyle(color: c.textTertiary, fontSize: 11),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: _playlists.length,
                    itemBuilder: (context, index) {
                      final pl = _playlists[index];
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapDown: (d) =>
                            _showPlaylistSummaryContextMenu(
                              d.globalPosition,
                              pl,
                            ),
                        child: InkWell(
                          onTap: () => _openPlaylist(pl.id),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c.accentContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.playlist_play_rounded,
                                    size: 20,
                                    color: c.accent,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pl.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${pl.itemCount} 项${pl.totalDurationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: pl.totalDurationMs))}' : ''}',
                                        style: TextStyle(
                                          color: c.textTertiary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: '列表操作',
                                  icon: Icon(
                                    Icons.more_vert_rounded,
                                    size: 18,
                                    color: c.textTertiary,
                                  ),
                                  color: c.surfaceElevated,
                                  onSelected: (v) {
                                    switch (v) {
                                      case 'rename':
                                        _renamePlaylist(pl);
                                      case 'delete':
                                        _deletePlaylist(pl);
                                      case 'export':
                                        _exportPlaylist(pl);
                                    }
                                  },
                                  itemBuilder: (_) =>
                                      const <PopupMenuEntry<String>>[
                                        PopupMenuItem<String>(
                                          value: 'rename',
                                          height: 36,
                                          child: Text('重命名'),
                                        ),
                                        PopupMenuItem<String>(
                                          value: 'export',
                                          height: 36,
                                          child: Text('导出 M3U8'),
                                        ),
                                        PopupMenuItem<String>(
                                          value: 'delete',
                                          height: 36,
                                          child: Text('删除播放列表'),
                                        ),
                                      ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _playlistDetail(SuonaColors c, PlaylistSummary pl) {
    final items = _playlistItems;
    final invalidCount = items
        .where((e) => _invalidUris.contains(e.uri))
        .length;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) =>
          _showPlaylistDetailBlankMenu(d.globalPosition, pl),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 4, 2),
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回播放列表',
                  iconSize: 20,
                  onPressed: () => _openPlaylist(null),
                  icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${items.length} 项${pl.totalDurationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: pl.totalDurationMs))}' : ''}',
                        style: TextStyle(color: c.textTertiary, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多操作：排序 / 打乱 / 添加 / 管理',
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 20,
                    color: c.textSecondary,
                  ),
                  color: c.surfaceElevated,
                  onSelected: (v) {
                    switch (v) {
                      case 'nameAsc':
                      case 'nameDesc':
                      case 'addedAsc':
                      case 'addedDesc':
                      case 'durationAsc':
                      case 'durationDesc':
                      case 'shuffle':
                        _handlePlaylistReorderValue(pl, v);
                      case 'addFiles':
                        _addFilesToPlaylist(pl);
                      case 'addFolder':
                        _addFolderToPlaylist(pl);
                      case 'dedupe':
                        _dedupePlaylist(pl);
                      case 'cleanInvalid':
                        _cleanInvalidPlaylist(pl);
                      case 'clear':
                        _clearPlaylist(pl);
                      case 'rename':
                        _renamePlaylist(pl);
                      case 'export':
                        _exportPlaylist(pl);
                      case 'delete':
                        _deletePlaylist(pl);
                    }
                  },
                  itemBuilder: (_) => <PopupMenuEntry<String>>[
                    ..._playlistSortMenuEntries(),
                    const PopupMenuDivider(height: 8),
                    _ctxItem(
                      '添加文件…',
                      'addFiles',
                      icon: Icons.playlist_add_rounded,
                    ),
                    _ctxItem(
                      '添加文件夹…',
                      'addFolder',
                      icon: Icons.create_new_folder_rounded,
                    ),
                    const PopupMenuDivider(height: 8),
                    _ctxItem(
                      '去重',
                      'dedupe',
                      icon: Icons.cleaning_services_rounded,
                    ),
                    _ctxItem(
                      '清理失效条目',
                      'cleanInvalid',
                      icon: Icons.link_off_rounded,
                    ),
                    _ctxItem(
                      '清空列表',
                      'clear',
                      icon: Icons.clear_all_rounded,
                      danger: true,
                    ),
                    const PopupMenuDivider(height: 8),
                    _ctxItem(
                      '重命名',
                      'rename',
                      icon: Icons.drive_file_rename_outline_rounded,
                    ),
                    _ctxItem(
                      '导出 M3U8',
                      'export',
                      icon: Icons.ios_share_rounded,
                    ),
                    _ctxItem(
                      '删除播放列表',
                      'delete',
                      icon: Icons.delete_outline_rounded,
                      danger: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 8, 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                FilledButton.icon(
                  onPressed: items.isEmpty
                      ? null
                      : () => _playPlaylistEntries(),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 15),
                  label: const Text('播放全部'),
                ),
                Tooltip(
                  message: '随机打乱列表顺序（重排条目）',
                  child: OutlinedButton.icon(
                    onPressed: items.length < 2
                        ? null
                        : () => _shufflePlaylist(pl),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                    icon: const Icon(Icons.shuffle_rounded, size: 14),
                    label: const Text('随机'),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '排序 / 乱序重排',
                  color: c.surfaceElevated,
                  position: PopupMenuPosition.under,
                  onSelected: (v) => _handlePlaylistReorderValue(pl, v),
                  itemBuilder: (_) => _playlistSortMenuEntries(),
                  child: _panelMenuButton(
                    c,
                    icon: Icons.sort_rounded,
                    label: '排序',
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '添加文件 / 文件夹',
                  color: c.surfaceElevated,
                  position: PopupMenuPosition.under,
                  onSelected: (v) {
                    if (v == 'addFiles') _addFilesToPlaylist(pl);
                    if (v == 'addFolder') _addFolderToPlaylist(pl);
                  },
                  itemBuilder: (_) => <PopupMenuEntry<String>>[
                    _ctxItem(
                      '添加文件…',
                      'addFiles',
                      icon: Icons.playlist_add_rounded,
                    ),
                    _ctxItem(
                      '添加文件夹…',
                      'addFolder',
                      icon: Icons.create_new_folder_rounded,
                    ),
                  ],
                  child: _panelMenuButton(
                    c,
                    icon: Icons.add_rounded,
                    label: '添加',
                  ),
                ),
              ],
            ),
          ),
          if (invalidCount > 0)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                color: c.accentContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$invalidCount 个条目已失效（文件不存在）',
                      style: TextStyle(color: c.warning, fontSize: 11.5),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _cleanInvalidPlaylist(pl),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('清理', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 40,
                          color: c.textTertiary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '列表是空的',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '点击“添加”加入文件 / 文件夹，或从队列另存为列表',
                          style: TextStyle(color: c.textTertiary, fontSize: 12),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '右键条目可播放 / 移除 / 定位；右键空白处可排序 / 打乱',
                          style: TextStyle(color: c.textTertiary, fontSize: 11),
                        ),
                      ],
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: items.length,
                    onReorder: (oldIndex, newIndex) {
                      var target = newIndex;
                      if (target > oldIndex) target -= 1;
                      _playlistSelectedIndex = null;
                      _playlistRepo.move(pl.id, oldIndex, target);
                      _playlistsChanged();
                    },
                    itemBuilder: (context, index) {
                      final e = items[index];
                      final invalid = _invalidUris.contains(e.uri);
                      final current =
                          _pb.state.current?.id == e.mediaKey &&
                          _pb.state.status != PlaybackStatus.idle &&
                          _pb.state.status != PlaybackStatus.stopped;
                      final selected = _playlistSelectedIndex == index;
                      return GestureDetector(
                        key: ValueKey<String>(
                          'pl-${pl.id}-$index-${e.mediaKey}',
                        ),
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapDown: (d) {
                          setState(() => _playlistSelectedIndex = index);
                          _showPlaylistDetailItemContextMenu(
                            d.globalPosition,
                            pl,
                            index,
                          );
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: current
                                ? c.accentContainer.withValues(alpha: 0.5)
                                : (selected
                                      ? c.surfaceVariant
                                      : Colors.transparent),
                            border: Border(
                              left: BorderSide(
                                color: selected ? c.accent : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.only(left: 2, right: 2),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.drag_indicator_rounded,
                                    size: 16,
                                    color: c.textTertiary,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: InstantSelectDoubleTap(
                                  onSelect: () {
                                    if (_playlistSelectedIndex != index) {
                                      setState(
                                        () => _playlistSelectedIndex = index,
                                      );
                                    }
                                  },
                                  onDoubleTap: () => _playPlaylistEntry(index),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 2,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          e.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: invalid
                                                ? c.textTertiary
                                                : (current
                                                      ? c.accent
                                                      : c.textPrimary),
                                            fontSize: 13,
                                            fontWeight: current
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            decoration: invalid
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          invalid
                                              ? '文件不存在'
                                              : '${e.durationMs != null ? formatDuration(Duration(milliseconds: e.durationMs!)) : (e.type == MediaType.video ? '视频' : '音频')}',
                                          style: TextStyle(
                                            color: invalid
                                                ? c.danger
                                                : c.textTertiary,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '从列表移除 (Del)',
                                iconSize: 16,
                                onPressed: () =>
                                    _removePlaylistEntryAt(pl, index),
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: c.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryPanel(SuonaColors c) {
    if (_history.isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) =>
            _showHistoryBlankContextMenu(d.globalPosition),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history_rounded, size: 42, color: c.textTertiary),
              const SizedBox(height: 10),
              Text(
                '暂无播放记录',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }
    final groups = groupHistoryByDay(
      _history,
      (e) => e.playedAt,
      now: DateTime.now(),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _showHistoryBlankContextMenu(d.globalPosition),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            child: Row(
              children: [
                Text(
                  '共 ${_history.length} 条记录',
                  style: TextStyle(color: c.textTertiary, fontSize: 12),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () async {
                    await _pb.progress.clearAll();
                    _showToast('已清空播放记录与续播进度');
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('清空', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: Checkbox(
                          value: widget
                              .settings
                              .settings
                              .general
                              .clearHistoryOnExit,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          onChanged: (v) => widget.settings.update(
                            (s) => s.copyWith(
                              general: s.general.copyWith(
                                clearHistoryOnExit: v ?? false,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '退出时清空播放记录',
                        style: TextStyle(color: c.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                for (final group in groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                    child: Text(
                      group.label,
                      style: TextStyle(
                        color: c.textTertiary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  for (final e in group.entries) _historyTile(c, e),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _playHistoryEntry(HistoryEntry e) async {
    await _pb.playItem(
      e.item,
      contextItems: _history.map((h) => h.item).toList(growable: false),
      sourceKind: 'history',
    );
  }

  Widget _historyTile(SuonaColors c, HistoryEntry e) {
    final current =
        _pb.state.current?.id == e.item.id &&
        _pb.state.status != PlaybackStatus.idle &&
        _pb.state.status != PlaybackStatus.stopped;
    final selected = _historySelectedId == e.item.id;
    final played = e.playedAt.toLocal();
    final now = DateTime.now();
    final timeLabel =
        played.year == now.year &&
            played.month == now.month &&
            played.day == now.day
        ? '${played.hour.toString().padLeft(2, '0')}:${played.minute.toString().padLeft(2, '0')}'
        : '${played.month}月${played.day}日';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) {
        setState(() => _historySelectedId = e.item.id);
        _showHistoryItemContextMenu(d.globalPosition, e);
      },
      child: InstantSelectDoubleTap(
        onSelect: () {
          if (_historySelectedId != e.item.id) {
            setState(() => _historySelectedId = e.item.id);
          }
        },
        onDoubleTap: () => _playHistoryEntry(e),
        child: Container(
          decoration: BoxDecoration(
            color: current
                ? c.accentContainer.withValues(alpha: 0.45)
                : (selected ? c.surfaceVariant : Colors.transparent),
            border: Border(
              left: BorderSide(
                color: selected ? c.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.surfaceVariant,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(
                  e.item.type == MediaType.video
                      ? Icons.movie_rounded
                      : Icons.music_note_rounded,
                  size: 18,
                  color: current ? c.accent : c.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: current ? c.accent : c.textPrimary,
                        fontSize: 13,
                        fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatHistoryProgress(position: e.position, completed: e.completed)} · $timeLabel',
                      style: TextStyle(color: c.textTertiary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (current)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    '正在播放',
                    style: TextStyle(color: c.accent, fontSize: 10.5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({
    required this.c,
    required this.state,
    required this.onTap,
  });

  final SuonaColors c;
  final PlaybackState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final loading =
        state.status == PlaybackStatus.loading ||
        state.status == PlaybackStatus.buffering;
    return Tooltip(
      message: state.isPlaying ? '暂停' : '播放',
      child: Material(
        color: c.accent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(
            child: loading && !state.isPlaying
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: c.onAccent,
                    ),
                  )
                : Icon(
                    state.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: c.onAccent,
                    size: 26,
                  ),
          ),
        ),
      ),
    );
  }
}

class _TitleIconButton extends StatelessWidget {
  const _TitleIconButton({
    required this.tooltip,
    required this.icon,
    required this.c,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final SuonaColors c;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 36,
          height: 40,
          child: Icon(icon, size: 18, color: c.textSecondary),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.icon,
    required this.c,
    required this.onTap,
    this.danger = false,
    this.tooltip,
  });

  final IconData icon;
  final SuonaColors c;
  final VoidCallback onTap;
  final bool danger;
  final String? tooltip;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final bg = _hover
        ? (widget.danger ? c.danger : c.surfaceVariant)
        : Colors.transparent;
    final fg = _hover && widget.danger ? Colors.white : c.textSecondary;
    final child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          width: 46,
          height: 40,
          color: bg,
          alignment: Alignment.center,
          child: Icon(widget.icon, size: 17, color: fg),
        ),
      ),
    );
    return widget.tooltip == null
        ? child
        : Tooltip(message: widget.tooltip!, child: child);
  }
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({
    required this.c,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final SuonaColors c;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 168,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Column(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: c.accentContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 24, color: c.accent),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textTertiary, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
