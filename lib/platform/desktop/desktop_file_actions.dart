import 'dart:io';

import 'package:flutter/services.dart';

/// Windows 原生文件操作：移到回收站、复制图片（文件 + 图像内容到剪贴板）。
class DesktopFileActions {
  DesktopFileActions._();

  static const MethodChannel _channel = MethodChannel('suona/window');

  /// 将文件移入 Windows 回收站。
  static Future<bool> recycleFile(String path) async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('recycleFile', path) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 把图片文件写入剪贴板：同时提供文件列表（CF_HDROP）与位图（CF_DIB）。
  static Future<bool> copyImageFile(String path) async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('copyImageFile', path) ?? false;
    } catch (_) {
      return false;
    }
  }
}
