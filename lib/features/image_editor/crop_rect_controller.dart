import 'dart:ui' show Offset, Rect;

enum CropHandle { topLeft, topRight, bottomLeft, bottomRight, move }

/// 裁剪框控制器：全部在归一化坐标（0..1，原点左上）中运算。
///
/// - 固定比例时用“像素宽高比”描述（例如 16:9），内部换算到归一化宽高比：
///   `normRatio = pixelAspect / imageAspect`；
/// - 拖动角点时对角固定；拖动内部时整体平移；
/// - 所有结果始终位于 [0,1] 内，宽高不小于 [minNormalizedSize]（尽可能满足）。
class CropRectController {
  CropRectController({
    required this.imageWidth,
    required this.imageHeight,
    Rect? initialRect,
    double? aspectRatio,
    this.minNormalizedSize = 0.04,
  }) : _aspect = aspectRatio,
       _rect = _normalizeRect(initialRect ?? const Rect.fromLTRB(0, 0, 1, 1)) {
    if (_aspect != null) {
      _rect = _largestFitted(_normRatioFor(_aspect!), center: _rect.center);
    } else {
      _rect = _clampRectSizeAndBounds(_rect);
    }
  }

  final int imageWidth;
  final int imageHeight;

  /// 归一化最小边长（宽与高各自的下限）。
  final double minNormalizedSize;

  double? _aspect;
  Rect _rect;
  CropHandle? _activeHandle;

  double get imageAspect => imageHeight <= 0 ? 1.0 : imageWidth / imageHeight;

  /// 当前像素宽高比。
  double? get aspectRatio => _aspect;

  /// 归一化宽高比（width / height）。
  double? get normRatio => _aspect == null ? null : _normRatioFor(_aspect!);

  Rect get rect => _rect;

  CropHandle? get activeHandle => _activeHandle;

  double _normRatioFor(double pixelAspect) => pixelAspect / imageAspect;

  /// 切换像素宽高比；为 null 表示自由比例（保持当前裁剪框）。
  /// 选择比例后围绕当前中心初始化为最大可容纳矩形。
  void setAspectRatio(double? pixelAspect) {
    _aspect = pixelAspect;
    if (pixelAspect == null) return;
    _rect = _largestFitted(_normRatioFor(pixelAspect), center: _rect.center);
  }

  /// 重置为整图（自由）或按当前比例的最大居中矩形（比例视图）。
  void reset() {
    if (_aspect == null) {
      _rect = const Rect.fromLTRB(0, 0, 1, 1);
    } else {
      _rect = _largestFitted(
        _normRatioFor(_aspect!),
        center: const Offset(0.5, 0.5),
      );
    }
  }

  void beginDrag(CropHandle handle) {
    _activeHandle = handle;
  }

  void endDrag() {
    _activeHandle = null;
  }

  /// 增量拖动（归一化坐标增量）。
  void drag(CropHandle handle, Offset delta) {
    final r = _rect;
    if (!delta.dx.isFinite || !delta.dy.isFinite) return;
    if (handle == CropHandle.move) {
      final dx = delta.dx.clamp(-r.left, 1.0 - r.right);
      final dy = delta.dy.clamp(-r.top, 1.0 - r.bottom);
      _rect = r.shift(Offset(dx.toDouble(), dy.toDouble()));
      return;
    }

    final ratio = normRatio;
    if (ratio == null) {
      _dragFree(handle, delta);
    } else {
      _dragWithRatio(handle, delta, ratio);
    }
  }

  void _dragFree(CropHandle handle, Offset delta) {
    final r = _rect;
    var left = r.left, top = r.top, right = r.right, bottom = r.bottom;
    const eps = 1e-9;
    switch (handle) {
      case CropHandle.topLeft:
        left = (left + delta.dx).clamp(0.0, right - minNormalizedSize + eps);
        top = (top + delta.dy).clamp(0.0, bottom - minNormalizedSize + eps);
      case CropHandle.topRight:
        right = (right + delta.dx).clamp(left + minNormalizedSize - eps, 1.0);
        top = (top + delta.dy).clamp(0.0, bottom - minNormalizedSize + eps);
      case CropHandle.bottomLeft:
        left = (left + delta.dx).clamp(0.0, right - minNormalizedSize + eps);
        bottom = (bottom + delta.dy).clamp(top + minNormalizedSize - eps, 1.0);
      case CropHandle.bottomRight:
        right = (right + delta.dx).clamp(left + minNormalizedSize - eps, 1.0);
        bottom = (bottom + delta.dy).clamp(top + minNormalizedSize - eps, 1.0);
      case CropHandle.move:
        break;
    }
    _rect = _normalizeRect(Rect.fromLTRB(left, top, right, bottom));
  }

  void _dragWithRatio(CropHandle handle, Offset delta, double ratio) {
    final r = _rect;
    // 固定角（对角）坐标。
    final anchorX =
        (handle == CropHandle.topLeft || handle == CropHandle.bottomLeft)
        ? r.right
        : r.left;
    final anchorY =
        (handle == CropHandle.topLeft || handle == CropHandle.topRight)
        ? r.bottom
        : r.top;
    final extendsLeft =
        handle == CropHandle.topLeft || handle == CropHandle.bottomLeft;
    final extendsUp =
        handle == CropHandle.topLeft || handle == CropHandle.topRight;

    final maxW = extendsLeft ? anchorX : 1.0 - anchorX;
    final maxH = extendsUp ? anchorY : 1.0 - anchorY;

    var rawW = extendsLeft
        ? (anchorX - (r.left + delta.dx))
        : ((r.right + delta.dx) - anchorX);
    var rawH = extendsUp
        ? (anchorY - (r.top + delta.dy))
        : ((r.bottom + delta.dy) - anchorY);
    rawW = rawW.clamp(0.0, double.infinity);
    rawH = rawH.clamp(0.0, double.infinity);

    // 以指针矩形为界，保持比例。
    double w, h;
    if (rawW / ratio >= rawH) {
      w = rawW;
      h = rawW / ratio;
    } else {
      h = rawH;
      w = rawH * ratio;
    }

    final maxWByBounds = [maxW, maxH * ratio].reduce((a, b) => a < b ? a : b);
    final minW = minNormalizedSize * (ratio > 1 ? ratio : 1.0);
    // 如果图像非常小/比例极极端导致最小与最大冲突，以边界为上。
    final lowerW = minW <= maxWByBounds ? minW : maxWByBounds;
    w = w.clamp(lowerW, maxWByBounds);
    h = w / ratio;
    if (h > maxH) {
      h = maxH;
      w = h * ratio;
    }
    if (w < lowerW) {
      w = lowerW;
      h = w / ratio;
    }

    final left = extendsLeft ? anchorX - w : anchorX;
    final top = extendsUp ? anchorY - h : anchorY;
    _rect = _normalizeRect(Rect.fromLTRB(left, top, left + w, top + h));
  }

  Rect _largestFitted(double ratio, {required Offset center}) {
    // 最大可放入 [0,1]² 的 ratio 矩形。
    double w = 1.0;
    double h = w / ratio;
    if (h > 1.0) {
      h = 1.0;
      w = h * ratio;
    }
    w = w.clamp(0.0, 1.0);
    h = h.clamp(0.0, 1.0);
    final left = (center.dx - w / 2).clamp(0.0, 1.0 - w);
    final top = (center.dy - h / 2).clamp(0.0, 1.0 - h);
    return _normalizeRect(Rect.fromLTWH(left, top, w, h));
  }

  static Rect _normalizeRect(Rect r) {
    final left = r.left.clamp(0.0, 1.0).toDouble();
    final right = r.right.clamp(0.0, 1.0).toDouble();
    final top = r.top.clamp(0.0, 1.0).toDouble();
    final bottom = r.bottom.clamp(0.0, 1.0).toDouble();
    return Rect.fromLTRB(
      left,
      top,
      right < left ? left : right,
      bottom < top ? top : bottom,
    );
  }

  Rect _clampRectSizeAndBounds(Rect r) {
    final min = minNormalizedSize.clamp(0.0, 1.0).toDouble();
    var width = r.width.clamp(min, 1.0).toDouble();
    var height = r.height.clamp(min, 1.0).toDouble();
    var left = r.left.clamp(0.0, 1.0 - width).toDouble();
    var top = r.top.clamp(0.0, 1.0 - height).toDouble();
    // 若原矩形靠右/下越界，优先保留中心并推回界内。
    return _normalizeRect(Rect.fromLTWH(left, top, width, height));
  }
}
