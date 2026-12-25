import 'dart:io';
import 'dart:ui' show Color, Rect, Size;

import 'package:screen_retriever/legacy.dart' show ScreenRetriever;
import 'package:window_manager/legacy.dart';

/// 桌面窗口生命周期封装（Windows / macOS / Linux）。
class DesktopWindowService {
  static bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static const Size initialSize = Size(1280, 800);
  static const Size minimumSize = Size(960, 600);

  /// 初始化主窗口。[bounds] 为上次退出时保存的窗口位置（需已在设置中开启“记住窗口位置与大小”），
  /// [maximized] 为是否恢复最大化状态。恢复前会把位置/尺寸夹到主显示器的可见区域内。
  Future<void> init({Rect? bounds, bool maximized = false}) async {
    if (!isDesktop) return;
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: initialSize,
      minimumSize: minimumSize,
      center: true,
      backgroundColor: Color(0xFF0E1211),
      title: 'Suona',
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: false,
      skipTaskbar: false,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (bounds != null) {
        try {
          final safe = await _clampBounds(bounds);
          await windowManager.setBounds(safe);
        } catch (_) {}
      }
      await windowManager.show();
      await windowManager.focus();
      if (maximized) {
        try {
          await windowManager.maximize();
        } catch (_) {}
      }
    });
  }

  Future<Rect> _clampBounds(Rect b) async {
    var width = b.width.clamp(320.0, 20000.0).toDouble();
    var height = b.height.clamp(240.0, 20000.0).toDouble();
    var left = b.left;
    var top = b.top;
    try {
      final display = await ScreenRetriever.instance.getPrimaryDisplay();
      final pos = display.visiblePosition;
      final size = display.visibleSize ?? display.size;
      if (pos != null && size.width > 0 && size.height > 0) {
        width = width.clamp(320.0, size.width).toDouble();
        height = height.clamp(240.0, size.height).toDouble();
        left = left.clamp(pos.dx, pos.dx + size.width - width).toDouble();
        top = top.clamp(pos.dy, pos.dy + size.height - height).toDouble();
      }
    } catch (_) {
      // 取不到显示器信息时按原样恢复（窗口管理器仍会约束在可见范围）
    }
    return Rect.fromLTWH(left, top, width, height);
  }

  /// 退出前采集当前窗口位置/大小/最大化状态；全屏时不采集（保留上次普通窗口状态）。
  Future<({Rect bounds, bool maximized})?> captureBounds() async {
    if (!isDesktop) return null;
    try {
      if (await windowManager.isFullScreen()) return null;
      final bounds = await windowManager.getBounds();
      if (bounds.width < 200 || bounds.height < 150) return null;
      final maximized = await windowManager.isMaximized();
      return (bounds: bounds, maximized: maximized);
    } catch (_) {
      return null;
    }
  }

  Future<void> toggleMaximize() async {
    if (!isDesktop) return;
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  Future<void> minimize() async {
    if (isDesktop) await windowManager.minimize();
  }

  Future<void> startDragging() async {
    if (isDesktop) await windowManager.startDragging();
  }

  Future<void> close() async {
    if (isDesktop) await windowManager.close();
  }

  Future<void> setAlwaysOnTop(bool value) async {
    if (isDesktop) await windowManager.setAlwaysOnTop(value);
  }

  Future<bool> toggleFullScreen() async {
    if (!isDesktop) return false;
    final current = await windowManager.isFullScreen();
    final next = !current;
    await windowManager.setFullScreen(next);
    return next;
  }
}
