import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/models/hotkeys.dart';
import 'package:suona/platform/desktop/hotkey_keymap.dart';

void main() {
  group('hotkey keymap lookups', () {
    test(
      'chordActionsFromBindings filters by scope and skips null/unknown keys',
      () {
        final bindings = <HotkeyAction, HotkeyChord?>{
          HotkeyAction.imageInfo: HotkeyChord.tryParse('J'),
          HotkeyAction.zoomIn: HotkeyChord.tryParse('='),
          HotkeyAction.undo: HotkeyChord.tryParse('Ctrl+Z'),
          HotkeyAction.compare: HotkeyChord.tryParse(r'\'),
          HotkeyAction.save: HotkeyChord.tryParse('Ctrl+S'),
          HotkeyAction.stop: null,
          HotkeyAction.openFile: const HotkeyChord('NotAKey'),
        };
        final viewer = chordActionsFromBindings(
          bindings,
          scopes: const <HotkeyScope>{HotkeyScope.viewer},
        );
        expect(viewer.length, 2);
        expect(viewer[HotkeyChord.tryParse('J')!], HotkeyAction.imageInfo);
        expect(viewer[HotkeyChord.tryParse('=')!], HotkeyAction.zoomIn);
        expect(viewer.containsKey(HotkeyChord.tryParse('Ctrl+Z')!), isFalse);

        final editor = chordActionsFromBindings(
          bindings,
          scopes: const <HotkeyScope>{HotkeyScope.editor},
        );
        expect(editor[HotkeyChord.tryParse('Ctrl+Z')!], HotkeyAction.undo);
        expect(editor[HotkeyChord.tryParse(r'\')!], HotkeyAction.compare);
        expect(editor[HotkeyChord.tryParse('Ctrl+S')!], HotkeyAction.save);
        expect(editor.length, 3);
      },
    );

    test('chordActionsFromOverrides defaults to app+player scopes only', () {
      final map = chordActionsFromOverrides(<String, String?>{
        'imageInfo': 'J',
        'openFile': 'Ctrl+Alt+O',
        'playPause': 'Ctrl+Alt+P',
        'next': null,
      });
      expect(map[HotkeyChord.tryParse('Ctrl+Alt+O')!], HotkeyAction.openFile);
      expect(map[HotkeyChord.tryParse('Ctrl+Alt+P')!], HotkeyAction.playPause);
      expect(map.containsKey(HotkeyChord.tryParse('J')!), isFalse);
      expect(map.containsKey(HotkeyChord.tryParse('N')!), isFalse);
      expect(map.containsKey(HotkeyChord.tryParse('Space')!), isFalse);
      // 未覆盖的播放动作保留默认键
      expect(map[HotkeyChord.tryParse('M')!], HotkeyAction.toggleMute);
      expect(map[HotkeyChord.tryParse('F11')!], HotkeyAction.toggleFullscreen);
      expect(map[HotkeyChord.tryParse('Ctrl+[')!], HotkeyAction.previous);
      // next 已被覆盖清空，默认的 Ctrl+] 不再生效
      expect(map.containsKey(HotkeyChord.tryParse('Ctrl+]')!), isFalse);
    });

    test(
      'viewer/editor scope overrides resolve through effective bindings',
      () {
        final bindings = effectiveHotkeyBindings(<String, String?>{
          'imageInfo': 'J',
          'save': 'Ctrl+Alt+S',
        });
        final viewer = chordActionsFromBindings(
          bindings,
          scopes: const <HotkeyScope>{HotkeyScope.viewer},
        );
        expect(viewer[HotkeyChord.tryParse('J')!], HotkeyAction.imageInfo);
        expect(viewer.containsKey(HotkeyChord.tryParse('I')!), isFalse);
        final editor = chordActionsFromBindings(
          bindings,
          scopes: const <HotkeyScope>{HotkeyScope.editor},
        );
        expect(editor[HotkeyChord.tryParse('Ctrl+Alt+S')!], HotkeyAction.save);
        expect(editor.containsKey(HotkeyChord.tryParse('Ctrl+S')!), isFalse);
      },
    );
  });
}
