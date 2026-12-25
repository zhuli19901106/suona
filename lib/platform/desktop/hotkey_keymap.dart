import 'package:flutter/services.dart';

import '../../core/models/hotkeys.dart';

Map<String, LogicalKeyboardKey> _buildTokenMap() {
  final m = <String, LogicalKeyboardKey>{};
  const letters = <String, LogicalKeyboardKey>{
    'A': LogicalKeyboardKey.keyA,
    'B': LogicalKeyboardKey.keyB,
    'C': LogicalKeyboardKey.keyC,
    'D': LogicalKeyboardKey.keyD,
    'E': LogicalKeyboardKey.keyE,
    'F': LogicalKeyboardKey.keyF,
    'G': LogicalKeyboardKey.keyG,
    'H': LogicalKeyboardKey.keyH,
    'I': LogicalKeyboardKey.keyI,
    'J': LogicalKeyboardKey.keyJ,
    'K': LogicalKeyboardKey.keyK,
    'L': LogicalKeyboardKey.keyL,
    'M': LogicalKeyboardKey.keyM,
    'N': LogicalKeyboardKey.keyN,
    'O': LogicalKeyboardKey.keyO,
    'P': LogicalKeyboardKey.keyP,
    'Q': LogicalKeyboardKey.keyQ,
    'R': LogicalKeyboardKey.keyR,
    'S': LogicalKeyboardKey.keyS,
    'T': LogicalKeyboardKey.keyT,
    'U': LogicalKeyboardKey.keyU,
    'V': LogicalKeyboardKey.keyV,
    'W': LogicalKeyboardKey.keyW,
    'X': LogicalKeyboardKey.keyX,
    'Y': LogicalKeyboardKey.keyY,
    'Z': LogicalKeyboardKey.keyZ,
  };
  m.addAll(letters);
  const digits = <String, LogicalKeyboardKey>{
    '0': LogicalKeyboardKey.digit0,
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    '9': LogicalKeyboardKey.digit9,
  };
  m.addAll(digits);
  m.addAll(const <String, LogicalKeyboardKey>{
    'Space': LogicalKeyboardKey.space,
    'ArrowLeft': LogicalKeyboardKey.arrowLeft,
    'ArrowRight': LogicalKeyboardKey.arrowRight,
    'ArrowUp': LogicalKeyboardKey.arrowUp,
    'ArrowDown': LogicalKeyboardKey.arrowDown,
    'Enter': LogicalKeyboardKey.enter,
    'Escape': LogicalKeyboardKey.escape,
    'Tab': LogicalKeyboardKey.tab,
    'Backspace': LogicalKeyboardKey.backspace,
    'Delete': LogicalKeyboardKey.delete,
    'Insert': LogicalKeyboardKey.insert,
    'Home': LogicalKeyboardKey.home,
    'End': LogicalKeyboardKey.end,
    'PageUp': LogicalKeyboardKey.pageUp,
    'PageDown': LogicalKeyboardKey.pageDown,
    'F1': LogicalKeyboardKey.f1,
    'F2': LogicalKeyboardKey.f2,
    'F3': LogicalKeyboardKey.f3,
    'F4': LogicalKeyboardKey.f4,
    'F5': LogicalKeyboardKey.f5,
    'F6': LogicalKeyboardKey.f6,
    'F7': LogicalKeyboardKey.f7,
    'F8': LogicalKeyboardKey.f8,
    'F9': LogicalKeyboardKey.f9,
    'F10': LogicalKeyboardKey.f10,
    'F11': LogicalKeyboardKey.f11,
    'F12': LogicalKeyboardKey.f12,
    '[': LogicalKeyboardKey.bracketLeft,
    ']': LogicalKeyboardKey.bracketRight,
    '-': LogicalKeyboardKey.minus,
    '=': LogicalKeyboardKey.equal,
    r'\': LogicalKeyboardKey.backslash,
    ',': LogicalKeyboardKey.comma,
    '.': LogicalKeyboardKey.period,
    '/': LogicalKeyboardKey.slash,
    ';': LogicalKeyboardKey.semicolon,
    "'": LogicalKeyboardKey.quote,
    '`': LogicalKeyboardKey.backquote,
  });
  return m;
}

final Map<String, LogicalKeyboardKey> _tokenToKey = _buildTokenMap();
final Map<LogicalKeyboardKey, String> _keyToToken =
    <LogicalKeyboardKey, String>{
      for (final e in _tokenToKey.entries) e.value: e.key,
    };

LogicalKeyboardKey? logicalKeyForHotkeyToken(String token) =>
    _tokenToKey[token];

String? hotkeyTokenForLogicalKey(LogicalKeyboardKey key) => _keyToToken[key];

/// 把“动作 → 和弦”的生效绑定过滤为指定作用域、可按物理键匹配的“和弦 → 动作”查找表。
///
/// 值为 null（清空/未绑定）或按键 token 无法映射到物理键的条目会被忽略；同一和弦重复时保留首个。
Map<HotkeyChord, HotkeyAction> chordActionsFromBindings(
  Map<HotkeyAction, HotkeyChord?> bindings, {
  required Set<HotkeyScope> scopes,
}) {
  final result = <HotkeyChord, HotkeyAction>{};
  for (final entry in bindings.entries) {
    final chord = entry.value;
    if (chord == null) continue;
    if (!scopes.contains(hotkeySpecFor(entry.key).scope)) continue;
    if (logicalKeyForHotkeyToken(chord.key) == null) continue;
    result.putIfAbsent(chord, () => entry.key);
  }
  return result;
}

/// 把设置里的热键覆盖表解析为“和弦 → 动作”查找表（全局热键不在此处理）。
Map<HotkeyChord, HotkeyAction> chordActionsFromOverrides(
  Map<String, String?> overrides, {
  Set<HotkeyScope> scopes = const <HotkeyScope>{
    HotkeyScope.app,
    HotkeyScope.player,
  },
}) {
  return chordActionsFromBindings(
    effectiveHotkeyBindings(overrides),
    scopes: scopes,
  );
}
