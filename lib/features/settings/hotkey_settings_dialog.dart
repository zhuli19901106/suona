import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../core/models/hotkeys.dart';
import '../../data/settings/settings_controller.dart';
import '../../platform/desktop/hotkey_keymap.dart';

enum _ConflictChoice { replace, retry }

/// 快捷键编辑面板：录制 / 清除应用内快捷键（应用、播放、图片查看、图片编辑）与全局快捷键。
///
/// 直接嵌入设置弹窗的“快捷键”标签页；独立弹窗 [HotkeySettingsDialog] 也复用它。
class HotkeyEditor extends StatefulWidget {
  const HotkeyEditor({super.key, required this.settings});

  final SettingsController settings;

  @override
  State<HotkeyEditor> createState() => _HotkeyEditorState();
}

/// 独立的快捷键设置弹窗。
class HotkeySettingsDialog extends StatelessWidget {
  const HotkeySettingsDialog({super.key, required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return Dialog(
      backgroundColor: c.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 660),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '快捷键设置',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '点击“录制”后按下新组合键（Esc 取消）；同一作用域内冲突会提示替换。',
                          style: TextStyle(color: c.textTertiary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Flexible(child: HotkeyEditor(settings: settings)),
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(
                children: [
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HotkeyEditorState extends State<HotkeyEditor> {
  static const List<HotkeyScope> _localScopes = <HotkeyScope>[
    HotkeyScope.app,
    HotkeyScope.player,
    HotkeyScope.viewer,
    HotkeyScope.editor,
  ];

  SettingsController get _settings => widget.settings;

  Map<String, String?> _rawOverrides({required bool global}) {
    final hk = _settings.settings.hotkeys;
    return global ? hk.globalBindings : hk.bindings;
  }

  void _saveOverrides(Map<String, String?> next, {required bool global}) {
    _settings.update((s) {
      final hotkeys = s.hotkeys;
      return s.copyWith(
        hotkeys: hotkeys.copyWith(
          bindings: global ? hotkeys.bindings : next,
          globalBindings: global ? next : hotkeys.globalBindings,
        ),
      );
    });
  }

  void _clearBinding(HotkeyAction action, {required bool global}) {
    _saveOverrides(
      withHotkeyOverride(
        _rawOverrides(global: global),
        action,
        null,
        global: global,
      ),
      global: global,
    );
  }

  void _resetBinding(HotkeyAction action) {
    final next = Map<String, String?>.of(_settings.settings.hotkeys.bindings)
      ..remove(action.name);
    _saveOverrides(next, global: false);
  }

  void _resetAll() {
    _settings.update(
      (s) => s.copyWith(
        hotkeys: s.hotkeys.copyWith(
          bindings: const <String, String?>{},
          globalBindings: const <String, String?>{},
        ),
      ),
    );
  }

  Future<void> _record({
    required HotkeyAction action,
    required bool global,
  }) async {
    final label = hotkeySpecFor(action).label;
    while (true) {
      if (!mounted) return;
      final chord = await showDialog<HotkeyChord>(
        context: context,
        barrierDismissible: false,
        builder: (_) => HotkeyRecorderDialog(
          actionLabel: label,
          requireGlobalHotkeyRule: global,
        ),
      );
      if (chord == null || !mounted) return;

      final overrides = _rawOverrides(global: global);
      final effective = global
          ? effectiveGlobalHotkeyBindings(overrides)
          : effectiveHotkeyBindings(overrides);
      final conflict = findHotkeyConflict(
        action: action,
        chord: chord,
        bindings: effective,
      );
      if (conflict == null) {
        _saveOverrides(
          withHotkeyOverride(overrides, action, chord, global: global),
          global: global,
        );
        return;
      }
      final choice = await showDialog<_ConflictChoice>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('快捷键冲突'),
          content: Text(
            '「${chord.displayLabel}」已经绑定给「${hotkeySpecFor(conflict).label}」。\n要用它替换对方的绑定，还是重新录制？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(_ConflictChoice.retry),
              child: const Text('重新录制'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(_ConflictChoice.replace),
              child: const Text('替换'),
            ),
          ],
        ),
      );
      if (choice == _ConflictChoice.replace) {
        var next = withHotkeyOverride(
          overrides,
          conflict,
          null,
          global: global,
        );
        next = withHotkeyOverride(next, action, chord, global: global);
        _saveOverrides(next, global: global);
        return;
      }
      if (choice != _ConflictChoice.retry) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _settings,
      builder: (context, _) {
        final c = SuonaColors.of(context);
        final hk = _settings.settings.hotkeys;
        final localEffective = effectiveHotkeyBindings(hk.bindings);
        final globalEffective = effectiveGlobalHotkeyBindings(
          hk.globalBindings,
        );
        final overrideCount =
            countHotkeyOverrides(hk.bindings) +
            countHotkeyOverrides(hk.globalBindings);
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
          children: [
            for (final scope in _localScopes) ...[
              _sectionTitle(c, scope.label),
              for (final spec in hotkeyCatalog.where((s) => s.scope == scope))
                _bindingRow(
                  c,
                  action: spec.action,
                  chord: localEffective[spec.action],
                  global: false,
                  hasOverride: hk.bindings.containsKey(spec.action.name),
                ),
            ],
            const SizedBox(height: 6),
            _sectionTitle(c, '全局（系统级，窗口在后台时也生效）'),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: hk.globalEnabled,
              activeThumbColor: c.accent,
              title: Text(
                '启用全局快捷键',
                style: TextStyle(color: c.textPrimary, fontSize: 13),
              ),
              subtitle: Text(
                '仅 Windows 桌面端有效；全局键需要 Ctrl/Alt/Shift/Meta 修饰键或 F1–F12。若被其他程序占用会提示失败。',
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
              onChanged: (value) {
                _settings.update(
                  (s) => s.copyWith(
                    hotkeys: s.hotkeys.copyWith(globalEnabled: value),
                  ),
                );
              },
            ),
            for (final action in globalHotkeyActions)
              _bindingRow(
                c,
                action: action,
                chord: globalEffective[action],
                global: true,
                hasOverride: hk.globalBindings.containsKey(action.name),
              ),
            const SizedBox(height: 4),
            Divider(height: 1, color: c.border),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton(
                  onPressed: hk.bindings.isEmpty && hk.globalBindings.isEmpty
                      ? null
                      : _resetAll,
                  child: const Text('全部恢复默认'),
                ),
                const Spacer(),
                Text(
                  overrideCount == 0 ? '全部为默认键位' : '$overrideCount 项自定义',
                  style: TextStyle(color: c.textTertiary, fontSize: 11.5),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _sectionTitle(SuonaColors c, String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          color: c.accent,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _bindingRow(
    SuonaColors c, {
    required HotkeyAction action,
    required HotkeyChord? chord,
    required bool global,
    required bool hasOverride,
  }) {
    final spec = hotkeySpecFor(action);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: Text(
              spec.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textPrimary, fontSize: 13),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 92),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: c.surfaceVariant,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Text(
              chord?.displayLabel ?? '未绑定',
              style: TextStyle(
                color: chord == null ? c.textTertiary : c.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: () => _record(action: action, global: global),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('录制', style: TextStyle(fontSize: 12)),
          ),
          SizedBox(
            width: 30,
            child: hasOverride
                ? IconButton(
                    tooltip: global ? '清除绑定' : '恢复默认',
                    padding: EdgeInsets.zero,
                    iconSize: 17,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    onPressed: () => global
                        ? _clearBinding(action, global: true)
                        : _resetBinding(action),
                    icon: Icon(
                      global
                          ? Icons.backspace_outlined
                          : Icons.restart_alt_rounded,
                      color: c.textSecondary,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// 录制单个快捷键的弹窗：直接监听 [HardwareKeyboard]（不依赖文本框焦点）。
///
/// 返回录制到的 [HotkeyChord]；按 Esc 或取消返回 null。全局模式会校验
/// [isValidGlobalHotkey]（需要修饰键或 F1–F12），不满足时在弹窗内提示并继续录制。
class HotkeyRecorderDialog extends StatefulWidget {
  const HotkeyRecorderDialog({
    super.key,
    required this.actionLabel,
    this.requireGlobalHotkeyRule = false,
  });

  final String actionLabel;
  final bool requireGlobalHotkeyRule;

  @override
  State<HotkeyRecorderDialog> createState() => _HotkeyRecorderDialogState();
}

class _HotkeyRecorderDialogState extends State<HotkeyRecorderDialog> {
  static final Set<LogicalKeyboardKey> _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
  };

  String? _error;
  String _preview = '';
  bool _done = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  String _modifierPrefix() {
    final kb = HardwareKeyboard.instance;
    return <String>[
      if (kb.isControlPressed) 'Ctrl',
      if (kb.isShiftPressed) 'Shift',
      if (kb.isAltPressed) 'Alt',
      if (kb.isMetaPressed) 'Meta',
    ].join('+');
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || _done) return true;
    final prefix = _modifierPrefix();
    if (event is! KeyDownEvent) {
      // 修饰键松开时更新预览
      setState(() => _preview = prefix.isEmpty ? '' : '$prefix+…');
      return true;
    }
    if (_modifierKeys.contains(event.logicalKey)) {
      setState(() => _preview = prefix.isEmpty ? '' : '$prefix+…');
      return true;
    }
    final token = hotkeyTokenForLogicalKey(event.logicalKey);
    if (token == null) {
      setState(() {
        _preview = prefix.isEmpty ? '' : '$prefix+…';
        _error = '不支持的按键，请使用字母、数字、方向键、F1–F12 或常用符号';
      });
      return true;
    }
    final kb = HardwareKeyboard.instance;
    final chord = HotkeyChord(
      token,
      ctrl: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
    if (token == 'Escape' &&
        !chord.ctrl &&
        !chord.shift &&
        !chord.alt &&
        !chord.meta) {
      _done = true;
      Navigator.of(context).pop();
      return true;
    }
    if (widget.requireGlobalHotkeyRule && !isValidGlobalHotkey(chord)) {
      setState(() {
        _preview = chord.displayLabel;
        _error = '全局快捷键需要至少一个修饰键（Ctrl / Alt / Shift / Meta），或使用 F1–F12';
      });
      return true;
    }
    _done = true;
    Navigator.of(context).pop(chord);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return AlertDialog(
      backgroundColor: c.surfaceElevated,
      title: Text(
        '录制快捷键：${widget.actionLabel}',
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.accent.withValues(alpha: 0.6)),
              ),
              child: Text(
                _preview.isEmpty ? '请按下新的快捷键…' : _preview,
                style: TextStyle(
                  color: _preview.isEmpty ? c.textTertiary : c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _error ?? '按 Esc 取消录制；保存时会检查同一作用域内的冲突。',
              style: TextStyle(
                color: _error != null ? c.danger : c.textTertiary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            _done = true;
            Navigator.of(context).pop();
          },
          child: const Text('取消'),
        ),
      ],
    );
  }
}
