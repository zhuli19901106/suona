import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../media/media_classifier.dart';

/// 把用户输入/系统来源规范化为统一的媒体来源 URI。
///
/// - `content://...` 原样保留（Android MediaStore / SAF）
/// - 本地路径 → `file:///...`（Windows 盘符大写、分隔符统一为 `/`）
/// - 其它协议（http(s)、asset 等）原样保留
String normalizeMediaUri(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;
  if (s.startsWith('content://')) return s;
  if (s.startsWith('file://')) {
    final path = filePathFromMediaUri(s);
    if (path == null) return s;
    return uriFromFilePath(path);
  }
  if (_isWindowsAbsolutePath(s) || s.startsWith('/')) {
    return uriFromFilePath(s);
  }
  return s;
}

String uriFromFilePath(String path) {
  var normalized = path;
  if (_isWindowsAbsolutePath(normalized)) {
    normalized = normalized.replaceAll('/', '\\');
    // 盘符大写，便于跨来源去重。
    normalized = normalized[0].toUpperCase() + normalized.substring(1);
  }
  return Uri.file(
    normalized,
    windows: _isWindowsAbsolutePath(normalized),
  ).toString();
}

/// 仅对 `file://` URI 返回本地路径；`content://` 等返回 null。
String? filePathFromMediaUri(String uri) {
  if (!uri.startsWith('file://')) return null;
  final u = Uri.tryParse(uri);
  if (u == null) return null;
  final windowsPath = _isWindowsFileUri(u);
  try {
    var path = u.toFilePath(windows: windowsPath);
    if (windowsPath && path.length >= 2 && path[1] == ':') {
      path = path[0].toUpperCase() + path.substring(1);
    }
    return path;
  } catch (_) {
    return null;
  }
}

bool _isWindowsFileUri(Uri u) {
  if (u.path.length >= 3 && RegExp(r'^/[A-Za-z]:').hasMatch(u.path))
    return true;
  return u.host.isNotEmpty && u.host != 'localhost';
}

bool _isWindowsAbsolutePath(String s) {
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(s)) return true;
  if (s.startsWith(r'\\')) return true;
  return false;
}

/// 只用于比较/生成键的规范化：
/// - Windows 文件路径（盘符或 UNC）大小写不敏感，统一转小写；
/// - 其它（POSIX 路径、content://）保留大小写。
String canonicalMediaKeyUri(String uri) {
  final normalized = normalizeMediaUri(uri);
  if (normalized.startsWith('file://')) {
    final path = filePathFromMediaUri(normalized);
    if (path != null &&
        (RegExp(r'^[A-Za-z]:\\').hasMatch(path) || path.startsWith(r'\\'))) {
      return normalized.toLowerCase();
    }
  }
  return normalized;
}

String mediaKeyForUri(String uri) {
  return sha1.convert(utf8.encode(canonicalMediaKeyUri(uri))).toString();
}

class MediaItem {
  const MediaItem({
    required this.id,
    required this.type,
    required this.uri,
    required this.title,
    required this.fileName,
    this.mime,
    this.sizeBytes,
    this.durationMs,
    this.width,
    this.height,
    this.dateAddedMs,
    this.dateModifiedMs,
    this.artworkPath,
    this.thumbnailPath,
    this.artist,
    this.album,
    this.originPath,
    this.bucketId,
    this.bucketName,
    this.relativePath,
  });

  final String id;
  final MediaType type;
  final String uri;
  final String title;
  final String fileName;
  final String? mime;
  final int? sizeBytes;
  final int? durationMs;
  final int? width;
  final int? height;
  final int? dateAddedMs;
  final int? dateModifiedMs;
  final String? artworkPath;
  final String? thumbnailPath;
  final String? artist;
  final String? album;

  /// Android MediaStore 桶或 SAF 目录名；桌面为相对目录名。
  final String? bucketId;
  final String? bucketName;

  /// Android MediaStore RELATIVE_PATH（如 `Music/SuonaTest/`），用于定位所属目录。
  final String? relativePath;

  /// 直接可用的本地路径（file:// 时）或 Android DATA 路径（仅作展示缓存）。
  final String? originPath;

  Duration? get duration =>
      durationMs == null ? null : Duration(milliseconds: durationMs!);

  /// 从本地路径或 URI 构造一个基础媒体项（元数据后续补全）。
  /// [id] 为稳定媒体键（如 Android SAF 文档 URI 的哈希）；缺省按本地 URI 计算。
  factory MediaItem.fromSource(
    String source, {
    String? id,
    String? fileName,
    MediaType? type,
    String? title,
    String? mime,
    int? sizeBytes,
    int? durationMs,
    int? width,
    int? height,
    int? dateAddedMs,
    int? dateModifiedMs,
    String? artist,
    String? album,
    String? bucketId,
    String? bucketName,
    String? originPath,
    String? relativePath,
  }) {
    final uri = normalizeMediaUri(source);
    final resolvedFileName = fileName ?? _fileNameFromSource(source);
    final resolvedType =
        type ?? classifyMimeType(mime) ?? classifyMediaName(resolvedFileName);
    if (resolvedType == null) {
      throw ArgumentError.value(source, 'source', '无法识别媒体类型');
    }
    return MediaItem(
      id: id ?? mediaKeyForUri(uri),
      type: resolvedType,
      uri: uri,
      title: (title == null || title.trim().isEmpty)
          ? titleFromFileName(resolvedFileName)
          : title,
      fileName: resolvedFileName,
      mime: mime,
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      width: width,
      height: height,
      dateAddedMs: dateAddedMs,
      dateModifiedMs: dateModifiedMs,
      artist: artist,
      album: album,
      bucketId: bucketId,
      bucketName: bucketName,
      relativePath: relativePath,
      originPath: originPath ?? filePathFromMediaUri(uri),
    );
  }

  static String _fileNameFromSource(String source) {
    if (source.startsWith('file://')) {
      final path = filePathFromMediaUri(source);
      if (path != null) return baseNameOf(path);
    }
    if (source.startsWith('content://')) {
      try {
        final segments = Uri.parse(source).pathSegments;
        if (segments.isNotEmpty) return segments.last;
      } catch (_) {
        // ignore
      }
    }
    return baseNameOf(source.split('?').first);
  }

  MediaItem copyWith({
    String? title,
    String? fileName,
    String? mime,
    int? sizeBytes,
    int? durationMs,
    int? width,
    int? height,
    int? dateAddedMs,
    int? dateModifiedMs,
    String? artworkPath,
    String? thumbnailPath,
    String? artist,
    String? album,
    String? bucketId,
    String? bucketName,
    String? originPath,
    String? relativePath,
  }) {
    return MediaItem(
      id: id,
      type: type,
      uri: uri,
      title: title ?? this.title,
      fileName: fileName ?? this.fileName,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      durationMs: durationMs ?? this.durationMs,
      width: width ?? this.width,
      height: height ?? this.height,
      dateAddedMs: dateAddedMs ?? this.dateAddedMs,
      dateModifiedMs: dateModifiedMs ?? this.dateModifiedMs,
      artworkPath: artworkPath ?? this.artworkPath,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      bucketId: bucketId ?? this.bucketId,
      bucketName: bucketName ?? this.bucketName,
      relativePath: relativePath ?? this.relativePath,
      originPath: originPath ?? this.originPath,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'type': type.storageName,
      'uri': uri,
      'title': title,
      'fileName': fileName,
      'mime': mime,
      'sizeBytes': sizeBytes,
      'durationMs': durationMs,
      'width': width,
      'height': height,
      'dateAddedMs': dateAddedMs,
      'dateModifiedMs': dateModifiedMs,
      'artworkPath': artworkPath,
      'thumbnailPath': thumbnailPath,
      'artist': artist,
      'album': album,
      'bucketId': bucketId,
      'bucketName': bucketName,
      'relativePath': relativePath,
      'originPath': originPath,
    };
  }

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    final type = MediaTypeX.fromStorageName(json['type']);
    final uri = json['uri'] as String? ?? '';
    if (type == null || uri.isEmpty) {
      throw const FormatException('Invalid MediaItem JSON');
    }
    final fileName = json['fileName'] as String? ?? _fileNameFromSource(uri);
    return MediaItem(
      id: json['id'] as String? ?? mediaKeyForUri(uri),
      type: type,
      uri: uri,
      title: json['title'] as String? ?? titleFromFileName(fileName),
      fileName: fileName,
      mime: json['mime'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      dateAddedMs: (json['dateAddedMs'] as num?)?.toInt(),
      dateModifiedMs: (json['dateModifiedMs'] as num?)?.toInt(),
      artworkPath: json['artworkPath'] as String?,
      thumbnailPath: json['thumbnailPath'] as String?,
      artist: json['artist'] as String?,
      album: json['album'] as String?,
      bucketId: json['bucketId'] as String?,
      bucketName: json['bucketName'] as String?,
      relativePath: json['relativePath'] as String?,
      originPath: json['originPath'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MediaItem &&
      other.id == id &&
      other.uri == uri &&
      other.type == type;

  @override
  int get hashCode => Object.hash(id, uri, type);

  @override
  String toString() => 'MediaItem($type, $title, $uri)';
}
