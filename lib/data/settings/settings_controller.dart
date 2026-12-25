import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/models/app_settings.dart';
import 'json_settings_store.dart';

/// 设置控制器：内存态即时通知 UI，300ms 防抖原子写盘；退出前可 [flush]。
class SettingsController extends ChangeNotifier {
  SettingsController({
    required JsonSettingsStore store,
    required AppSettings initial,
    required bool isWindows,
    this.loadedFromCorruptFile = false,
  }) : _store = store,
       _settings = initial,
       _isWindows = isWindows;

  final JsonSettingsStore _store;
  final bool _isWindows;
  final bool loadedFromCorruptFile;
  AppSettings _settings;
  Timer? _saveTimer;
  bool _disposed = false;

  AppSettings get settings => _settings;

  static Future<SettingsController> load({
    required String path,
    required bool isWindows,
  }) async {
    final store = JsonSettingsStore(File(path));
    await store.cleanupTemp();
    final result = await store.load(isWindows: isWindows);
    return SettingsController(
      store: store,
      initial: result.settings,
      isWindows: isWindows,
      loadedFromCorruptFile: result.wasCorrupted,
    );
  }

  void update(AppSettings Function(AppSettings current) mutate) {
    if (_disposed) return;
    final next = mutate(_settings);
    _settings = next;
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _store.save(_settings);
  }

  Future<void> resetSection(String section) async {
    update((s) => s.resetSection(section, isWindows: _isWindows));
    await flush();
  }

  Future<void> resetAll() async {
    update((_) => AppSettings.defaults(isWindows: _isWindows));
    await flush();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }
}
