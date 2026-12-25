import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../media/media_classifier.dart';
import '../models/media_item.dart';
import '../utils/natural_compare.dart';

class ScannedMedia {
  const ScannedMedia({
    required this.video,
    required this.audio,
    required this.images,
  });

  final List<MediaItem> video;
  final List<MediaItem> audio;
  final List<MediaItem> images;

  bool get isEmpty => video.isEmpty && audio.isEmpty && images.isEmpty;

  /// 可进入播放队列的条目：视频在前、音频在后（各自已按自然文件名排序）。
  List<MediaItem> get playable => <MediaItem>[...video, ...audio];

  /// 混合文件夹的全部媒体：视频、音频、图片（各自已按自然文件名排序）。
  List<MediaItem> get all => <MediaItem>[...video, ...audio, ...images];
}

MediaItem? _fileToMediaItem(String path, MediaType type) {
  try {
    final file = File(path);
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file) return null;
    return MediaItem.fromSource(
      path,
      type: type,
      sizeBytes: stat.size,
      dateModifiedMs: stat.modified.millisecondsSinceEpoch,
    );
  } catch (_) {
    return null;
  }
}

/// 同步扫描目录（可在 isolate 中运行）。忽略隐藏目录与系统目录。
ScannedMedia scanMediaDirectorySync(
  String dirPath, {
  bool recursive = true,
  bool includeHidden = false,
}) {
  final video = <MediaItem>[];
  final audio = <MediaItem>[];
  final images = <MediaItem>[];

  bool skipDirName(String name) {
    if (name == r'$RECYCLE.BIN' || name == 'System Volume Information')
      return true;
    if (!includeHidden && name.startsWith('.')) return true;
    return false;
  }

  void visit(Directory dir) {
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final entity in entries) {
      final name = p.basename(entity.path);
      if (entity is Directory) {
        if (recursive && !skipDirName(name)) visit(entity);
        continue;
      }
      if (entity is! File) continue;
      if (!includeHidden && name.startsWith('.')) continue;
      final type = classifyMediaName(name);
      if (type == null) continue;
      final item = _fileToMediaItem(entity.path, type);
      if (item == null) continue;
      switch (type) {
        case MediaType.video:
          video.add(item);
        case MediaType.audio:
          audio.add(item);
        case MediaType.image:
          images.add(item);
      }
    }
  }

  visit(Directory(dirPath));
  video.sort((a, b) => naturalCompare(a.title, b.title));
  audio.sort((a, b) => naturalCompare(a.title, b.title));
  images.sort((a, b) => naturalCompare(a.title, b.title));
  return ScannedMedia(video: video, audio: audio, images: images);
}

/// 后台 isolate 扫描目录。
Future<ScannedMedia> scanMediaDirectory(
  String dirPath, {
  bool recursive = true,
  bool includeHidden = false,
}) {
  return Isolate.run(
    () => scanMediaDirectorySync(
      dirPath,
      recursive: recursive,
      includeHidden: includeHidden,
    ),
  );
}

/// 处理“打开文件/拖放/命令行参数”等混合路径输入：文件直接分类，文件夹递归扫描。
ScannedMedia scanPathsSync(
  List<String> paths, {
  bool recursive = true,
  bool includeHidden = false,
}) {
  final video = <MediaItem>[];
  final audio = <MediaItem>[];
  final images = <MediaItem>[];
  final seen = <String>{};

  void merge(ScannedMedia s) {
    for (final v in s.video) {
      if (seen.add(v.id)) video.add(v);
    }
    for (final a in s.audio) {
      if (seen.add(a.id)) audio.add(a);
    }
    for (final i in s.images) {
      if (seen.add(i.id)) images.add(i);
    }
  }

  for (final raw in paths) {
    final path = raw.trim();
    if (path.isEmpty) continue;
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      merge(
        scanMediaDirectorySync(
          path,
          recursive: recursive,
          includeHidden: includeHidden,
        ),
      );
    } else if (type == FileSystemEntityType.file) {
      final name = p.basename(path);
      final mediaType = classifyMediaName(name);
      if (mediaType == null) continue;
      final item = _fileToMediaItem(path, mediaType);
      if (item == null || !seen.add(item.id)) continue;
      switch (mediaType) {
        case MediaType.video:
          video.add(item);
        case MediaType.audio:
          audio.add(item);
        case MediaType.image:
          images.add(item);
      }
    }
  }
  video.sort((a, b) => naturalCompare(a.title, b.title));
  audio.sort((a, b) => naturalCompare(a.title, b.title));
  images.sort((a, b) => naturalCompare(a.title, b.title));
  return ScannedMedia(video: video, audio: audio, images: images);
}

Future<ScannedMedia> scanPaths(
  List<String> paths, {
  bool recursive = true,
  bool includeHidden = false,
}) {
  return Isolate.run(
    () => scanPathsSync(
      paths,
      recursive: recursive,
      includeHidden: includeHidden,
    ),
  );
}
