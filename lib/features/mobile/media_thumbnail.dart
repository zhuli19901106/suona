import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../platform/android/android_bridge.dart';

/// 惰性媒体缩略图（视频/图片列表用）。
///
/// - 只有真正出现在屏幕上的行才会创建本 Widget；
/// - 创建后延迟 100ms 再请求，快速滑动时离屏的行不会浪费生成；
/// - 原生侧在 2 个 IO 线程上按需生成方形缩略图并缓存到磁盘，Dart 侧复用相同请求；
/// - 失败/无缩略图时显示占位图标，不影响列表滚动。
class MediaThumb extends StatefulWidget {
  const MediaThumb({
    super.key,
    required this.uri,
    this.width = 44,
    this.height = 44,
    this.requestSize = 128,
    this.fallbackIcon = Icons.image_rounded,
  });

  final String uri;
  final double width;
  final double height;
  final int requestSize;
  final IconData fallbackIcon;

  @override
  State<MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends State<MediaThumb> {
  String? _path;
  bool _failed = false;
  Timer? _timer;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant MediaThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri ||
        oldWidget.requestSize != widget.requestSize) {
      _timer?.cancel();
      _path = null;
      _failed = false;
      _loading = false;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    if (!widget.uri.startsWith('content://')) {
      _failed = true;
      return;
    }
    _timer = Timer(const Duration(milliseconds: 100), () async {
      if (!mounted) return;
      _loading = true;
      final path = await AndroidBridge.getThumbnail(
        uri: widget.uri,
        size: widget.requestSize,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _path = path;
        _failed = path == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    final fallback = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: _loading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: c.textTertiary,
              ),
            )
          : Icon(
              widget.fallbackIcon,
              size: 20,
              color: _failed ? c.textTertiary : c.textSecondary,
            ),
    );
    final path = _path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: path == null
            ? fallback
            : Image.file(
                File(path),
                width: widget.width,
                height: widget.height,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
