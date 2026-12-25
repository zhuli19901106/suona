import 'dart:io';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/theme/suona_theme.dart';
import '../core/models/app_settings.dart';
import '../data/db/suona_database.dart';
import '../data/settings/settings_controller.dart';
import '../features/mobile/mobile_shell.dart';
import '../features/shell/desktop_shell.dart';
import '../playback/playback_service.dart';
import '../platform/desktop/desktop_window_service.dart';

class SuonaApp extends StatelessWidget {
  const SuonaApp({
    super.key,
    required this.playback,
    required this.settings,
    required this.database,
    this.initialPaths = const <String>[],
    this.incomingPaths,
  });

  final PlaybackService playback;
  final SettingsController settings;
  final SuonaDatabase database;
  final List<String> initialPaths;

  /// 第二个实例转发过来的打开请求（单实例）。
  final Stream<List<String>>? incomingPaths;

  ThemeMode _themeModeFor(ThemeModeSetting mode) => switch (mode) {
    ThemeModeSetting.system => ThemeMode.system,
    ThemeModeSetting.light => ThemeMode.light,
    ThemeModeSetting.dark => ThemeMode.dark,
  };

  @override
  Widget build(BuildContext context) {
    final isDesktop = DesktopWindowService.isDesktop;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final themeMode = _themeModeFor(settings.settings.general.themeMode);
        return MaterialApp(
          title: 'Suona',
          debugShowCheckedModeBanner: false,
          theme: buildSuonaTheme(Brightness.light),
          darkTheme: buildSuonaTheme(Brightness.dark),
          themeMode: themeMode,
          home: isDesktop
              ? DesktopShell(
                  playback: playback,
                  settings: settings,
                  database: database,
                  initialPaths: initialPaths,
                  incomingPaths: incomingPaths,
                )
              : MobileShell(
                  playback: playback,
                  settings: settings,
                  database: database,
                  initialPaths: initialPaths,
                  incomingPaths: incomingPaths,
                ),
        );
      },
    );
  }
}

/// 供移动端/测试使用的路径判断（不涉及窗口）。
bool get isDesktopPlatform =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
