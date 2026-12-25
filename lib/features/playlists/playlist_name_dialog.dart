import 'package:material_ui/material_ui.dart';

/// 新建/重命名播放列表的名称输入弹窗。
///
/// 由弹窗自身持有 [TextEditingController] 并在路由完全销毁时释放：
/// 若在 `showDialog` 返回后立刻 dispose，弹窗退出动画期间 TextField 仍在使用控制器，
/// 会触发 “ChangeNotifier was used after being disposed” / 依赖元素断言。
class PlaylistNameDialog extends StatefulWidget {
  const PlaylistNameDialog({
    super.key,
    required this.title,
    this.initial = '',
    this.action = '确定',
  });

  final String title;
  final String initial;
  final String action;

  @override
  State<PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<PlaylistNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(
            hintText: '输入播放列表名称',
            counterText: '',
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.action)),
      ],
    );
  }
}
