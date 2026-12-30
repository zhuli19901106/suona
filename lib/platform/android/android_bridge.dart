import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';

/// MediaStore 目录聚合结果（移动端“目录”视图用）。
class MediaFolder {
  const MediaFolder({
    required this.path,
    required this.name,
    required this.count,
  });

  /// RELATIVE_PATH（API 29+），如 `Music/SuonaTest/`；根目录为空串。
  final String path;
  final String name;
  final int count;
}

/// Android 平台桥接（Kotlin 侧见 `MainActivity.kt`，通道 `suona/android`）。
///
/// - `getInitialMedia`：解析启动 Intent（ACTION_VIEW / ACTION_SEND）为本地可播放路径；
/// - `onIncomingMedia`：应用运行期间再次收到打开请求（onNewIntent）；
/// - `saveImageToGallery`：把编辑后的图片写入系统相册 `Pictures/Suona`（API 29+ 走 MediaStore）；
/// - `hasMediaPermissions` / `requestMediaPermissions` / `openAppSettings`：媒体读取权限；
/// - `queryMedia`：MediaStore 媒体库列表（音频/视频/图片，返回 content:// 媒体项）；
/// - `resolveMediaUri`：把 content:// 媒体项复制到 `cache/incoming/<名称>`，供 mpv / 图片查看器读取。
///
/// 所有方法都只在 Android 上工作；其它平台直接返回空值，不触碰通道。
class AndroidBridge {
  AndroidBridge._();

  static const MethodChannel _channel = MethodChannel('suona/android');
  static final StreamController<String> _incoming =
      StreamController<String>.broadcast();
  static bool _initialized = false;

  static bool get isSupported => Platform.isAndroid;

  /// 运行期间通过 VIEW/SEND 打开的新文件路径。
  static Stream<String> get incomingMedia => _incoming.stream;

  /// 注册原生回调（仅 Android 调用一次）。
  static void ensureInitialized() {
    if (_initialized || !isSupported) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingMedia') {
        final path = call.arguments as String?;
        if (path != null && path.isNotEmpty && !_incoming.isClosed) {
          _incoming.add(path);
        }
      }
      return null;
    });
  }

  /// 启动应用时 Intent 携带的媒体路径（无则返回 null）。
  static Future<String?> getInitialMedia() async {
    if (!isSupported) return null;
    try {
      final path = await _channel.invokeMethod<String>('getInitialMedia');
      return (path == null || path.isEmpty) ? null : path;
    } catch (_) {
      return null;
    }
  }

  /// 把图片字节保存到系统相册。返回 `content://` URI（API 29+）或本地文件路径（旧版本）。
  static Future<String?> saveImageToGallery({
    required Uint8List bytes,
    required String name,
    required String mime,
  }) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<String>(
        'saveImageToGallery',
        <String, Object>{'bytes': bytes, 'name': name, 'mime': mime},
      );
    } catch (_) {
      return null;
    }
  }

  /// 是否已拥有读取音频、视频、图片的权限（Android 13+ 为 READ_MEDIA_*，旧版为存储读取）。
  static Future<bool> hasMediaPermissions() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasMediaPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 弹出系统权限请求；返回请求结束后是否已获得全部媒体读取权限。
  static Future<bool> requestMediaPermissions() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestMediaPermissions') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 打开本应用的系统设置页（权限被永久拒绝时引导用户手动开启）。
  static Future<void> openAppSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }

  /// 分页查询系统媒体库（只返回元数据，`MediaItem.uri` 仍是 `content://`）。
  ///
  /// 真机媒体库可能上万条，按 [offset]/[limit] 增量加载；[hasMore] 通过多取一条判断。
  /// [folder] 非空时只查该目录（RELATIVE_PATH / 旧系统相对目录），用于目录详情页。
  static Future<({List<MediaItem> items, bool hasMore})> queryLibrary(
    MediaType type, {
    int offset = 0,
    int limit = 80,
    String? folder,
    String? search,
    String? sortField,
    bool? sortAsc,
  }) async {
    if (!isSupported) {
      return (items: const <MediaItem>[], hasMore: false);
    }
    final kind = switch (type) {
      MediaType.audio => 'audio',
      MediaType.video => 'video',
      MediaType.image => 'image',
    };
    final keyword = search?.trim();
    final raw = await _channel.invokeMethod<List<Object?>>(
      'queryMedia',
      <String, Object>{
        'type': kind,
        'offset': offset,
        'limit': limit + 1,
        if (folder != null) 'folder': folder,
        if (keyword != null && keyword.isNotEmpty) 'search': keyword,
        if (sortField != null) 'sortField': sortField,
        if (sortAsc != null) 'sortAsc': sortAsc,
      },
    );
    final parsed = parseLibraryItems(raw, type);
    final hasMore = parsed.length > limit;
    return (
      items: hasMore ? parsed.sublist(0, limit) : parsed,
      hasMore: hasMore,
    );
  }

  /// 查询媒体库目录列表（只按目录聚合，不拉取全部媒体元数据）。
  static Future<List<MediaFolder>> queryLibraryFolders(MediaType type) async {
    if (!isSupported) return const <MediaFolder>[];
    final kind = switch (type) {
      MediaType.audio => 'audio',
      MediaType.video => 'video',
      MediaType.image => 'image',
    };
    final raw = await _channel.invokeMethod<List<Object?>>(
      'queryMediaFolders',
      <String, Object>{'type': kind},
    );
    return parseLibraryFolders(raw);
  }

  /// 把原生 `queryMediaFolders` 返回的列表转换为 [MediaFolder]（纯逻辑，便于单测）。
  static List<MediaFolder> parseLibraryFolders(List<Object?>? raw) {
    final out = <MediaFolder>[];
    for (final entry in raw ?? const <Object?>[]) {
      if (entry is! Map) continue;
      final path = (entry['path'] ?? '').toString();
      var name = (entry['name'] ?? '').toString().trim();
      if (name.isEmpty) {
        name = path.trimRight().isEmpty
            ? '根目录'
            : path
                  .replaceAll(RegExp(r'/+$'), '')
                  .split('/')
                  .lastWhere((s) => s.isNotEmpty, orElse: () => '根目录');
      }
      final count = (entry['count'] as num?)?.toInt() ?? 0;
      if (count <= 0) continue;
      out.add(MediaFolder(path: path, name: name, count: count));
    }
    return out;
  }

  /// 把原生 `queryMedia` 返回的 map 列表转换为 [MediaItem]（纯逻辑，便于单测）。
  ///
  /// `fileName` 来自 MediaStore 的 DISPLAY_NAME，`title` 为空或 `<unknown>` 时回退为文件名；
  /// 媒体键固定为 `mediaKeyForUri(contentUri)`，历史/续播跨进程稳定。
  static List<MediaItem> parseLibraryItems(List<Object?>? raw, MediaType type) {
    String? clean(Object? v) {
      final s = v?.toString().trim();
      if (s == null || s.isEmpty || s == '<unknown>') return null;
      return s;
    }

    final out = <MediaItem>[];
    for (final entry in raw ?? const <Object?>[]) {
      if (entry is! Map) continue;
      final uri = clean(entry['uri']);
      if (uri == null) continue;
      final fileName = clean(entry['name']) ?? uri.split('/').last;
      // 过滤 MediaStore 里扫进来的不支持格式（如 KGM/NCM 等加密音频）：
      // 文件名带可识别扩展名但不在支持列表里时直接跳过。
      final ext = extensionFromName(fileName);
      if (ext != null && classifyMediaExtension(ext) != type) continue;
      final title = clean(entry['title']);
      final item = MediaItem.fromSource(
        uri,
        id: mediaKeyForUri(uri),
        fileName: fileName,
        type: type,
        title: title ?? titleFromFileName(fileName),
        mime: clean(entry['mime']),
        sizeBytes: (entry['sizeBytes'] as num?)?.toInt(),
        durationMs: (entry['durationMs'] as num?)?.toInt(),
        width: (entry['width'] as num?)?.toInt(),
        height: (entry['height'] as num?)?.toInt(),
        dateAddedMs: (entry['dateAddedMs'] as num?)?.toInt(),
        dateModifiedMs: (entry['dateModifiedMs'] as num?)?.toInt(),
        artist: clean(entry['artist']),
        album: clean(entry['album']),
        bucketName: clean(entry['bucketName']),
        relativePath: entry['folder'] is String
            ? entry['folder'] as String
            : null,
      );
      out.add(item);
    }
    return out;
  }

  static final Map<String, Future<String?>> _thumbCache =
      <String, Future<String?>>{};

  /// 惰性获取本地缩略图（缓存文件路径）；仅对可见条目调用。
  /// 同一个 URI+尺寸的内存 Future 会复用，避免列表刷新/重建重复请求原生层。
  static Future<String?> getThumbnail({required String uri, int size = 128}) {
    if (!isSupported || !uri.startsWith('content://')) {
      return Future<String?>.value(null);
    }
    final key = '$uri|$size';
    final existing = _thumbCache[key];
    if (existing != null) return existing;
    if (_thumbCache.length > 800) _thumbCache.clear();
    final future = () async {
      try {
        return await _channel.invokeMethod<String>(
          'getThumbnail',
          <String, Object>{'uri': uri, 'size': size},
        );
      } catch (_) {
        return null;
      }
    }();
    _thumbCache[key] = future;
    return future;
  }

  /// 查询一个 MediaStore content URI 所属的 RELATIVE_PATH（目录），用于“定位正在播放”跳转到所属目录。
  static Future<String?> getMediaFolder({required String uri}) async {
    if (!isSupported || !uri.startsWith('content://')) return null;
    try {
      return await _channel.invokeMethod<String>(
        'getMediaFolder',
        <String, Object>{'uri': uri},
      );
    } catch (_) {
      return null;
    }
  }

  /// 读取系统当前音频模式（AudioManager.mode）：
  /// 2=通话中、3=语音/视频通话或会议通信模式、4=来电筛选。
  static Future<int?> getAudioMode() async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<int>('getAudioMode');
    } catch (_) {
      return null;
    }
  }

  /// 把媒体 URI 解析为本地路径：`content://` 会复制到 `cache/incoming/<name>`（同名且大小一致时复用），
  /// 其余 URI（本地路径、file://）原样返回。失败返回 null。
  static Future<String?> resolveMediaUri({
    required String uri,
    String? name,
    int? sizeBytes,
  }) async {
    if (!isSupported) return uri;
    if (!uri.startsWith('content://')) return uri;
    try {
      return await _channel.invokeMethod<String>(
        'resolveMediaUri',
        <String, Object?>{'uri': uri, 'name': name, 'size': sizeBytes},
      );
    } catch (_) {
      return null;
    }
  }
}
