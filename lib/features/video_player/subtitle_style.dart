import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

import '../../core/models/app_settings.dart';

/// 把设置里的字幕样式映射为 media_kit_video 的 [SubtitleViewConfiguration]。
///
/// - 字号：小 24 / 中 30 / 大 38（[compact] 移动端按 0.75 缩放）；
/// - 颜色：白 / 黄 / 绿；
/// - 描边：开启时四向黑色阴影，关闭时无阴影；
/// - 背景：开启时半透明黑底条并保留更大底部留白，关闭时透明。
SubtitleViewConfiguration subtitleViewConfigurationFor(
  SubtitleSettings settings, {
  bool compact = false,
}) {
  final scale = compact ? 0.78 : 1.0;
  final fontSize =
      switch (settings.size) {
        SubtitleSize.small => 24.0,
        SubtitleSize.medium => 30.0,
        SubtitleSize.large => 38.0,
      } *
      scale;
  final color = switch (settings.color) {
    SubtitleColor.white => const Color(0xFFFFFFFF),
    SubtitleColor.yellow => const Color(0xFFFFEB3B),
    SubtitleColor.green => const Color(0xFF69F0AE),
  };
  final shadows = settings.outline
      ? const <Shadow>[
          Shadow(
            offset: Offset(-1.5, -1.5),
            blurRadius: 2,
            color: Colors.black,
          ),
          Shadow(offset: Offset(1.5, -1.5), blurRadius: 2, color: Colors.black),
          Shadow(offset: Offset(-1.5, 1.5), blurRadius: 2, color: Colors.black),
          Shadow(offset: Offset(1.5, 1.5), blurRadius: 2, color: Colors.black),
        ]
      : const <Shadow>[];
  return SubtitleViewConfiguration(
    style: TextStyle(
      height: 1.35,
      fontSize: fontSize,
      color: color,
      fontWeight: FontWeight.w600,
      backgroundColor: settings.background
          ? const Color(0xB3000000)
          : const Color(0x00000000),
      shadows: shadows,
    ),
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      (settings.background ? 22.0 : 18.0) * scale,
    ),
  );
}
