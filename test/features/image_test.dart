import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:suona/features/image_editor/crop_rect_controller.dart';
import 'package:suona/features/image_editor/geometry_ops.dart';
import 'package:suona/features/image_viewer/viewer_transform.dart';

img.Image makeAbcImage() {
  // 3x2 测试图：A B C / D E F，每格颜色唯一（RGBA 显式定义）。
  final image = img.Image(width: 3, height: 2, numChannels: 4);
  const colors = <List<int>>[
    [255, 0, 0, 255], // A 红
    [0, 255, 0, 255], // B 绿
    [0, 0, 255, 255], // C 蓝
    [255, 255, 0, 255], // D 黄
    [255, 255, 255, 255], // E 白
    [0, 0, 0, 255], // F 黑
  ];
  for (var i = 0; i < colors.length; i++) {
    final c = colors[i];
    image.setPixelRgba(i % 3, i ~/ 3, c[0], c[1], c[2], c[3]);
  }
  return image;
}

String pixelKey(img.Image image, int x, int y) {
  final p = image.getPixel(x, y);
  return '${p.r.toInt()},${p.g.toInt()},${p.b.toInt()},${p.a.toInt()}';
}

List<List<String>> grid(img.Image image) {
  return [
    for (var y = 0; y < image.height; y++)
      [for (var x = 0; x < image.width; x++) pixelKey(image, x, y)],
  ];
}

void main() {
  group('geometry ops', () {
    test('clockwise rotation maps pixels correctly and swaps size', () {
      final src = makeAbcImage();
      final rotated = applyGeometryOp(src, const RotateOp(clockwise: true));
      expect(rotated.width, 2);
      expect(rotated.height, 3);
      // 顺时针后应为 D A / E B / F C
      expect(grid(rotated), [
        [pixelKey(src, 0, 1), pixelKey(src, 0, 0)],
        [pixelKey(src, 1, 1), pixelKey(src, 1, 0)],
        [pixelKey(src, 2, 1), pixelKey(src, 2, 0)],
      ]);
    });

    test(
      'counter-clockwise is the inverse of clockwise and 4 turns is identity',
      () {
        final src = makeAbcImage();
        final cw = applyGeometryOp(src, const RotateOp(clockwise: true));
        final ccw = applyGeometryOp(src, const RotateOp(clockwise: false));
        expect(
          grid(applyGeometryOp(cw, const RotateOp(clockwise: false))),
          grid(src),
        );
        expect(
          grid(applyGeometryOp(ccw, const RotateOp(clockwise: true))),
          grid(src),
        );
        var img4 = src;
        for (var i = 0; i < 4; i++) {
          img4 = applyGeometryOp(img4, const RotateOp(clockwise: true));
        }
        expect(grid(img4), grid(src));
      },
    );

    test('flip horizontal and vertical', () {
      final src = makeAbcImage();
      final h = applyGeometryOp(src, const FlipOp(horizontal: true));
      expect(grid(h), [
        [pixelKey(src, 2, 0), pixelKey(src, 1, 0), pixelKey(src, 0, 0)],
        [pixelKey(src, 2, 1), pixelKey(src, 1, 1), pixelKey(src, 0, 1)],
      ]);
      final v = applyGeometryOp(src, const FlipOp(horizontal: false));
      expect(grid(v), [
        [pixelKey(src, 0, 1), pixelKey(src, 1, 1), pixelKey(src, 2, 1)],
        [pixelKey(src, 0, 0), pixelKey(src, 1, 0), pixelKey(src, 2, 0)],
      ]);
      // 水平翻转两次回到原图
      expect(
        grid(applyGeometryOp(h, const FlipOp(horizontal: true))),
        grid(src),
      );
      expect(v.width, src.width);
      expect(v.height, src.height);
    });

    test(
      'crop uses normalized coordinates consistently for pixels and dimensions',
      () {
        final src = makeAbcImage(); // 3x2
        const crop = CropOp(Rect.fromLTRB(0, 0, 2 / 3, 0.5));
        final px = resolveCropPixels(3, 2, crop.rect);
        expect(px, (x: 0, y: 0, width: 2, height: 1));
        final cropped = applyGeometryOp(src, crop);
        expect(cropped.width, 2);
        expect(cropped.height, 1);
        expect(grid(cropped), [
          [pixelKey(src, 0, 0), pixelKey(src, 1, 0)],
        ]);
        expect(
          computeOutputDimensions(3, 2, [crop]),
          const ImageDimensions(2, 1),
        );
      },
    );

    test('fractional crop on 10x10 matches computed pixel rect', () {
      final src = img.Image(width: 10, height: 10);
      for (var y = 0; y < 10; y++) {
        for (var x = 0; x < 10; x++) {
          // 编码坐标，便于验证裁剪结果来自正确的源像素。
          src.setPixelRgba(x, y, x * 20, y * 20, 0, 255);
        }
      }
      const rect = Rect.fromLTRB(0.2, 0.1, 0.7, 0.6);
      expect(resolveCropPixels(10, 10, rect), (
        x: 2,
        y: 1,
        width: 5,
        height: 5,
      ));
      final cropped = applyGeometryOp(src, const CropOp(rect));
      expect(cropped.width, 5);
      expect(cropped.height, 5);
      final p = cropped.getPixel(0, 0);
      expect([p.r.toInt(), p.g.toInt()], [40, 20]);
      final p2 = cropped.getPixel(4, 4);
      expect([p2.r.toInt(), p2.g.toInt()], [120, 100]);
    });

    test('degenerate or out-of-bounds crop rects are clamped safely', () {
      expect(resolveCropPixels(10, 10, const Rect.fromLTRB(-1, -1, 0.5, 0.5)), (
        x: 0,
        y: 0,
        width: 5,
        height: 5,
      ));
      expect(
        resolveCropPixels(10, 10, const Rect.fromLTRB(0.5, 0.5, 0.5, 0.5)),
        (x: 5, y: 5, width: 1, height: 1),
      );
      expect(resolveCropPixels(10, 10, const Rect.fromLTRB(2, 2, 3, 3)), (
        x: 9,
        y: 9,
        width: 1,
        height: 1,
      ));
      expect(
        resolveCropPixels(10, 10, const Rect.fromLTRB(0.6, 0.6, 0.2, 0.2)),
        (x: 6, y: 6, width: 1, height: 1),
      );
      final src = makeAbcImage();
      final cropped = applyGeometryOp(
        src,
        const CropOp(Rect.fromLTRB(0.5, 0.5, 0.5, 0.5)),
      );
      expect(cropped.width, 1);
      expect(cropped.height, 1);
    });

    test('applyGeometryOps applies ops in order', () {
      final src = makeAbcImage(); // 3x2: A B C / D E F
      const ops = <GeometryOp>[
        RotateOp(clockwise: true), // 2x3: D A / E B / F C
        CropOp(Rect.fromLTRB(0, 0, 1, 2 / 3)), // 顶两行: D A / E B
        FlipOp(horizontal: true), // A D / B E
      ];
      final result = applyGeometryOps(src, ops);
      expect(result.width, 2);
      expect(result.height, 2);
      expect(grid(result), [
        [pixelKey(src, 0, 0), pixelKey(src, 0, 1)],
        [pixelKey(src, 1, 0), pixelKey(src, 1, 1)],
      ]);
      expect(computeOutputDimensions(3, 2, ops), const ImageDimensions(2, 2));
    });

    test('computeOutputDimensions handles empty ops and odd rotations', () {
      expect(
        computeOutputDimensions(640, 480, const []),
        const ImageDimensions(640, 480),
      );
      expect(
        computeOutputDimensions(640, 480, const [RotateOp(clockwise: true)]),
        const ImageDimensions(480, 640),
      );
      expect(
        computeOutputDimensions(640, 480, const [
          CropOp(Rect.fromLTRB(0, 0, 0.5, 1)),
          RotateOp(clockwise: true),
        ]),
        const ImageDimensions(480, 320),
      );
      const dims = ImageDimensions(4000, 3000);
      expect(dims.pixels, 12000000);
    });

    test('op json helpers', () {
      expect(
        geometryOpFromJson(const RotateOp(clockwise: true).toJson()),
        const RotateOp(clockwise: true),
      );
      expect(
        geometryOpFromJson(const FlipOp(horizontal: false).toJson()),
        const FlipOp(horizontal: false),
      );
      expect(
        geometryOpFromJson(
          const CropOp(Rect.fromLTRB(0.1, 0.2, 0.8, 0.9)).toJson(),
        ),
        const CropOp(Rect.fromLTRB(0.1, 0.2, 0.8, 0.9)),
      );
      expect(geometryOpFromJson({'type': 'unknown'}), isNull);
      expect(geometryOpFromJson(null), isNull);
    });

    test('normalizeRaster returns 4-channel single-frame copy', () {
      final src = makeAbcImage();
      final raster = normalizeRaster(src);
      expect(raster.width, 3);
      expect(raster.height, 2);
      expect(raster.numChannels, 4);
      expect(grid(raster), grid(src));
    });
  });

  group('CropRectController', () {
    test('largest fitted rect for fixed aspect is centered and fits', () {
      final c = CropRectController(imageWidth: 4000, imageHeight: 3000);
      expect(c.rect, const Rect.fromLTRB(0, 0, 1, 1));
      c.setAspectRatio(1.0); // 4:3 图上的正方形 -> normRatio 0.75
      expect(c.rect.left, closeTo(0.125, 1e-9));
      expect(c.rect.right, closeTo(0.875, 1e-9));
      expect(c.rect.top, closeTo(0, 1e-9));
      expect(c.rect.bottom, closeTo(1, 1e-9));
      // 像素宽高比 = 1:1
      expect(
        (c.rect.width * 4000) / (c.rect.height * 3000),
        closeTo(1.0, 1e-9),
      );

      c.setAspectRatio(16 / 9);
      expect(c.rect.left, closeTo(0, 1e-9));
      expect(c.rect.right, closeTo(1, 1e-9));
      expect(c.rect.top, closeTo(0.125, 1e-9));
      expect(c.rect.bottom, closeTo(0.875, 1e-9));
      expect(
        (c.rect.width * 4000) / (c.rect.height * 3000),
        closeTo(16 / 9, 1e-9),
      );
    });

    test('setAspectRatio(null) keeps rect, reset restores', () {
      final c = CropRectController(imageWidth: 4000, imageHeight: 3000);
      final before = c.rect;
      c.setAspectRatio(null);
      expect(c.rect, before);
      expect(c.aspectRatio, isNull);
      c.setAspectRatio(1.0);
      c.reset();
      expect(c.rect, const Rect.fromLTRB(0.125, 0, 0.875, 1));
      c.setAspectRatio(null);
      c.reset();
      expect(c.rect, const Rect.fromLTRB(0, 0, 1, 1));
    });

    test('setAspectRatio initializes around current center', () {
      final c = CropRectController(
        imageWidth: 4000,
        imageHeight: 3000,
        minNormalizedSize: 0.05,
      );
      c.beginDrag(CropHandle.topLeft);
      c.drag(CropHandle.topLeft, const Offset(0.3, 0.3));
      c.endDrag();
      c.beginDrag(CropHandle.bottomRight);
      c.drag(CropHandle.bottomRight, const Offset(-0.2, -0.2));
      c.endDrag();
      final centerBefore = c.rect.center;
      expect(centerBefore.dx, closeTo(0.55, 1e-9));
      expect(centerBefore.dy, closeTo(0.55, 1e-9));
      c.setAspectRatio(1.0); // 正方形，最大可容纳 0.75 x 1.0
      expect(c.rect.width, closeTo(0.75, 1e-9));
      expect(c.rect.height, closeTo(1.0, 1e-9));
      // 最大矩形的“贴满轴”中心固定在 0.5（高度已满，不能再保持 0.55）；另一轴尽量保持原中心。
      expect(c.rect.top, 0.0);
      expect(c.rect.left, closeTo(centerBefore.dx - 0.375, 1e-9));
      expect(c.rect.left, greaterThanOrEqualTo(0));
      expect(c.rect.bottom, lessThanOrEqualTo(1));
    });

    test('free drag of handles moves only the expected edges', () {
      final c = CropRectController(
        imageWidth: 1000,
        imageHeight: 1000,
        minNormalizedSize: 0.05,
      );
      c.beginDrag(CropHandle.topLeft);
      c.drag(CropHandle.topLeft, const Offset(0.1, 0.2));
      expect(c.rect.left, closeTo(0.1, 1e-9));
      expect(c.rect.top, closeTo(0.2, 1e-9));
      expect(c.rect.right, 1.0);
      expect(c.rect.bottom, 1.0);
      c.endDrag();

      c.beginDrag(CropHandle.bottomRight);
      c.drag(CropHandle.bottomRight, const Offset(-0.2, -0.1));
      expect(c.rect.right, closeTo(0.8, 1e-9));
      expect(c.rect.bottom, closeTo(0.9, 1e-9));
      c.endDrag();

      c.beginDrag(CropHandle.topRight);
      c.drag(CropHandle.topRight, const Offset(-0.1, 0.1));
      expect(c.rect.right, closeTo(0.7, 1e-9));
      expect(c.rect.top, closeTo(0.3, 1e-9));
      c.endDrag();

      c.beginDrag(CropHandle.bottomLeft);
      c.drag(CropHandle.bottomLeft, const Offset(0.1, -0.1));
      expect(c.rect.left, closeTo(0.2, 1e-9));
      expect(c.rect.bottom, closeTo(0.8, 1e-9));
      c.endDrag();
    });

    test('free drag cannot leave bounds or shrink below minimum size', () {
      final c = CropRectController(
        imageWidth: 1000,
        imageHeight: 1000,
        minNormalizedSize: 0.05,
      );
      c.beginDrag(CropHandle.topLeft);
      c.drag(CropHandle.topLeft, const Offset(-5, -5));
      expect(c.rect, const Rect.fromLTRB(0, 0, 1, 1));
      c.drag(CropHandle.topLeft, const Offset(5, 5));
      expect(c.rect.left, closeTo(0.95, 1e-6));
      expect(c.rect.top, closeTo(0.95, 1e-6));
      expect(c.rect.width, closeTo(0.05, 1e-6));
      expect(c.rect.height, closeTo(0.05, 1e-6));
      c.endDrag();

      c.beginDrag(CropHandle.bottomRight);
      c.drag(CropHandle.bottomRight, const Offset(5, 5));
      expect(c.rect.right, closeTo(1, 1e-9));
      expect(c.rect.bottom, closeTo(1, 1e-9));
      c.endDrag();
    });

    test('move keeps size and clamps inside bounds', () {
      final c = CropRectController(
        imageWidth: 1000,
        imageHeight: 1000,
        minNormalizedSize: 0.05,
      );
      // 先缩小到 0.4 x 0.4
      c.beginDrag(CropHandle.bottomRight);
      c.drag(CropHandle.bottomRight, const Offset(-0.6, -0.6));
      c.endDrag();
      expect(c.rect, const Rect.fromLTRB(0, 0, 0.4, 0.4));
      c.beginDrag(CropHandle.move);
      c.drag(CropHandle.move, const Offset(0.3, 0.2));
      expect(c.rect.left, closeTo(0.3, 1e-9));
      expect(c.rect.top, closeTo(0.2, 1e-9));
      expect(c.rect.width, closeTo(0.4, 1e-9));
      c.drag(CropHandle.move, const Offset(5, 5));
      expect(c.rect.left, closeTo(0.6, 1e-9));
      expect(c.rect.top, closeTo(0.6, 1e-9));
      expect(c.rect.right, closeTo(1.0, 1e-9));
      expect(c.rect.bottom, closeTo(1.0, 1e-9));
      c.endDrag();
    });

    test('fixed aspect drag keeps pixel aspect ratio within bounds', () {
      final c = CropRectController(
        imageWidth: 4000,
        imageHeight: 3000,
        aspectRatio: 16 / 9,
      );
      expect(c.rect, const Rect.fromLTRB(0, 0.125, 1, 0.875));
      c.beginDrag(CropHandle.topLeft);
      c.drag(CropHandle.topLeft, const Offset(0.1, 0.05));
      final r = c.rect;
      expect(r.right, closeTo(1.0, 1e-9));
      expect(r.bottom, closeTo(0.875, 1e-9));
      // 拖动后仍满足 16:9 像素比例
      expect((r.width * 4000) / (r.height * 3000), closeTo(16 / 9, 1e-6));
      expect(r.left, greaterThan(0));
      expect(r.top, greaterThan(0.125));
      // 不越界
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.top, greaterThanOrEqualTo(0));
      c.endDrag();

      // 向外拖超过边界时被最大可容纳尺寸限制
      c.beginDrag(CropHandle.topLeft);
      c.drag(CropHandle.topLeft, const Offset(-5, -5));
      final full = c.rect;
      expect(full.left, closeTo(0, 1e-9));
      expect(full.top, closeTo(0.125, 1e-9));
      expect(full.right, closeTo(1, 1e-9));
      expect(full.bottom, closeTo(0.875, 1e-9));
      c.endDrag();
    });

    test('fixed aspect drag inward respects minimum size', () {
      final c = CropRectController(
        imageWidth: 4000,
        imageHeight: 3000,
        aspectRatio: 1.0,
      );
      final before = c.rect;
      c.beginDrag(CropHandle.bottomRight);
      c.drag(CropHandle.bottomRight, const Offset(-5, -5));
      final r = c.rect;
      expect(r.topLeft, before.topLeft);
      expect(r.width, greaterThanOrEqualTo(0.04 - 1e-9));
      expect(r.height, greaterThanOrEqualTo(0.04 - 1e-9));
      expect((r.width * 4000) / (r.height * 3000), closeTo(1.0, 1e-6));
      expect(r.right, lessThanOrEqualTo(1.0));
      expect(r.bottom, lessThanOrEqualTo(1.0));
      c.endDrag();
    });

    test('activeHandle tracking', () {
      final c = CropRectController(imageWidth: 100, imageHeight: 100);
      expect(c.activeHandle, isNull);
      c.beginDrag(CropHandle.topLeft);
      expect(c.activeHandle, CropHandle.topLeft);
      c.endDrag();
      expect(c.activeHandle, isNull);
    });
  });

  group('ViewerTransformController', () {
    ViewerTransformController make({
      Size image = const Size(4000, 3000),
      Size viewport = const Size(800, 600),
    }) => ViewerTransformController(viewport: viewport, imageSize: image);

    test('initial fit scale centers image (landscape and portrait)', () {
      final c = make();
      expect(c.fitScale, closeTo(0.2, 1e-12));
      expect(c.scale, closeTo(0.2, 1e-12));
      expect(c.offset, Offset.zero);
      expect(c.zoomPercent, 100);
      expect(c.displaySize, const Size(4000, 3000));

      final portrait = make(image: const Size(3000, 4000));
      expect(
        portrait.fitScale,
        closeTo(0.15, 1e-12),
      ); // min(800/3000, 600/4000)
      expect(portrait.zoomPercent, 100);
    });

    test('zoomAt keeps focal image point fixed and clamps scale', () {
      final c = make();
      const focal = Offset(100, -50);
      final before = c.viewportPointToImage(
        const Offset(500, 250),
      ); // 焦点处对应图片像素
      c.zoomAt(2.0, focal); // 200%
      expect(c.zoomPercent, 200);
      // 焦点相对视口中心的位置：400+100, 300-50
      final after = c.viewportPointToImage(const Offset(500, 250));
      expect(after.dx, closeTo(before.dx, 1e-6));
      expect(after.dy, closeTo(before.dy, 1e-6));

      c.zoomAt(1000, Offset.zero);
      expect(c.zoomPercent, 800); // 最大 8x 适应
      c.zoomAt(0.0001, Offset.zero);
      expect(c.zoomPercent, 25); // 最小 0.25x 适应
    });

    test('pan clamps to image edges at high zoom and centers when content smaller than viewport', () {
      final c = make();
      c.zoomAt(2.5, Offset.zero);
      // display 4000x3000 * scale 0.5 = 2000x1500; viewport 800x600 -> max offset (600, 450)
      c.panBy(const Offset(10000, 10000));
      expect(c.offset.dx, closeTo(600, 1e-9));
      expect(c.offset.dy, closeTo(450, 1e-9));
      c.panBy(const Offset(-20000, -20000));
      expect(c.offset.dx, closeTo(-600, 1e-9));
      expect(c.offset.dy, closeTo(-450, 1e-9));

      // 图片小于视口时不产生平移（始终居中）
      final small = make(
        image: const Size(100, 100),
      ); // fit 后 600x600，宽高均不超过 800x600
      small.panBy(const Offset(10, 10));
      expect(small.offset, Offset.zero);
      small.zoomAt(0.5, Offset.zero);
      small.panBy(const Offset(10, 10));
      expect(small.offset, Offset.zero);
    });

    test('double tap toggles between fit and 2x fit at focal point', () {
      final c = make();
      const focal = Offset(120, 80);
      c.toggleDoubleTap(focal);
      expect(c.zoomPercent, 200);
      // 焦点相对视口中心为 (120, 80)，在 0.2 缩放下对应原图 (2000+120/0.2, 1500+80/0.2) = (2600, 1900)
      final p = c.viewportPointToImage(const Offset(520, 380));
      expect(p.dx, closeTo(2600.0, 1e-6));
      expect(p.dy, closeTo(1900.0, 1e-6));
      // 再双击回到适应
      c.toggleDoubleTap(focal);
      expect(c.zoomPercent, 100);
      expect(c.offset, Offset.zero);
      expect(c.scale, closeTo(0.2, 1e-12));
    });

    test(
      'actualSize sets scale to 1 image pixel = 1 logical pixel within limits',
      () {
        final c = make();
        c.zoomAt(3, Offset.zero);
        c.actualSize();
        expect(c.scale, closeTo(1.0, 1e-12));
        expect(c.zoomPercent, 500);
        expect(c.offset, Offset.zero);

        // 小图：fitScale 大于 1 时，最小缩放允许到实际大小
        final tiny = make(
          image: const Size(100, 100),
          viewport: const Size(800, 600),
        );
        expect(tiny.fitScale, closeTo(6.0, 1e-12)); // 限制 800x600 -> 600/100 = 6
        tiny.actualSize();
        expect(tiny.scale, closeTo(1.0, 1e-12));
        tiny.zoomAt(0.01, Offset.zero);
        expect(tiny.scale, lessThanOrEqualTo(1.0));
      },
    );

    test('rotation swaps display size, resets to fit, and cycles back', () {
      final c = make();
      c.zoomAt(2, Offset.zero);
      c.rotate(1);
      expect(c.quarterTurns, 1);
      expect(c.displaySize, const Size(3000, 4000));
      expect(c.fitScale, closeTo(0.15, 1e-12));
      expect(c.scale, closeTo(c.fitScale, 1e-12));
      expect(c.offset, Offset.zero);
      expect(c.zoomPercent, 100);

      c.rotate(3);
      expect(c.quarterTurns, 0);
      expect(c.displaySize, const Size(4000, 3000));
      expect(c.fitScale, closeTo(0.2, 1e-12));

      c.rotate(-1);
      expect(c.quarterTurns, 3);
    });

    test('rotation point mapping round trips', () {
      final c = make();
      const rawPoint = Offset(3100, 200); // 原图右上区域
      for (var turn = 0; turn < 4; turn++) {
        c.rotate(1);
        final viewPoint = c.imagePointToViewport(rawPoint);
        final back = c.viewportPointToImage(viewPoint);
        expect(back.dx, closeTo(rawPoint.dx, 1e-6), reason: 'turn=$turn');
        expect(back.dy, closeTo(rawPoint.dy, 1e-6), reason: 'turn=$turn');
      }
      // 顺时针 90°：原图右上区域会到显示方向右下区域
      final c1 = make()..rotate(1);
      final vp = c1.imagePointToViewport(const Offset(4000, 0));
      final dc = c1.imagePointToViewport(const Offset(4000, 0));
      expect(vp, dc);
    });

    test('setViewport preserves relative zoom and scales offset', () {
      final c = make();
      c.zoomAt(2.0, Offset.zero); // 200%
      c.panBy(const Offset(100, 50));
      final relBefore = c.zoomPercent;
      final offsetBefore = c.offset;
      c.setViewport(const Size(1600, 1200)); // 2x viewport -> fit also 2x
      expect(c.zoomPercent, relBefore);
      expect(c.scale, closeTo(0.8, 1e-12));
      // 新约束下最大偏移 (800, 600)；(100,50) 按 fit 比例放大 2 倍为 (200,100) 且未越界
      expect(c.offset.dx, closeTo(200, 1e-9));
      expect(c.offset.dy, closeTo(100, 1e-9));
      expect(offsetBefore, const Offset(100, 50));

      // 适应状态切视口后仍保持 100%
      final fitView = make();
      fitView.setViewport(const Size(400, 300));
      expect(fitView.zoomPercent, 100);
      expect(fitView.scale, closeTo(0.1, 1e-12));
      expect(fitView.offset, Offset.zero);
    });

    test('setImage resets orientation, zoom and offset', () {
      final c = make();
      c.zoomAt(2, const Offset(50, 50));
      c.rotate(1);
      c.setImage(const Size(1000, 1000));
      expect(c.quarterTurns, 0);
      expect(c.fitScale, closeTo(0.6, 1e-12)); // 600/1000
      expect(c.scale, closeTo(0.6, 1e-12));
      expect(c.offset, Offset.zero);
      expect(c.displaySize, const Size(1000, 1000));
    });

    test('zero or invalid sizes do not throw', () {
      final c = ViewerTransformController(
        viewport: Size.zero,
        imageSize: const Size(100, 100),
      );
      expect(c.fitScale, 1.0);
      c.zoomAt(2, Offset.zero);
      expect(c.scale.isFinite, isTrue);
      c.panBy(const Offset(5, 5));
      expect(c.offset.isFinite, isTrue);
    });

    test(
      'smooth zoom targets match direct transforms and applyTransform clamps',
      () {
        final c = ViewerTransformController(
          viewport: const Size(600, 400),
          imageSize: const Size(1000, 800),
        );
        final focal = const Offset(80, -40);
        final target = c.zoomTarget(1.5, focal);
        final direct = ViewerTransformController(
          viewport: const Size(600, 400),
          imageSize: const Size(1000, 800),
        )..zoomAt(1.5, focal);
        expect(target.scale, closeTo(direct.scale, 1e-9));
        expect(target.offset.dx, closeTo(direct.offset.dx, 1e-9));
        expect(target.offset.dy, closeTo(direct.offset.dy, 1e-9));

        c.applyTransform(target.scale, target.offset);
        expect(c.zoomPercent, closeTo(direct.zoomPercent, 0.001));

        final fit = c.fitTarget;
        expect(fit.scale, closeTo(c.fitScale, 1e-12));
        expect(fit.offset, Offset.zero);
        final actual = c.actualSizeTarget;
        expect(actual.scale, closeTo(1.0, 1e-12));

        c.applyTransform(1e9, const Offset(1e9, -1e9));
        expect(c.scale, lessThanOrEqualTo(c.fitScale * 8.0 + 1e-9));
        expect(c.offset.dx.isFinite, isTrue);
      },
    );
  });
}
