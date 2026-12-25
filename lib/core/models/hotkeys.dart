/// 键盘快捷键的纯数据模型（不依赖 Flutter UI，便于单测与持久化）。
library;

enum HotkeyScope { app, player, viewer, editor, global }

extension HotkeyScopeX on HotkeyScope {
  String get label => switch (this) {
    HotkeyScope.app => '应用',
    HotkeyScope.player => '播放',
    HotkeyScope.viewer => '图片查看',
    HotkeyScope.editor => '图片编辑',
    HotkeyScope.global => '全局（系统）',
  };
}

/// 规范化键盘按键名称（字母大写、命名按键用 Flutter 风格的名字）。
String? normalizeHotkeyKey(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (s.length == 1) {
    final c = s.codeUnitAt(0);
    if (c >= 0x61 && c <= 0x7A) return s.toUpperCase(); // a-z
    return s;
  }
  final lower = s.toLowerCase();
  const named = <String, String>{
    'space': 'Space',
    'spacebar': 'Space',
    'arrowleft': 'ArrowLeft',
    'arrowright': 'ArrowRight',
    'arrowup': 'ArrowUp',
    'arrowdown': 'ArrowDown',
    'left': 'ArrowLeft',
    'right': 'ArrowRight',
    'up': 'ArrowUp',
    'down': 'ArrowDown',
    'enter': 'Enter',
    'return': 'Enter',
    'escape': 'Escape',
    'esc': 'Escape',
    'tab': 'Tab',
    'backspace': 'Backspace',
    'delete': 'Delete',
    'del': 'Delete',
    'insert': 'Insert',
    'home': 'Home',
    'end': 'End',
    'pageup': 'PageUp',
    'pagedown': 'PageDown',
    'comma': ',',
    'period': '.',
    'slash': '/',
    'backslash': '\\',
    'minus': '-',
    'equal': '=',
    'bracketleft': '[',
    'bracketright': ']',
    'semicolon': ';',
    'quote': "'",
    'backquote': '`',
  };
  if (named.containsKey(lower)) return named[lower];
  final f = RegExp(r'^f([1-9]|1[0-2])$').firstMatch(lower);
  if (f != null) return 'F${f.group(1)}';
  // 也接受 'KeyO' / 'Digit0' 这类物理键名。
  final key = RegExp(r'^key([a-z])$', caseSensitive: false).firstMatch(s);
  if (key != null) return key.group(1)!.toUpperCase();
  final digit = RegExp(r'^digit([0-9])$', caseSensitive: false).firstMatch(s);
  if (digit != null) return digit.group(1)!;
  return null;
}

extension HotkeyActionRepeat on HotkeyAction {
  /// 按住不放时允许连续触发的动作（方向键微调进度 / 音量）。
  bool get repeatsWhileHeld => switch (this) {
    HotkeyAction.seekBack5 ||
    HotkeyAction.seekForward5 ||
    HotkeyAction.seekBack30 ||
    HotkeyAction.seekForward30 ||
    HotkeyAction.volumeUp ||
    HotkeyAction.volumeDown => true,
    _ => false,
  };
}

class HotkeyChord {
  const HotkeyChord(
    this.key, {
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  /// 已规范化的按键（如 `Space`、`O`、`ArrowLeft`、`[`）。
  final String key;
  final bool ctrl;
  final bool shift;
  final bool alt;
  final bool meta;

  /// 存储格式：修饰键按 Ctrl/Shift/Alt/Meta 固定顺序 + `+` + 按键，例如 `Ctrl+Shift+Z`。
  String toStorage() {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (shift) 'Shift',
      if (alt) 'Alt',
      if (meta) 'Meta',
      key,
    ];
    return parts.join('+');
  }

  /// 解析字符串；格式非法返回 null。修饰键大小写不敏感，重复修饰键会被合并。
  static HotkeyChord? tryParse(String? value) {
    if (value == null) return null;
    final s = value.trim();
    if (s.isEmpty) return null;
    final tokens = s.split('+');
    var ctrl = false, shift = false, alt = false, meta = false;
    String? key;
    for (final raw in tokens) {
      final token = raw.trim();
      if (token.isEmpty) return null;
      final lower = token.toLowerCase();
      switch (lower) {
        case 'ctrl':
        case 'control':
          ctrl = true;
          continue;
        case 'shift':
          shift = true;
          continue;
        case 'alt':
        case 'option':
          alt = true;
          continue;
        case 'meta':
        case 'win':
        case 'cmd':
        case 'super':
          meta = true;
          continue;
      }
      if (key != null) return null; // 只允许一个主键
      final normalized = normalizeHotkeyKey(token);
      if (normalized == null) return null;
      key = normalized;
    }
    if (key == null) return null;
    return HotkeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);
  }

  /// 适合展示在界面上的标签（方向键用箭头符号）。
  String get displayLabel {
    String keyLabel = switch (key) {
      'ArrowLeft' => '←',
      'ArrowRight' => '→',
      'ArrowUp' => '↑',
      'ArrowDown' => '↓',
      'Space' => 'Space',
      _ => key,
    };
    return <String>[
      if (ctrl) 'Ctrl',
      if (shift) 'Shift',
      if (alt) 'Alt',
      if (meta) 'Meta',
      keyLabel,
    ].join('+');
  }

  @override
  bool operator ==(Object other) =>
      other is HotkeyChord &&
      other.key == key &&
      other.ctrl == ctrl &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, ctrl, shift, alt, meta);

  @override
  String toString() => toStorage();
}

enum HotkeyAction {
  openFile,
  openFolder,
  toggleSidePanel,
  openSettings,
  // 播放作用域
  playPause,
  stop,
  next,
  previous,
  seekBack5,
  seekForward5,
  seekBack30,
  seekForward30,
  volumeUp,
  volumeDown,
  toggleMute,
  toggleFullscreen,
  screenshot,
  speedDown,
  speedUp,
  seekPercent0,
  seekPercent1,
  seekPercent2,
  seekPercent3,
  seekPercent4,
  seekPercent5,
  seekPercent6,
  seekPercent7,
  seekPercent8,
  seekPercent9,
  // 图片查看
  prevImage,
  nextImage,
  zoomIn,
  zoomOut,
  zoomFit,
  zoomActual,
  rotateImage,
  imageInfo,
  editImage,
  viewerFullscreen,
  // 图片编辑
  undo,
  redo,
  save,
  compare,
}

class HotkeySpec {
  const HotkeySpec({
    required this.action,
    required this.label,
    required this.scope,
    this.defaultChord,
  });

  final HotkeyAction action;
  final String label;
  final HotkeyScope scope;
  final String? defaultChord;
}

const List<HotkeySpec> hotkeyCatalog = <HotkeySpec>[
  HotkeySpec(
    action: HotkeyAction.openFile,
    label: '打开文件',
    scope: HotkeyScope.app,
    defaultChord: 'Ctrl+O',
  ),
  HotkeySpec(
    action: HotkeyAction.openFolder,
    label: '打开文件夹',
    scope: HotkeyScope.app,
    defaultChord: 'Ctrl+Shift+O',
  ),
  HotkeySpec(
    action: HotkeyAction.toggleSidePanel,
    label: '显示/隐藏右侧面板',
    scope: HotkeyScope.app,
    defaultChord: 'F3',
  ),
  HotkeySpec(
    action: HotkeyAction.openSettings,
    label: '打开设置',
    scope: HotkeyScope.app,
    defaultChord: 'F2',
  ),
  HotkeySpec(
    action: HotkeyAction.playPause,
    label: '播放/暂停',
    scope: HotkeyScope.player,
    defaultChord: 'Space',
  ),
  HotkeySpec(action: HotkeyAction.stop, label: '停止', scope: HotkeyScope.player),
  HotkeySpec(
    action: HotkeyAction.previous,
    label: '上一首',
    scope: HotkeyScope.player,
    defaultChord: 'Ctrl+[',
  ),
  HotkeySpec(
    action: HotkeyAction.next,
    label: '下一首',
    scope: HotkeyScope.player,
    defaultChord: 'Ctrl+]',
  ),
  HotkeySpec(
    action: HotkeyAction.seekBack5,
    label: '后退 5 秒',
    scope: HotkeyScope.player,
    defaultChord: 'ArrowLeft',
  ),
  HotkeySpec(
    action: HotkeyAction.seekForward5,
    label: '前进 5 秒',
    scope: HotkeyScope.player,
    defaultChord: 'ArrowRight',
  ),
  HotkeySpec(
    action: HotkeyAction.seekBack30,
    label: '后退 30 秒',
    scope: HotkeyScope.player,
    defaultChord: 'Shift+ArrowLeft',
  ),
  HotkeySpec(
    action: HotkeyAction.seekForward30,
    label: '前进 30 秒',
    scope: HotkeyScope.player,
    defaultChord: 'Shift+ArrowRight',
  ),
  HotkeySpec(
    action: HotkeyAction.volumeUp,
    label: '音量 +5',
    scope: HotkeyScope.player,
    defaultChord: 'ArrowUp',
  ),
  HotkeySpec(
    action: HotkeyAction.volumeDown,
    label: '音量 -5',
    scope: HotkeyScope.player,
    defaultChord: 'ArrowDown',
  ),
  HotkeySpec(
    action: HotkeyAction.toggleMute,
    label: '静音切换',
    scope: HotkeyScope.player,
    defaultChord: 'M',
  ),
  HotkeySpec(
    action: HotkeyAction.toggleFullscreen,
    label: '全屏切换',
    scope: HotkeyScope.player,
    defaultChord: 'F11',
  ),
  HotkeySpec(
    action: HotkeyAction.screenshot,
    label: '视频截图',
    scope: HotkeyScope.player,
    defaultChord: 'S',
  ),
  HotkeySpec(
    action: HotkeyAction.speedDown,
    label: '减速 0.25×',
    scope: HotkeyScope.player,
    defaultChord: '[',
  ),
  HotkeySpec(
    action: HotkeyAction.speedUp,
    label: '加速 0.25×',
    scope: HotkeyScope.player,
    defaultChord: ']',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent0,
    label: '跳到 0%',
    scope: HotkeyScope.player,
    defaultChord: '0',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent1,
    label: '跳到 10%',
    scope: HotkeyScope.player,
    defaultChord: '1',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent2,
    label: '跳到 20%',
    scope: HotkeyScope.player,
    defaultChord: '2',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent3,
    label: '跳到 30%',
    scope: HotkeyScope.player,
    defaultChord: '3',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent4,
    label: '跳到 40%',
    scope: HotkeyScope.player,
    defaultChord: '4',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent5,
    label: '跳到 50%',
    scope: HotkeyScope.player,
    defaultChord: '5',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent6,
    label: '跳到 60%',
    scope: HotkeyScope.player,
    defaultChord: '6',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent7,
    label: '跳到 70%',
    scope: HotkeyScope.player,
    defaultChord: '7',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent8,
    label: '跳到 80%',
    scope: HotkeyScope.player,
    defaultChord: '8',
  ),
  HotkeySpec(
    action: HotkeyAction.seekPercent9,
    label: '跳到 90%',
    scope: HotkeyScope.player,
    defaultChord: '9',
  ),
  HotkeySpec(
    action: HotkeyAction.prevImage,
    label: '上一张',
    scope: HotkeyScope.viewer,
    defaultChord: 'ArrowLeft',
  ),
  HotkeySpec(
    action: HotkeyAction.nextImage,
    label: '下一张',
    scope: HotkeyScope.viewer,
    defaultChord: 'ArrowRight',
  ),
  HotkeySpec(
    action: HotkeyAction.zoomIn,
    label: '放大',
    scope: HotkeyScope.viewer,
    defaultChord: '=',
  ),
  HotkeySpec(
    action: HotkeyAction.zoomOut,
    label: '缩小',
    scope: HotkeyScope.viewer,
    defaultChord: '-',
  ),
  HotkeySpec(
    action: HotkeyAction.zoomFit,
    label: '适应屏幕',
    scope: HotkeyScope.viewer,
    defaultChord: '0',
  ),
  HotkeySpec(
    action: HotkeyAction.zoomActual,
    label: '实际大小',
    scope: HotkeyScope.viewer,
    defaultChord: '1',
  ),
  HotkeySpec(
    action: HotkeyAction.rotateImage,
    label: '顺时针旋转 90°',
    scope: HotkeyScope.viewer,
    defaultChord: 'R',
  ),
  HotkeySpec(
    action: HotkeyAction.imageInfo,
    label: '图片信息',
    scope: HotkeyScope.viewer,
    defaultChord: 'I',
  ),
  HotkeySpec(
    action: HotkeyAction.editImage,
    label: '编辑图片',
    scope: HotkeyScope.viewer,
    defaultChord: 'E',
  ),
  HotkeySpec(
    action: HotkeyAction.viewerFullscreen,
    label: '全屏',
    scope: HotkeyScope.viewer,
    defaultChord: 'F',
  ),
  HotkeySpec(
    action: HotkeyAction.undo,
    label: '撤销',
    scope: HotkeyScope.editor,
    defaultChord: 'Ctrl+Z',
  ),
  HotkeySpec(
    action: HotkeyAction.redo,
    label: '重做',
    scope: HotkeyScope.editor,
    defaultChord: 'Ctrl+Shift+Z',
  ),
  HotkeySpec(
    action: HotkeyAction.save,
    label: '保存/导出',
    scope: HotkeyScope.editor,
    defaultChord: 'Ctrl+S',
  ),
  HotkeySpec(
    action: HotkeyAction.compare,
    label: '按住对比原图',
    scope: HotkeyScope.editor,
    defaultChord: r'\',
  ),
];

final Map<HotkeyAction, HotkeySpec> _specByAction = {
  for (final s in hotkeyCatalog) s.action: s,
};

HotkeySpec hotkeySpecFor(HotkeyAction action) => _specByAction[action]!;

HotkeyAction? hotkeyActionFromName(String? name) {
  if (name == null) return null;
  for (final a in HotkeyAction.values) {
    if (a.name == name) return a;
  }
  return null;
}

/// 全部默认绑定（未绑定的动作值为 null）。
Map<HotkeyAction, HotkeyChord?> defaultHotkeyBindings() {
  return <HotkeyAction, HotkeyChord?>{
    for (final spec in hotkeyCatalog)
      spec.action: HotkeyChord.tryParse(spec.defaultChord),
  };
}

/// 用设置里的覆盖项（动作名 → 键字符串；null 表示清空）计算生效绑定。
/// 非法字符串/未知动作会被忽略并保留默认。
Map<HotkeyAction, HotkeyChord?> effectiveHotkeyBindings(
  Map<String, String?> overrides,
) {
  final result = defaultHotkeyBindings();
  for (final entry in overrides.entries) {
    final action = hotkeyActionFromName(entry.key);
    if (action == null) continue;
    final raw = entry.value;
    if (raw == null) {
      result[action] = null;
      continue;
    }
    final chord = HotkeyChord.tryParse(raw);
    if (chord != null) result[action] = chord;
  }
  return result;
}

/// 返回与 [chord] 冲突的动作（仅比较同一作用域，忽略 [action] 自身当前绑定）。
HotkeyAction? findHotkeyConflict({
  required HotkeyAction action,
  required HotkeyChord chord,
  required Map<HotkeyAction, HotkeyChord?> bindings,
}) {
  final scope = hotkeySpecFor(action).scope;
  for (final entry in bindings.entries) {
    if (entry.key == action) continue;
    final otherChord = entry.value;
    if (otherChord == null) continue;
    if (hotkeySpecFor(entry.key).scope != scope) continue;
    if (otherChord == chord) return entry.key;
  }
  return null;
}

/// 可作为全局（系统级）快捷键的动作：仅包含不依赖窗口焦点的播放控制。
const List<HotkeyAction> globalHotkeyActions = <HotkeyAction>[
  HotkeyAction.playPause,
  HotkeyAction.stop,
  HotkeyAction.previous,
  HotkeyAction.next,
  HotkeyAction.volumeUp,
  HotkeyAction.volumeDown,
  HotkeyAction.toggleMute,
];

/// 全局热键生效绑定：只读取覆盖表（无默认值），未绑定/非法/非全局动作不会出现在结果中。
Map<HotkeyAction, HotkeyChord?> effectiveGlobalHotkeyBindings(
  Map<String, String?> overrides,
) {
  final result = <HotkeyAction, HotkeyChord?>{
    for (final a in globalHotkeyActions) a: null,
  };
  for (final entry in overrides.entries) {
    final action = hotkeyActionFromName(entry.key);
    if (action == null || !result.containsKey(action)) continue;
    final raw = entry.value;
    if (raw == null) continue;
    final chord = HotkeyChord.tryParse(raw);
    if (chord != null) result[action] = chord;
  }
  return result;
}

/// 全局热键必须带至少一个修饰键，或是 F1–F12（避免抢占普通键盘输入）。
bool isValidGlobalHotkey(HotkeyChord chord) {
  if (chord.ctrl || chord.shift || chord.alt || chord.meta) return true;
  return RegExp(r'^F([1-9]|1[0-2])$').hasMatch(chord.key);
}

/// 返回写入/清除某个动作绑定后的新覆盖表（不修改入参）。
///
/// - [chord] 为 null 表示清除绑定：本地作用域写入 `null`（覆盖默认值为空绑定），全局作用域删除键（无绑定）。
/// - 本地作用域下与默认绑定相同则删除覆盖，保持覆盖表精简。
/// - [global] 为 true 时只处理 [globalHotkeyActions] 中的动作。
Map<String, String?> withHotkeyOverride(
  Map<String, String?> overrides,
  HotkeyAction action,
  HotkeyChord? chord, {
  bool global = false,
}) {
  final next = Map<String, String?>.of(overrides);
  if (global && !globalHotkeyActions.contains(action)) return next;
  if (chord == null) {
    if (global) {
      next.remove(action.name);
    } else {
      next[action.name] = null;
    }
    return next;
  }
  if (!global) {
    final def = HotkeyChord.tryParse(hotkeySpecFor(action).defaultChord);
    if (def == chord) {
      next.remove(action.name);
      return next;
    }
  }
  next[action.name] = chord.toStorage();
  return next;
}

/// 覆盖表里有效的自定义条目数（未知动作忽略）。
int countHotkeyOverrides(Map<String, String?> overrides) =>
    overrides.keys.where((k) => hotkeyActionFromName(k) != null).length;

/// 校验覆盖表内是否存在冲突（返回第一个冲突的动作对，用于设置页/恢复导入时提示）。
(HotkeyAction, HotkeyAction)? findAnyHotkeyConflict(
  Map<HotkeyAction, HotkeyChord?> bindings,
) {
  final seen = <HotkeyScope, Map<HotkeyChord, HotkeyAction>>{};
  for (final entry in bindings.entries) {
    final chord = entry.value;
    if (chord == null) continue;
    final scope = hotkeySpecFor(entry.key).scope;
    final scopeMap = seen.putIfAbsent(
      scope,
      () => <HotkeyChord, HotkeyAction>{},
    );
    final existing = scopeMap[chord];
    if (existing != null) return (existing, entry.key);
    scopeMap[chord] = entry.key;
  }
  return null;
}
