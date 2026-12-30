import 'dart:async';
import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart'
    show
        AndroidPlatformFile,
        AndroidSAFGrant,
        AndroidSAFOptions,
        FilePickerAndroidOptions;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;

import '../../app/theme/suona_theme.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/media_item.dart';
import '../../core/models/playback.dart';
import '../../core/utils/formatters.dart';
import '../../data/db/playlist_repository.dart';
import '../../data/db/suona_database.dart';
import '../../data/settings/settings_controller.dart';
import '../../platform/android/android_bridge.dart';
import '../../playback/playback_service.dart';
import '../image_viewer/image_viewer_page.dart';
import '../playlists/playlist_name_dialog.dart';
import '../playlists/playlist_rules.dart';
import '../settings/audio_controls.dart';
import '../video_player/subtitle_style.dart';
import 'media_thumbnail.dart';
import 'mobile_playlist_actions.dart';
import 'mobile_seek_bar.dart';
import 'mobile_queue_page.dart';
import 'mobile_settings_page.dart';

/// Android 正式移动外壳（第一版）：抽屉导航 + 文件选择 + 历史 + 迷你播放条 + 全屏播放页。
class MobileShell extends StatefulWidget {
  const MobileShell({
    super.key,
    required this.playback,
    required this.settings,
    required this.database,
    this.initialPaths = const <String>[],
    this.incomingPaths,
  });

  final PlaybackService playback;
  final SettingsController settings;
  final SuonaDatabase database;

  /// 启动时由系统“打开方式 / 分享”传入的本地路径（已由 AndroidBridge 解析）。
  final List<String> initialPaths;

  /// 运行期间再次收到的打开请求。
  final Stream<List<String>>? incomingPaths;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _section = 1; // 0 视频 1 音频 2 图片 3 历史 4 播放列表
  List<HistoryEntry> _history = const <HistoryEntry>[];
  StreamSubscription<List<HistoryEntry>>? _historySub;
  StreamSubscription<List<String>>? _incomingSub;
  bool _picking = false;
  bool _openingExternal = false;
  bool _playerOpen = false;
  bool _showLocateFab = false;
  bool _locating = false;

  /// MediaStore 媒体库（仅 Android）：
  /// - 目录视图只缓存每类的目录聚合（单列统计），点击目录再分页加载该目录条目；
  /// - “全部”视图与目录详情都按页增量加载（滚动到底继续加载），
  ///   避免上万条媒体一次性过桥、占内存。
  static const int _pageSize = 80;
  static const int _imagePageSize = 90;
  static const int _fetchAllPageSize = 300;
  final Map<MediaType, List<MediaFolder>> _folders =
      <MediaType, List<MediaFolder>>{};
  final Set<MediaType> _foldersLoading = <MediaType>{};
  final Map<MediaType, int> _foldersGen = <MediaType, int>{};
  final Map<String, List<MediaItem>> _itemsByKey = <String, List<MediaItem>>{};
  final Map<String, bool> _hasMoreByKey = <String, bool>{};
  final Map<String, int> _nextOffsetByKey = <String, int>{};
  final Set<String> _loadingKeys = <String>{};
  final Map<String, int> _listGen = <String, int>{};
  final Map<MediaType, bool> _browseFolders = <MediaType, bool>{
    MediaType.audio: true,
    MediaType.video: true,
    MediaType.image: true,
  };
  final Map<MediaType, String?> _openFolder = <MediaType, String?>{};
  static const double _rowExtent = 72;
  final Map<String, ScrollController> _scrollCtrls =
      <String, ScrollController>{};
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searchOpen = false;
  bool _searchPending = false;
  String _searchQuery = '';
  Timer? _searchDebounce;
  bool? _hasPermission;
  bool _permissionDeniedOnce = false;

  /// 播放列表（SQLite，与桌面端共用同一仓储）。
  late final PlaylistRepository _playlistRepo;
  List<PlaylistSummary> _playlists = const <PlaylistSummary>[];
  String? _selectedPlaylistId;
  List<PlaylistEntry> _playlistItems = const <PlaylistEntry>[];
  Set<String> _invalidPlaylistUris = <String>{};

  // 音视频列表（媒体库全部/文件夹详情/历史）多选状态
  bool _mediaSelectionMode = false;
  final Map<String, MediaItem> _selectedMedia = <String, MediaItem>{};
  // 多选“删除/移除”仅从当前媒体库列表隐藏，不删除本地文件（重启后恢复）。
  final Set<String> _hiddenLibraryMedia = <String>{};

  // 音视频媒体列表排序（与播放列表排序字段一致；影响列表顺序及批量添加顺序）
  PlaylistSortField _librarySortField = PlaylistSortField.name;
  bool _librarySortAsc = true;
  bool _playlistSelectionMode = false;
  final Set<String> _selectedPlaylistKeys = <String>{};

  PlaybackService get _pb => widget.playback;

  MediaType? get _libraryType => switch (_section) {
    0 => MediaType.video,
    1 => MediaType.audio,
    2 => MediaType.image,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _playlistRepo = PlaylistRepository(widget.database);
    _reloadPlaylists();
    _pb.addListener(_onPlayback);
    _historySub = _pb.progress.watchHistory().listen((h) {
      if (mounted) setState(() => _history = h);
    });
    _incomingSub = widget.incomingPaths?.listen((paths) {
      if (paths.isNotEmpty) _openExternalPaths(paths);
    });
    if (widget.initialPaths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openExternalPaths(widget.initialPaths);
      });
    }
    _initLibraryPermission();
  }

  // ───────────────────────── 媒体库（MediaStore） ─────────────────────────

  Future<void> _initLibraryPermission() async {
    if (!AndroidBridge.isSupported) return;
    final ok = await AndroidBridge.hasMediaPermissions();
    if (!mounted) return;
    setState(() => _hasPermission = ok);
    if (ok) {
      final type = _libraryType;
      if (type != null) _ensureLibraryLoaded(type);
    }
  }

  Future<void> _requestLibraryPermission() async {
    final ok = await AndroidBridge.requestMediaPermissions();
    if (!mounted) return;
    setState(() {
      _hasPermission = ok;
      if (!ok) _permissionDeniedOnce = true;
    });
    if (ok) {
      _clearLibraryCaches();
      final type = _libraryType;
      if (type != null) _ensureLibraryLoaded(type);
    } else {
      _toast('未获得媒体读取权限，可点“去系统设置”开启，或直接用“选择文件”');
    }
  }

  String _listKey(MediaType type, {String? folder, String? search}) =>
      '${type.name}|${folder ?? '\u0000all'}|${search ?? ''}';

  String? get _activeSearch {
    final q = _searchQuery.trim();
    return q.isEmpty ? null : q;
  }

  ScrollController _scrollFor(String key) =>
      _scrollCtrls.putIfAbsent(key, ScrollController.new);

  bool get _showLocateButton {
    if (_pb.state.current == null) return false;
    if (_section <= 2) return _hasPermission == true;
    if (_section == 3) return true;
    if (_section == 4) return _selectedPlaylistId != null;
    return false;
  }

  /// 当前不在正在播放条目所属的目录 / 列表时，直接显示定位按钮；
  /// 否则只在用户滚动列表后显示。
  bool get _showLocateFabAlways {
    final cur = _pb.state.current;
    if (cur == null || !_showLocateButton) return false;
    if (_section <= 2) {
      final type = _libraryType;
      if (type == null) return false;
      if (cur.type != type) return true;
      final folder = _openFolder[type];
      if (folder == null) {
        if (_browseFolders[type] ?? true) return true;
        final items = _itemsByKey[_listKey(type, search: _activeSearch)];
        return items == null || !items.any((e) => e.id == cur.id);
      }
      final rel = cur.relativePath?.trim();
      if (rel != null && rel != folder) return true;
      final items =
          _itemsByKey[_listKey(type, folder: folder, search: _activeSearch)];
      return items == null || !items.any((e) => e.id == cur.id);
    }
    if (_section == 3) {
      return _searchQuery.trim().isNotEmpty ||
          !_history.any((e) => e.item.id == cur.id);
    }
    if (_section == 4) {
      final pl = _findPlaylist(_selectedPlaylistId);
      if (pl == null) return false;
      return _searchQuery.trim().isNotEmpty ||
          !_playlistItems.any((e) => e.mediaKey == cur.id);
    }
    return false;
  }

  List<HistoryEntry> _filteredHistory() {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _history;
    return _history
        .where((e) {
          final item = e.item;
          return item.title.toLowerCase().contains(q) ||
              item.fileName.toLowerCase().contains(q) ||
              (item.artist?.toLowerCase().contains(q) ?? false) ||
              (item.album?.toLowerCase().contains(q) ?? false);
        })
        .toList(growable: false);
  }

  List<PlaylistSummary> _filteredPlaylists() {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _playlists;
    return _playlists
        .where((p) => p.name.toLowerCase().contains(q))
        .toList(growable: false);
  }

  List<({int index, PlaylistEntry entry})> _filteredPlaylistEntries() {
    final q = _searchQuery.trim().toLowerCase();
    final out = <({int index, PlaylistEntry entry})>[];
    for (var i = 0; i < _playlistItems.length; i++) {
      final e = _playlistItems[i];
      if (q.isNotEmpty &&
          !e.title.toLowerCase().contains(q) &&
          !e.uri.toLowerCase().contains(q)) {
        continue;
      }
      out.add((index: i, entry: e));
    }
    return out;
  }

  List<MediaFolder> _filteredFolders(MediaType type) {
    final folders = _folders[type] ?? const <MediaFolder>[];
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return folders;
    return folders
        .where(
          (f) =>
              f.name.toLowerCase().contains(q) ||
              f.path.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  String get _librarySortValue {
    final base = switch (_librarySortField) {
      PlaylistSortField.name => 'name',
      PlaylistSortField.addedAt => 'added',
      PlaylistSortField.duration => 'dur',
      PlaylistSortField.size => 'size',
    };
    return '$base${_librarySortAsc ? 'Asc' : 'Desc'}';
  }

  List<PopupMenuEntry<String>> _librarySortMenuEntries() {
    PopupMenuEntry<String> entry(String value, String label) {
      final selected = _librarySortValue == value;
      return PopupMenuItem<String>(
        value: value,
        height: 38,
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: selected
                  ? const Icon(Icons.check_rounded, size: 17)
                  : null,
            ),
            Text(label),
          ],
        ),
      );
    }

    return <PopupMenuEntry<String>>[
      entry('nameAsc', '文件名 A → Z'),
      entry('nameDesc', '文件名 Z → A'),
      const PopupMenuDivider(height: 8),
      entry('addedDesc', '添加时间 新 → 旧'),
      entry('addedAsc', '添加时间 旧 → 新'),
      entry('durDesc', '时长 长 → 短'),
      entry('durAsc', '时长 短 → 长'),
      entry('sizeDesc', '大小 大 → 小'),
      entry('sizeAsc', '大小 小 → 大'),
    ];
  }

  void _applyLibrarySort(String value) {
    final (PlaylistSortField field, bool asc) = switch (value) {
      'nameAsc' => (PlaylistSortField.name, true),
      'nameDesc' => (PlaylistSortField.name, false),
      'addedAsc' => (PlaylistSortField.addedAt, true),
      'addedDesc' => (PlaylistSortField.addedAt, false),
      'durAsc' => (PlaylistSortField.duration, true),
      'durDesc' => (PlaylistSortField.duration, false),
      'sizeAsc' => (PlaylistSortField.size, true),
      'sizeDesc' => (PlaylistSortField.size, false),
      _ => (_librarySortField, _librarySortAsc),
    };
    if (field == _librarySortField && asc == _librarySortAsc) return;
    final type = _libraryType;
    setState(() {
      _librarySortField = field;
      _librarySortAsc = asc;
      _clearMediaSelection();
      if (type != null && type != MediaType.image) {
        _invalidateListItems(type);
      }
    });
    if (type == null || type == MediaType.image) return;
    final folder = _openFolder[type];
    if (folder != null) {
      unawaited(
        _loadFirstPage(
          type,
          folder: folder,
          search: _activeSearch,
          force: true,
        ),
      );
    } else if (_browseFolders[type] == false) {
      unawaited(_loadFirstPage(type, search: _activeSearch, force: true));
    }
  }

  Widget _librarySortButton(SuonaColors c) {
    return PopupMenuButton<String>(
      tooltip: '排序',
      icon: Icon(Icons.sort_rounded, size: 20, color: c.textSecondary),
      color: c.surfaceElevated,
      onSelected: _applyLibrarySort,
      itemBuilder: (_) => _librarySortMenuEntries(),
    );
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    _searchDebounce?.cancel();
    final type = _libraryType;
    if (type == null || _section > 2 || _hasPermission != true) return;
    final foldersMode =
        _openFolder[type] == null && (_browseFolders[type] ?? true);
    if (foldersMode) return; // 目录列表本地过滤即可
    // 媒体库“全部”/目录详情：媒体库可能上万条，交给 MediaStore 侧 LIKE 分页搜索。
    setState(() => _searchPending = true);
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      final folder = _openFolder[type];
      _invalidateListItems(type);
      setState(() => _searchPending = false);
      unawaited(
        _loadFirstPage(
          type,
          folder: folder,
          search: _activeSearch,
          force: true,
        ),
      );
    });
  }

  void _openSearch() {
    _exitMediaSelection();
    setState(() {
      _searchOpen = true;
      _searchQuery = '';
      _searchController.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _onSearchChanged('');
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    final hadQuery = _searchQuery.trim().isNotEmpty;
    setState(() {
      _searchOpen = false;
      _searchPending = false;
      _searchQuery = '';
      _searchController.clear();
      _searchFocus.unfocus();
    });
    final type = _libraryType;
    if (hadQuery && type != null && _section <= 2 && _hasPermission == true) {
      final foldersMode =
          _openFolder[type] == null && (_browseFolders[type] ?? true);
      if (!foldersMode) {
        final folder = _openFolder[type];
        _invalidateListItems(type);
        unawaited(
          _loadFirstPage(type, folder: folder, search: null, force: true),
        );
      }
    }
  }

  /// 切换页面/目录时收起搜索并清空关键字（避免把上一页过滤条件带过去）。
  void _resetSearchForNavigation() {
    _searchDebounce?.cancel();
    _searchPending = false;
    _showLocateFab = false;
    if (!_searchOpen && _searchQuery.isEmpty) return;
    _searchQuery = '';
    _searchOpen = false;
    _searchController.clear();
    _searchFocus.unfocus();
  }

  Future<void> _scrollToIndex(String key, int index) async {
    final ctrl = _scrollFor(key);
    await Future<void>.delayed(Duration.zero);
    if (!mounted || !ctrl.hasClients) return;
    final target = (index * _rowExtent).clamp(
      0.0,
      ctrl.position.maxScrollExtent,
    );
    await ctrl.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// 列表快速定位到正在播放的曲目（必要时继续分页加载直到找到）。
  Future<void> _locateCurrent() async {
    _locating = true;
    try {
      await _locateCurrentImpl();
    } finally {
      _locating = false;
    }
  }

  Future<void> _locateCurrentImpl() async {
    final cur = _pb.state.current;
    if (cur == null) return;
    // 历史 / 播放列表里如果存在正在播放的条目，优先在当前列表中定位；
    // 找不到时再跳到媒体库中该条目所属的目录。
    if (_section == 3) {
      if (_searchQuery.trim().isNotEmpty) {
        _resetSearchForNavigation();
        setState(() {});
      }
      final index = _history.indexWhere((e) => e.item.id == cur.id);
      if (index >= 0) {
        await _scrollToIndex('history|', index);
        if (mounted) _toast('已定位到：${cur.title}');
        return;
      }
    }
    if (_section == 4) {
      final pl = _findPlaylist(_selectedPlaylistId);
      if (pl != null) {
        if (_searchQuery.trim().isNotEmpty) {
          _resetSearchForNavigation();
          setState(() {});
        }
        final index = _playlistItems.indexWhere((e) => e.mediaKey == cur.id);
        if (index >= 0) {
          await _scrollToIndex('playlist|${pl.id}|', index);
          if (mounted) _toast('已定位到：${cur.title}');
          return;
        }
      }
    }
    final type = cur.type;
    final targetSection = switch (type) {
      MediaType.video => 0,
      MediaType.audio => 1,
      MediaType.image => 2,
    };
    var switched = false;
    if (_section != targetSection) {
      _resetSearchForNavigation();
      setState(() {
        _section = targetSection;
        _showLocateFab = false;
      });
      switched = true;
    }
    if (_hasPermission != true) {
      _toast('请先允许访问媒体库后再定位');
      return;
    }

    // 解析当前条目所属目录：优先用 MediaStore 的 RELATIVE_PATH，其次实时查询。
    String? folder = cur.relativePath;
    if (folder == null && cur.uri.startsWith('content://')) {
      folder = await AndroidBridge.getMediaFolder(uri: cur.uri);
    }
    folder = folder?.trim();
    if (folder == null) {
      if (_folders[type] == null) await _loadFolders(type);
      final matches = (_folders[type] ?? const <MediaFolder>[])
          .where((f) => f.name == cur.bucketName)
          .toList(growable: false);
      if (matches.length == 1) folder = matches.first.path;
    }

    if (folder != null) {
      final currentFolder = _openFolder[type];
      final wasFoldersMode = _browseFolders[type] ?? true;
      final needJump = currentFolder != folder || wasFoldersMode;
      if (needJump) {
        _resetSearchForNavigation();
        setState(() {
          _openFolder[type] = folder;
          _browseFolders[type] = false;
          _showLocateFab = false;
        });
        await _loadFirstPage(type, folder: folder);
      }
      final key = _listKey(type, folder: folder);
      var items = _itemsByKey[key] ?? const <MediaItem>[];
      var index = items.indexWhere((e) => e.id == cur.id);
      var guard = 0;
      while (index < 0 && _hasMoreByKey[key] == true && guard++ < 200) {
        if (_loadingKeys.contains(key)) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          continue;
        }
        await _loadNextPage(type, folder: folder);
        items = _itemsByKey[key] ?? const <MediaItem>[];
        index = items.indexWhere((e) => e.id == cur.id);
      }
      final label = _folderNameOf(folder);
      if (index < 0) {
        _toast('已跳转到目录「$label」，但未在列表中找到：${cur.title}');
        return;
      }
      await _scrollToIndex(key, index);
      if (mounted) {
        _toast(
          needJump || switched
              ? '已跳转到目录「$label」并定位到：${cur.title}'
              : '已在「$label」定位到：${cur.title}',
        );
      }
      return;
    }

    // 无法确定所属目录（例如旧数据或非 MediaStore 文件）：退回“全部”列表定位。
    final needAll = _openFolder[type] != null || (_browseFolders[type] ?? true);
    if (needAll) {
      _resetSearchForNavigation();
      setState(() {
        _openFolder[type] = null;
        _browseFolders[type] = false;
        _showLocateFab = false;
      });
    }
    final key = _listKey(type);
    await _loadFirstPage(type);
    var items = _itemsByKey[key] ?? const <MediaItem>[];
    var index = items.indexWhere((e) => e.id == cur.id);
    var guard = 0;
    while (index < 0 && _hasMoreByKey[key] == true && guard++ < 200) {
      if (_loadingKeys.contains(key)) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        continue;
      }
      await _loadNextPage(type);
      items = _itemsByKey[key] ?? const <MediaItem>[];
      index = items.indexWhere((e) => e.id == cur.id);
    }
    if (index < 0) {
      _toast('未在媒体库中找到正在播放的条目：${cur.title}');
      return;
    }
    await _scrollToIndex(key, index);
    if (mounted) {
      _toast('已切换到「全部${_typeLabel(type)}」并定位到：${cur.title}');
    }
  }

  void _clearLibraryCaches() {
    _folders.clear();
    _foldersLoading.clear();
    for (final k in _foldersGen.keys.toList()) {
      _foldersGen[k] = (_foldersGen[k] ?? 0) + 1;
    }
    for (final k in _listGen.keys.toList()) {
      _listGen[k] = (_listGen[k] ?? 0) + 1;
    }
    _itemsByKey.clear();
    _hasMoreByKey.clear();
    _nextOffsetByKey.clear();
    _loadingKeys.clear();
    _openFolder.clear();
  }

  Future<void> _loadFolders(MediaType type, {bool force = false}) async {
    if (!AndroidBridge.isSupported) return;
    if (_foldersLoading.contains(type)) return;
    if (!force && _folders.containsKey(type)) return;
    final gen = (_foldersGen[type] ?? 0) + 1;
    _foldersGen[type] = gen;
    setState(() {
      _foldersLoading.add(type);
      if (force) _folders.remove(type);
    });
    try {
      final folders = await AndroidBridge.queryLibraryFolders(type);
      if (!mounted || _foldersGen[type] != gen) return;
      setState(() => _folders[type] = folders);
    } catch (e) {
      if (mounted) _toast('读取媒体目录失败：$e');
    } finally {
      if (mounted && _foldersGen[type] == gen) {
        setState(() => _foldersLoading.remove(type));
      }
    }
  }

  Future<void> _loadFirstPage(
    MediaType type, {
    String? folder,
    String? search,
    bool force = false,
  }) async {
    if (!AndroidBridge.isSupported) return;
    final key = _listKey(type, folder: folder, search: search);
    if (!force && _itemsByKey.containsKey(key)) return;
    if (!force && _loadingKeys.contains(key)) return;
    final gen = (_listGen[key] ?? 0) + 1;
    _listGen[key] = gen;
    setState(() {
      _loadingKeys.add(key);
      if (force) {
        _itemsByKey.remove(key);
        _hasMoreByKey.remove(key);
        _nextOffsetByKey.remove(key);
      }
    });
    try {
      final limit = type == MediaType.image ? _imagePageSize : _pageSize;
      final page = await AndroidBridge.queryLibrary(
        type,
        offset: 0,
        limit: limit,
        folder: folder,
        search: search,
        sortField: type == MediaType.image ? null : _librarySortField.name,
        sortAsc: type == MediaType.image ? null : _librarySortAsc,
      );
      if (!mounted || _listGen[key] != gen) return;
      setState(() {
        _itemsByKey[key] = page.items;
        _hasMoreByKey[key] = page.hasMore;
        _nextOffsetByKey[key] = page.items.length;
      });
    } catch (e) {
      if (mounted) _toast('读取媒体库失败：$e');
    } finally {
      if (mounted && _listGen[key] == gen) {
        setState(() => _loadingKeys.remove(key));
      }
    }
  }

  Future<void> _loadNextPage(
    MediaType type, {
    String? folder,
    String? search,
  }) async {
    final key = _listKey(type, folder: folder, search: search);
    if (_loadingKeys.contains(key) || _hasMoreByKey[key] != true) return;
    if (!_itemsByKey.containsKey(key)) return;
    final gen = _listGen[key] ?? 0;
    setState(() => _loadingKeys.add(key));
    try {
      final limit = type == MediaType.image ? _imagePageSize : _pageSize;
      final offset = _nextOffsetByKey[key] ?? (_itemsByKey[key]?.length ?? 0);
      final page = await AndroidBridge.queryLibrary(
        type,
        offset: offset,
        limit: limit,
        folder: folder,
        search: search,
        sortField: type == MediaType.image ? null : _librarySortField.name,
        sortAsc: type == MediaType.image ? null : _librarySortAsc,
      );
      if (!mounted || _listGen[key] != gen) return;
      setState(() {
        final cur = _itemsByKey[key] ?? const <MediaItem>[];
        final seen = cur.map((e) => e.id).toSet();
        _itemsByKey[key] = <MediaItem>[
          ...cur,
          ...page.items.where((e) => seen.add(e.id)),
        ];
        _hasMoreByKey[key] = page.hasMore;
        _nextOffsetByKey[key] = offset + page.items.length;
      });
    } catch (e) {
      if (mounted) _toast('加载更多失败：$e');
    } finally {
      if (mounted && _listGen[key] == gen) {
        setState(() => _loadingKeys.remove(key));
      }
    }
  }

  void _invalidateListItems(MediaType type) {
    final prefix = '${type.name}|';
    final keys = <String>{
      ..._itemsByKey.keys.where((k) => k.startsWith(prefix)),
      ..._loadingKeys.where((k) => k.startsWith(prefix)),
      ..._listGen.keys.where((k) => k.startsWith(prefix)),
    };
    for (final key in keys) {
      _itemsByKey.remove(key);
      _hasMoreByKey.remove(key);
      _nextOffsetByKey.remove(key);
      _loadingKeys.remove(key);
      _listGen[key] = (_listGen[key] ?? 0) + 1;
    }
  }

  void _ensureLibraryLoaded(MediaType type) {
    if (!AndroidBridge.isSupported || _hasPermission != true) return;
    final folder = _openFolder[type];
    if (folder != null) {
      unawaited(_loadFirstPage(type, folder: folder, search: _activeSearch));
    } else if (_browseFolders[type] == true) {
      unawaited(_loadFolders(type));
    } else {
      unawaited(_loadFirstPage(type, search: _activeSearch));
    }
  }

  void _refreshLibrary(MediaType type) {
    final folder = _openFolder[type];
    if (folder != null) {
      unawaited(
        _loadFirstPage(
          type,
          folder: folder,
          search: _activeSearch,
          force: true,
        ),
      );
      unawaited(_loadFolders(type, force: true));
      return;
    }
    if (_browseFolders[type] == true) {
      _invalidateListItems(type);
      unawaited(_loadFolders(type, force: true));
    } else {
      unawaited(_loadFirstPage(type, search: _activeSearch, force: true));
    }
  }

  void _openLibraryFolder(MediaType type, MediaFolder folder) {
    _resetSearchForNavigation();
    _clearMediaSelection();
    setState(() => _openFolder[type] = folder.path);
    unawaited(_loadFirstPage(type, folder: folder.path));
  }

  void _closeLibraryFolder(MediaType type) {
    _resetSearchForNavigation();
    _clearMediaSelection();
    setState(() => _openFolder[type] = null);
    unawaited(_loadFolders(type));
  }

  String _folderNameOf(String path) {
    final trimmed = path.replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '根目录';
    final i = trimmed.lastIndexOf('/');
    final name = i >= 0 ? trimmed.substring(i + 1) : trimmed;
    return name.isEmpty ? '根目录' : name;
  }

  /// 播放前按页取全列表/目录的元数据，保证队列里上一首/下一首序号连续正确。
  Future<List<MediaItem>> _fetchAllItems(
    MediaType type, {
    String? folder,
    String? search,
  }) async {
    var offset = 0;
    final out = <MediaItem>[];
    final seen = <String>{};
    while (true) {
      final page = await AndroidBridge.queryLibrary(
        type,
        offset: offset,
        limit: _fetchAllPageSize,
        folder: folder,
        search: search,
        sortField: type == MediaType.image ? null : _librarySortField.name,
        sortAsc: type == MediaType.image ? null : _librarySortAsc,
      );
      for (final it in page.items) {
        if (seen.add(it.id)) out.add(it);
      }
      offset += page.items.length;
      if (!page.hasMore || page.items.isEmpty || offset >= 50000) break;
    }
    return out;
  }

  void _selectSection(int index) {
    _resetSearchForNavigation();
    _clearMediaSelection();
    setState(() {
      _section = index;
      _showLocateFab = false;
    });
    final type = _libraryType;
    if (type != null) _ensureLibraryLoaded(type);
  }

  String _typeLabel(MediaType t) => switch (t) {
    MediaType.video => '视频',
    MediaType.audio => '音频',
    MediaType.image => '图片',
  };

  IconData _typeIcon(MediaType t) => switch (t) {
    MediaType.video => Icons.movie_rounded,
    MediaType.audio => Icons.music_note_rounded,
    MediaType.image => Icons.photo_rounded,
  };

  /// 显示阻塞式进度弹窗并执行 [action]，结束后自动关闭。
  Future<void> _withBusy(String message, Future<void> Function() action) async {
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: Dialog(
            backgroundColor: SuonaColors.of(ctx).surfaceElevated,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(message, style: const TextStyle(fontSize: 14)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    try {
      await action();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _openLibraryItem(
    MediaType type,
    MediaItem item, {
    String? folder,
  }) async {
    if (type == MediaType.image) {
      await _openLibraryImage(item);
      return;
    }
    var ok = false;
    try {
      await _withBusy('正在准备播放「${item.title}」…', () async {
        var queueItems = await _fetchAllItems(
          type,
          folder: folder,
          search: _activeSearch,
        );
        var index = queueItems.indexWhere((e) => e.id == item.id);
        if (index < 0) {
          queueItems = <MediaItem>[item];
          index = 0;
        }
        await _pb.playQueue(
          queueItems,
          startIndex: index,
          sourceKind: folder == null ? 'library' : 'library-folder',
        );
        ok = true;
      });
    } catch (e) {
      if (mounted) _toast('无法播放「${item.title}」：$e');
      return;
    }
    if (!mounted || !ok) return;
    if (_pb.state.status == PlaybackStatus.error &&
        _pb.state.errorMessage != null) {
      _toast(_pb.state.errorMessage!);
      return;
    }
    await _openPlayer();
  }

  Future<void> _playLibraryFolderAll(MediaType type, String folder) async {
    if (type == MediaType.image) return;
    var ok = false;
    try {
      await _withBusy('正在准备播放…', () async {
        final items = await _fetchAllItems(
          type,
          folder: folder,
          search: _activeSearch,
        );
        if (items.isEmpty) return;
        await _pb.playQueue(items, sourceKind: 'library-folder');
        ok = true;
      });
    } catch (e) {
      if (mounted) _toast('无法播放该目录：$e');
      return;
    }
    if (!mounted || !ok) return;
    if (_pb.state.status == PlaybackStatus.error &&
        _pb.state.errorMessage != null) {
      _toast(_pb.state.errorMessage!);
      return;
    }
    await _openPlayer();
  }

  Future<void> _openLibraryImage(
    MediaItem item, {
    List<MediaItem>? contextItems,
    int? contextIndex,
  }) async {
    final items = (contextItems != null && contextItems.isNotEmpty)
        ? contextItems
        : <MediaItem>[item];
    var initialIndex = contextIndex ?? 0;
    if (initialIndex < 0 || initialIndex >= items.length) {
      initialIndex = items.indexWhere((e) => e.id == item.id);
      if (initialIndex < 0) initialIndex = 0;
    }
    final listSettings = widget.settings.settings.list;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ImageViewerPage(
          items: items,
          initialIndex: initialIndex,
          edgeSwipeNavigation: true,
          // 图片按需解析（content:// 复制到缓存），不提前扫描/复制整个目录。
          imageResolver: (media) => AndroidBridge.resolveMediaUri(
            uri: media.uri,
            name: media.fileName,
            sizeBytes: media.sizeBytes,
          ),
          slideshowIntervalSeconds: listSettings.slideshowIntervalSeconds,
          slideshowTransition: listSettings.slideshowTransition,
          autoHideHudInSlideshow: true,
          onSlideshowSettingsChanged: _updateSlideshowSettings,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pb.removeListener(_onPlayback);
    _historySub?.cancel();
    _incomingSub?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    for (final ctrl in _scrollCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _openExternalPaths(List<String> paths) async {
    if (_openingExternal) return;
    _openingExternal = true;
    var openPlayer = false;
    try {
      final playable = <MediaItem>[];
      final images = <MediaItem>[];
      for (final raw in paths) {
        final path = raw.trim();
        if (path.isEmpty) continue;
        final name = path.split(Platform.pathSeparator).last.split('/').last;
        final type = classifyMediaName(name);
        if (type == null) continue;
        int? size;
        try {
          size = await File(path).length();
        } catch (_) {}
        final item = MediaItem.fromSource(
          path,
          type: type,
          title: titleFromFileName(name),
          sizeBytes: size,
        );
        if (type == MediaType.image) {
          images.add(item);
        } else {
          playable.add(item);
        }
      }
      if (!mounted) return;
      if (playable.isEmpty && images.isEmpty) {
        _toast('无法打开：不支持的文件类型');
        return;
      }
      if (playable.isEmpty) {
        // 不等待查看器关闭：立即释放 _openingExternal，期间仍可响应新的打开请求。
        unawaited(
          Navigator.of(context, rootNavigator: true).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => ImageViewerPage(
                items: images,
                edgeSwipeNavigation: true,
                slideshowIntervalSeconds:
                    widget.settings.settings.list.slideshowIntervalSeconds,
                slideshowTransition:
                    widget.settings.settings.list.slideshowTransition,
                autoHideHudInSlideshow: true,
                onSlideshowSettingsChanged: _updateSlideshowSettings,
              ),
            ),
          ),
        );
        return;
      }
      setState(() => _section = playable.first.type == MediaType.video ? 0 : 1);
      await _pb.playQueue(playable, sourceKind: 'open-with');
      if (!mounted) return;
      if (_pb.state.status == PlaybackStatus.error &&
          _pb.state.errorMessage != null) {
        _toast(_pb.state.errorMessage!);
        return;
      }
      openPlayer = true;
    } finally {
      _openingExternal = false;
    }
    if (openPlayer && mounted) await _openPlayer();
  }

  void _onPlayback() {
    if (mounted) setState(() {});
  }

  // ───────────────────────── 播放列表 ─────────────────────────

  void _reloadPlaylists() {
    try {
      _playlists = _playlistRepo.list();
    } catch (_) {
      _playlists = const <PlaylistSummary>[];
    }
    _refreshPlaylistDetail();
  }

  void _refreshPlaylistDetail() {
    final id = _selectedPlaylistId;
    if (id == null || _playlistRepo.find(id) == null) {
      _selectedPlaylistId = null;
      _playlistItems = const <PlaylistEntry>[];
      _invalidPlaylistUris = <String>{};
      _playlistSelectionMode = false;
      _selectedPlaylistKeys.clear();
      return;
    }
    _playlistItems = _playlistRepo.items(id);
    _invalidPlaylistUris = <String>{
      for (final e in _playlistItems)
        if (_isMissingLocal(e.uri)) e.uri,
    };
    final keys = _playlistItems.map((e) => e.mediaKey).toSet();
    _selectedPlaylistKeys.removeWhere((k) => !keys.contains(k));
  }

  static bool _isMissingLocal(String uri) {
    final path = filePathFromMediaUri(uri);
    return path != null && !File(path).existsSync();
  }

  void _playlistsChanged() {
    setState(_reloadPlaylists);
  }

  void _exitPlaylistSelection() {
    if (!_playlistSelectionMode && _selectedPlaylistKeys.isEmpty) return;
    setState(() {
      _playlistSelectionMode = false;
      _selectedPlaylistKeys.clear();
    });
  }

  void _enterPlaylistSelection(String key) {
    setState(() {
      _playlistSelectionMode = true;
      _selectedPlaylistKeys.add(key);
    });
  }

  void _togglePlaylistSelection(String key) {
    setState(() {
      if (!_selectedPlaylistKeys.add(key)) {
        _selectedPlaylistKeys.remove(key);
      }
    });
  }

  void _toggleSelectAllPlaylist(Iterable<String> visibleKeys) {
    final keys = visibleKeys.toSet();
    if (keys.isEmpty) return;
    setState(() {
      if (_selectedPlaylistKeys.containsAll(keys)) {
        _selectedPlaylistKeys.removeAll(keys);
      } else {
        _selectedPlaylistKeys.addAll(keys);
      }
    });
  }

  Future<void> _confirmRemoveSelectedPlaylist(PlaylistSummary pl) async {
    final n = _selectedPlaylistKeys.length;
    if (n == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('从「${pl.name}」移除 $n 项？'),
        content: const Text('仅从播放列表移除这些条目，不会删除设备里的本地文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final keys = Set<String>.of(_selectedPlaylistKeys);
    final removed = _playlistRepo.removeWhere(
      pl.id,
      (e) => keys.contains(e.mediaKey),
    );
    setState(() {
      _playlistSelectionMode = false;
      _selectedPlaylistKeys.clear();
      _reloadPlaylists();
    });
    _toast('已从列表移除 $removed 项（未删除本地文件）');
  }

  Future<String?> _promptPlaylistName({
    required String title,
    String initial = '',
    String action = '确定',
  }) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) =>
          PlaylistNameDialog(title: title, initial: initial, action: action),
    );
    final trimmed = result?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _createPlaylist() async {
    final name = await _promptPlaylistName(title: '新建播放列表', action: '创建');
    if (name == null || !mounted) return;
    try {
      final id = _playlistRepo.create(name);
      setState(() {
        _selectedPlaylistId = id;
        _playlistSelectionMode = false;
        _selectedPlaylistKeys.clear();
        _reloadPlaylists();
      });
    } on PlaylistException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('创建播放列表失败：$e');
    }
  }

  Future<void> _renamePlaylist(PlaylistSummary pl) async {
    final name = await _promptPlaylistName(
      title: '重命名播放列表',
      initial: pl.name,
      action: '保存',
    );
    if (name == null || !mounted) return;
    try {
      _playlistRepo.rename(pl.id, name);
      _playlistsChanged();
    } on PlaylistException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _deletePlaylist(PlaylistSummary pl) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除播放列表「${pl.name}」？'),
        content: const Text('只删除列表本身，不会删除列表里的文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SuonaColors.of(ctx).danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _playlistRepo.delete(pl.id);
    if (_selectedPlaylistId == pl.id) _selectedPlaylistId = null;
    _playlistsChanged();
    _toast('已删除播放列表「${pl.name}」');
  }

  Future<void> _clearPlaylist(PlaylistSummary pl) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空播放列表？'),
        content: Text('将移除「${pl.name}」中的所有条目，列表本身保留，文件不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _playlistRepo.removeWhere(pl.id, (_) => true);
    _playlistsChanged();
  }

  void _cleanInvalidPlaylist(PlaylistSummary pl) {
    final removed = _playlistRepo.removeWhere(
      pl.id,
      (e) => _isMissingLocal(e.uri),
    );
    _playlistsChanged();
    _toast(removed == 0 ? '没有发现失效条目' : '已清理 $removed 个失效条目');
  }

  int _addQueueToPlaylist(PlaylistSummary pl) {
    final queue = _pb.state.queue.entries;
    if (queue.isEmpty) return 0;
    final drafts = queue
        .map((e) => _playlistRepo.draftFromMediaItem(e.item))
        .toList(growable: false);
    final added = _playlistRepo.addItems(pl.id, drafts, prepend: true);
    _playlistsChanged();
    return added;
  }

  /// 手机端通用：把一批媒体加入已有播放列表，或新建列表后一并加入。
  /// 返回是否完成了添加操作（取消/类型冲突返回 false）。
  Future<bool> _addItemsToPlaylist(List<MediaItem> items) async {
    if (items.isEmpty) return false;
    final res = await showAddToPlaylistSheet(
      context: context,
      repo: _playlistRepo,
      items: items,
    );
    if (res == null || !mounted) return false;
    setState(_reloadPlaylists);
    final skipped = res.total - res.added;
    if (res.added == 0) {
      _toast('「${res.playlist.name}」中已存在这些条目');
    } else {
      _toast(
        '已添加 ${res.added} 项到「${res.playlist.name}」${skipped > 0 ? '（跳过 $skipped 项重复）' : ''}',
      );
    }
    return true;
  }

  // ───────────────────────── 音视频列表多选 ─────────────────────────

  bool get _canSelectMedia {
    if (_section == 3) return true;
    if (_section == 0 || _section == 1) {
      final type = _section == 0 ? MediaType.video : MediaType.audio;
      final foldersMode =
          _openFolder[type] == null && (_browseFolders[type] ?? true);
      return !foldersMode;
    }
    return false;
  }

  List<MediaItem> _visibleSelectableMedia() {
    if (_section == 3) {
      return _filteredHistory()
          .map((e) => e.item)
          .where((e) => e.type != MediaType.image)
          .toList(growable: false);
    }
    if (_section == 0 || _section == 1) {
      final type = _section == 0 ? MediaType.video : MediaType.audio;
      final folder = _openFolder[type];
      if (folder == null && (_browseFolders[type] ?? true)) {
        return const <MediaItem>[];
      }
      final key = _listKey(type, folder: folder, search: _activeSearch);
      return (_itemsByKey[key] ?? const <MediaItem>[])
          .where(
            (e) =>
                e.type != MediaType.image &&
                !_hiddenLibraryMedia.contains(e.id),
          )
          .toList(growable: false);
    }
    return const <MediaItem>[];
  }

  void _clearMediaSelection() {
    if (!_mediaSelectionMode && _selectedMedia.isEmpty) return;
    _mediaSelectionMode = false;
    _selectedMedia.clear();
  }

  void _exitMediaSelection() {
    if (!_mediaSelectionMode && _selectedMedia.isEmpty) return;
    setState(() {
      _mediaSelectionMode = false;
      _selectedMedia.clear();
    });
  }

  void _enterMediaSelection(MediaItem item) {
    if (item.type == MediaType.image) return;
    setState(() {
      _mediaSelectionMode = true;
      _selectedMedia[item.id] = item;
    });
  }

  void _toggleMediaSelection(MediaItem item) {
    if (item.type == MediaType.image) return;
    setState(() {
      if (_selectedMedia.containsKey(item.id)) {
        _selectedMedia.remove(item.id);
      } else {
        _selectedMedia[item.id] = item;
      }
    });
  }

  void _toggleSelectAllMedia() {
    final visible = _visibleSelectableMedia();
    if (visible.isEmpty) return;
    final ids = visible.map((e) => e.id).toSet();
    setState(() {
      if (_selectedMedia.keys.toSet().containsAll(ids)) {
        _selectedMedia.removeWhere((k, _) => ids.contains(k));
      } else {
        for (final item in visible) {
          _selectedMedia[item.id] = item;
        }
      }
    });
  }

  List<MediaItem> _selectedMediaInDisplayOrder() {
    if (_selectedMedia.isEmpty) return const <MediaItem>[];
    if (_section == 3) {
      return _filteredHistory()
          .map((e) => e.item)
          .where(
            (e) => e.type != MediaType.image && _selectedMedia.containsKey(e.id),
          )
          .toList(growable: false);
    }
    return _visibleSelectableMedia()
        .where((e) => _selectedMedia.containsKey(e.id))
        .toList(growable: false);
  }

  Future<void> _addSelectedMediaToPlaylist() async {
    final items = _selectedMediaInDisplayOrder();
    if (items.isEmpty) return;
    final ok = await _addItemsToPlaylist(items);
    if (ok && mounted) _exitMediaSelection();
  }

  Future<void> _confirmRemoveSelectedMedia() async {
    final selected = _selectedMediaInDisplayOrder();
    if (selected.isEmpty) return;
    final isHistory = _section == 3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isHistory
              ? '从历史记录移除 ${selected.length} 项？'
              : '从当前列表移除 ${selected.length} 项？',
        ),
        content: Text(
          isHistory
              ? '仅移除所选播放历史记录，不会删除手机里的本地文件。'
              : '仅从当前列表隐藏所选条目，不会删除手机里的本地文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final keys = selected.map((e) => e.id).toSet();
    if (isHistory) {
      await _pb.removeHistoryItems(keys);
      if (!mounted) return;
      setState(() {
        _history = _history
            .where((e) => !keys.contains(e.item.id))
            .toList(growable: false);
        _mediaSelectionMode = false;
        _selectedMedia.clear();
      });
      _toast('已从历史记录移除 ${keys.length} 项（未删除本地文件）');
    } else {
      setState(() {
        _hiddenLibraryMedia.addAll(keys);
        _mediaSelectionMode = false;
        _selectedMedia.clear();
      });
      _toast('已从当前列表移除 ${keys.length} 项（未删除本地文件）');
    }
  }

  /// 播放列表详情里“添加曲目”：从媒体库挑选音频或视频加入当前列表。
  Future<void> _addTracksToPlaylist(PlaylistSummary pl) async {
    final existingTypes = _playlistRepo.playableTypes(pl.id);
    if (existingTypes.length > 1) {
      _toast('该列表同时包含音频和视频，请分列表管理后再添加');
      return;
    }
    final lockedType = existingTypes.isEmpty ? null : existingTypes.first;
    final kindLabel = (lockedType ?? MediaType.audio) == MediaType.audio
        ? '音频'
        : '视频';
    final added = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => AddSongsToQueuePage(
          initialType: lockedType ?? MediaType.audio,
          lockType: lockedType != null,
          clearSelectionOnTypeChange: true,
          confirmLabel: '添加到播放列表',
          description: '从媒体库选择$kindLabel加入「${pl.name}」',
          onConfirm: (picked) async {
            final drafts = picked
                .map(_playlistRepo.draftFromMediaItem)
                .toList(growable: false);
            return _playlistRepo.addItems(pl.id, drafts);
          },
        ),
      ),
    );
    if (added == null || !mounted) return;
    setState(_reloadPlaylists);
    if (added == 0) {
      _toast('所选条目都已在该播放列表中');
    } else {
      _toast('已添加 $added 项到「${pl.name}」');
    }
  }

  void _sortPlaylist(PlaylistSummary pl, PlaylistSortField field, bool asc) {
    _playlistRepo.sort(pl.id, field, asc);
    _playlistsChanged();
    _toast(
      '已按${switch (field) {
        PlaylistSortField.name => '文件名',
        PlaylistSortField.addedAt => '添加时间',
        PlaylistSortField.duration => '时长',
        PlaylistSortField.size => '文件大小',
      }}${asc ? '正序' : '倒序'}排列',
    );
  }

  void _shufflePlaylist(PlaylistSummary pl) {
    if (_playlistItems.length < 2) {
      _toast('列表少于 2 项，无需打乱');
      return;
    }
    _playlistRepo.shuffle(pl.id);
    _playlistsChanged();
    _toast('已随机打乱列表顺序');
  }

  Future<void> _saveQueueAsPlaylist() async {
    final queue = _pb.state.queue.entries;
    if (queue.isEmpty) {
      _toast('当前播放队列是空的');
      return;
    }
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final defaultName =
        '队列 ${now.month}-${now.day} ${two(now.hour)}:${two(now.minute)}';
    final name = await _promptPlaylistName(
      title: '当前队列存为播放列表',
      initial: defaultName,
      action: '保存',
    );
    if (name == null || !mounted) return;
    try {
      final summary = _playlistRepo.saveQueueAsPlaylist(name, queue);
      _resetSearchForNavigation();
      setState(() {
        _selectedPlaylistId = summary.id;
        _playlistSelectionMode = false;
        _selectedPlaylistKeys.clear();
        _reloadPlaylists();
      });
      _toast('已保存为播放列表「${summary.name}」');
    } on PlaylistException catch (e) {
      _toast(e.message);
    }
  }

  void _updateSlideshowSettings(int seconds, SlideshowTransition transition) {
    widget.settings.update(
      (s) => s.copyWith(
        list: s.list.copyWith(
          slideshowIntervalSeconds: seconds,
          slideshowTransition: transition,
        ),
      ),
    );
  }

  Future<void> _openPlaylistImages(
    List<PlaylistEntry> entries,
    PlaylistEntry tapped,
  ) async {
    final images = entries
        .where(
          (e) =>
              e.type == MediaType.image &&
              !_invalidPlaylistUris.contains(e.uri),
        )
        .map((e) => e.toMediaItem())
        .toList(growable: false);
    if (images.isEmpty) {
      _toast('没有可查看的图片');
      return;
    }
    var initialIndex = images.indexWhere((e) => e.id == tapped.mediaKey);
    if (initialIndex < 0) initialIndex = 0;
    final listSettings = widget.settings.settings.list;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ImageViewerPage(
          items: images,
          initialIndex: initialIndex,
          edgeSwipeNavigation: true,
          imageResolver: (media) => AndroidBridge.resolveMediaUri(
            uri: media.uri,
            name: media.fileName,
            sizeBytes: media.sizeBytes,
          ),
          slideshowIntervalSeconds: listSettings.slideshowIntervalSeconds,
          slideshowTransition: listSettings.slideshowTransition,
          autoHideHudInSlideshow: true,
          onSlideshowSettingsChanged: _updateSlideshowSettings,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _playPlaylist(
    PlaylistSummary pl, {
    int startIndex = 0,
    bool shuffle = false,
    List<PlaylistEntry>? entries,
  }) async {
    final sourceEntries = entries ?? _playlistItems;
    final items = sourceEntries
        .map((e) => e.toMediaItem())
        .toList(growable: false);
    if (items.isEmpty) {
      _toast('列表是空的');
      return;
    }
    if (sourceEntries.every((e) => e.type == MediaType.image)) {
      await _openPlaylistImages(sourceEntries, sourceEntries.first);
      return;
    }
    await _pb.playQueue(
      items,
      startIndex: startIndex.clamp(0, items.length - 1),
      mode: shuffle ? PlayMode.shuffle : null,
      sourceKind: 'playlist',
      sourceId: pl.id,
    );
    if (!mounted) return;
    if (_pb.state.status == PlaybackStatus.error &&
        _pb.state.errorMessage != null) {
      _toast(_pb.state.errorMessage!);
      return;
    }
    await _openPlayer();
  }

  String get _title => switch (_section) {
    0 => '视频',
    1 => '音频',
    2 => '图片',
    3 => '历史记录',
    _ => '播放列表',
  };

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _pick(MediaType type) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final extensions = switch (type) {
        MediaType.video => videoExtensions.toList()..sort(),
        MediaType.audio => audioExtensions.toList()..sort(),
        MediaType.image => imageExtensions.toList()..sort(),
      };
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: extensions,
        // SAF：取持久只读授权，且不让 file_picker 再复制一份到 cache/file_picker；
        // 媒体项保留 content:// URI，播放/查看时由 AndroidBridge 按需解析并复用缓存。
        androidOptions: const FilePickerAndroidOptions(
          safOptions: AndroidSAFOptions(
            grant: AndroidSAFGrant.lifetime,
            copyToCache: false,
          ),
        ),
      );
      if (picked.isEmpty) return;
      final items = <MediaItem>[];
      for (final f in picked) {
        final ext = extensionFromName(f.name);
        if (ext != null && classifyMediaExtension(ext) != type) continue;
        final safUri = f is AndroidPlatformFile
            ? f.safHandle?.uri.toString()
            : null;
        final source = safUri ?? f.path;
        if (source == null || source.isEmpty) continue;
        items.add(
          MediaItem.fromSource(
            source,
            id: mediaKeyForUri(safUri ?? source),
            type: type,
            title: titleFromFileName(f.name),
            sizeBytes: f.lengthSync(),
          ),
        );
      }
      if (items.isEmpty) {
        _toast(
          '没有选中有效的${type == MediaType.image
              ? '图片'
              : type == MediaType.video
              ? '视频'
              : '音频'}文件',
        );
        return;
      }
      if (type == MediaType.image) {
        final localItems = <MediaItem>[];
        await _withBusy('正在打开图片…', () async {
          for (final it in items) {
            final local = await AndroidBridge.resolveMediaUri(
              uri: it.uri,
              name: it.fileName,
              sizeBytes: it.sizeBytes,
            );
            if (local == null) continue;
            localItems.add(
              MediaItem.fromSource(
                local,
                id: it.id,
                fileName: it.fileName,
                type: MediaType.image,
                title: it.title,
                sizeBytes: it.sizeBytes,
              ),
            );
          }
        });
        if (!mounted) return;
        if (localItems.isEmpty) {
          _toast('无法访问所选图片');
          return;
        }
        await Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => ImageViewerPage(
              items: localItems,
              edgeSwipeNavigation: true,
              slideshowIntervalSeconds:
                  widget.settings.settings.list.slideshowIntervalSeconds,
              slideshowTransition:
                  widget.settings.settings.list.slideshowTransition,
              autoHideHudInSlideshow: true,
              onSlideshowSettingsChanged: _updateSlideshowSettings,
            ),
          ),
        );
        return;
      }
      await _withBusy('正在准备播放…', () async {
        await _pb.playQueue(items, sourceKind: 'mobile-picker');
      });
      if (!mounted) return;
      if (_pb.state.status == PlaybackStatus.error &&
          _pb.state.errorMessage != null) {
        _toast(_pb.state.errorMessage!);
        return;
      }
      await _openPlayer();
    } catch (e) {
      _toast('选择文件失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openPlayer() async {
    // 播放页已打开时不重复入栈：页面监听 PlaybackService，会自动显示新的当前媒体。
    if (_pb.state.current == null || _playerOpen) return;
    _playerOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => MobilePlayerPage(
            playback: _pb,
            settings: widget.settings,
            playlistRepo: _playlistRepo,
            onPlaylistsChanged: () {
              if (mounted) setState(_reloadPlaylists);
            },
          ),
        ),
      );
    } finally {
      _playerOpen = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _openQueuePage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MobileQueuePage(
          playback: _pb,
          playlistRepo: _playlistRepo,
          onPlaylistsChanged: () {
            if (mounted) setState(_reloadPlaylists);
          },
        ),
      ),
    );
    if (mounted) setState(_reloadPlaylists);
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    final st = _pb.state;
    final libraryType = _libraryType;
    final folderOpen = libraryType != null && _openFolder[libraryType] != null;
    final mediaSelecting = _mediaSelectionMode && _canSelectMedia;
    final visibleSelectable = _canSelectMedia
        ? _visibleSelectableMedia()
        : const <MediaItem>[];
    final selectedAllMedia =
        visibleSelectable.isNotEmpty &&
        visibleSelectable.every((e) => _selectedMedia.containsKey(e.id));
    return PopScope(
      canPop: !folderOpen && !mediaSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (mediaSelecting) {
          _exitMediaSelection();
          return;
        }
        if (folderOpen) _closeLibraryFolder(libraryType);
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: c.bg,
        drawer: mediaSelecting ? null : _buildDrawer(c),
        appBar: AppBar(
          backgroundColor: c.surface,
          foregroundColor: c.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: mediaSelecting
              ? IconButton(
                  tooltip: '退出多选',
                  onPressed: _exitMediaSelection,
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                )
              : null,
          title: mediaSelecting
              ? Text(
                  '已选 ${_selectedMedia.length} 项',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                )
              : _searchOpen
              ? TextField(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(color: c.textPrimary, fontSize: 16),
                  decoration: InputDecoration(
                    hintText: '搜索${_title}…',
                    hintStyle: TextStyle(color: c.textTertiary, fontSize: 16),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                )
              : Row(
                  children: [
                    Image.asset(
                      'assets/branding/suona_glyph_512.png',
                      width: 24,
                      height: 24,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _title,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
          actions: mediaSelecting
              ? [
                  IconButton(
                    tooltip: selectedAllMedia ? '取消全选' : '全选',
                    onPressed: visibleSelectable.isEmpty
                        ? null
                        : _toggleSelectAllMedia,
                    icon: Icon(
                      selectedAllMedia
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                      color: visibleSelectable.isEmpty
                          ? c.textTertiary
                          : c.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: '添加选中到播放列表',
                    onPressed: _selectedMedia.isEmpty
                        ? null
                        : () => unawaited(_addSelectedMediaToPlaylist()),
                    icon: Icon(
                      Icons.playlist_add_rounded,
                      color: _selectedMedia.isEmpty
                          ? c.textTertiary
                          : c.accent,
                    ),
                  ),
                  IconButton(
                    tooltip: '删除选中项',
                    onPressed: _selectedMedia.isEmpty
                        ? null
                        : () => unawaited(_confirmRemoveSelectedMedia()),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: _selectedMedia.isEmpty
                          ? c.textTertiary
                          : c.danger,
                    ),
                  ),
                ]
              : _searchOpen
              ? [
                  if (_searchQuery.isNotEmpty)
                    IconButton(
                      tooltip: '清除',
                      onPressed: _clearSearch,
                      icon: Icon(Icons.clear_rounded, color: c.textSecondary),
                    ),
                  IconButton(
                    tooltip: '退出搜索',
                    onPressed: _closeSearch,
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  ),
                ]
              : [
                  if (_canSelectMedia && visibleSelectable.isNotEmpty)
                    IconButton(
                      tooltip: '多选',
                      onPressed: () =>
                          setState(() => _mediaSelectionMode = true),
                      icon: Icon(
                        Icons.checklist_rounded,
                        color: c.textSecondary,
                      ),
                    ),
                  IconButton(
                    tooltip: '当前播放队列',
                    onPressed: _openQueuePage,
                    icon: Icon(
                      Icons.queue_music_rounded,
                      color: c.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: '搜索',
                    onPressed: _openSearch,
                    icon: Icon(Icons.search_rounded, color: c.textSecondary),
                  ),
                ],
        ),
        body: Column(
          children: [
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (_locating) return false;
                  final show = _showLocateButton && n.metrics.pixels > 24;
                  if (show != _showLocateFab && mounted) {
                    setState(() => _showLocateFab = show);
                  }
                  return false;
                },
                child: Builder(
                  builder: (context) {
                    final showLocate =
                        _showLocateButton &&
                        (_showLocateFab || _showLocateFabAlways);
                    return Stack(
                      children: [
                        Positioned.fill(child: _buildBody(c)),
                        if (showLocate)
                          Positioned(
                            right: 16,
                            bottom: 16,
                            child: FloatingActionButton.small(
                              tooltip: '定位正在播放',
                              backgroundColor: c.accent,
                              foregroundColor: c.onAccent,
                              onPressed: () {
                                setState(() => _showLocateFab = false);
                                unawaited(_locateCurrent());
                              },
                              child: const Icon(Icons.my_location_rounded),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (st.current != null) _buildMiniPlayer(c, st),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer(SuonaColors c) {
    Widget item(int index, IconData icon, String label) {
      final selected = _section == index;
      return ListTile(
        selected: selected,
        selectedTileColor: c.accentContainer.withValues(alpha: 0.6),
        leading: Icon(icon, color: selected ? c.accent : c.textSecondary),
        title: Text(
          label,
          style: TextStyle(
            color: selected ? c.accent : c.textPrimary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        onTap: () {
          Navigator.of(context).pop();
          _selectSection(index);
        },
      );
    }

    return Drawer(
      backgroundColor: c.surface,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 18),
              child: Row(
                children: [
                  Image.asset(
                    'assets/branding/suona_glyph_512.png',
                    width: 34,
                    height: 34,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Suona',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            item(0, Icons.movie_rounded, '视频'),
            item(1, Icons.music_note_rounded, '音频'),
            item(2, Icons.photo_rounded, '图片'),
            const Divider(height: 16),
            item(3, Icons.history_rounded, '历史记录'),
            item(4, Icons.playlist_play_rounded, '播放列表'),
            const Divider(height: 16),
            ListTile(
              leading: Icon(Icons.queue_music_rounded, color: c.textSecondary),
              title: Text('当前播放队列', style: TextStyle(color: c.textPrimary)),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_openQueuePage());
              },
            ),
            ListTile(
              leading: Icon(Icons.settings_rounded, color: c.textSecondary),
              title: Text('设置', style: TextStyle(color: c.textPrimary)),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => MobileSettingsPage(
                      playback: _pb,
                      settings: widget.settings,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(SuonaColors c) {
    if (_section == 3) return _buildHistorySection(c);
    if (_section == 4) return _buildPlaylistsSection(c);
    return _buildLibrarySection(c, _libraryType ?? MediaType.audio);
  }

  PlaylistSummary? _findPlaylist(String? id) {
    if (id == null) return null;
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  Widget _buildPlaylistsSection(SuonaColors c) {
    final selected = _findPlaylist(_selectedPlaylistId);
    if (selected == null) return _buildPlaylistsDirectory(c);
    return _buildPlaylistDetail(c, selected);
  }

  Widget _buildPlaylistsDirectory(SuonaColors c) {
    final playlists = _filteredPlaylists();
    final searching = _searchQuery.trim().isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  searching
                      ? '找到 ${playlists.length} 个播放列表'
                      : '${playlists.length} 个播放列表',
                  style: TextStyle(color: c.textTertiary, fontSize: 12),
                ),
              ),
              TextButton.icon(
                onPressed: _saveQueueAsPlaylist,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.playlist_add_rounded, size: 18),
                label: const Text('队列存为列表', style: TextStyle(fontSize: 12.5)),
              ),
              TextButton.icon(
                onPressed: _createPlaylist,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _playlists.isEmpty
              ? _buildEmptyState(
                  c,
                  icon: Icons.playlist_play_rounded,
                  title: '还没有播放列表',
                  subtitle: '点击“新建”创建列表，或把正在播放的队列存为列表',
                  actions: [
                    FilledButton.icon(
                      onPressed: _createPlaylist,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('新建播放列表'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _saveQueueAsPlaylist,
                      icon: const Icon(Icons.playlist_add_rounded, size: 18),
                      label: const Text('当前队列存为列表'),
                    ),
                  ],
                )
              : playlists.isEmpty
              ? _buildEmptyState(
                  c,
                  icon: Icons.search_off_rounded,
                  title: '没有匹配的播放列表',
                  subtitle: '换个关键字试试',
                )
              : ListView.builder(
                  controller: _scrollFor('playlists'),
                  itemExtent: _rowExtent,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: playlists.length,
                  itemBuilder: (context, index) {
                    final pl = playlists[index];
                    return _listRow(
                      c,
                      ListTile(
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: c.accentContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.playlist_play_rounded,
                            color: c.accent,
                            size: 24,
                          ),
                        ),
                        title: Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          '${pl.itemCount} 项${pl.totalDurationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: pl.totalDurationMs))}' : ''}',
                          style: TextStyle(color: c.textTertiary, fontSize: 12),
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: '列表操作',
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 20,
                            color: c.textTertiary,
                          ),
                          color: c.surfaceElevated,
                          onSelected: (v) {
                            switch (v) {
                              case 'rename':
                                _renamePlaylist(pl);
                              case 'clear':
                                _clearPlaylist(pl);
                              case 'delete':
                                _deletePlaylist(pl);
                            }
                          },
                          itemBuilder: (_) => const <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'rename',
                              height: 38,
                              child: Text('重命名'),
                            ),
                            PopupMenuItem<String>(
                              value: 'clear',
                              height: 38,
                              child: Text('清空列表'),
                            ),
                            PopupMenuItem<String>(
                              value: 'delete',
                              height: 38,
                              child: Text('删除播放列表'),
                            ),
                          ],
                        ),
                        onTap: () {
                          _resetSearchForNavigation();
                          setState(() {
                            _selectedPlaylistId = pl.id;
                            _playlistSelectionMode = false;
                            _selectedPlaylistKeys.clear();
                            _refreshPlaylistDetail();
                          });
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  List<PopupMenuEntry<String>>
  _playlistSortMenuEntries() => const <PopupMenuEntry<String>>[
    PopupMenuItem<String>(value: 'recent', height: 38, child: Text('最近添加')),
    PopupMenuItem<String>(value: 'oldest', height: 38, child: Text('最早添加')),
    PopupMenuDivider(height: 8),
    PopupMenuItem<String>(
      value: 'nameAsc',
      height: 38,
      child: Text('文件名 A → Z'),
    ),
    PopupMenuItem<String>(
      value: 'nameDesc',
      height: 38,
      child: Text('文件名 Z → A'),
    ),
    PopupMenuItem<String>(value: 'durAsc', height: 38, child: Text('时长 短 → 长')),
    PopupMenuItem<String>(
      value: 'durDesc',
      height: 38,
      child: Text('时长 长 → 短'),
    ),
    PopupMenuDivider(height: 8),
    PopupMenuItem<String>(value: 'shuffle', height: 38, child: Text('随机打乱顺序')),
  ];

  void _handlePlaylistSortMenu(PlaylistSummary pl, String v) {
    switch (v) {
      case 'recent':
        _sortPlaylist(pl, PlaylistSortField.addedAt, false);
      case 'oldest':
        _sortPlaylist(pl, PlaylistSortField.addedAt, true);
      case 'nameAsc':
        _sortPlaylist(pl, PlaylistSortField.name, true);
      case 'nameDesc':
        _sortPlaylist(pl, PlaylistSortField.name, false);
      case 'durAsc':
        _sortPlaylist(pl, PlaylistSortField.duration, true);
      case 'durDesc':
        _sortPlaylist(pl, PlaylistSortField.duration, false);
      case 'shuffle':
        _shufflePlaylist(pl);
    }
  }

  IconData _playModeIcon(PlayMode mode) => switch (mode) {
    PlayMode.single => Icons.looks_one_rounded,
    PlayMode.singleLoop => Icons.repeat_one_rounded,
    PlayMode.sequential => Icons.playlist_play_rounded,
    PlayMode.sequentialLoop => Icons.repeat_rounded,
    PlayMode.shuffle => Icons.shuffle_rounded,
  };

  Widget _buildPlaylistDetail(SuonaColors c, PlaylistSummary pl) {
    final allItems = _playlistItems;
    final entries = _filteredPlaylistEntries();
    final items = entries.map((x) => x.entry).toList(growable: false);
    final searching = _searchQuery.trim().isNotEmpty;
    final invalidCount = allItems
        .where((e) => _invalidPlaylistUris.contains(e.uri))
        .length;
    final queueCount = _pb.state.queue.entries.length;
    final selecting = _playlistSelectionMode;
    final selectedCount = _selectedPlaylistKeys.length;
    final visibleKeys = entries.map((x) => x.entry.mediaKey);
    final allVisibleSelected = items.isNotEmpty &&
        _selectedPlaylistKeys.containsAll(items.map((e) => e.mediaKey));
    final selectionKeys = visibleKeys.toList(growable: false);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: selecting ? '退出多选' : '返回播放列表',
                onPressed: selecting
                    ? _exitPlaylistSelection
                    : () {
                        _resetSearchForNavigation();
                        setState(() {
                          _selectedPlaylistId = null;
                          _playlistSelectionMode = false;
                          _selectedPlaylistKeys.clear();
                          _refreshPlaylistDetail();
                        });
                      },
                icon: Icon(
                  selecting ? Icons.close_rounded : Icons.arrow_back_rounded,
                  color: c.textSecondary,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selecting ? '已选 $selectedCount 项' : pl.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      selecting
                          ? '点条目勾选 · 仅从列表移除，不删本地文件'
                          : '${searching ? '${items.length}/${allItems.length}' : '${items.length}'} 项${pl.totalDurationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: pl.totalDurationMs))}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textTertiary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (selecting) ...[
                IconButton(
                  tooltip: allVisibleSelected ? '取消全选' : '全选',
                  onPressed: selectionKeys.isEmpty
                      ? null
                      : () => _toggleSelectAllPlaylist(selectionKeys),
                  icon: Icon(
                    allVisibleSelected
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                    color: c.textSecondary,
                  ),
                ),
                IconButton(
                  tooltip: '添加选中到播放列表',
                  onPressed: selectedCount == 0
                      ? null
                      : () {
                          final picked = _playlistItems
                              .where(
                                (e) =>
                                    _selectedPlaylistKeys.contains(e.mediaKey) &&
                                    e.type != MediaType.image,
                              )
                              .map((e) => e.toMediaItem())
                              .toList(growable: false);
                          if (picked.isEmpty) {
                            _toast('只能把音频或视频添加到播放列表');
                          } else {
                            unawaited(_addItemsToPlaylist(picked));
                          }
                        },
                  icon: Icon(
                    Icons.playlist_add_rounded,
                    color: selectedCount == 0 ? c.textTertiary : c.accent,
                  ),
                ),
                IconButton(
                  tooltip: '从列表移除选中项',
                  onPressed: selectedCount == 0
                      ? null
                      : () => _confirmRemoveSelectedPlaylist(pl),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: selectedCount == 0 ? c.textTertiary : c.danger,
                  ),
                ),
              ] else ...[
                IconButton(
                  tooltip: '多选',
                  onPressed: allItems.isEmpty
                      ? null
                      : () => setState(() => _playlistSelectionMode = true),
                  icon: Icon(
                    Icons.checklist_rounded,
                    size: 21,
                    color: allItems.isEmpty ? c.textTertiary : c.textSecondary,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '排序 / 乱序',
                  icon: Icon(
                    Icons.sort_rounded,
                    size: 21,
                    color: c.textSecondary,
                  ),
                  color: c.surfaceElevated,
                  onSelected: (v) => _handlePlaylistSortMenu(pl, v),
                  itemBuilder: (_) => _playlistSortMenuEntries(),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 20,
                    color: c.textSecondary,
                  ),
                  color: c.surfaceElevated,
                  onSelected: (v) {
                    switch (v) {
                      case 'rename':
                        _renamePlaylist(pl);
                      case 'clear':
                        _clearPlaylist(pl);
                      case 'delete':
                        _deletePlaylist(pl);
                    }
                  },
                  itemBuilder: (_) => const <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'rename',
                      height: 38,
                      child: Text('重命名'),
                    ),
                    PopupMenuItem<String>(
                      value: 'clear',
                      height: 38,
                      child: Text('清空列表'),
                    ),
                    PopupMenuItem<String>(
                      value: 'delete',
                      height: 38,
                      child: Text('删除播放列表'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: items.isEmpty
                    ? null
                    : () => _playPlaylist(pl, entries: items),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                  textStyle: const TextStyle(fontSize: 13),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('播放全部'),
              ),
              OutlinedButton.icon(
                onPressed: items.isEmpty
                    ? null
                    : () => _playPlaylist(pl, shuffle: true, entries: items),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                  textStyle: const TextStyle(fontSize: 13),
                ),
                icon: const Icon(Icons.shuffle_rounded, size: 16),
                label: const Text('随机播放'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await _addTracksToPlaylist(pl);
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                  textStyle: const TextStyle(fontSize: 13),
                ),
                icon: const Icon(Icons.library_add_rounded, size: 17),
                label: const Text('添加曲目'),
              ),
              OutlinedButton.icon(
                onPressed: queueCount == 0
                    ? null
                    : () {
                        final added = _addQueueToPlaylist(pl);
                        _toast(
                          added == 0 ? '队列中的条目都已在该列表中' : '已把当前队列的 $added 项加入列表',
                        );
                      },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                  textStyle: const TextStyle(fontSize: 13),
                ),
                icon: const Icon(Icons.playlist_add_rounded, size: 17),
                label: const Text('加入当前队列'),
              ),
              PopupMenuButton<PlayMode>(
                tooltip: '播放模式',
                color: c.surfaceElevated,
                initialValue: _pb.state.queue.mode,
                onSelected: (m) {
                  _pb.setMode(m);
                  _toast('播放模式：${m.label}');
                },
                itemBuilder: (_) => PlayMode.values
                    .map(
                      (m) => PopupMenuItem<PlayMode>(
                        value: m,
                        height: 38,
                        child: Text(m.label),
                      ),
                    )
                    .toList(),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _playModeIcon(_pb.state.queue.mode),
                        size: 16,
                        color: c.accent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _pb.state.queue.mode.label,
                        style: TextStyle(color: c.textPrimary, fontSize: 12.5),
                      ),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (invalidCount > 0)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              color: c.accentContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$invalidCount 个条目的本地缓存已失效',
                    style: TextStyle(color: c.warning, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => _cleanInvalidPlaylist(pl),
                  child: const Text('清理', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
        Expanded(
          child: allItems.isEmpty
              ? _buildEmptyState(
                  c,
                  icon: Icons.playlist_add_rounded,
                  title: '列表是空的',
                  subtitle: '点击“添加曲目”从媒体库选择，或把当前播放队列加入列表',
                  actions: [
                    FilledButton.icon(
                      onPressed: () async {
                        await _addTracksToPlaylist(pl);
                      },
                      icon: const Icon(Icons.library_add_rounded, size: 18),
                      label: const Text('添加曲目'),
                    ),
                  ],
                )
              : entries.isEmpty
              ? _buildEmptyState(
                  c,
                  icon: Icons.search_off_rounded,
                  title: '没有匹配的曲目',
                  subtitle: '换个关键字试试',
                )
              : ListView.builder(
                  controller: _scrollFor(
                    'playlist|${pl.id}|${_activeSearch ?? ''}',
                  ),
                  itemExtent: _rowExtent,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final originalIndex = entries[index].index;
                    final e = entries[index].entry;
                    final invalid = _invalidPlaylistUris.contains(e.uri);
                    final current =
                        _pb.state.current?.id == e.mediaKey &&
                        _pb.state.status != PlaybackStatus.idle &&
                        _pb.state.status != PlaybackStatus.stopped;
                    final selected = _selectedPlaylistKeys.contains(e.mediaKey);
                    return _listRow(
                      c,
                      ListTile(
                        tileColor: selected
                            ? c.accentContainer.withValues(alpha: 0.55)
                            : (current
                                  ? c.accentContainer.withValues(alpha: 0.35)
                                  : null),
                        leading: selecting
                            ? Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: selected ? c.accent : c.textTertiary,
                              )
                            : Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: current
                                      ? c.accentContainer
                                      : c.surfaceVariant,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  e.type == MediaType.video
                                      ? Icons.movie_rounded
                                      : (e.type == MediaType.image
                                            ? Icons.photo_rounded
                                            : Icons.music_note_rounded),
                                  color: current ? c.accent : c.textSecondary,
                                ),
                              ),
                        title: Text(
                          e.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: invalid
                                ? c.textTertiary
                                : (selected || current
                                      ? c.accent
                                      : c.textPrimary),
                            fontSize: 15,
                            fontWeight: selected || current
                                ? FontWeight.w600
                                : FontWeight.w400,
                            decoration: invalid
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        subtitle: Text(
                          invalid
                              ? '本地缓存已失效（文件不存在）'
                              : '${e.durationMs != null && e.durationMs! > 0 ? formatDuration(Duration(milliseconds: e.durationMs!)) : (e.type == MediaType.video ? '视频' : (e.type == MediaType.image ? '图片' : '音频'))}'
                                    '${e.uri.startsWith('content://') ? ' · 媒体库' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: invalid ? c.danger : c.textTertiary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: selecting
                            ? null
                            : IconButton(
                                tooltip: '从列表移除',
                                onPressed: () {
                                  _playlistRepo.removeAt(pl.id, originalIndex);
                                  _playlistsChanged();
                                },
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: c.textTertiary,
                                ),
                              ),
                        onLongPress: () {
                          if (selecting) {
                            _togglePlaylistSelection(e.mediaKey);
                          } else {
                            _enterPlaylistSelection(e.mediaKey);
                          }
                        },
                        onTap: selecting
                            ? () => _togglePlaylistSelection(e.mediaKey)
                            : (invalid
                                  ? null
                                  : () {
                                      if (e.type == MediaType.image) {
                                        unawaited(
                                          _openPlaylistImages(
                                            _playlistItems,
                                            e,
                                          ),
                                        );
                                        return;
                                      }
                                      final originalIndex = _playlistItems
                                          .indexWhere(
                                            (x) => x.mediaKey == e.mediaKey,
                                          );
                                      _playPlaylist(
                                        pl,
                                        startIndex: originalIndex < 0
                                            ? 0
                                            : originalIndex,
                                      );
                                    }),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildHistorySection(SuonaColors c) {
    final history = _filteredHistory();
    if (_history.isEmpty) {
      return _buildEmptyState(
        c,
        icon: Icons.history_rounded,
        title: '暂无播放记录',
        subtitle: '播放过的音频、视频会出现在这里',
      );
    }
    if (history.isEmpty) {
      return _buildEmptyState(
        c,
        icon: Icons.search_off_rounded,
        title: '没有匹配的播放记录',
        subtitle: '换个关键字试试',
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _searchQuery.trim().isEmpty
                  ? '共 ${_history.length} 条记录'
                  : '找到 ${history.length} 条记录',
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scrollFor('history|${_activeSearch ?? ''}'),
            itemExtent: _rowExtent,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: history.length,
            itemBuilder: (context, index) =>
                _listRow(c, _historyTile(c, history[index])),
          ),
        ),
      ],
    );
  }

  Widget _listRow(SuonaColors c, Widget child) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: child,
    );
  }

  Widget _buildEmptyState(
    SuonaColors c, {
    required IconData icon,
    required String title,
    String? subtitle,
    List<Widget> actions = const <Widget>[],
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 60, color: c.textTertiary),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textSecondary, fontSize: 14),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLibrarySection(SuonaColors c, MediaType type) {
    final label = _typeLabel(type);
    final pickButton = FilledButton.icon(
      onPressed: _picking ? null : () => _pick(type),
      icon: const Icon(Icons.folder_open_rounded, size: 18),
      label: Text('选择$label文件'),
    );
    if (!AndroidBridge.isSupported) {
      return _buildEmptyState(
        c,
        icon: _typeIcon(type),
        title: '选择本地$label',
        actions: [pickButton],
      );
    }
    if (_hasPermission != true) {
      // 未授权（或尚未检查完）：先请求媒体读取权限，同时保留“选择文件”入口。
      return _buildEmptyState(
        c,
        icon: Icons.folder_shared_rounded,
        title: '允许 Suona 访问本机$label',
        subtitle: _permissionDeniedOnce
            ? '权限被拒绝：可再次授权，或在系统设置中开启媒体权限'
            : '授权后可浏览和播放设备上的$label',
        actions: [
          FilledButton.icon(
            onPressed: _requestLibraryPermission,
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('允许访问媒体库'),
          ),
          OutlinedButton.icon(
            onPressed: _picking ? null : () => _pick(type),
            icon: const Icon(Icons.folder_open_rounded, size: 18),
            label: const Text('选择文件'),
          ),
          if (_permissionDeniedOnce)
            TextButton(
              onPressed: AndroidBridge.openAppSettings,
              child: const Text('去系统设置'),
            ),
        ],
      );
    }
    final openFolder = _openFolder[type];
    if (openFolder != null) return _buildFolderDetail(c, type, openFolder);
    final foldersMode = _browseFolders[type] ?? true;
    return Column(
      children: [
        _buildLibraryHeader(c, type, foldersMode: foldersMode),
        Expanded(
          child: foldersMode
              ? _buildFolderList(c, type)
              : _buildAllItemsList(c, type),
        ),
      ],
    );
  }

  Widget _buildLibraryHeader(
    SuonaColors c,
    MediaType type, {
    required bool foldersMode,
  }) {
    final label = _typeLabel(type);
    final folders = _folders[type];
    final searching = _searchQuery.trim().isNotEmpty;
    final key = _listKey(type, search: _activeSearch);
    final items = _itemsByKey[key] ?? const <MediaItem>[];
    final loading = foldersMode
        ? _foldersLoading.contains(type)
        : _loadingKeys.contains(key);
    final visibleFolders = _filteredFolders(type);
    final countText = foldersMode
        ? (folders == null
              ? '正在读取目录…'
              : searching
              ? '找到 ${visibleFolders.length} 个文件夹'
              : '本机$label · ${folders.length} 个文件夹')
        : '本机$label · ${searching ? '搜索“${_searchQuery.trim()}” · ' : ''}已加载 ${items.length} 项${_hasMoreByKey[key] == true ? '+' : ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 6, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  countText,
                  style: TextStyle(color: c.textTertiary, fontSize: 12),
                ),
              ),
              TextButton.icon(
                onPressed: _picking ? null : () => _pick(type),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: const Text('选择文件', style: TextStyle(fontSize: 12.5)),
              ),
              if (!foldersMode && type != MediaType.image)
                _librarySortButton(c),
              IconButton(
                tooltip: '刷新',
                onPressed: loading ? null : () => _refreshLibrary(type),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 12),
                ),
              ),
              segments: const <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.folder_rounded, size: 15),
                  label: Text('目录'),
                ),
                ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.list_rounded, size: 15),
                  label: Text('全部'),
                ),
              ],
              selected: <bool>{foldersMode},
              onSelectionChanged: (v) {
                final next = v.first;
                if (_browseFolders[type] == next) return;
                setState(() {
                  _browseFolders[type] = next;
                  _clearMediaSelection();
                });
                _ensureLibraryLoaded(type);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFolderList(SuonaColors c, MediaType type) {
    final folders = _folders[type];
    final loading = _foldersLoading.contains(type);
    final searching = _searchQuery.trim().isNotEmpty;
    final visible = _filteredFolders(type);
    if (folders == null) {
      if (!loading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ensureLibraryLoaded(type);
        });
      }
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (folders.isEmpty) {
      return _buildEmptyState(
        c,
        icon: _typeIcon(type),
        title: '媒体库里没有找到${_typeLabel(type)}',
        subtitle: '可点击刷新，或点击“选择文件”从任意文件夹打开',
        actions: [
          OutlinedButton.icon(
            onPressed: () => _refreshLibrary(type),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('刷新'),
          ),
        ],
      );
    }
    if (visible.isEmpty && searching) {
      return _buildEmptyState(
        c,
        icon: Icons.search_off_rounded,
        title: '没有匹配的文件夹',
        subtitle: '换个关键字试试',
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadFolders(type, force: true),
      child: ListView.builder(
        controller: _scrollFor('folders|${type.name}'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemExtent: _rowExtent,
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: visible.length,
        itemBuilder: (context, index) =>
            _listRow(c, _folderTile(c, type, visible[index])),
      ),
    );
  }

  Widget _folderTile(SuonaColors c, MediaType type, MediaFolder folder) {
    final path = folder.path.trim();
    // 目录数量固定在右侧独立显示，长路径/长目录名只截断中间文字，不再把“N 项”挤掉。
    return ListTile(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: c.surfaceVariant,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(Icons.folder_rounded, color: c.textSecondary),
      ),
      title: Text(
        folder.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.textPrimary, fontSize: 15),
      ),
      subtitle: path.isEmpty
          ? null
          : Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.surfaceVariant,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${folder.count} 项',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, color: c.textTertiary),
        ],
      ),
      onTap: () => _openLibraryFolder(type, folder),
    );
  }

  Widget _listFooter(
    SuonaColors c, {
    required bool loading,
    required bool hasMore,
    required VoidCallback onMore,
  }) {
    return Center(
      child: loading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : hasMore
          ? TextButton(onPressed: onMore, child: const Text('加载更多'))
          : Text(
              '已加载全部',
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
    );
  }

  Widget _buildAllItemsList(SuonaColors c, MediaType type) {
    final search = _activeSearch;
    final key = _listKey(type, search: search);
    final rawItems = _itemsByKey[key] ?? const <MediaItem>[];
    final items = _hiddenLibraryMedia.isEmpty
        ? rawItems
        : rawItems
              .where((e) => !_hiddenLibraryMedia.contains(e.id))
              .toList(growable: false);
    final loading = _loadingKeys.contains(key);
    final hasMore = _hasMoreByKey[key] == true;
    final searching = search != null;
    if (items.isEmpty) {
      if (loading || _searchPending) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
      }
      return _buildEmptyState(
        c,
        icon: searching ? Icons.search_off_rounded : _typeIcon(type),
        title: searching
            ? '没有找到匹配的${_typeLabel(type)}'
            : '媒体库里没有找到${_typeLabel(type)}',
        subtitle: searching ? '换个关键字试试' : '可点击刷新，或点击“选择文件”从任意文件夹打开',
        actions: [
          if (!searching)
            OutlinedButton.icon(
              onPressed: () => _refreshLibrary(type),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('刷新'),
            ),
        ],
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600 && hasMore && !loading) {
          unawaited(_loadNextPage(type, search: search));
        }
        return false;
      },
      child: RefreshIndicator(
        onRefresh: () => _loadFirstPage(type, search: search, force: true),
        child: ListView.builder(
          controller: _scrollFor(key),
          physics: const AlwaysScrollableScrollPhysics(),
          itemExtent: _rowExtent,
          padding: const EdgeInsets.only(bottom: 12),
          itemCount: items.length + 1,
          itemBuilder: (context, index) {
            if (index >= items.length) {
              return _listRow(
                c,
                _listFooter(
                  c,
                  loading: loading,
                  hasMore: hasMore,
                  onMore: () => _loadNextPage(type, search: search),
                ),
              );
            }
            return _listRow(c, _libraryTile(c, type, items, index));
          },
        ),
      ),
    );
  }

  Widget _buildFolderDetail(SuonaColors c, MediaType type, String folderPath) {
    final search = _activeSearch;
    final searching = search != null;
    final key = _listKey(type, folder: folderPath, search: search);
    final rawItems = _itemsByKey[key] ?? const <MediaItem>[];
    final items = _hiddenLibraryMedia.isEmpty
        ? rawItems
        : rawItems
              .where((e) => !_hiddenLibraryMedia.contains(e.id))
              .toList(growable: false);
    final loading = _loadingKeys.contains(key);
    final hasMore = _hasMoreByKey[key] == true;
    final folderName = _folderNameOf(folderPath);
    var folderCount = items.length;
    final known = _folders[type];
    if (known != null) {
      for (final f in known) {
        if (f.path == folderPath) {
          folderCount = f.count;
          break;
        }
      }
    }
    final countText = searching
        ? '找到 ${items.length} 项${hasMore ? '+' : ''}'
        : '$folderCount 项';
    final subtitle = folderPath.trim().isEmpty
        ? countText
        : '$folderPath · $countText';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
          child: Row(
            children: [
              IconButton(
                tooltip: '返回目录',
                onPressed: () => _closeLibraryFolder(type),
                icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textTertiary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (type != MediaType.image)
                TextButton.icon(
                  onPressed: folderCount == 0
                      ? null
                      : () => _playLibraryFolderAll(type, folderPath),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('播放全部', style: TextStyle(fontSize: 12.5)),
                ),
              if (type != MediaType.image) _librarySortButton(c),
              IconButton(
                tooltip: '刷新目录',
                onPressed: loading
                    ? null
                    : () => _loadFirstPage(
                        type,
                        folder: folderPath,
                        search: search,
                        force: true,
                      ),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? (loading || _searchPending
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : _buildEmptyState(
                        c,
                        icon: searching
                            ? Icons.search_off_rounded
                            : Icons.folder_off_rounded,
                        title: searching
                            ? '没有找到匹配的${_typeLabel(type)}'
                            : '这个目录里没有可显示的${_typeLabel(type)}',
                        subtitle: searching ? '换个关键字试试' : '可返回目录或刷新重试',
                      ))
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 600 && hasMore && !loading) {
                      unawaited(
                        _loadNextPage(type, folder: folderPath, search: search),
                      );
                    }
                    return false;
                  },
                  child: RefreshIndicator(
                    onRefresh: () => _loadFirstPage(
                      type,
                      folder: folderPath,
                      search: search,
                      force: true,
                    ),
                    child: ListView.builder(
                      controller: _scrollFor(key),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemExtent: _rowExtent,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: items.length + 1,
                      itemBuilder: (context, index) {
                        if (index >= items.length) {
                          return _listRow(
                            c,
                            _listFooter(
                              c,
                              loading: loading,
                              hasMore: hasMore,
                              onMore: () => _loadNextPage(
                                type,
                                folder: folderPath,
                                search: search,
                              ),
                            ),
                          );
                        }
                        return _listRow(
                          c,
                          _libraryTile(
                            c,
                            type,
                            items,
                            index,
                            folder: folderPath,
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _libraryTile(
    SuonaColors c,
    MediaType type,
    List<MediaItem> items,
    int index, {
    String? folder,
  }) {
    final item = items[index];
    final selecting = _mediaSelectionMode && type != MediaType.image;
    final selected = selecting && _selectedMedia.containsKey(item.id);
    final current =
        _pb.state.current?.id == item.id &&
        _pb.state.status != PlaybackStatus.idle &&
        _pb.state.status != PlaybackStatus.stopped;
    final String subtitle;
    switch (type) {
      case MediaType.audio:
        final artist = item.artist?.trim();
        final album = item.album?.trim();
        subtitle = <String>[
          (artist == null || artist.isEmpty) ? '未知艺术家' : artist,
          if (album != null && album.isNotEmpty) album,
          if (item.durationMs != null && item.durationMs! > 0)
            formatDuration(Duration(milliseconds: item.durationMs!)),
        ].join(' · ');
      case MediaType.video:
        subtitle = <String>[
          if (item.durationMs != null && item.durationMs! > 0)
            formatDuration(Duration(milliseconds: item.durationMs!))
          else
            '视频',
          if (item.sizeBytes != null) formatBytes(item.sizeBytes),
        ].join(' · ');
      case MediaType.image:
        subtitle = <String>[
          if (item.width != null && item.height != null)
            '${item.width}×${item.height}',
          if (item.sizeBytes != null) formatBytes(item.sizeBytes),
        ].join(' · ');
    }
    return ListTile(
      tileColor: selected
          ? c.accentContainer.withValues(alpha: 0.55)
          : (current ? c.accentContainer.withValues(alpha: 0.35) : null),
      leading: selecting
          ? Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? c.accent : c.textTertiary,
            )
          : (type == MediaType.audio
                ? Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: current ? c.accentContainer : c.surfaceVariant,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _typeIcon(type),
                      color: current ? c.accent : c.textSecondary,
                    ),
                  )
                : MediaThumb(
                    uri: item.uri,
                    width: 46,
                    height: 46,
                    fallbackIcon: _typeIcon(type),
                  )),
      title: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: selected || current ? c.accent : c.textPrimary,
          fontSize: 15,
          fontWeight: selected || current ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.textTertiary, fontSize: 12),
      ),
      trailing: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current)
                  Icon(Icons.equalizer_rounded, color: c.accent, size: 20),
                if (type == MediaType.image)
                  Icon(Icons.chevron_right_rounded, color: c.textTertiary)
                else
                  IconButton(
                    tooltip: '添加到播放列表',
                    onPressed: () =>
                        unawaited(_addItemsToPlaylist(<MediaItem>[item])),
                    icon: Icon(
                      Icons.playlist_add_rounded,
                      size: 21,
                      color: c.textSecondary,
                    ),
                  ),
              ],
            ),
      onTap: () {
        if (selecting) {
          _toggleMediaSelection(item);
          return;
        }
        if (type == MediaType.image) {
          unawaited(
            _openLibraryImage(item, contextItems: items, contextIndex: index),
          );
        } else {
          unawaited(_openLibraryItem(type, item, folder: folder));
        }
      },
      onLongPress: type == MediaType.image
          ? null
          : () {
              if (selecting) {
                _toggleMediaSelection(item);
              } else {
                _enterMediaSelection(item);
              }
            },
    );
  }

  Widget _historyTile(SuonaColors c, HistoryEntry e) {
    final selecting = _mediaSelectionMode && e.item.type != MediaType.image;
    final selected = selecting && _selectedMedia.containsKey(e.item.id);
    final current =
        _pb.state.current?.id == e.item.id &&
        _pb.state.status != PlaybackStatus.idle &&
        _pb.state.status != PlaybackStatus.stopped;
    return ListTile(
      tileColor: selected
          ? c.accentContainer.withValues(alpha: 0.55)
          : (current ? c.accentContainer.withValues(alpha: 0.35) : null),
      leading: selecting
          ? Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? c.accent : c.textTertiary,
            )
          : Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: c.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                e.item.type == MediaType.video
                    ? Icons.movie_rounded
                    : Icons.music_note_rounded,
                color: current ? c.accent : c.textSecondary,
              ),
            ),
      title: Text(
        e.item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: selected || current ? c.accent : c.textPrimary,
          fontSize: 15,
          fontWeight: selected || current ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: Text(
        '${formatHistoryProgress(position: e.position, completed: e.completed)}'
        '${e.duration > Duration.zero ? ' · ${formatDuration(e.duration)}' : ''}',
        style: TextStyle(color: c.textTertiary, fontSize: 12),
      ),
      trailing: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current)
                  Icon(Icons.equalizer_rounded, color: c.accent, size: 20),
                if (e.item.type != MediaType.image)
                  IconButton(
                    tooltip: '添加到播放列表',
                    onPressed: () =>
                        unawaited(_addItemsToPlaylist(<MediaItem>[e.item])),
                    icon: Icon(
                      Icons.playlist_add_rounded,
                      size: 21,
                      color: c.textSecondary,
                    ),
                  ),
              ],
            ),
      onTap: selecting
          ? () => _toggleMediaSelection(e.item)
          : () async {
              await _pb.playItem(e.item, sourceKind: 'history');
              if (!mounted) return;
              if (_pb.state.status == PlaybackStatus.error &&
                  _pb.state.errorMessage != null) {
                _toast(_pb.state.errorMessage!);
              } else {
                await _openPlayer();
              }
            },
      onLongPress: e.item.type == MediaType.image
          ? null
          : () {
              if (selecting) {
                _toggleMediaSelection(e.item);
              } else {
                _enterMediaSelection(e.item);
              }
            },
    );
  }

  Widget _buildMiniPlayer(SuonaColors c, PlaybackState st) {
    final item = st.current!;
    final totalDuration = st.duration > Duration.zero
        ? st.duration
        : (item.duration ?? Duration.zero);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openPlayer,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MobileSeekBar(
              position: st.position,
              duration: totalDuration,
              color: c.accent,
              trackColor: c.surfaceVariant,
              height: 26,
              trackHeight: 4,
              thumbRadius: 6.5,
              onSeek: (target) => unawaited(_pb.seek(target)),
            ),
            SafeArea(
              top: false,
              child: SizedBox(
                height: 62,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.accentContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        item.type == MediaType.video
                            ? Icons.movie_rounded
                            : Icons.music_note_rounded,
                        color: c.accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.artist?.trim().isNotEmpty == true
                                ? item.artist!
                                : (st.queue.mode.label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '上一首',
                      onPressed: _pb.previous,
                      iconSize: 26,
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        color: c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: st.isPlaying ? '暂停' : '播放',
                      onPressed: _pb.togglePlayPause,
                      iconSize: 30,
                      icon: Icon(
                        st.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: c.accent,
                      ),
                    ),
                    IconButton(
                      tooltip: '下一首',
                      onPressed: _pb.next,
                      iconSize: 26,
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 移动端全屏播放页（音频 + 视频通用，第一版）。
class MobilePlayerPage extends StatelessWidget {
  const MobilePlayerPage({
    super.key,
    required this.playback,
    required this.settings,
    this.playlistRepo,
    this.onPlaylistsChanged,
  });

  final PlaybackService playback;
  final SettingsController settings;
  final PlaylistRepository? playlistRepo;
  final VoidCallback? onPlaylistsChanged;

  void _openQueue(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MobileQueuePage(
          playback: playback,
          playlistRepo: playlistRepo,
          onPlaylistsChanged: onPlaylistsChanged,
        ),
      ),
    );
  }

  Widget _quickAction(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required SuonaColors c,
  }) {
    return Material(
      color: c.surfaceVariant,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: c.accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[playback, settings]),
      builder: (context, _) {
        final s = playback.state;
        final item = s.current;
        final isVideo =
            item != null && (item.type == MediaType.video || s.hasVideo);
        final c = isVideo ? SuonaColors.dark : SuonaColors.of(context);
        if (item == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('正在播放')),
            body: const Center(child: Text('没有正在播放的内容')),
          );
        }
        return Scaffold(
          backgroundColor: isVideo ? Colors.black : c.bg,
          appBar: AppBar(
            backgroundColor: isVideo ? Colors.black : c.surface,
            foregroundColor: isVideo ? Colors.white : c.textPrimary,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            actions: [
              IconButton(
                tooltip: '当前播放队列',
                onPressed: () => _openQueue(context),
                icon: Icon(
                  Icons.queue_music_rounded,
                  color: isVideo ? Colors.white70 : c.textSecondary,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: isVideo ? _buildVideo(c, s) : _buildAudio(c, s, item),
                ),
                _buildControls(context, c, s, isVideo),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVideo(SuonaColors c, PlaybackState s) {
    final controller = playback.videoController;
    if (controller != null && !s.errorMessage.isNotEmptyOrNull) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: mkv.Video(
          controller: controller,
          controls: mkv.NoVideoControls,
          fit: BoxFit.contain,
          fill: Colors.black,
          wakelock: false,
          pauseUponEnteringBackgroundMode: false,
          subtitleViewConfiguration: subtitleViewConfigurationFor(
            settings.settings.subtitle,
            compact: true,
          ),
        ),
      );
    }
    return SafeArea(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.status == PlaybackStatus.loading ||
                    s.status == PlaybackStatus.buffering)
                  const CircularProgressIndicator(strokeWidth: 2.4)
                else
                  Icon(
                    Icons.movie_rounded,
                    size: 72,
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                const SizedBox(height: 14),
                Text(
                  s.errorMessage ??
                      (s.status == PlaybackStatus.paused
                          ? '已暂停，点击下方播放继续'
                          : '点击下方播放开始'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAudio(SuonaColors c, PlaybackState s, MediaItem item) {
    final artist = item.artist?.trim();
    final album = item.album?.trim();
    final subtitle =
        '${artist?.isNotEmpty == true ? artist : '未知艺术家'} - ${album?.isNotEmpty == true ? album : '未知专辑'}';
    final gain = settings.settings.audio.gainPercent;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 430;
        final hideArt = constraints.maxHeight < 340;
        final artSize = (constraints.maxHeight * 0.28)
            .clamp(120.0, 220.0)
            .toDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              Spacer(flex: compact ? 1 : 2),
              if (!hideArt) ...[
                Container(
                  width: artSize,
                  height: artSize,
                  decoration: BoxDecoration(
                    color: c.surfaceVariant,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.border),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 20,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Image.asset(
                    'assets/branding/suona_glyph_512.png',
                    width: artSize * 0.52,
                    height: artSize * 0.52,
                  ),
                ),
                SizedBox(height: compact ? 12 : 24),
              ],
              Text(
                item.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: compact ? 19 : 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.textSecondary, fontSize: 14),
              ),
              Spacer(flex: compact ? 1 : 2),
              // 中屏操作区：大拇指单手可达，播放列表 / 增益 / 音效都可直接点开。
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _quickAction(
                    context,
                    icon: Icons.queue_music_rounded,
                    label: '播放列表',
                    c: c,
                    onTap: () => _openQueue(context),
                  ),
                  _quickAction(
                    context,
                    icon: Icons.graphic_eq_rounded,
                    label: '增益 $gain%',
                    c: c,
                    onTap: () => showGainSheet(
                      context,
                      playback: playback,
                      settings: settings,
                    ),
                  ),
                  _quickAction(
                    context,
                    icon: Icons.auto_awesome_rounded,
                    label: '音效',
                    c: c,
                    onTap: () => showAudioEffectsSheet(
                      context,
                      playback: playback,
                      settings: settings,
                    ),
                  ),
                ],
              ),
              const Spacer(flex: 1),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControls(
    BuildContext context,
    SuonaColors c,
    PlaybackState s,
    bool isVideo,
  ) {
    final durMs = s.duration.inMilliseconds;
    final posMs = s.position.inMilliseconds
        .clamp(0, durMs <= 0 ? 1 : durMs)
        .toDouble();
    final fg = isVideo ? Colors.white : c.textPrimary;
    final sub = isVideo ? Colors.white70 : c.textSecondary;
    final rates = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                formatDuration(s.position),
                style: TextStyle(
                  color: sub,
                  fontSize: 12,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                  ),
                  child: Slider(
                    value: posMs,
                    max: durMs <= 0 ? 1 : durMs.toDouble(),
                    onChanged: durMs <= 0
                        ? null
                        : (v) =>
                              playback.seek(Duration(milliseconds: v.round())),
                  ),
                ),
              ),
              Text(
                formatDuration(s.duration > Duration.zero ? s.duration : null),
                style: TextStyle(
                  color: sub,
                  fontSize: 12,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: '后退 10 秒',
                onPressed: () => playback.seekBy(const Duration(seconds: -10)),
                iconSize: 28,
                icon: Icon(Icons.replay_10_rounded, color: sub),
              ),
              IconButton(
                tooltip: '上一首',
                onPressed: playback.previous,
                iconSize: 32,
                icon: Icon(Icons.skip_previous_rounded, color: fg),
              ),
              SizedBox(
                width: 64,
                height: 64,
                child: Material(
                  color: c.accent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: playback.togglePlayPause,
                    child: Center(
                      child:
                          (s.status == PlaybackStatus.loading ||
                                  s.status == PlaybackStatus.buffering) &&
                              !s.isPlaying
                          ? SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: c.onAccent,
                              ),
                            )
                          : Icon(
                              s.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: c.onAccent,
                              size: 38,
                            ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '下一首',
                onPressed: playback.next,
                iconSize: 32,
                icon: Icon(Icons.skip_next_rounded, color: fg),
              ),
              IconButton(
                tooltip: '前进 10 秒',
                onPressed: () => playback.seekBy(const Duration(seconds: 10)),
                iconSize: 28,
                icon: Icon(Icons.forward_10_rounded, color: sub),
              ),
            ],
          ),
          Row(
            children: [
              PopupMenuButton<PlayMode>(
                tooltip: '播放模式',
                color: c.surfaceElevated,
                initialValue: s.queue.mode,
                onSelected: playback.setMode,
                itemBuilder: (_) => PlayMode.values
                    .map(
                      (m) => PopupMenuItem<PlayMode>(
                        value: m,
                        height: 38,
                        child: Text(m.label),
                      ),
                    )
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        switch (s.queue.mode) {
                          PlayMode.single => Icons.looks_one_rounded,
                          PlayMode.singleLoop => Icons.repeat_one_rounded,
                          PlayMode.sequential => Icons.playlist_play_rounded,
                          PlayMode.sequentialLoop => Icons.repeat_rounded,
                          PlayMode.shuffle => Icons.shuffle_rounded,
                        },
                        size: 18,
                        color: c.accent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        s.queue.mode.label,
                        style: TextStyle(color: sub, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<double>(
                tooltip: '倍速',
                color: c.surfaceElevated,
                initialValue: rates.contains(s.rate) ? s.rate : 1.0,
                onSelected: playback.setRate,
                itemBuilder: (_) => rates
                    .map(
                      (r) => PopupMenuItem<double>(
                        value: r,
                        height: 38,
                        child: Text(formatSpeed(r)),
                      ),
                    )
                    .toList(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    formatSpeed(s.rate),
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Tooltip(
                message: '全局音量增益',
                child: TextButton.icon(
                  onPressed: () => showGainSheet(
                    context,
                    playback: playback,
                    settings: settings,
                  ),
                  icon: Icon(Icons.graphic_eq_rounded, size: 17, color: sub),
                  label: Text(
                    '${settings.settings.audio.gainPercent}%',
                    style: TextStyle(
                      color: sub,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              IconButton(
                tooltip: '播放列表',
                onPressed: () => _openQueue(context),
                iconSize: 24,
                icon: Icon(Icons.queue_music_rounded, color: fg),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

extension on String? {
  bool get isNotEmptyOrNull => this != null && this!.isNotEmpty;
}
