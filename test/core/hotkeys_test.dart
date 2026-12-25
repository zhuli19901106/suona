import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/models/hotkeys.dart';

void main() {
  group('HotkeyChord parsing', () {
    test('round trips simple and modified chords', () {
      for (final raw in [
        'Space',
        'Ctrl+O',
        'Ctrl+Shift+O',
        'Shift+ArrowLeft',
        'F3',
        'F12',
        '[',
        ']',
        r'\',
        '=',
        '-',
        '0',
        'Ctrl+Shift+Z',
        'Ctrl+S',
        'Meta+K',
        'Alt+Enter',
      ]) {
        final chord = HotkeyChord.tryParse(raw);
        expect(chord, isNotNull, reason: raw);
        expect(chord!.toStorage(), raw, reason: raw);
        expect(HotkeyChord.tryParse(chord.toStorage()), chord);
      }
    });

    test('normalizes modifier order, case and aliases', () {
      expect(HotkeyChord.tryParse('shift+ctrl+z')!.toStorage(), 'Ctrl+Shift+Z');
      expect(HotkeyChord.tryParse('control + o')!.toStorage(), 'Ctrl+O');
      expect(HotkeyChord.tryParse('option+space')!.toStorage(), 'Alt+Space');
      expect(HotkeyChord.tryParse('win+k')!.toStorage(), 'Meta+K');
      expect(HotkeyChord.tryParse('Esc')!.toStorage(), 'Escape');
      expect(HotkeyChord.tryParse('digit5')!.toStorage(), '5');
      expect(HotkeyChord.tryParse('KeyO')!.toStorage(), 'O');
      // 重复修饰键合并
      expect(HotkeyChord.tryParse('Ctrl+Control+O')!.toStorage(), 'Ctrl+O');
    });

    test('rejects invalid chords', () {
      for (final raw in [
        '',
        '   ',
        'Ctrl',
        'Ctrl+',
        '+O',
        'Ctrl+Shift',
        'Ctrl+A+B',
        'NotAKey',
        'Hyper+O',
      ]) {
        expect(HotkeyChord.tryParse(raw), isNull, reason: '"$raw"');
      }
      expect(HotkeyChord.tryParse(null), isNull);
    });

    test('displayLabel uses arrows for direction keys', () {
      final chord = HotkeyChord.tryParse('Ctrl+Shift+ArrowLeft')!;
      expect(chord.displayLabel, 'Ctrl+Shift+←');
      expect(HotkeyChord.tryParse('Space')!.displayLabel, 'Space');
      expect(HotkeyChord.tryParse('=')!.displayLabel, '=');
    });

    test('equality is independent of construction', () {
      final a = const HotkeyChord('Z', ctrl: true, shift: true);
      final b = HotkeyChord.tryParse('Shift+Ctrl+Z')!;
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == const HotkeyChord('Z', ctrl: true), isFalse);
    });
  });

  group('Hotkey catalog and bindings', () {
    test('previous is listed before next in player/global hotkey order', () {
      int idx(HotkeyAction a) => hotkeyCatalog.indexWhere((s) => s.action == a);
      expect(idx(HotkeyAction.previous), lessThan(idx(HotkeyAction.next)));
      expect(
        globalHotkeyActions.indexOf(HotkeyAction.previous),
        lessThan(globalHotkeyActions.indexOf(HotkeyAction.next)),
      );
    });

    test('catalog covers every action exactly once with valid defaults', () {
      expect(
        hotkeyCatalog.map((s) => s.action).toSet(),
        HotkeyAction.values.toSet(),
      );
      expect(hotkeyCatalog.length, HotkeyAction.values.length);
      for (final spec in hotkeyCatalog) {
        if (spec.defaultChord != null) {
          expect(
            HotkeyChord.tryParse(spec.defaultChord),
            isNotNull,
            reason: spec.action.name,
          );
        }
        expect(spec.label.trim().isNotEmpty, isTrue);
      }
    });

    test('default bindings have no conflicts inside each scope', () {
      final bindings = defaultHotkeyBindings();
      expect(findAnyHotkeyConflict(bindings), isNull);
      expect(bindings[HotkeyAction.playPause], const HotkeyChord('Space'));
      expect(bindings[HotkeyAction.stop], isNull);
      expect(
        bindings[HotkeyAction.seekBack30],
        const HotkeyChord('ArrowLeft', shift: true),
      );
      expect(bindings[HotkeyAction.next], const HotkeyChord(']', ctrl: true));
      expect(
        bindings[HotkeyAction.previous],
        const HotkeyChord('[', ctrl: true),
      );
      expect(bindings[HotkeyAction.compare], const HotkeyChord(r'\'));
      expect(bindings[HotkeyAction.seekPercent9], const HotkeyChord('9'));
    });

    test('effective bindings apply overrides, clearing and ignore invalid', () {
      final effective = effectiveHotkeyBindings({
        'playPause': 'K',
        'next': null,
        'previous': 'not a key',
        'unknownAction': 'X',
        'seekBack5': 'J',
      });
      expect(effective[HotkeyAction.playPause], const HotkeyChord('K'));
      expect(effective[HotkeyAction.next], isNull);
      expect(
        effective[HotkeyAction.previous],
        const HotkeyChord('[', ctrl: true),
      ); // 非法覆盖被忽略
      expect(effective[HotkeyAction.seekBack5], const HotkeyChord('J'));
      // 其余保持默认
      expect(
        effective[HotkeyAction.seekForward5],
        const HotkeyChord('ArrowRight'),
      );
      expect(
        effective[HotkeyAction.openFile],
        const HotkeyChord('O', ctrl: true),
      );
    });

    test('findHotkeyConflict is scoped and ignores self', () {
      final bindings = defaultHotkeyBindings();
      // player 作用域内 Space 已被 playPause 占用
      expect(
        findHotkeyConflict(
          action: HotkeyAction.next,
          chord: const HotkeyChord('Space'),
          bindings: bindings,
        ),
        HotkeyAction.playPause,
      );
      // 不同作用域可复用同一按键：viewer 的 '0' (zoomFit) 与 player 的 '0' (seekPercent0)
      expect(
        findHotkeyConflict(
          action: HotkeyAction.zoomFit,
          chord: const HotkeyChord('9'),
          bindings: bindings,
        ),
        isNull,
      );
      // 同作用域内 viewer 的 ArrowLeft 已被 prevImage 占用
      expect(
        findHotkeyConflict(
          action: HotkeyAction.zoomIn,
          chord: const HotkeyChord('ArrowLeft'),
          bindings: bindings,
        ),
        HotkeyAction.prevImage,
      );
      // 自身当前绑定不冲突
      expect(
        findHotkeyConflict(
          action: HotkeyAction.playPause,
          chord: const HotkeyChord('Space'),
          bindings: bindings,
        ),
        isNull,
      );
      // 清空后的 action 不算占用
      final cleared = Map<HotkeyAction, HotkeyChord?>.of(bindings)
        ..[HotkeyAction.playPause] = null;
      expect(
        findHotkeyConflict(
          action: HotkeyAction.next,
          chord: const HotkeyChord('Space'),
          bindings: cleared,
        ),
        isNull,
      );
    });

    test('findAnyHotkeyConflict detects a conflict after rebinding', () {
      final bindings = defaultHotkeyBindings();
      bindings[HotkeyAction.next] = const HotkeyChord('Space');
      final conflict = findAnyHotkeyConflict(bindings);
      expect(conflict, isNotNull);
      expect(
        {conflict!.$1, conflict.$2},
        {HotkeyAction.playPause, HotkeyAction.next},
      );
    });

    test('specs for actions', () {
      expect(hotkeySpecFor(HotkeyAction.playPause).scope, HotkeyScope.player);
      expect(hotkeySpecFor(HotkeyAction.openFile).scope, HotkeyScope.app);
      expect(hotkeySpecFor(HotkeyAction.editImage).scope, HotkeyScope.viewer);
      expect(hotkeySpecFor(HotkeyAction.undo).scope, HotkeyScope.editor);
      expect(hotkeyActionFromName('screenshot'), HotkeyAction.screenshot);
      expect(hotkeyActionFromName('nope'), isNull);
      expect(hotkeyActionFromName(null), isNull);
    });

    test(
      'withHotkeyOverride writes, resets and clears local/global bindings',
      () {
        // 本地：默认绑定不写覆盖；与默认不同的写入；清空写 null
        expect(
          withHotkeyOverride(
            const <String, String?>{},
            HotkeyAction.openFile,
            HotkeyChord.tryParse('Ctrl+O'),
          ),
          isEmpty,
        );
        final rebound = withHotkeyOverride(
          const <String, String?>{},
          HotkeyAction.openFile,
          HotkeyChord.tryParse('Ctrl+Alt+O'),
        );
        expect(rebound, {'openFile': 'Ctrl+Alt+O'});
        final cleared = withHotkeyOverride(
          rebound,
          HotkeyAction.openFile,
          null,
        );
        expect(cleared, {'openFile': null});
        expect(effectiveHotkeyBindings(cleared)[HotkeyAction.openFile], isNull);
        // 原有覆盖表不被修改
        expect(rebound, {'openFile': 'Ctrl+Alt+O'});
        // 全局：写入与移除；非全局动作被忽略
        final g = withHotkeyOverride(
          const <String, String?>{},
          HotkeyAction.playPause,
          HotkeyChord.tryParse('Ctrl+Alt+P'),
          global: true,
        );
        expect(g, {'playPause': 'Ctrl+Alt+P'});
        expect(
          withHotkeyOverride(g, HotkeyAction.playPause, null, global: true),
          isEmpty,
        );
        expect(
          withHotkeyOverride(
            const <String, String?>{},
            HotkeyAction.openFile,
            HotkeyChord.tryParse('Ctrl+Alt+O'),
            global: true,
          ),
          isEmpty,
        );
      },
    );

    test(
      'global bindings have no defaults and validate modifiers / function keys',
      () {
        final empty = effectiveGlobalHotkeyBindings(const <String, String?>{});
        expect(empty.keys.toSet(), globalHotkeyActions.toSet());
        expect(empty.values.every((c) => c == null), isTrue);
        final eff = effectiveGlobalHotkeyBindings({
          'playPause': 'Ctrl+Alt+P',
          'next': 'Ctrl+Alt+N',
          'openFile': 'Ctrl+O',
          'stop': 'bad+',
        });
        expect(eff[HotkeyAction.playPause], HotkeyChord.tryParse('Ctrl+Alt+P'));
        expect(eff[HotkeyAction.next], HotkeyChord.tryParse('Ctrl+Alt+N'));
        expect(eff.containsKey(HotkeyAction.openFile), isFalse);
        expect(eff[HotkeyAction.stop], isNull);
        expect(
          isValidGlobalHotkey(HotkeyChord.tryParse('Ctrl+Alt+P')!),
          isTrue,
        );
        expect(isValidGlobalHotkey(HotkeyChord.tryParse('F9')!), isTrue);
        expect(isValidGlobalHotkey(HotkeyChord.tryParse('Shift+F2')!), isTrue);
        expect(isValidGlobalHotkey(HotkeyChord.tryParse('P')!), isFalse);
        expect(isValidGlobalHotkey(HotkeyChord.tryParse('Space')!), isFalse);
        expect(
          isValidGlobalHotkey(
            HotkeyChord.tryParse('F13') ?? const HotkeyChord('X'),
          ),
          isFalse,
        );
        // 全局作用域内的冲突检测
        final conflict = findHotkeyConflict(
          action: HotkeyAction.next,
          chord: HotkeyChord.tryParse('Ctrl+Alt+P')!,
          bindings: eff,
        );
        expect(conflict, HotkeyAction.playPause);
        expect(
          countHotkeyOverrides({'playPause': 'Ctrl+Alt+P', 'nope': 'X'}),
          1,
        );
      },
    );

    test('only arrow seek/volume actions repeat while held', () {
      for (final action in <HotkeyAction>[
        HotkeyAction.seekBack5,
        HotkeyAction.seekForward5,
        HotkeyAction.seekBack30,
        HotkeyAction.seekForward30,
        HotkeyAction.volumeUp,
        HotkeyAction.volumeDown,
      ]) {
        expect(action.repeatsWhileHeld, isTrue, reason: action.name);
      }
      for (final action in <HotkeyAction>[
        HotkeyAction.playPause,
        HotkeyAction.next,
        HotkeyAction.toggleFullscreen,
        HotkeyAction.zoomIn,
        HotkeyAction.editImage,
      ]) {
        expect(action.repeatsWhileHeld, isFalse, reason: action.name);
      }
    });
  });
}
