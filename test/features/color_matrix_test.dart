import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/features/image_editor/color_matrix.dart';

Uint8List pixel(int r, int g, int b, [int a = 255]) =>
    Uint8List.fromList([r, g, b, a]);

List<int> applyOne(List<double> m, List<int> rgba) {
  final out = ColorMatrices.applyToRgba(Uint8List.fromList(rgba), m);
  return [out[0], out[1], out[2], out[3]];
}

void main() {
  group('ColorMatrices basic', () {
    test('identity leaves pixels untouched', () {
      expect(applyOne(ColorMatrices.identity, [12, 34, 56, 78]), [
        12,
        34,
        56,
        78,
      ]);
    });

    test('brightness adds offset and clamps', () {
      expect(applyOne(ColorMatrices.brightness(50), [10, 100, 250, 200]), [
        60,
        150,
        255,
        200,
      ]);
      expect(applyOne(ColorMatrices.brightness(-50), [10, 100, 250, 200]), [
        0,
        50,
        200,
        200,
      ]);
      // 超出范围被 clamp 到 ±100
      expect(applyOne(ColorMatrices.brightness(999), [200, 0, 0, 255]), [
        255,
        100,
        100,
        255,
      ]);
      expect(applyOne(ColorMatrices.brightness(-999), [0, 255, 255, 255]), [
        0,
        155,
        155,
        255,
      ]);
      // NaN / Infinity 视为 0
      expect(
        applyOne(ColorMatrices.brightness(double.nan), [10, 20, 30, 255]),
        [10, 20, 30, 255],
      );
    });

    test('contrast scales around 128', () {
      expect(applyOne(ColorMatrices.contrast(100), [128, 200, 0, 255]), [
        128,
        255,
        0,
        255,
      ]);
      final flat = applyOne(ColorMatrices.contrast(-100), [0, 128, 255, 255]);
      expect(flat, [128, 128, 128, 255]);
      // 默认参数 (0) 是恒等
      expect(applyOne(ColorMatrices.contrast(0), [12, 34, 56, 255]), [
        12,
        34,
        56,
        255,
      ]);
    });

    test('saturation -100 produces luminance grayscale', () {
      final out = applyOne(ColorMatrices.saturation(-100), [255, 0, 0, 255]);
      // 0.2126 * 255 = 54.213 -> 54
      expect(out, [54, 54, 54, 255]);
      final out2 = applyOne(ColorMatrices.saturation(-100), [
        200,
        100,
        50,
        128,
      ]);
      const lum = 0.2126 * 200 + 0.7152 * 100 + 0.0722 * 50;
      expect(out2[0], lum.round());
      expect(out2[1], lum.round());
      expect(out2[2], lum.round());
      expect(out2[3], 128);
    });

    test('saturation +100 doubles color difference from luminance', () {
      final out = applyOne(ColorMatrices.saturation(100), [200, 100, 50, 255]);
      const lum = 0.2126 * 200 + 0.7152 * 100 + 0.0722 * 50;
      expect(out[0], (2 * 200 - lum).round().clamp(0, 255));
      expect(out[1], (2 * 100 - lum).round().clamp(0, 255));
      expect(out[2], (2 * 50 - lum).round().clamp(0, 255));
    });

    test('temperature warms or cools channels', () {
      final warm = applyOne(ColorMatrices.temperature(100), [
        200,
        100,
        100,
        255,
      ]);
      expect(warm, [250, 100, 75, 255]); // R*1.25, G*1.0, B*0.75
      final cool = applyOne(ColorMatrices.temperature(-100), [
        200,
        100,
        100,
        255,
      ]);
      expect(cool, [150, 100, 125, 255]);
      expect(applyOne(ColorMatrices.temperature(0), [200, 100, 100, 255]), [
        200,
        100,
        100,
        255,
      ]);
    });

    test('invert flips rgb', () {
      expect(
        applyOne(ColorMatrices.filterMatrix(FilterPreset.invert), [
          0,
          10,
          255,
          77,
        ]),
        [255, 245, 0, 77],
      );
    });
  });

  group('ColorMatrices composition', () {
    test('multiply with identity is identity on both sides', () {
      final m = ColorMatrices.total(
        FilterPreset.vintage,
        const ColorParams(
          brightness: 10,
          contrast: 5,
          saturation: 15,
          temperature: -20,
        ),
      );
      expect(ColorMatrices.multiply(ColorMatrices.identity, m), m);
      expect(ColorMatrices.multiply(m, ColorMatrices.identity), m);
    });

    test('multiply(A, B) applies B first then A', () {
      final a = ColorMatrices.brightness(30);
      final b = ColorMatrices.temperature(60);
      final composed = ColorMatrices.multiply(a, b);
      final viaComposed = applyOne(composed, [100, 100, 100, 255]);
      final bFirst = applyOne(b, [100, 100, 100, 255]);
      final viaSteps = applyOne(a, bFirst);
      expect(viaComposed, viaSteps);
    });

    test('total equals adjustments applied after filter', () {
      const params = ColorParams(
        brightness: 12,
        contrast: -8,
        saturation: 20,
        temperature: 15,
      );
      const preset = FilterPreset.vintage;
      final total = ColorMatrices.total(preset, params);
      final pixel = [180, 90, 40, 255];
      final filtered = applyOne(ColorMatrices.filterMatrix(preset), pixel);
      final expected = applyOne(ColorMatrices.fromParams(params), filtered);
      final actual = applyOne(total, pixel);
      // 逐步计算时中间结果会先取整，允许每通道 ±1 的取整误差。
      for (var i = 0; i < 4; i++) {
        expect(
          (actual[i] - expected[i]).abs() <= 1,
          isTrue,
          reason: 'channel $i: $actual vs $expected',
        );
      }
    });

    test('preset filters behave as documented', () {
      final pixel = [200, 120, 60, 255];
      // 黑白：R=G=B
      final mono = applyOne(
        ColorMatrices.filterMatrix(FilterPreset.mono),
        pixel,
      );
      expect(mono[0], mono[1]);
      expect(mono[1], mono[2]);
      expect(mono[3], 255);

      // 暖阳的 R 增益高于冷调的 R 增益
      final warm = applyOne(
        ColorMatrices.filterMatrix(FilterPreset.warm),
        pixel,
      );
      final cool = applyOne(
        ColorMatrices.filterMatrix(FilterPreset.cool),
        pixel,
      );
      expect(warm[0], greaterThan(cool[0]));

      // 所有预设都返回有限数值
      for (final p in FilterPreset.values) {
        final out = applyOne(ColorMatrices.filterMatrix(p), pixel);
        expect(out.every((v) => v >= 0 && v <= 255), isTrue, reason: p.name);
      }
    });

    test('applyToRgba handles multiple pixels and keeps alpha', () {
      final rgba = Uint8List.fromList([10, 20, 30, 255, 100, 150, 200, 128]);
      final out = ColorMatrices.applyToRgba(rgba, ColorMatrices.brightness(10));
      expect(out.sublist(0, 4), [20, 30, 40, 255]);
      expect(out.sublist(4, 8), [110, 160, 210, 128]);
      // 不修改原缓冲
      expect(rgba[0], 10);
    });

    test('flattenOnWhite composites alpha over white', () {
      final rgba = Uint8List.fromList([
        255, 0, 0, 255, // 不透明红
        255, 0, 0, 0, // 全透明
        0, 0, 255, 128, // 半透明蓝
      ]);
      final rgb = ColorMatrices.flattenOnWhite(rgba);
      expect(rgb.sublist(0, 3), [255, 0, 0]);
      expect(rgb.sublist(3, 6), [255, 255, 255]);
      expect(rgb.length, 9);
      expect(rgb[6], closeTo(127, 1));
      expect(rgb[7], closeTo(127, 1));
      expect(rgb[8], 255);
    });

    test('params outside range are clamped and non-finite treated as zero', () {
      expect(ColorMatrices.brightness(300), ColorMatrices.brightness(100));
      expect(ColorMatrices.contrast(-300), ColorMatrices.contrast(-100));
      expect(
        ColorMatrices.saturation(double.infinity),
        ColorMatrices.saturation(0),
      );
    });
  });

  group('ColorFilter.matrix parity (Skia rendering)', () {
    test('ColorFilter.matrix matches pure applyToRgba', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const argbColors = <int>[
        0xFF336699,
        0xFFCC6633,
        0xFF7FCE4A,
        0xFF000000,
        0xFFFFFFFF,
      ];
      final cases = <(FilterPreset, ColorParams)>[
        (
          FilterPreset.none,
          const ColorParams(
            brightness: 15,
            contrast: -10,
            saturation: 30,
            temperature: -25,
          ),
        ),
        (FilterPreset.vintage, const ColorParams()),
        (FilterPreset.mono, const ColorParams(brightness: 8)),
        (FilterPreset.invert, const ColorParams(contrast: 10)),
        (
          FilterPreset.warm,
          const ColorParams(saturation: -20, temperature: 10),
        ),
      ];

      for (final (preset, params) in cases) {
        final m = ColorMatrices.total(preset, params);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 5, 1));
        for (var i = 0; i < argbColors.length; i++) {
          final paint = ui.Paint()
            ..color = Color(argbColors[i])
            ..colorFilter = ui.ColorFilter.matrix(m);
          canvas.drawRect(ui.Rect.fromLTWH(i.toDouble(), 0, 1, 1), paint);
        }
        final picture = recorder.endRecording();
        final image = await picture.toImage(argbColors.length, 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(data, isNotNull, reason: '${preset.name} toByteData failed');
        final pixels = data!.buffer.asUint8List();
        expect(pixels.length, argbColors.length * 4);

        for (var i = 0; i < argbColors.length; i++) {
          final c = Color(argbColors[i]);
          final expected = ColorMatrices.applyToRgba(
            Uint8List.fromList([
              (c.r * 255).round(),
              (c.g * 255).round(),
              (c.b * 255).round(),
              255,
            ]),
            m,
          );
          final outOffset = i * 4;
          for (var ch = 0; ch < 3; ch++) {
            expect(
              (pixels[outOffset + ch] - expected[ch]).abs() <= 2,
              isTrue,
              reason:
                  'preset=${preset.name} color#${i} channel=$ch '
                  'rendered=${pixels.sublist(outOffset, outOffset + 4)} '
                  'expected=${expected.sublist(0, 4)}',
            );
          }
          expect(pixels[outOffset + 3], 255);
        }
        image.dispose();
        picture.dispose();
      }
    });
  });
}
