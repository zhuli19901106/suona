import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';

class M3uEntry {
  const M3uEntry({
    required this.uri,
    required this.title,
    required this.type,
    this.durationMs,
  });

  /// 规范化后的可播放来源 URI（file:// 或 content:// 等）。
  final String uri;
  final String title;
  final MediaType type;
  final int? durationMs;
}

class M3uParseResult {
  const M3uParseResult({
    required this.entries,
    this.skippedUnsupported = 0,
    this.skippedRemote = 0,
    this.skippedInvalid = 0,
  });

  final List<M3uEntry> entries;

  /// 图片/非媒体扩展名/未知协议。
  final int skippedUnsupported;

  /// http/https/rtsp 等网络地址（本版本不支持）。
  final int skippedRemote;

  /// 相对路径但缺少 baseDir、或无法识别。
  final int skippedInvalid;

  int get skippedTotal => skippedUnsupported + skippedRemote + skippedInvalid;
}

class M3uParser {
  const M3uParser._();

  static final RegExp _extInf = RegExp(
    r'^#EXTINF\s*:\s*(-?\d+(?:\.\d+)?)\s*,(.*)$',
    caseSensitive: false,
  );
  static final RegExp _windowsPath = RegExp(r'^[A-Za-z]:[\\/]');
  static final RegExp _remoteScheme = RegExp(
    r'^(https?|rtsp|rtsps|mms|mmsh|ftp|smb|nfs)://',
    caseSensitive: false,
  );
  static final RegExp _anyScheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://');

  /// 解析 M3U/M3U8 文本。相对路径相对 [baseDir]（文件系统路径）解析。
  static M3uParseResult parse(String text, {String? baseDir}) {
    var content = text;
    if (content.startsWith('\uFEFF')) content = content.substring(1);
    final lines = content.split(RegExp(r'\r\n|\r|\n'));

    final entries = <M3uEntry>[];
    var skippedUnsupported = 0;
    var skippedRemote = 0;
    var skippedInvalid = 0;

    Duration? pendingDuration;
    String? pendingTitle;

    var base = baseDir?.trim();
    if (base != null && base.startsWith('file://')) {
      base = filePathFromMediaUri(base);
    }
    if (base != null && base.isEmpty) base = null;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        final ext = _extInf.firstMatch(line);
        if (ext != null) {
          final seconds = double.tryParse(ext.group(1)!);
          pendingDuration = (seconds != null && seconds >= 0)
              ? Duration(milliseconds: (seconds * 1000).round())
              : null;
          final rawTitle = ext.group(2)!.trim();
          pendingTitle = rawTitle.isEmpty ? null : rawTitle;
        }
        // 其它注释/标签忽略；不把它当作条目。
        continue;
      }

      final duration = pendingDuration;
      final title = pendingTitle;
      pendingDuration = null;
      pendingTitle = null;

      final location = line;
      if (_remoteScheme.hasMatch(location)) {
        skippedRemote++;
        continue;
      }

      String? resolvedPathOrUri;
      if (location.startsWith('content://')) {
        resolvedPathOrUri = location;
      } else if (location.startsWith('file://')) {
        resolvedPathOrUri = filePathFromMediaUri(location);
        if (resolvedPathOrUri == null) {
          skippedInvalid++;
          continue;
        }
      } else if (_anyScheme.hasMatch(location)) {
        // 其它自定义 scheme 或无 // 的协议（如 rtsp:）暂不支持。
        if (RegExp(
          r'^(https?|rtsp|mms|ftp|smb):',
          caseSensitive: false,
        ).hasMatch(location)) {
          skippedRemote++;
        } else {
          skippedUnsupported++;
        }
        continue;
      } else if (_windowsPath.hasMatch(location) ||
          location.startsWith(r'\\') ||
          location.startsWith('/')) {
        resolvedPathOrUri = location;
      } else {
        // 相对路径
        if (base == null) {
          skippedInvalid++;
          continue;
        }
        final sep = base.contains('\\') ? '\\' : '/';
        final baseTrimmed = base.endsWith('\\') || base.endsWith('/')
            ? base.substring(0, base.length - 1)
            : base;
        final rel = base.contains('\\')
            ? location.replaceAll('/', '\\')
            : location.replaceAll('\\', '/');
        resolvedPathOrUri = '$baseTrimmed$sep$rel';
      }

      final looksLikeContentUri = resolvedPathOrUri.startsWith('content://');
      final isAbsolutePath =
          _windowsPath.hasMatch(resolvedPathOrUri) ||
          resolvedPathOrUri.startsWith('/') ||
          resolvedPathOrUri.startsWith(r'\\');
      if (!looksLikeContentUri && !isAbsolutePath) {
        skippedInvalid++;
        continue;
      }

      final MediaType? type;
      final String fileName;
      if (looksLikeContentUri) {
        final uri = normalizeMediaUri(resolvedPathOrUri);
        type = classifyMediaUri(uri);
        fileName = baseNameOf(_lastSegment(uri));
      } else {
        final path = resolvedPathOrUri;
        final uri = normalizeMediaUri(path);
        type = classifyMediaName(baseNameOf(path));
        if (type == null || type == MediaType.image) {
          skippedUnsupported++;
          continue;
        }
        entries.add(
          M3uEntry(
            uri: uri,
            title: (title != null && title.isNotEmpty)
                ? title
                : titleFromFileName(baseNameOf(path)),
            type: type,
            durationMs: duration?.inMilliseconds,
          ),
        );
        continue;
      }

      if (type == null || type == MediaType.image) {
        skippedUnsupported++;
        continue;
      }
      entries.add(
        M3uEntry(
          uri: resolvedPathOrUri.startsWith('content://')
              ? resolvedPathOrUri
              : normalizeMediaUri(resolvedPathOrUri),
          title: (title != null && title.isNotEmpty)
              ? title
              : titleFromFileName(fileName),
          type: type,
          durationMs: duration?.inMilliseconds,
        ),
      );
    }

    return M3uParseResult(
      entries: List<M3uEntry>.unmodifiable(entries),
      skippedUnsupported: skippedUnsupported,
      skippedRemote: skippedRemote,
      skippedInvalid: skippedInvalid,
    );
  }

  static String _lastSegment(String uri) {
    try {
      final segments = Uri.parse(uri).pathSegments;
      return segments.isEmpty ? uri : segments.last;
    } catch (_) {
      return uri;
    }
  }
}

class M3uWriter {
  const M3uWriter._();

  /// 输出 M3U8 文本（UTF-8，无 BOM）。本地文件输出绝对路径，content:// 保持 URI 形式。
  static String write(Iterable<M3uEntry> entries) {
    final buffer = StringBuffer('#EXTM3U\n');
    for (final e in entries) {
      final seconds = e.durationMs == null
          ? -1
          : (e.durationMs! / 1000).round();
      final title = e.title.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
      final location = e.uri.startsWith('file://')
          ? (filePathFromMediaUri(e.uri) ?? e.uri)
          : e.uri;
      buffer.writeln('#EXTINF:$seconds,$title');
      buffer.writeln(location);
    }
    return buffer.toString();
  }
}
