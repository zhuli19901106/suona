import 'dart:math' as math;
import 'dart:typed_data';

/// 画面预设滤镜（与 docs/modules/07-image-editor.md 对应）。
enum FilterPreset { none, mono, vintage, warm, cool, vivid, faded, invert }

extension FilterPresetX on FilterPreset {
  String get label => switch (this) {
    FilterPreset.none => '原图',
    FilterPreset.mono => '黑白',
    FilterPreset.vintage => '复古',
    FilterPreset.warm => '暖阳',
    FilterPreset.cool => '冷调',
    FilterPreset.vivid => '鲜艳',
    FilterPreset.faded => '褪色',
    FilterPreset.invert => '反色',
  };

  String get storageName => name;

  static FilterPreset fromStorageName(Object? value) {
    for (final p in FilterPreset.values) {
      if (p.name == value) return p;
    }
    return FilterPreset.none;
  }
}

/// 用户可调的四个滑杆参数（-100..100，0 为默认）。
class ColorParams {
  const ColorParams({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.temperature = 0,
  });

  final double brightness;
  final double contrast;
  final double saturation;
  final double temperature;

  static const ColorParams zero = ColorParams();

  bool get isZero =>
      brightness == 0 && contrast == 0 && saturation == 0 && temperature == 0;

  ColorParams copyWith({
    double? brightness,
    double? contrast,
    double? saturation,
    double? temperature,
  }) {
    return ColorParams(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      temperature: temperature ?? this.temperature,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ColorParams &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation &&
      other.temperature == temperature;

  @override
  int get hashCode =>
      Object.hash(brightness, contrast, saturation, temperature);

  @override
  String toString() =>
      'ColorParams(b:$brightness, c:$contrast, s:$saturation, t:$temperature)';
}

/// 颜色矩阵工具：4×5 仿射矩阵（行主序 20 个 double，偏移列按 0..255 空间），
/// 与 Flutter `ColorFilter.matrix` 的约定一致。
class ColorMatrices {
  const ColorMatrices._();

  static const List<double> identity = <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0, //
    0, 0, 1, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  static double _clampParam(double v) =>
      v.isFinite ? v.clamp(-100.0, 100.0).toDouble() : 0.0;

  static List<double> brightness(double value) {
    final b = _clampParam(value);
    return <double>[
      1, 0, 0, 0, b, //
      0, 1, 0, 0, b, //
      0, 0, 1, 0, b, //
      0, 0, 0, 1, 0, //
    ];
  }

  static List<double> contrast(double value) {
    final f = (100.0 + _clampParam(value)) / 100.0;
    final o = 128.0 * (1.0 - f);
    return <double>[
      f, 0, 0, 0, o, //
      0, f, 0, 0, o, //
      0, 0, f, 0, o, //
      0, 0, 0, 1, 0, //
    ];
  }

  static List<double> saturation(double value) {
    final f = (100.0 + _clampParam(value)) / 100.0;
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final inv = 1.0 - f;
    return <double>[
      inv * lr + f, inv * lg, inv * lb, 0, 0, //
      inv * lr, inv * lg + f, inv * lb, 0, 0, //
      inv * lr, inv * lg, inv * lb + f, 0, 0, //
      0, 0, 0, 1, 0, //
    ];
  }

  static List<double> temperature(double value) {
    final k = _clampParam(value) / 100.0;
    final rGain = 1.0 + 0.25 * k;
    final bGain = 1.0 - 0.25 * k;
    return <double>[
      rGain, 0, 0, 0, 0, //
      0, 1, 0, 0, 0, //
      0, 0, bGain, 0, 0, //
      0, 0, 0, 1, 0, //
    ];
  }

  static const List<double> _invert = <double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0, //
  ];

  static const Map<FilterPreset, ColorParams> _presetParams =
      <FilterPreset, ColorParams>{
        FilterPreset.none: ColorParams.zero,
        FilterPreset.mono: ColorParams(saturation: -100, contrast: 8),
        FilterPreset.vintage: ColorParams(
          brightness: 6,
          contrast: -8,
          saturation: -25,
          temperature: 30,
        ),
        FilterPreset.warm: ColorParams(
          brightness: 4,
          saturation: 10,
          temperature: 45,
        ),
        FilterPreset.cool: ColorParams(
          brightness: 2,
          saturation: 6,
          temperature: -45,
        ),
        FilterPreset.vivid: ColorParams(
          brightness: 2,
          contrast: 15,
          saturation: 35,
        ),
        FilterPreset.faded: ColorParams(
          brightness: 12,
          contrast: -20,
          saturation: -30,
        ),
      };

  /// 四个参数对应的矩阵：先色温，再饱和度，再对比度，最后亮度。
  static List<double> fromParams(ColorParams p) {
    return multiply(
      brightness(p.brightness),
      multiply(
        contrast(p.contrast),
        multiply(saturation(p.saturation), temperature(p.temperature)),
      ),
    );
  }

  static List<double> filterMatrix(FilterPreset preset) {
    if (preset == FilterPreset.invert) return _invert;
    return fromParams(_presetParams[preset] ?? ColorParams.zero);
  }

  /// 先应用 [after]，再应用 [before] 的复合矩阵：`result = before ∘ after`。
  ///
  /// 即 `multiply(A, B)` 表示对像素先做 B 再做 A。
  static List<double> multiply(List<double> a, List<double> b) {
    assert(a.length == 20 && b.length == 20);
    final out = List<double>.filled(20, 0.0);
    for (var r = 0; r < 4; r++) {
      final aRow = r * 5;
      for (var c = 0; c < 5; c++) {
        var sum = c == 4 ? a[aRow + 4] : 0.0;
        for (var k = 0; k < 4; k++) {
          final ak = a[aRow + k];
          final bkc = b[k * 5 + c];
          sum += ak * bkc;
        }
        out[aRow + c] = sum;
      }
    }
    return out;
  }

  /// 最终导出/预览矩阵：先滤镜，再用户调整（亮度 ∘ 对比度 ∘ 饱和度 ∘ 色温 ∘ 滤镜）。
  static List<double> total(FilterPreset preset, ColorParams params) {
    return multiply(fromParams(params), filterMatrix(preset));
  }

  /// 对行主序 RGBA 字节（每像素 4 字节，straight alpha）逐像素应用矩阵，返回新缓冲。
  /// alpha 保持原值；RGB 会被截断到 0..255 并四舍五入。
  static Uint8List applyToRgba(Uint8List rgba, List<double> m) {
    assert(m.length == 20);
    final out = Uint8List(rgba.length);
    final m0 = m[0], m1 = m[1], m2 = m[2], m3 = m[3], m4 = m[4];
    final m5 = m[5], m6 = m[6], m7 = m[7], m8 = m[8], m9 = m[9];
    final m10 = m[10], m11 = m[11], m12 = m[12], m13 = m[13], m14 = m[14];
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final r = rgba[i].toDouble();
      final g = rgba[i + 1].toDouble();
      final b = rgba[i + 2].toDouble();
      final a = rgba[i + 3].toDouble();
      final nr = (m0 * r + m1 * g + m2 * b + m3 * a + m4).round();
      final ng = (m5 * r + m6 * g + m7 * b + m8 * a + m9).round();
      final nb = (m10 * r + m11 * g + m12 * b + m13 * a + m14).round();
      out[i] = nr < 0 ? 0 : (nr > 255 ? 255 : nr);
      out[i + 1] = ng < 0 ? 0 : (ng > 255 ? 255 : ng);
      out[i + 2] = nb < 0 ? 0 : (nb > 255 ? 255 : nb);
      out[i + 3] = rgba[i + 3];
    }
    return out;
  }

  /// 把带透明度的 RGBA 合成到白色背景上，返回 RGB 3 字节/像素缓冲（JPEG 导出用）。
  static Uint8List flattenOnWhite(Uint8List rgba) {
    assert(rgba.length % 4 == 0);
    final pixels = rgba.length ~/ 4;
    final out = Uint8List(pixels * 3);
    for (var i = 0, o = 0; i + 3 < rgba.length; i += 4, o += 3) {
      final a = rgba[i + 3] / 255.0;
      for (var c = 0; c < 3; c++) {
        final v = (rgba[i + c] * a + 255.0 * (1.0 - a)).round();
        out[o + c] = v < 0 ? 0 : (v > 255 ? 255 : v);
      }
    }
    return out;
  }

  static double clampUnit(double v) =>
      v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0.0;

  static double luminance(int r, int g, int b) =>
      0.2126 * r + 0.7152 * g + 0.0722 * b;

  static double safeLog2(double v) => v <= 0 ? 0 : math.log(v) / math.ln2;
}
