import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/utils/formatters.dart';

/// 续播提示：打开带续播位置的媒体时短暂显示，数秒后自动隐藏。
class ResumeToast extends StatefulWidget {
  const ResumeToast({
    super.key,
    required this.resumedFrom,
    required this.onRestart,
    this.autoHideDuration = const Duration(seconds: 4),
  });

  final Duration resumedFrom;
  final Future<void> Function() onRestart;
  final Duration autoHideDuration;

  @override
  State<ResumeToast> createState() => _ResumeToastState();
}

class _ResumeToastState extends State<ResumeToast> {
  Timer? _hideTimer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void didUpdateWidget(covariant ResumeToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resumedFrom != widget.resumedFrom ||
        oldWidget.autoHideDuration != widget.autoHideDuration) {
      _visible = true;
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(widget.autoHideDuration, () {
      if (!mounted) return;
      setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '已从 ${formatDuration(widget.resumedFrom)} 继续播放',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          TextButton(
            onPressed: () async {
              _hideTimer?.cancel();
              setState(() => _visible = false);
              await widget.onRestart();
            },
            child: const Text('从头播放', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
