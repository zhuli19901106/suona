import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 单行文字：放得下就静态显示；放不下时先停 [pause]，再缓慢横向滚动循环。
class AutoScrollText extends StatelessWidget {
  const AutoScrollText(
    this.text, {
    super.key,
    required this.style,
    this.pause = const Duration(milliseconds: 1500),
    this.speed = 28,
    this.gap = 44,
  });

  final String text;
  final TextStyle style;
  final Duration pause;
  final double speed;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          return Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: effectiveStyle,
          );
        }
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          maxLines: 1,
          textDirection: Directionality.of(context),
        )..layout();
        if (painter.width <= maxWidth + 0.5) {
          return Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: effectiveStyle,
          );
        }
        return _MarqueeText(
          text: text,
          style: effectiveStyle,
          width: maxWidth,
          textWidth: painter.width,
          height: painter.height,
          pause: pause,
          speed: speed,
          gap: gap,
        );
      },
    );
  }
}

class _MarqueeText extends StatefulWidget {
  const _MarqueeText({
    required this.text,
    required this.style,
    required this.width,
    required this.textWidth,
    required this.height,
    required this.pause,
    required this.speed,
    required this.gap,
  });

  final String text;
  final TextStyle style;
  final double width;
  final double textWidth;
  final double height;
  final Duration pause;
  final double speed;
  final double gap;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  double get _distance => widget.textWidth + widget.gap;

  Duration get _totalDuration {
    final travelMs = (_distance / math.max(1, widget.speed) * 1000).round();
    return Duration(
      milliseconds: widget.pause.inMilliseconds + travelMs.clamp(200, 600000),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _totalDuration)
      ..repeat();
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.textWidth != widget.textWidth ||
        oldWidget.gap != widget.gap ||
        oldWidget.speed != widget.speed ||
        oldWidget.pause != widget.pause) {
      _controller.duration = _totalDuration;
      _controller.value = 0;
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pauseSeconds = widget.pause.inMilliseconds / 1000.0;
    final totalSeconds = _totalDuration.inMilliseconds / 1000.0;
    final travelSeconds = math.max(0.001, totalSeconds - pauseSeconds);
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: double.infinity,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value * totalSeconds;
              final dx = t <= pauseSeconds
                  ? 0.0
                  : -((t - pauseSeconds) / travelSeconds) * _distance;
              return Transform.translate(
                offset: Offset(dx, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.text,
                      maxLines: 1,
                      softWrap: false,
                      style: widget.style,
                    ),
                    SizedBox(width: widget.gap),
                    Text(
                      widget.text,
                      maxLines: 1,
                      softWrap: false,
                      style: widget.style,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
