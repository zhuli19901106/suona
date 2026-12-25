import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// 列表条目：按下即选中（无延迟），双击触发播放/跳转。
///
/// 普通 `InkWell(onTap: ..., onDoubleTap: ...)` 会把单击延迟到双击判定超时
/// （约 300ms）才回调，选中会明显发黏；这里把选中放到原始 pointer down，
/// 双击仍交给 InkWell 处理。
class InstantSelectDoubleTap extends StatelessWidget {
  const InstantSelectDoubleTap({
    super.key,
    required this.onSelect,
    required this.onDoubleTap,
    required this.child,
  });

  final VoidCallback onSelect;
  final VoidCallback onDoubleTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if ((event.buttons & kPrimaryButton) != 0) onSelect();
      },
      child: InkWell(onDoubleTap: onDoubleTap, child: child),
    );
  }
}
