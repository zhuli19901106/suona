import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:suona/features/image_editor/color_matrix.dart';
import 'package:suona/features/image_editor/geometry_ops.dart';
import 'package:suona/features/image_editor/image_editor_page.dart';

Uint8List makePng(int w, int h) {
  final image = img.Image(width: w, height: h, numChannels: 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgba(
        x,
        y,
        (x * 255 ~/ (w - 1)),
        (y * 255 ~/ (h - 1)),
        128,
        255,
      );
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('image editor export pipeline', () {
    test('applies geometry, color filter and encodes JPEG', () async {
      final original = makePng(8, 6);
      final (bytes, width, height) = await debugRenderExportForTest(
        originalBytes: original,
        ops: const <GeometryOp>[
          CropOp(Rect.fromLTRB(0, 0, 1, 0.5)), // 8x3
          RotateOp(clockwise: true), // 3x8
          FlipOp(horizontal: true),
        ],
        filter: FilterPreset.vintage,
        color: const ColorParams(
          brightness: 10,
          contrast: 5,
          saturation: 10,
          temperature: 5,
        ),
        jpeg: true,
        quality: 85,
      );
      expect(width, 3);
      expect(height, 8);
      expect(bytes.isNotEmpty, isTrue);
      // JPEG 魔数 FF D8
      expect(bytes[0], 0xFF);
      expect(bytes[1], 0xD8);
      final decoded = img.decodeJpg(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 3);
      expect(decoded.height, 8);
    });

    test('PNG export keeps dimensions and alpha channel', () async {
      final original = makePng(10, 4);
      final (bytes, width, height) = await debugRenderExportForTest(
        originalBytes: original,
        ops: const <GeometryOp>[RotateOp(clockwise: false)], // 4x10
        filter: FilterPreset.invert,
        color: ColorParams.zero,
        jpeg: false,
        quality: 92,
      );
      expect(width, 4);
      expect(height, 10);
      final decoded = img.decodePng(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 4);
      expect(decoded.height, 10);
      // 反色后 alpha 仍为 255
      expect(decoded.getPixel(0, 0).a.toInt(), 255);
    });

    test('identity export matches source dimensions', () async {
      final original = makePng(5, 5);
      final (bytes, width, height) = await debugRenderExportForTest(
        originalBytes: original,
        ops: const <GeometryOp>[],
        filter: FilterPreset.none,
        color: ColorParams.zero,
        jpeg: false,
        quality: 92,
      );
      expect((width, height), (5, 5));
      expect(img.decodePng(bytes)!.width, 5);
    });
  });
}
