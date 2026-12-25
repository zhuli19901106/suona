import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/features/video_player/subtitle_style.dart';

void main() {
  group('subtitleViewConfigurationFor', () {
    test('maps size, color, outline and background', () {
      const settings = SubtitleSettings(
        size: SubtitleSize.large,
        color: SubtitleColor.yellow,
        outline: true,
        background: true,
      );
      final cfg = subtitleViewConfigurationFor(settings);
      expect(cfg.style.fontSize, 38.0);
      expect(cfg.style.color, const Color(0xFFFFEB3B));
      expect(cfg.style.shadows, hasLength(4));
      expect(cfg.style.backgroundColor, const Color(0xB3000000));
      expect(cfg.padding.bottom, 22.0);
    });

    test('small/green without outline/background and compact scale', () {
      const settings = SubtitleSettings(
        size: SubtitleSize.small,
        color: SubtitleColor.green,
        outline: false,
        background: false,
      );
      final desktop = subtitleViewConfigurationFor(settings);
      expect(desktop.style.fontSize, 24.0);
      expect(desktop.style.color, const Color(0xFF69F0AE));
      expect(desktop.style.shadows, isEmpty);
      expect(desktop.style.backgroundColor?.a, 0);
      expect(desktop.padding.bottom, 18.0);

      final mobile = subtitleViewConfigurationFor(settings, compact: true);
      expect(mobile.style.fontSize, closeTo(24.0 * 0.78, 0.0001));
      expect(mobile.padding.bottom, closeTo(18.0 * 0.78, 0.0001));
      expect(mobile.style.color, desktop.style.color);
    });

    test('medium/white defaults', () {
      const settings = SubtitleSettings();
      final cfg = subtitleViewConfigurationFor(settings);
      expect(cfg.style.fontSize, 30.0);
      expect(cfg.style.color, const Color(0xFFFFFFFF));
      expect(cfg.style.shadows, hasLength(4));
      expect(cfg.style.backgroundColor, const Color(0xB3000000));
    });
  });
}
