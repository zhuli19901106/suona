import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/app/theme/suona_theme.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/data/settings/json_settings_store.dart';
import 'package:suona/data/settings/settings_controller.dart';
import 'package:suona/features/settings/hotkey_settings_dialog.dart';

void main() {
  testWidgets(
    'hotkey settings dialog renders all groups and toggles global switch',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_hotkey_ui_');
      final settings = SettingsController(
        store: JsonSettingsStore(File('${dir.path}/settings.json')),
        initial: AppSettings.defaults(isWindows: true),
        isWindows: true,
      );
      addTearDown(() async {
        settings.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.dark),
          home: Scaffold(
            body: Center(child: HotkeySettingsDialog(settings: settings)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('快捷键设置'), findsOneWidget);
      expect(find.text('应用'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('Space'), findsOneWidget);

      // 全局区在列表下方，滚动到“启用全局快捷键”并打开
      await tester.scrollUntilVisible(
        find.text('启用全局快捷键'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('启用全局快捷键'));
      await tester.pumpAndSettle();
      expect(settings.settings.hotkeys.globalEnabled, isTrue);
    },
  );
}
