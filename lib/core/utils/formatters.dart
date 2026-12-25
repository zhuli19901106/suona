/// 时间、大小等展示文本的统一格式化。
String formatDuration(Duration? duration, {bool alwaysShowHours = false}) {
  if (duration == null) return '--:--';
  final totalSeconds = duration.inMilliseconds <= 0
      ? 0
      : duration.inMilliseconds ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (hours > 0 || alwaysShowHours) {
    return '${hours > 0 ? hours : 0}:${two(minutes)}:${two(seconds)}';
  }
  return '${two(minutes)}:${two(seconds)}';
}

/// 例如 01:23:45（用于较长的总计时间，总是带小时位）。
String formatLongDuration(Duration? duration) =>
    formatDuration(duration, alwaysShowHours: true);

String formatBytes(int? bytes) {
  if (bytes == null || bytes < 0) return '--';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatSpeed(double rate) {
  // 1.0× / 1.5× / 1.25×；保留能精确表达的最短小数位，但整数倍速至少保留一位小数。
  var text = rate.toStringAsFixed(2);
  text = text.replaceFirst(RegExp(r'0$'), '');
  if (text.endsWith('.')) text = '${text}0';
  return '$text×';
}

String formatPercent(num ratio) => '${(ratio * 100).round()}%';

String formatResolution(int? width, int? height) {
  if (width == null || height == null || width <= 0 || height <= 0) return '--';
  return '$width×$height';
}

/// 播放记录里的位置文案：播到 mm:ss / 已播完 / 播放过。
String formatHistoryProgress({
  required Duration position,
  required bool completed,
}) {
  if (completed) return '已播完';
  if (position.inSeconds >= 5) return '播到 ${formatDuration(position)}';
  return '播放过';
}

String sanitizeFileName(String name, {String fallback = 'file'}) {
  final cleaned = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '')
      .trim();
  if (cleaned.isEmpty) return fallback;
  const reserved = {
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };
  if (reserved.contains(cleaned.toUpperCase())) return '_$cleaned';
  return cleaned;
}
