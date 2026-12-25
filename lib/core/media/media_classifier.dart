import 'package:path/path.dart' as p;

enum MediaType { audio, video, image }

extension MediaTypeX on MediaType {
  String get storageName => name;

  static MediaType? fromStorageName(Object? value) {
    return switch (value) {
      'audio' => MediaType.audio,
      'video' => MediaType.video,
      'image' => MediaType.image,
      _ => null,
    };
  }
}

/// 图片/视频的扩展名（不区分大小写）。
const videoExtensions = <String>{
  'mp4',
  'm4v',
  'mkv',
  'webm',
  'avi',
  'mov',
  'wmv',
  'flv',
  'f4v',
  'ts',
  'm2ts',
  'mpg',
  'mpeg',
  'mpe',
  '3gp',
  '3g2',
  'ogv',
  'rmvb',
  'rm',
  'vob',
  'asf',
};

const audioExtensions = <String>{
  'mp3',
  'flac',
  'aac',
  'm4a',
  'm4b',
  'alac',
  'wav',
  'ogg',
  'oga',
  'opus',
  'wma',
  'ape',
  'aiff',
  'aif',
  'aifc',
  'amr',
  'dsf',
  'dff',
};

const imageExtensions = <String>{
  'jpg',
  'jpeg',
  'jpe',
  'png',
  'webp',
  'gif',
  'bmp',
  'dib',
  'ico',
  'tif',
  'tiff',
  'avif',
  'heic',
  'heif',
};

/// 仅用于“手动添加外挂字幕”选择器过滤。
const subtitleExtensions = <String>{'srt', 'ass', 'ssa', 'vtt'};

/// 播放列表导入导出。
const playlistExtensions = <String>{'m3u', 'm3u8', 'pls'};

/// 按文件名/URI 的扩展名识别媒体类型（不校验文件是否可解码）。
MediaType? classifyMediaExtension(String? extension) {
  if (extension == null) return null;
  final ext = extension.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
  if (videoExtensions.contains(ext)) return MediaType.video;
  if (audioExtensions.contains(ext)) return MediaType.audio;
  if (imageExtensions.contains(ext)) return MediaType.image;
  return null;
}

String? extensionFromName(String name) {
  final base = name.replaceAll('\\', '/').split('/').last;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return null;
  return base.substring(dot + 1).toLowerCase();
}

MediaType? classifyMediaName(String name) {
  return classifyMediaExtension(extensionFromName(name));
}

/// 支持 content://、file:// 以及普通路径/URL。
MediaType? classifyMediaUri(String uri) {
  String candidate = uri;
  if (uri.startsWith('content://')) {
    candidate = uri.split('?').first;
    // MediaStore 的 display name 往往不在 URI 里，此时返回 null，由 MIME/DB 兜底。
    try {
      final segments = Uri.parse(uri).pathSegments;
      if (segments.isNotEmpty) candidate = segments.last;
    } catch (_) {
      // ignore, fall through to extension check on raw string
    }
  } else if (uri.startsWith('file://')) {
    try {
      final parsed = Uri.parse(uri);
      candidate = parsed.pathSegments.isEmpty ? uri : parsed.pathSegments.last;
    } catch (_) {
      candidate = uri;
    }
  } else {
    candidate = uri.split('?').first;
  }
  // 某些 content URI 以数字 id 结尾，没有扩展名（例如 MediaStore 的
  // content://media/external/video/media/42）；先按路径里的类型段兜底。
  final byExt =
      classifyMediaName(candidate) ??
      classifyMediaExtension(extensionFromName(uri.split('?').first));
  if (byExt != null) return byExt;
  if (uri.startsWith('content://')) {
    final segments = Uri.tryParse(uri)?.pathSegments ?? const <String>[];
    for (final segment in segments) {
      switch (segment) {
        case 'audio':
          return MediaType.audio;
        case 'video':
          return MediaType.video;
        case 'image':
        case 'images':
          return MediaType.image;
      }
    }
  }
  return null;
}

/// 由 MIME 粗分媒体类型，用于 Android MediaStore。
MediaType? classifyMimeType(String? mime) {
  if (mime == null) return null;
  final m = mime.toLowerCase();
  if (m.startsWith('video/')) return MediaType.video;
  if (m.startsWith('audio/')) return MediaType.audio;
  if (m.startsWith('image/')) return MediaType.image;
  return null;
}

bool isSupportedSubtitleName(String name) {
  return subtitleExtensions.contains(extensionFromName(name));
}

bool isSupportedMediaName(String name) => classifyMediaName(name) != null;

/// 取路径/URI 的最后一段文件名（处理 `/` 与 `\`）。
String baseNameOf(String pathOrUri) {
  final normalized = pathOrUri.replaceAll('\\', '/');
  final trimmed = normalized.endsWith('/')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
  final slash = trimmed.lastIndexOf('/');
  return slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
}

String titleFromFileName(String fileName) {
  final base = baseNameOf(fileName);
  final dot = base.lastIndexOf('.');
  if (dot > 0) return base.substring(0, dot);
  return base.isEmpty ? fileName : base;
}

/// 给规范化后的路径使用；避免依赖当前运行平台（便于单测）。
String fileNameOfPath(String path) => p.basename(path);
