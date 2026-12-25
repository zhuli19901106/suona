import 'dart:ui' show Rect;

import 'package:image/image.dart' as img;

/// 非破坏式几何操作；按顺序作用在图像上。
sealed class GeometryOp {
  const GeometryOp();
}

class RotateOp extends GeometryOp {
  const RotateOp({required this.clockwise});

  final bool clockwise;

  Map<String, dynamic> toJson() => {'type': 'rotate', 'clockwise': clockwise};

  @override
  bool operator ==(Object other) =>
      other is RotateOp && other.clockwise == clockwise;

  @override
  int get hashCode => Object.hash('rotate', clockwise);
}

class FlipOp extends GeometryOp {
  const FlipOp({required this.horizontal});

  final bool horizontal;

  Map<String, dynamic> toJson() => {'type': 'flip', 'horizontal': horizontal};

  @override
  bool operator ==(Object other) =>
      other is FlipOp && other.horizontal == horizontal;

  @override
  int get hashCode => Object.hash('flip', horizontal);
}

class CropOp extends GeometryOp {
  const CropOp(this.rect);

  /// 归一化坐标（0..1），相对于“执行到此操作时”的图像方向。
  final Rect rect;

  Map<String, dynamic> toJson() => {
    'type': 'crop',
    'left': rect.left,
    'top': rect.top,
    'right': rect.right,
    'bottom': rect.bottom,
  };

  @override
  bool operator ==(Object other) => other is CropOp && other.rect == rect;

  @override
  int get hashCode => Object.hash('crop', rect);
}

GeometryOp? geometryOpFromJson(Map<String, dynamic>? json) {
  if (json == null) return null;
  switch (json['type']) {
    case 'rotate':
      return RotateOp(clockwise: json['clockwise'] == true);
    case 'flip':
      return FlipOp(horizontal: json['horizontal'] == true);
    case 'crop':
      final l = (json['left'] as num?)?.toDouble() ?? 0;
      final t = (json['top'] as num?)?.toDouble() ?? 0;
      final r = (json['right'] as num?)?.toDouble() ?? 1;
      final b = (json['bottom'] as num?)?.toDouble() ?? 1;
      return CropOp(Rect.fromLTRB(l, t, r, b));
    default:
      return null;
  }
}

class ImageDimensions {
  const ImageDimensions(this.width, this.height);

  final int width;
  final int height;

  int get pixels => width * height;

  @override
  bool operator ==(Object other) =>
      other is ImageDimensions &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

/// 原始图像上某次裁剪操作对应的像素矩形（预览与导出必须共用这一函数）。
({int x, int y, int width, int height}) resolveCropPixels(
  int imageWidth,
  int imageHeight,
  Rect normalized,
) {
  double c(double v) => v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0.0;
  final l = c(normalized.left);
  final t = c(normalized.top);
  final r = c(normalized.right);
  final b = c(normalized.bottom);
  final leftPx = (l * imageWidth).round().clamp(0, imageWidth - 1);
  var rightPx = (r * imageWidth).round().clamp(0, imageWidth);
  final topPx = (t * imageHeight).round().clamp(0, imageHeight - 1);
  var bottomPx = (b * imageHeight).round().clamp(0, imageHeight);
  if (rightPx <= leftPx) rightPx = (leftPx + 1).clamp(1, imageWidth);
  if (bottomPx <= topPx) bottomPx = (topPx + 1).clamp(1, imageHeight);
  return (
    x: leftPx,
    y: topPx,
    width: rightPx - leftPx,
    height: bottomPx - topPx,
  );
}

ImageDimensions computeOutputDimensions(
  int width,
  int height,
  Iterable<GeometryOp> ops,
) {
  var w = width;
  var h = height;
  for (final op in ops) {
    switch (op) {
      case RotateOp():
        final tmp = w;
        w = h;
        h = tmp;
      case FlipOp():
        break;
      case CropOp():
        final px = resolveCropPixels(w, h, op.rect);
        w = px.width;
        h = px.height;
    }
  }
  return ImageDimensions(w, h);
}

/// 应用一次几何操作（返回新图像，不修改输入）。
img.Image applyGeometryOp(img.Image source, GeometryOp op) {
  switch (op) {
    case RotateOp(:final clockwise):
      return img.copyRotate(source, angle: clockwise ? 90 : -90);
    case FlipOp(:final horizontal):
      // package:image 的 flipHorizontal/flipVertical 会原地修改输入图像，
      // 这里先拷贝，保证所有 GeometryOp 都不修改传入的 source。
      final copy = img.Image.from(source);
      return horizontal ? img.flipHorizontal(copy) : img.flipVertical(copy);
    case CropOp(:final rect):
      final px = resolveCropPixels(source.width, source.height, rect);
      return img.copyCrop(
        source,
        x: px.x,
        y: px.y,
        width: px.width,
        height: px.height,
      );
  }
}

img.Image applyGeometryOps(img.Image source, Iterable<GeometryOp> ops) {
  var current = source;
  for (final op in ops) {
    current = applyGeometryOp(current, op);
  }
  return current;
}

/// 给预览/导出使用的纯像素拷贝，去除动画帧与调色板，统一为 4 通道 RGBA 风格（image 包内部顺序为 RGBA）。
img.Image normalizeRaster(img.Image source) {
  final frame = source.numFrames > 1 ? source.frames.first : source;
  final copy = img.Image.from(frame);
  return copy.convert(numChannels: 4);
}
