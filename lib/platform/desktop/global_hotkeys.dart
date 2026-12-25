import 'dart:async';

import 'package:hotkey_manager/hotkey_manager.dart' as hm;

import '../../core/models/hotkeys.dart';
import 'hotkey_keymap.dart';

/// 全局（系统级）快捷键注册：把设置里的 `globalBindings` 同步到 hotkey_manager。
///
/// 仅桌面端调用。`sync` 串行执行：先注销不再需要/已变更的项，再注册新增项；
/// 注册失败（例如被其他程序占用）的动作会记录在返回的失败表里，不会抛出异常。
class GlobalHotkeys {
  final Map<HotkeyAction, hm.HotKey> _registered = <HotkeyAction, hm.HotKey>{};
  final Map<HotkeyAction, HotkeyChord> _registeredChords =
      <HotkeyAction, HotkeyChord>{};
  Future<void> _pending = Future<void>.value();

  /// 当前已成功注册的全局和弦。
  Set<HotkeyChord> get activeChords =>
      Set<HotkeyChord>.unmodifiable(_registeredChords.values);

  /// 当前已成功注册的动作 → 和弦。
  Map<HotkeyAction, HotkeyChord> get activeBindings =>
      Map<HotkeyAction, HotkeyChord>.unmodifiable(_registeredChords);

  Future<Map<HotkeyAction, Object>> sync({
    required bool enabled,
    required Map<String, String?> overrides,
    required void Function(HotkeyAction action) onAction,
  }) {
    final completer = Completer<Map<HotkeyAction, Object>>();
    _pending = _pending.then((_) async {
      final failures = <HotkeyAction, Object>{};
      try {
        final desired = <HotkeyAction, HotkeyChord>{};
        if (enabled) {
          final effective = effectiveGlobalHotkeyBindings(overrides);
          for (final entry in effective.entries) {
            final chord = entry.value;
            if (chord == null) continue;
            if (!isValidGlobalHotkey(chord)) continue;
            if (logicalKeyForHotkeyToken(chord.key) == null) continue;
            desired[entry.key] = chord;
          }
        }
        // 1) 注销不再需要或已变更的注册
        for (final action in _registered.keys.toList()) {
          final want = desired[action];
          if (want != null && want == _registeredChords[action]) continue;
          final old = _registered.remove(action);
          _registeredChords.remove(action);
          if (old != null) {
            try {
              await hm.hotKeyManager.unregister(old);
            } catch (_) {}
          }
        }
        // 2) 注册新增项
        for (final entry in desired.entries) {
          if (_registered.containsKey(entry.key)) continue;
          final chord = entry.value;
          final logicalKey = logicalKeyForHotkeyToken(chord.key);
          if (logicalKey == null) continue;
          final hotKey = hm.HotKey(
            identifier: 'suona.global.${entry.key.name}',
            key: logicalKey,
            modifiers: <hm.HotKeyModifier>[
              if (chord.ctrl) hm.HotKeyModifier.control,
              if (chord.shift) hm.HotKeyModifier.shift,
              if (chord.alt) hm.HotKeyModifier.alt,
              if (chord.meta) hm.HotKeyModifier.meta,
            ],
            scope: hm.HotKeyScope.system,
          );
          final action = entry.key;
          try {
            await hm.hotKeyManager.register(
              hotKey,
              keyDownHandler: (_) => onAction(action),
            );
            _registered[action] = hotKey;
            _registeredChords[action] = chord;
          } catch (e) {
            failures[action] = e;
          }
        }
      } catch (e) {
        // 防御：任何意外都不应中断后续同步
      } finally {
        if (!completer.isCompleted) completer.complete(failures);
      }
    });
    return completer.future;
  }

  /// 注销全部已注册的全局快捷键（应用退出/销毁时调用）。
  Future<void> dispose() async {
    try {
      await _pending;
    } catch (_) {}
    final list = _registered.values.toList(growable: false);
    _registered.clear();
    _registeredChords.clear();
    for (final hotKey in list) {
      try {
        await hm.hotKeyManager.unregister(hotKey);
      } catch (_) {}
    }
  }
}
