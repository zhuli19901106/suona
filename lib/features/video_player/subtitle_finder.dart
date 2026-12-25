import '../../core/media/media_classifier.dart';

/// 给定视频文件名和同目录文件名列表，按优先级挑出可以作为外挂字幕的文件。
///
/// 匹配规则：
/// - 扩展名为 srt / ass / ssa / vtt；
/// - 文件名（去扩展名）与视频名（去扩展名）忽略大小写相等，或以 `视频名.` 开头；
/// - 排序：完全同名优先 → 含中文语言标记（zh/chs/cht/chi/中文/简/繁）优先 → 其余按自然顺序。
List<String> findSiblingSubtitles(
  String videoFileName,
  Iterable<String> siblingFileNames,
) {
  final videoBase = baseNameOf(videoFileName);
  final dot = videoBase.lastIndexOf('.');
  final stem = (dot > 0 ? videoBase.substring(0, dot) : videoBase)
      .toLowerCase();
  if (stem.isEmpty) return const <String>[];

  final exact = <String>[];
  final chinese = <String>[];
  final others = <String>[];

  for (final candidate in siblingFileNames) {
    final name = baseNameOf(candidate);
    final cDot = name.lastIndexOf('.');
    if (cDot <= 0) continue;
    final ext = name.substring(cDot + 1).toLowerCase();
    if (!subtitleExtensions.contains(ext)) continue;
    final candidateStem = name.substring(0, cDot).toLowerCase();
    if (candidateStem == stem) {
      exact.add(candidate);
      continue;
    }
    if (candidateStem.startsWith('$stem.')) {
      final tag = candidateStem.substring(stem.length + 1);
      if (_looksChinese(tag)) {
        chinese.add(candidate);
      } else {
        others.add(candidate);
      }
    }
  }

  int byLowerName(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  exact.sort(byLowerName);
  chinese.sort(byLowerName);
  others.sort(byLowerName);
  return List<String>.unmodifiable(<String>[...exact, ...chinese, ...others]);
}

bool _looksChinese(String tag) {
  final t = tag.toLowerCase();
  if (t.contains('zh') ||
      t.contains('chs') ||
      t.contains('cht') ||
      t.contains('chi'))
    return true;
  if (t.contains('中文') ||
      t.contains('简') ||
      t.contains('繁') ||
      t.contains('中字'))
    return true;
  return false;
}
