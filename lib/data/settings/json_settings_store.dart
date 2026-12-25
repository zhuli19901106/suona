import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/models/app_settings.dart';

class SettingsLoadResult {
  const SettingsLoadResult({
    required this.settings,
    this.fileExisted = false,
    this.wasCorrupted = false,
    this.corruptBackupPath,
  });

  final AppSettings settings;
  final bool fileExisted;
  final bool wasCorrupted;

  /// 损坏文件被备份到的路径（用于日志/提示）。
  final String? corruptBackupPath;
}

/// 基于单个 JSON 文件的设置存储：原子写入 + 损坏自愈（备份后使用默认值）。
class JsonSettingsStore {
  JsonSettingsStore(this.file);

  final File file;

  String get _tmpPath => '${file.path}.tmp';

  Future<SettingsLoadResult> load({bool isWindows = true}) async {
    if (!await file.exists()) {
      return SettingsLoadResult(
        settings: AppSettings.defaults(isWindows: isWindows),
        fileExisted: false,
      );
    }
    try {
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const FormatException('settings root is not a JSON object');
      }
      final migrated = migrateSettingsJson(Map<String, dynamic>.from(decoded));
      final settings = AppSettings.fromJson(migrated, isWindows: isWindows);
      return SettingsLoadResult(settings: settings, fileExisted: true);
    } catch (_) {
      final backupPath = await _quarantineCorruptFile();
      return SettingsLoadResult(
        settings: AppSettings.defaults(isWindows: isWindows),
        fileExisted: true,
        wasCorrupted: true,
        corruptBackupPath: backupPath,
      );
    }
  }

  Future<String?> _quarantineCorruptFile() async {
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final backup = File(
        p.join(file.parent.path, 'settings.corrupt-$stamp.json'),
      );
      try {
        await file.rename(backup.path);
        return backup.path;
      } catch (_) {
        // 无法移动（被占用等）时至少复制一份备份，然后尽量删除原文件避免下次继续报错。
        await file.copy(backup.path);
        return backup.path;
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> save(AppSettings settings) async {
    await file.parent.create(recursive: true);
    final tmp = File(_tmpPath);
    await tmp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    try {
      await tmp.rename(file.path);
    } catch (_) {
      // 某些平台/情况下 rename 不能覆盖已有文件：退回“复制覆盖 + 清理临时文件”。
      await tmp.copy(file.path);
      try {
        await tmp.delete();
      } catch (_) {
        // 临时文件清理失败不影响保存结果。
      }
    }
  }

  /// 清理遗留的临时文件（例如上次写入中途退出）。
  Future<void> cleanupTemp() async {
    try {
      final tmp = File(_tmpPath);
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {
      // ignore
    }
  }
}
