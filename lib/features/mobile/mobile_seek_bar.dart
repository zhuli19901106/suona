import 'package:material_ui/material_ui.dart';

/// 移动端播放卡片顶部的可点击 / 可拖动进度条。
///
/// 拖动期间只更新本地预览位置，松手后再真正 seek，避免高频 seek 卡顿。
class MobileSeekBar extends StatefulWidget {
  const MobileSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.color,
    required this.trackColor,
    this.height = 18,
    this.trackHeight = 3,
    this.thumbRadius = 5,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final Color color;
  final Color trackColor;
  final double height;
  final double trackHeight;
  final double thumbRadius;

  @override
  State<MobileSeekBar> createState() => _MobileSeekBarState();
}

class _MobileSeekBarState extends State<MobileSeekBar> {
  double? _dragMs;

  double get _durationMs => widget.duration.inMilliseconds.toDouble();

  @override
  void didUpdateWidget(covariant MobileSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _dragMs = null;
    }
  }

  void _updateFromDx(double dx, double width) {
    final dur = _durationMs;
    if (dur <= 0 || width <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragMs = ratio * dur);
  }

  void _commit() {
    final ms = _dragMs;
    final dur = _durationMs;
    if (ms != null && dur > 0) {
      widget.onSeek(Duration(milliseconds: ms.round()));
    }
    if (_dragMs != null && mounted) {
      setState(() => _dragMs = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final dur = _durationMs;
        final shownMs = (_dragMs ?? widget.position.inMilliseconds.toDouble())
            .clamp(0.0, dur <= 0 ? 0.0 : dur);
        final ratio = dur <= 0 ? 0.0 : shownMs / dur;
        final thumbX = ratio * width;
        final thumbSize = widget.thumbRadius * 2;
        final trackTop = (widget.height - widget.trackHeight) / 2;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            if (dur <= 0) return;
            _updateFromDx(details.localPosition.dx, width);
            _commit();
          },
          onHorizontalDragStart: (details) {
            if (dur <= 0) return;
            _updateFromDx(details.localPosition.dx, width);
          },
          onHorizontalDragUpdate: (details) {
            if (dur <= 0) return;
            _updateFromDx(details.localPosition.dx, width);
          },
          onHorizontalDragEnd: (_) => _commit(),
          onHorizontalDragCancel: () {
            if (_dragMs != null) setState(() => _dragMs = null);
          },
          child: SizedBox(
            width: width,
            height: widget.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: trackTop,
                  child: Container(
                    height: widget.trackHeight,
                    decoration: BoxDecoration(
                      color: widget.trackColor,
                      borderRadius: BorderRadius.circular(widget.trackHeight),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: trackTop,
                  width: thumbX,
                  child: Container(
                    height: widget.trackHeight,
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(widget.trackHeight),
                    ),
                  ),
                ),
                Positioned(
                  left: (thumbX - widget.thumbRadius).clamp(
                    0.0,
                    width > thumbSize ? width - thumbSize : 0.0,
                  ),
                  top: (widget.height - thumbSize) / 2,
                  child: Container(
                    width: thumbSize,
                    height: thumbSize,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
