import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart' show windowManager;

import '../../app/theme/suona_theme.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/hotkeys.dart';
import '../../core/models/media_item.dart';
import '../../core/utils/formatters.dart';
import '../../platform/desktop/desktop_file_actions.dart';
import '../../platform/desktop/hotkey_keymap.dart';
import '../image_editor/image_editor_page.dart';
import 'viewer_transform.dart';

/// 图片查看器（桌面第一版）：缩放、平移、旋转、双击、上一张/下一张。
///
/// 桌面端支持可配置快捷键（图片查看作用域，见 [hotkeyCatalog]）：
/// 上一张/下一张、放大/缩小、适应屏幕、实际大小、旋转、信息栏、编辑、全屏。
class ImageViewerPage extends StatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.hotkeyBindings,
    this.onClose,
    this.onIndexChanged,
    this.onOpenEditor,
    this.onImageDeleted,
    this.onToggleFullscreen,
    this.isFullscreen = false,
    this.hudVisible = true,
    this.autoHideHudInSlideshow = false,
    this.onSlideshowSettingsChanged,
    this.slideshowIntervalSeconds = 3,
    this.slideshowTransition = SlideshowTransition.fade,
    this.imageResolver,
    this.edgeSwipeNavigation = false,
  });

  final List<MediaItem> items;
  final int initialIndex;

  /// 移动端把 `content://` 图片解析为本地可读路径（按需复制缓存）；桌面端为 null。
  final Future<String?> Function(MediaItem item)? imageResolver;

  /// 手机端手势：在图片边缘继续向外水平滑动时切换上一张/下一张。
  /// 图片适应屏幕时任意方向水平滑动都可切换；放大后先平移图片，滑到边缘后再继续滑动才切换。
  final bool edgeSwipeNavigation;

  /// 幻灯片切换间隔（1–10 秒）与切换动画效果（无 / 淡入淡出）。
  final int slideshowIntervalSeconds;
  final SlideshowTransition slideshowTransition;

  /// 生效的快捷键绑定（`effectiveHotkeyBindings(settings.hotkeys.bindings)`）；
  /// 缺省使用默认绑定。移动端不传（无实体键盘）。
  final Map<HotkeyAction, HotkeyChord?>? hotkeyBindings;

  /// 嵌入主窗口内容区时由外层提供的关闭回调；缺省为路由模式（`Navigator.pop`）。
  final VoidCallback? onClose;

  /// 切换图片时通知外层（嵌入模式下外层记录索引，编辑返回后恢复当前图片）。
  final ValueChanged<int>? onIndexChanged;

  /// 点击“编辑”/按 E 时由外层接管（在内容区显示编辑器）；缺省 push 路由。
  final Future<bool> Function(MediaItem item)? onOpenEditor;

  /// 图片被删除后通知外层同步查看器上下文。
  final ValueChanged<MediaItem>? onImageDeleted;

  /// 嵌入桌面外壳时由外壳统一切换全屏（隐藏标题栏/播放栏等 HUD）；缺省用窗口管理器。
  final VoidCallback? onToggleFullscreen;

  /// 外层当前是否处于全屏（嵌入模式下由外壳提供，用于 Esc 优先退出全屏）。
  final bool isFullscreen;

  /// 全屏沉浸时由外层控制：闲置隐藏查看器工具栏/提示，鼠标活动后恢复。
  final bool hudVisible;

  /// 幻灯片自动播放期间隐藏顶部 HUD（手机端用）；用户单击停止放映后恢复显示。
  final bool autoHideHudInSlideshow;

  /// 幻灯片播放中直接调整间隔 / 切换效果时写回设置（立即持久化）。
  final void Function(int seconds, SlideshowTransition transition)?
  onSlideshowSettingsChanged;

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late List<MediaItem> _items;
  int _index = 0;
  String? _notice;
  Timer? _noticeTimer;
  int _loadGeneration = 0;
  ui.Image? _image;
  bool _loading = false;
  String? _error;
  ViewerTransformController? _ctrl;
  int _lastLoggedZoom = 100;
  bool _showInfo = true;
  bool _windowFullscreen = false;
  Map<HotkeyChord, HotkeyAction> _chordActions =
      const <HotkeyChord, HotkeyAction>{};

  double _gestureLastScale = 1.0;
  Offset _doubleTapFocal = Offset.zero;
  int _activePointers = 0;
  Offset? _tapDownPos;
  bool _tapMoved = false;
  // 边缘继续滑动切图：累计被边界钳制的水平/竖直位移，避免斜向拖动误触发。
  static const double _edgeSwipeTriggerDistance = 64.0;
  double _edgeSwipeDx = 0;
  double _edgeSwipeDy = 0;
  bool _edgeSwipeConsumed = false;
  String? _resolvedLocalPath;
  final Map<String, String> _localOverrides = <String, String>{};

  // 幻灯片放映状态
  bool _slideshow = false;
  bool _slideshowControlsVisible = false;
  Timer? _slideshowControlsTimer;
  late int _slideshowIntervalSeconds;
  late SlideshowTransition _slideshowTransition;
  Timer? _slideTimer;
  final Set<ui.Image> _fadingOutImages = <ui.Image>{};
  final Set<Timer> _fadeDisposeTimers = <Timer>{};

  // 缩放平滑过渡
  late final AnimationController _zoomAnim;
  double _zoomFromScale = 1.0;
  double _zoomToScale = 1.0;
  Offset _zoomFromOffset = Offset.zero;
  Offset _zoomToOffset = Offset.zero;

  MediaItem get _current => _items[_index];

  @override
  void initState() {
    super.initState();
    _items = List<MediaItem>.of(widget.items);
    _index = widget.initialIndex.clamp(0, _items.length - 1);
    _slideshowIntervalSeconds = widget.slideshowIntervalSeconds.clamp(1, 10);
    _slideshowTransition = widget.slideshowTransition;
    _zoomAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(_onZoomTick);
    _rebuildChordActions();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切到后台/息屏时停止幻灯片，避免在后台继续解码、复制图片耗电。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _stopSlideshow();
    }
  }

  @override
  void didUpdateWidget(covariant ImageViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.hotkeyBindings, widget.hotkeyBindings)) {
      _rebuildChordActions();
    }
    if (oldWidget.slideshowIntervalSeconds != widget.slideshowIntervalSeconds) {
      _slideshowIntervalSeconds = widget.slideshowIntervalSeconds.clamp(1, 10);
      if (_slideshow) _scheduleSlide();
    }
    if (oldWidget.slideshowTransition != widget.slideshowTransition) {
      _slideshowTransition = widget.slideshowTransition;
    }
    if (!_sameItemList(oldWidget.items, widget.items) &&
        !_sameItemList(_items, widget.items)) {
      _items = List<MediaItem>.of(widget.items);
      if (_items.isNotEmpty) {
        _index = _index.clamp(0, _items.length - 1);
      }
    }
  }

  bool _sameItemList(List<MediaItem> a, List<MediaItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  void _showNotice(String message) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _rebuildChordActions() {
    final bindings = widget.hotkeyBindings ?? defaultHotkeyBindings();
    _chordActions = chordActionsFromBindings(
      bindings,
      scopes: const <HotkeyScope>{HotkeyScope.viewer},
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    if (_windowFullscreen) {
      unawaited(_setWindowFullscreen(false));
    }
    _slideTimer?.cancel();
    _slideshowControlsTimer?.cancel();
    _noticeTimer?.cancel();
    for (final timer in _fadeDisposeTimers) {
      timer.cancel();
    }
    _fadeDisposeTimers.clear();
    for (final image in _fadingOutImages) {
      image.dispose();
    }
    _fadingOutImages.clear();
    _zoomAnim.dispose();
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  // ───────────────────────── 幻灯片 ─────────────────────────

  void _toggleSlideshow() {
    if (_slideshow) {
      _stopSlideshow();
    } else {
      _startSlideshow();
    }
  }

  void _startSlideshow() {
    if (_items.length < 2) return;
    _slideshowControlsTimer?.cancel();
    setState(() {
      _slideshow = true;
      _slideshowControlsVisible = true;
    });
    if (!widget.autoHideHudInSlideshow) {
      _slideshowControlsTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _slideshow) {
          setState(() => _slideshowControlsVisible = false);
        }
      });
    }
    _scheduleSlide();
  }

  void _stopSlideshow() {
    _slideTimer?.cancel();
    _slideTimer = null;
    _slideshowControlsTimer?.cancel();
    _slideshowControlsTimer = null;
    if ((_slideshow || _slideshowControlsVisible) && mounted) {
      setState(() {
        _slideshow = false;
        _slideshowControlsVisible = false;
      });
    }
  }

  void _showSlideshowControls() {
    if (!_slideshow || widget.autoHideHudInSlideshow) return;
    _slideshowControlsTimer?.cancel();
    _slideshowControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _slideshow) {
        setState(() => _slideshowControlsVisible = false);
      }
    });
    if (!_slideshowControlsVisible) {
      setState(() => _slideshowControlsVisible = true);
    }
  }

  void _setSlideshowInterval(int seconds) {
    final next = seconds.clamp(1, 10);
    if (next == _slideshowIntervalSeconds) return;
    setState(() => _slideshowIntervalSeconds = next);
    widget.onSlideshowSettingsChanged?.call(
      _slideshowIntervalSeconds,
      _slideshowTransition,
    );
    if (_slideshow) {
      _scheduleSlide();
      _showSlideshowControls();
    }
  }

  void _setSlideshowTransition(SlideshowTransition transition) {
    if (transition == _slideshowTransition) return;
    setState(() => _slideshowTransition = transition);
    widget.onSlideshowSettingsChanged?.call(
      _slideshowIntervalSeconds,
      _slideshowTransition,
    );
    _showSlideshowControls();
  }

  void _scheduleSlide() {
    _slideTimer?.cancel();
    final seconds = _slideshowIntervalSeconds.clamp(1, 10);
    _slideTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted || !_slideshow) return;
      _goTo((_index + 1) % _items.length);
      _scheduleSlide();
    });
  }

  // ───────────────────────── 缩放平滑动画 ─────────────────────────

  void _onZoomTick() {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    final t = Curves.easeOutCubic.transform(_zoomAnim.value);
    final scale = _zoomFromScale + (_zoomToScale - _zoomFromScale) * t;
    final offset = Offset.lerp(_zoomFromOffset, _zoomToOffset, t)!;
    setState(() {
      ctrl.applyTransform(scale, offset);
      _lastLoggedZoom = ctrl.zoomPercent;
    });
  }

  void _animateTransform(
    ({double scale, Offset offset}) target, {
    Duration duration = const Duration(milliseconds: 180),
  }) {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    if (!mounted) return;
    _zoomAnim.stop();
    _zoomFromScale = ctrl.scale;
    _zoomFromOffset = ctrl.offset;
    _zoomToScale = target.scale;
    _zoomToOffset = target.offset;
    if ((_zoomFromScale - _zoomToScale).abs() < 1e-6 &&
        (_zoomFromOffset - _zoomToOffset).distance < 1e-3) {
      ctrl.applyTransform(target.scale, target.offset);
      setState(() => _lastLoggedZoom = ctrl.zoomPercent);
      return;
    }
    _zoomAnim.duration = duration;
    _zoomAnim.forward(from: 0);
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted) return false;
    // 有弹窗等后续路由时让出按键（例如编辑器 / 对话框）。
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final kb = HardwareKeyboard.instance;
    final noMods =
        !kb.isControlPressed &&
        !kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed;
    // 标准全屏快捷键：F11、Alt+Enter。
    if ((event.logicalKey == LogicalKeyboardKey.f11 && noMods) ||
        (event.logicalKey == LogicalKeyboardKey.enter &&
            kb.isAltPressed &&
            !kb.isControlPressed &&
            !kb.isShiftPressed &&
            !kb.isMetaPressed)) {
      unawaited(_toggleFullscreen());
      return true;
    }
    // F5：开始 / 停止幻灯片放映（固定标准键，不占用可配置快捷键）。
    if (event.logicalKey == LogicalKeyboardKey.f5 && noMods) {
      _toggleSlideshow();
      return true;
    }
    // 图片查看器专属：Delete 移到回收站；Ctrl+C 复制图片（文件 + 图像内容）。
    if (event.logicalKey == LogicalKeyboardKey.delete && noMods) {
      unawaited(_deleteCurrentImage());
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyC &&
        kb.isControlPressed &&
        !kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed) {
      unawaited(_copyCurrentImage());
      return true;
    }
    final token = hotkeyTokenForLogicalKey(event.logicalKey);
    if (token == null) return false;
    final chord = HotkeyChord(
      token,
      ctrl: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
    final action = _chordActions[chord];
    if (action == null) {
      // Esc：全屏时先退出全屏（幻灯片同时停止）；否则停止幻灯片或关闭查看器。
      if (chord.key == 'Escape' &&
          !chord.ctrl &&
          !chord.shift &&
          !chord.alt &&
          !chord.meta) {
        final fullscreen = widget.onToggleFullscreen != null
            ? widget.isFullscreen
            : _windowFullscreen;
        if (fullscreen) {
          if (_slideshow) _stopSlideshow();
          unawaited(_toggleFullscreen());
        } else if (_slideshow) {
          _stopSlideshow();
        } else {
          _close();
        }
        return true;
      }
      return false;
    }
    switch (action) {
      case HotkeyAction.prevImage:
        if (_index > 0) _go(-1);
      case HotkeyAction.nextImage:
        if (_index < _items.length - 1) _go(1);
      case HotkeyAction.zoomIn:
        if (_image != null) _zoom(1.25, Offset.zero);
      case HotkeyAction.zoomOut:
        if (_image != null) _zoom(1 / 1.25, Offset.zero);
      case HotkeyAction.zoomFit:
        if (_image != null) _fit();
      case HotkeyAction.zoomActual:
        if (_image != null) _actualSize();
      case HotkeyAction.rotateImage:
        if (_image != null) _rotate(1);
      case HotkeyAction.imageInfo:
        setState(() => _showInfo = !_showInfo);
      case HotkeyAction.editImage:
        if (_image != null && !_loading) unawaited(_openEditor());
      case HotkeyAction.viewerFullscreen:
        unawaited(_toggleFullscreen());
      default:
        return false;
    }
    return true;
  }

  Future<void> _setWindowFullscreen(bool value) async {
    try {
      await windowManager.setFullScreen(value);
    } catch (_) {
      // 非桌面平台/测试环境没有窗口插件。
    }
  }

  Future<void> _toggleFullscreen() async {
    final delegate = widget.onToggleFullscreen;
    if (delegate != null) {
      delegate();
      return;
    }
    final next = !_windowFullscreen;
    await _setWindowFullscreen(next);
    if (mounted) setState(() => _windowFullscreen = next);
  }

  void _close() {
    final cb = widget.onClose;
    if (cb != null) {
      cb();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openEditor() async {
    _stopSlideshow();
    final current = _current;
    final localPath = _resolvedLocalPath;
    final editItem = !current.uri.startsWith('file://') && localPath != null
        ? MediaItem.fromSource(
            localPath,
            id: current.id,
            fileName: current.fileName,
            type: MediaType.image,
            title: current.title,
            sizeBytes: current.sizeBytes,
          )
        : current;
    final embedded = widget.onOpenEditor;
    if (embedded != null) {
      final overwritten = await embedded(editItem);
      if (!mounted) return;
      if (overwritten) {
        if (editItem.uri != current.uri) {
          _localOverrides[current.id] = editItem.uri;
        }
        _load();
      }
      return;
    }
    final overwritten = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => ImageEditorPage(
              item: editItem,
              hotkeyBindings: widget.hotkeyBindings,
            ),
          ),
        );
    if (!mounted) return;
    if (overwritten == true) {
      if (editItem.uri != current.uri) {
        _localOverrides[current.id] = editItem.uri;
      }
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _zoomAnim.stop();
    setState(() {
      _loading = true;
      _error = null;
    });
    String? path;
    try {
      final item = _current;
      path = _localOverrides[item.id];
      if (path == null) {
        if (item.uri.startsWith('file://')) {
          path = filePathFromMediaUri(item.uri) ?? item.uri;
        } else if (widget.imageResolver != null) {
          path = await widget.imageResolver!(item);
        }
      }
      if (!mounted || generation != _loadGeneration) return;
      if (path == null || path.isEmpty) {
        throw '无法访问图片文件';
      }
      final bytes = await File(path).readAsBytes();
      if (!mounted || generation != _loadGeneration) return;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      if (!mounted || generation != _loadGeneration) {
        img.dispose();
        return;
      }
      final old = _image;
      final fading =
          _slideshow && _slideshowTransition == SlideshowTransition.fade;
      setState(() {
        _image = img;
        _resolvedLocalPath = path;
        _loading = false;
        _error = null;
        _ctrl = ViewerTransformController(
          viewport: _ctrl?.viewport ?? const Size(1, 1),
          imageSize: Size(img.width.toDouble(), img.height.toDouble()),
        );
        _lastLoggedZoom = 100;
      });
      if (old != null) {
        if (fading) {
          // 淡入淡出期间旧图仍需参与绘制：延迟释放，避免 AnimatedSwitcher 引用已 dispose 的 ui.Image。
          _fadingOutImages.add(old);
          late final Timer timer;
          timer = Timer(const Duration(milliseconds: 520), () {
            _fadeDisposeTimers.remove(timer);
            if (_fadingOutImages.remove(old)) old.dispose();
          });
          _fadeDisposeTimers.add(timer);
        } else {
          old.dispose();
        }
      }
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '无法打开图片：$e';
      });
    }
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _items.length) return;
    _goTo(next);
    if (_slideshow) _scheduleSlide();
  }

  void _goTo(int next) {
    if (next == _index) return;
    setState(() => _index = next);
    widget.onIndexChanged?.call(next);
    _load();
  }

  /// 单指拖动：先正常平移图片，超出图片边界的部分作为“继续向外滑动”的累计量，
  /// 达到阈值后切换上一张/下一张（仅在启用 edgeSwipeNavigation 的手机端生效）。
  void _panWithEdgeSwipe(ViewerTransformController ctrl, Offset delta) {
    final raw = ctrl.offset + delta;
    final clamped = ctrl.clampOffset(raw);
    final excess = raw - clamped;
    ctrl.panBy(delta);
    if (!widget.edgeSwipeNavigation || _edgeSwipeConsumed) return;
    if (excess.dx.abs() < 0.01) {
      _edgeSwipeDx = 0;
      _edgeSwipeDy = 0;
      return;
    }
    if (_edgeSwipeDx != 0 && (_edgeSwipeDx > 0) != (excess.dx > 0)) {
      _edgeSwipeDx = 0;
      _edgeSwipeDy = 0;
    }
    _edgeSwipeDx += excess.dx;
    _edgeSwipeDy += excess.dy;
    if (_edgeSwipeDx.abs() < _edgeSwipeTriggerDistance) return;
    // 主要是竖直方向拖动时不切图，避免在边缘上下拖动误触发。
    if (_edgeSwipeDx.abs() < _edgeSwipeDy.abs() * 1.25) return;
    final goPrevious = _edgeSwipeDx > 0;
    _edgeSwipeConsumed = true;
    _edgeSwipeDx = 0;
    _edgeSwipeDy = 0;
    _go(goPrevious ? -1 : 1);
  }

  void _zoom(double factor, Offset focalFromCenter) {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    _animateTransform(ctrl.zoomTarget(factor, focalFromCenter));
  }

  void _rotate(int steps) {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    _zoomAnim.stop();
    setState(() {
      ctrl.rotate(steps);
      _lastLoggedZoom = ctrl.zoomPercent;
    });
  }

  void _fit() {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    _animateTransform(ctrl.fitTarget);
  }

  void _actualSize() {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    _animateTransform(ctrl.actualSizeTarget);
  }

  String? _currentLocalPath() {
    final item = _current;
    final fromUri = filePathFromMediaUri(item.uri);
    if (fromUri != null) return fromUri;
    return _resolvedLocalPath;
  }

  Future<void> _deleteCurrentImage() async {
    if (_items.isEmpty) return;
    final item = _current;
    if (item.type != MediaType.image) return;
    if (!Platform.isWindows) {
      _showNotice('仅 Windows 支持移到回收站');
      return;
    }
    final path = _currentLocalPath();
    if (path == null || path.isEmpty) {
      _showNotice('无法定位图片文件');
      return;
    }
    final ok = await DesktopFileActions.recycleFile(path);
    if (!mounted) return;
    if (!ok) {
      _showNotice('移到回收站失败');
      return;
    }
    final removedIndex = _index;
    final nextItems = List<MediaItem>.of(_items)..removeAt(removedIndex);
    widget.onImageDeleted?.call(item);
    if (!mounted) return;
    if (nextItems.isEmpty) {
      _showNotice('已移到回收站');
      _close();
      return;
    }
    var nextIndex = removedIndex;
    if (nextIndex >= nextItems.length) nextIndex = nextItems.length - 1;
    setState(() {
      _items
        ..clear()
        ..addAll(nextItems);
      _index = nextIndex;
    });
    widget.onIndexChanged?.call(nextIndex);
    _showNotice('已移到回收站');
    await _load();
  }

  Future<void> _copyCurrentImage() async {
    if (_items.isEmpty) return;
    if (!Platform.isWindows) {
      _showNotice('仅 Windows 支持复制图片');
      return;
    }
    final path = _currentLocalPath();
    if (path == null || path.isEmpty) {
      _showNotice('无法定位图片文件');
      return;
    }
    if (!File(path).existsSync()) {
      _showNotice('图片文件不存在');
      return;
    }
    final ok = await DesktopFileActions.copyImageFile(path);
    if (!mounted) return;
    _showNotice(ok ? '已复制图片（可粘贴文件或图像）' : '复制图片失败');
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.dark; // 查看器始终使用深色画布
    // 深色主题包裹，避免移动端系统浅色主题下 Material 按钮/弹窗与深色画布对比度不足。
    return Theme(
      data: buildSuonaTheme(Brightness.dark),
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0D0C),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = Size(constraints.maxWidth, constraints.maxHeight);
            final ctrl = _ctrl;
            if (ctrl != null) {
              if (ctrl.viewport != viewport) {
                ctrl.setViewport(viewport);
              }
            }
            final center = Offset(viewport.width / 2, viewport.height / 2);
            return Listener(
              behavior: HitTestBehavior.translucent,
              onPointerHover: (_) => _showSlideshowControls(),
              onPointerMove: (_) => _showSlideshowControls(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 画布
                  if (_image != null && ctrl != null)
                    _wrapSlideTransition(_buildInteractiveCanvas(ctrl, center))
                  else if (_loading)
                    const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  else if (_error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.broken_image_rounded,
                              color: c.danger,
                              size: 42,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  // 顶部工具条（宽屏单行；窄屏分两行，工具按钮可横向滑动）
                  if (widget.hudVisible &&
                      !(widget.autoHideHudInSlideshow && _slideshow))
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Builder(
                        builder: (context) {
                          final narrow = constraints.maxWidth < 720;
                          final backBtn = _toolButton(
                            c,
                            Icons.arrow_back_rounded,
                            '关闭',
                            () => _close(),
                          );
                          final titleBlock = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _current.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_showInfo) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '${_index + 1} / ${_items.length}  ·  '
                                  '${_image == null ? '…' : '${_image!.width}×${_image!.height}'}  ·  '
                                  '${formatBytes(_current.sizeBytes)}  ·  ${_lastLoggedZoom}%',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ],
                          );
                          final prevBtn = _toolButton(
                            c,
                            Icons.chevron_left_rounded,
                            '上一张',
                            _index > 0 ? () => _go(-1) : null,
                            large: true,
                          );
                          final nextBtn = _toolButton(
                            c,
                            Icons.chevron_right_rounded,
                            '下一张',
                            _index < _items.length - 1 ? () => _go(1) : null,
                            large: true,
                          );
                          final zoomOutBtn = _toolButton(
                            c,
                            Icons.zoom_out_rounded,
                            '缩小',
                            _image == null
                                ? null
                                : () => _zoom(1 / 1.25, Offset.zero),
                          );
                          final fitBtn = _toolButton(
                            c,
                            Icons.fit_screen_rounded,
                            '适应屏幕',
                            _image == null ? null : _fit,
                          );
                          final zoomInBtn = _toolButton(
                            c,
                            Icons.zoom_in_rounded,
                            '放大',
                            _image == null
                                ? null
                                : () => _zoom(1.25, Offset.zero),
                          );
                          final rotateCwBtn = _toolButton(
                            c,
                            Icons.rotate_90_degrees_cw_rounded,
                            '顺时针旋转 90°',
                            _image == null ? null : () => _rotate(1),
                          );
                          final rotateCcwBtn = _toolButton(
                            c,
                            Icons.rotate_90_degrees_ccw_rounded,
                            '逆时针旋转 90°',
                            _image == null ? null : () => _rotate(-1),
                          );
                          final slideshowBtn = _toolButton(
                            c,
                            Icons.slideshow_rounded,
                            _slideshow ? '停止幻灯片 (Esc)' : '幻灯片放映 (F5)',
                            _items.length < 2 ? null : _toggleSlideshow,
                            active: _slideshow,
                          );
                          final editBtn = OutlinedButton.icon(
                            onPressed: _image == null || _loading
                                ? null
                                : () => unawaited(_openEditor()),
                            icon: const Icon(Icons.tune_rounded, size: 16),
                            label: const Text('编辑'),
                          );
                          return Container(
                            padding: EdgeInsets.only(
                              top: MediaQuery.paddingOf(context).top + 8,
                              left: 12,
                              right: 12,
                              bottom: 10,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.72),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                            child: narrow
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        children: [
                                          backBtn,
                                          const SizedBox(width: 8),
                                          Expanded(child: titleBlock),
                                          const SizedBox(width: 8),
                                          editBtn,
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      SizedBox(
                                        height: 44,
                                        child: ListView(
                                          scrollDirection: Axis.horizontal,
                                          children: [
                                            prevBtn,
                                            nextBtn,
                                            const SizedBox(width: 6),
                                            slideshowBtn,
                                            zoomOutBtn,
                                            fitBtn,
                                            zoomInBtn,
                                            rotateCwBtn,
                                            rotateCcwBtn,
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      backBtn,
                                      const SizedBox(width: 8),
                                      Expanded(child: titleBlock),
                                      prevBtn,
                                      nextBtn,
                                      const SizedBox(width: 6),
                                      slideshowBtn,
                                      zoomOutBtn,
                                      fitBtn,
                                      zoomInBtn,
                                      rotateCwBtn,
                                      rotateCcwBtn,
                                      const SizedBox(width: 6),
                                      editBtn,
                                    ],
                                  ),
                          );
                        },
                      ),
                    ),
                  // 幻灯片播放中：底部居中直接调整间隔与切换效果。
                  if (_slideshow &&
                      widget.hudVisible &&
                      _slideshowControlsVisible)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Center(child: _buildSlideshowControls(c)),
                    )
                  // 普通查看模式底部提示。
                  else if (widget.hudVisible && !_slideshow)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Center(
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              constraints.maxWidth < 720
                                  ? (widget.edgeSwipeNavigation
                                        ? '双指缩放 · 双击适应/200% · 滑到边缘继续滑切图'
                                        : '双指缩放 · 双击 适应/200% · 拖动平移 · 上方按钮旋转/编辑')
                                  : '滚轮缩放 · 双击 适应/200% · 拖拽平移 · 顶部按钮切换/旋转 · F5 幻灯片',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_notice != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 48,
                      child: Center(
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xE61D2421),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: Text(
                              _notice!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSlideshowControls(SuonaColors c) {
    Widget transitionChip(String label, SlideshowTransition value) {
      final selected = _slideshowTransition == value;
      return InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => _setSlideshowTransition(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? c.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? c.accent : Colors.white.withValues(alpha: 0.22),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? c.onAccent : Colors.white70,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );
    }

    Widget stepButton({
      required IconData icon,
      required String tooltip,
      required bool enabled,
      required VoidCallback onTap,
    }) {
      return IconButton(
        tooltip: tooltip,
        onPressed: enabled ? onTap : null,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 28, height: 28),
        iconSize: 18,
        icon: Icon(icon, color: enabled ? Colors.white : Colors.white24),
      );
    }

    return Material(
      key: const ValueKey<String>('slideshow-controls'),
      color: const Color(0xCC151A18),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.slideshow_rounded,
              size: 16,
              color: Colors.white70,
            ),
            const SizedBox(width: 4),
            stepButton(
              icon: Icons.remove_rounded,
              tooltip: '缩短幻灯片间隔',
              enabled: _slideshowIntervalSeconds > 1,
              onTap: () => _setSlideshowInterval(_slideshowIntervalSeconds - 1),
            ),
            SizedBox(
              width: 38,
              child: Text(
                '${_slideshowIntervalSeconds} 秒',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
            stepButton(
              icon: Icons.add_rounded,
              tooltip: '增加幻灯片间隔',
              enabled: _slideshowIntervalSeconds < 10,
              onTap: () => _setSlideshowInterval(_slideshowIntervalSeconds + 1),
            ),
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: Colors.white.withValues(alpha: 0.14),
            ),
            transitionChip('无', SlideshowTransition.none),
            const SizedBox(width: 6),
            transitionChip('淡入淡出', SlideshowTransition.fade),
          ],
        ),
      ),
    );
  }

  Widget _buildInteractiveCanvas(
    ViewerTransformController ctrl,
    Offset center,
  ) {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          final focal = event.localPosition - center;
          _zoom(event.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12, focal);
        }
      },
      // 幻灯片放映时单击画面：停止放映并停留在当前图片，恢复查看模式。
      // 用原始指针事件判断“单指轻点”，不依赖手势竞技场，也不会被双击/缩放手势抢占。
      onPointerDown: (event) {
        _activePointers++;
        if (_activePointers == 1) {
          _tapDownPos = event.localPosition;
          _tapMoved = false;
        } else {
          _tapMoved = true;
        }
      },
      onPointerMove: (event) {
        final down = _tapDownPos;
        if (down != null && (event.localPosition - down).distance > 12) {
          _tapMoved = true;
        }
      },
      onPointerUp: (event) {
        _activePointers = (_activePointers - 1).clamp(0, 20);
        if (_activePointers == 0) {
          final tap = !_tapMoved && _slideshow;
          _tapDownPos = null;
          _tapMoved = false;
          if (tap) _stopSlideshow();
        }
      },
      onPointerCancel: (event) {
        _activePointers = (_activePointers - 1).clamp(0, 20);
        if (_activePointers == 0) {
          _tapDownPos = null;
          _tapMoved = false;
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown: (d) => _doubleTapFocal = d.localPosition - center,
        onDoubleTap: () {
          final ctrlNow = _ctrl;
          if (ctrlNow == null) return;
          _animateTransform(ctrlNow.doubleTapTarget(_doubleTapFocal));
        },
        onScaleStart: (details) {
          _zoomAnim.stop();
          _gestureLastScale = 1.0;
          _edgeSwipeDx = 0;
          _edgeSwipeDy = 0;
          _edgeSwipeConsumed = false;
        },
        onScaleUpdate: (details) {
          final ctrlNow = _ctrl;
          if (ctrlNow == null) return;
          if (details.pointerCount >= 2) {
            _edgeSwipeDx = 0;
            _edgeSwipeDy = 0;
            final factor = details.scale / _gestureLastScale;
            _gestureLastScale = details.scale;
            if (factor.isFinite && factor > 0 && (factor - 1).abs() > 0.001) {
              setState(() {
                ctrlNow.zoomAt(factor, details.localFocalPoint - center);
                _lastLoggedZoom = ctrlNow.zoomPercent;
              });
            }
          } else {
            final delta = details.focalPointDelta;
            if (delta != Offset.zero) {
              _panWithEdgeSwipe(ctrlNow, delta);
              setState(() {});
            }
          }
        },
        child: _buildImage(ctrl),
      ),
    );
  }

  Widget _wrapSlideTransition(Widget canvas) {
    if (!_slideshow ||
        _slideshowTransition != SlideshowTransition.fade ||
        _image == null) {
      return canvas;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      reverseDuration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: <Widget>[...previous, if (current != null) current],
      ),
      child: KeyedSubtree(
        key: ValueKey<int>(identityHashCode(_image)),
        child: canvas,
      ),
    );
  }

  Widget _buildImage(ViewerTransformController ctrl) {
    final img = _image!;
    final view = ctrl.viewport;
    final d = ctrl.displaySize;
    final s = ctrl.scale;
    final w = d.width * s;
    final h = d.height * s;
    final left = view.width / 2 + ctrl.offset.dx - w / 2;
    final top = view.height / 2 + ctrl.offset.dy - h / 2;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: left,
          top: top,
          width: w,
          height: h,
          child: RotatedBox(
            quarterTurns: ctrl.quarterTurns,
            child: RawImage(
              image: img,
              width: img.width * s,
              height: img.height * s,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ],
    );
  }

  Widget _toolButton(
    SuonaColors c,
    IconData icon,
    String tooltip,
    VoidCallback? onTap, {
    bool large = false,
    bool active = false,
  }) {
    final size = large ? 40.0 : 36.0;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active
              ? c.accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                icon,
                size: large ? 24 : 19,
                color: onTap == null
                    ? Colors.white24
                    : (active ? c.accent : Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
