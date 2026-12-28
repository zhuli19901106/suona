import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// 图片查看器的缩放/平移/旋转纯逻辑控制器。
///
/// 坐标约定：
/// - [scale] 为“屏幕逻辑像素 / 图片像素”；
/// - [offset] 为图片中心相对视口中心的偏移（屏幕逻辑像素）；
/// - [quarterTurns] 为顺时针 90° 的次数（0..3）；奇数时显示宽高互换。
class ViewerTransformController {
  ViewerTransformController({required Size viewport, required Size imageSize})
    : _viewport = viewport,
      _imageSize = imageSize {
    _fitScale = _computeFitScale();
    _scale = _fitScale;
    _offset = Offset.zero;
    _quarterTurns = 0;
  }

  Size _viewport;
  Size _imageSize;
  int _quarterTurns = 0;
  late double _fitScale;
  late double _scale;
  Offset _offset = Offset.zero;

  Size get viewport => _viewport;
  Size get imageSize => _imageSize;
  int get quarterTurns => _quarterTurns;
  double get scale => _scale;
  Offset get offset => _offset;
  double get fitScale => _fitScale;

  /// 相对“适应屏幕”的缩放百分比（适应=100%）。
  int get zoomPercent =>
      _fitScale <= 0 ? 100 : (_scale / _fitScale * 100).round();

  /// 相对实际大小（1 图片像素 = 1 逻辑像素）的百分比。
  int get actualSizePercent => (_scale * 100).round();

  double get _minScale => math.min(_fitScale * 0.25, 1.0);
  double get _maxScale => math.max(_fitScale * 8.0, 1.0);

  /// 当前缩放比例下，水平方向可平移的最大偏移（已居中为 0；无法放大超出视口时为 0）。
  double get maxHorizontalOffset {
    final scaledW = displaySize.width * _scale;
    if (scaledW <= _viewport.width) return 0.0;
    return (scaledW - _viewport.width) / 2.0;
  }

  /// 旋转后用于布局的显示尺寸（未乘 scale）。
  Size get displaySize => _quarterTurns.isOdd
      ? Size(_imageSize.height, _imageSize.width)
      : _imageSize;

  double _computeFitScale() {
    final d = displaySize;
    if (d.width <= 0 ||
        d.height <= 0 ||
        _viewport.width <= 0 ||
        _viewport.height <= 0) {
      return 1.0;
    }
    return math.min(_viewport.width / d.width, _viewport.height / d.height);
  }

  Offset clampOffset(Offset candidate, {double? scale}) {
    final s = scale ?? _scale;
    final d = displaySize;
    final scaledW = d.width * s;
    final scaledH = d.height * s;
    final vw = _viewport.width;
    final vh = _viewport.height;
    double clampAxis(double value, double content, double view) {
      if (content <= view) return 0.0;
      final max = (content - view) / 2.0;
      return value.clamp(-max, max).toDouble();
    }

    return Offset(
      clampAxis(candidate.dx, scaledW, vw),
      clampAxis(candidate.dy, scaledH, vh),
    );
  }

  /// 设置新图片（重置方向、适应屏幕）。
  void setImage(Size imageSize) {
    _imageSize = imageSize;
    _quarterTurns = 0;
    _fitScale = _computeFitScale();
    _scale = _fitScale;
    _offset = Offset.zero;
  }

  /// 视口尺寸变化（窗口缩放/横竖屏）：保持相对适应倍数与相对偏移。
  void setViewport(Size viewport) {
    if (viewport == _viewport) return;
    final oldFit = _fitScale;
    _viewport = viewport;
    _fitScale = _computeFitScale();
    final relative = oldFit <= 0 ? 1.0 : _scale / oldFit;
    _scale = (_fitScale * relative).clamp(_minScale, _maxScale).toDouble();
    final ratio = oldFit <= 0 ? 1.0 : _fitScale / oldFit;
    _offset = clampOffset(_offset * ratio);
  }

  /// 恢复“适应屏幕”的目标变换（供平滑动画使用）。
  ({double scale, Offset offset}) get fitTarget {
    _fitScale = _computeFitScale();
    return (scale: _fitScale, offset: Offset.zero);
  }

  /// 恢复“适应屏幕”。
  void fit() {
    final t = fitTarget;
    applyTransform(t.scale, t.offset);
  }

  /// 实际大小（1 图片像素 : 1 逻辑像素），受最小/最大缩放约束；保持中心。
  ({double scale, Offset offset}) get actualSizeTarget {
    _fitScale = _computeFitScale();
    final s = 1.0.clamp(_minScale, _maxScale).toDouble();
    return (scale: s, offset: clampOffset(Offset.zero, scale: s));
  }

  /// 实际大小（1 图片像素 : 1 逻辑像素），受最小/最大缩放约束；保持中心。
  void actualSize() {
    final t = actualSizeTarget;
    applyTransform(t.scale, t.offset);
  }

  /// 以 [focal]（相对视口中心的偏移）为不动点缩放 [factor] 倍的目标变换。
  ({double scale, Offset offset}) zoomTarget(double factor, Offset focal) {
    if (!factor.isFinite || factor <= 0) {
      return (scale: _scale, offset: _offset);
    }
    final newScale = (_scale * factor).clamp(_minScale, _maxScale).toDouble();
    if (newScale == _scale) return (scale: _scale, offset: _offset);
    final ratio = newScale / _scale;
    final newOffset = focal - (focal - _offset) * ratio;
    return (scale: newScale, offset: clampOffset(newOffset, scale: newScale));
  }

  /// 以 [focal]（相对视口中心的偏移）为不动点缩放 [factor] 倍。
  void zoomAt(double factor, Offset focal) {
    final t = zoomTarget(factor, focal);
    applyTransform(t.scale, t.offset);
  }

  /// 直接应用一个已计算好的缩放/偏移（动画插帧用），偏移会被约束在可视范围内。
  void applyTransform(double scale, Offset offset) {
    if (!scale.isFinite || scale <= 0) return;
    _scale = scale.clamp(_minScale, _maxScale).toDouble();
    _offset = clampOffset(offset, scale: _scale);
  }

  void panBy(Offset delta) {
    _offset = clampOffset(_offset + delta);
  }

  /// 旋转 90° 的整数倍（正数顺时针，负数逆时针），旋转后重新适应屏幕。
  void rotate(int steps) {
    final next = (_quarterTurns + steps) % 4;
    _quarterTurns = next < 0 ? next + 4 : next;
    _fitScale = _computeFitScale();
    _scale = _fitScale;
    _offset = Offset.zero;
  }

  /// 双击：已放大（> 适应×1.05）则回到适应；否则以 [focal] 为中心放大到 2× 适应。
  ({double scale, Offset offset}) doubleTapTarget(Offset focal) {
    if (_scale > _fitScale * 1.05) {
      return fitTarget;
    }
    final target = (_fitScale * 2.0).clamp(_minScale, _maxScale).toDouble();
    if (target <= _scale) return (scale: _scale, offset: _offset);
    final ratio = target / _scale;
    final newOffset = clampOffset(
      focal - (focal - _offset) * ratio,
      scale: target,
    );
    return (scale: target, offset: newOffset);
  }

  /// 双击：已放大（> 适应×1.05）则回到适应；否则以 [focal] 为中心放大到 2× 适应。
  void toggleDoubleTap(Offset focal) {
    final t = doubleTapTarget(focal);
    applyTransform(t.scale, t.offset);
  }

  /// 把图片上某点（图片坐标系，未旋转的原始像素）映射到视口坐标（左上为原点）。
  Offset imagePointToViewport(Offset imagePoint) {
    // 以图片中心为原点，按旋转次数换算到显示方向坐标。
    var dx = imagePoint.dx - _imageSize.width / 2.0;
    var dy = imagePoint.dy - _imageSize.height / 2.0;
    switch (_quarterTurns) {
      case 1:
        final nx = -dy;
        final ny = dx;
        dx = nx;
        dy = ny;
      case 2:
        dx = -dx;
        dy = -dy;
      case 3:
        final nx = dy;
        final ny = -dx;
        dx = nx;
        dy = ny;
    }
    final viewCenter = Offset(_viewport.width / 2.0, _viewport.height / 2.0);
    return viewCenter + _offset + Offset(dx, dy) * _scale;
  }

  /// 把视口点（左上为原点）映射回原始图片像素坐标（用于调试/测试/点击定位）。
  Offset viewportPointToImage(Offset viewportPoint) {
    final viewCenter = Offset(_viewport.width / 2.0, _viewport.height / 2.0);
    final p = (viewportPoint - viewCenter - _offset) / _scale;
    var dx = p.dx;
    var dy = p.dy;
    switch (_quarterTurns) {
      case 1:
        final nx = dy;
        final ny = -dx;
        dx = nx;
        dy = ny;
      case 2:
        dx = -dx;
        dy = -dy;
      case 3:
        final nx = -dy;
        final ny = dx;
        dx = nx;
        dy = ny;
    }
    // 注意：旋转后的坐标是相对“显示尺寸中心”；中心点本身不变。
    return Offset(dx + _imageSize.width / 2.0, dy + _imageSize.height / 2.0);
  }
}
