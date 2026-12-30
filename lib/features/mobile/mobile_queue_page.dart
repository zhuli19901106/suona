import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';
import '../../core/models/playback.dart';
import '../../core/utils/formatters.dart';
import '../../data/db/playlist_repository.dart';
import '../../platform/android/android_bridge.dart';
import '../../playback/playback_service.dart';
import 'media_thumbnail.dart';
import 'mobile_playlist_actions.dart';

/// 移动端“当前播放队列”页面：查看队列、点条目切换播放、拖动排序、移除、
/// 切换播放模式、继续从媒体库添加歌曲/视频、添加到播放列表、清空队列。
class MobileQueuePage extends StatefulWidget {
  const MobileQueuePage({
    super.key,
    required this.playback,
    this.playlistRepo,
    this.onPlaylistsChanged,
  });

  final PlaybackService playback;

  /// 传入后可在队列条目/多选条目上“添加到播放列表”。
  final PlaylistRepository? playlistRepo;
  final VoidCallback? onPlaylistsChanged;

  @override
  State<MobileQueuePage> createState() => _MobileQueuePageState();
}

class _MobileQueuePageState extends State<MobileQueuePage> {
  final ScrollController _scroll = ScrollController();
  bool _showLocate = false;
  bool _locating = false;
  bool _selectionMode = false;
  final Set<int> _selectedIndices = <int>{};

  PlaybackService get playback => widget.playback;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_locating) return;
    final show =
        _scroll.hasClients &&
        _scroll.position.pixels > 24 &&
        playback.state.current != null;
    if (show != _showLocate && mounted) {
      setState(() => _showLocate = show);
    }
  }

  Future<void> _locateCurrent() async {
    final idx = playback.state.queue.currentIndex;
    if (idx < 0 || !_scroll.hasClients) return;
    setState(() => _showLocate = false);
    _locating = true;
    final pos = _scroll.position;
    final target = (idx * 72.0 - pos.viewportDimension / 2 + 36.0).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    try {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _locating = false;
    }
  }

  Future<void> _openAddSongs(BuildContext context) async {
    final added = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => AddSongsToQueuePage(playback: playback),
      ),
    );
    if (added == null || added <= 0 || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已添加 $added 项到播放队列'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _addItemsToPlaylist(List<MediaItem> items) async {
    final repo = widget.playlistRepo;
    if (repo == null || items.isEmpty) return;
    final res = await showAddToPlaylistSheet(
      context: context,
      repo: repo,
      items: items,
    );
    if (res == null || !mounted) return;
    widget.onPlaylistsChanged?.call();
    if (_selectionMode) _exitSelection();
    final skipped = res.total - res.added;
    final msg = res.added == 0
        ? '「${res.playlist.name}」中已存在这些条目'
        : '已添加 ${res.added} 项到「${res.playlist.name}」${skipped > 0 ? '（跳过 $skipped 项重复）' : ''}';
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空当前队列？'),
        content: const Text('将停止播放并移除队列中的全部条目，不会删除本地文件。'),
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
    if (ok == true) {
      _exitSelection();
      await playback.clearQueue();
    }
  }

  void _exitSelection() {
    if (!_selectionMode && _selectedIndices.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedIndices.clear();
    });
  }

  void _toggleSelection(int index) {
    setState(() {
      if (!_selectedIndices.add(index)) _selectedIndices.remove(index);
    });
  }

  void _enterSelection(int index) {
    setState(() {
      _selectionMode = true;
      _selectedIndices.add(index);
    });
  }

  void _toggleSelectAll(int count) {
    setState(() {
      if (_selectedIndices.length == count && count > 0) {
        _selectedIndices.clear();
      } else {
        _selectedIndices
          ..clear()
          ..addAll(<int>[for (var i = 0; i < count; i++) i]);
      }
    });
  }

  Future<void> _confirmRemoveSelected(BuildContext context) async {
    final n = _selectedIndices.length;
    if (n == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('从当前队列移除 $n 项？'),
        content: const Text('仅从播放队列移除这些条目，不会删除手机里的本地文件。'),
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
    if (ok != true) return;
    final targets = Set<int>.of(_selectedIndices);
    _exitSelection();
    await playback.removeQueueItems(targets);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已从队列移除 ${targets.length} 项（未删除本地文件）'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final c = SuonaColors.of(context);
        final st = playback.state;
        final entries = st.queue.entries;
        _selectedIndices.removeWhere((i) => i < 0 || i >= entries.length);
        final selecting = _selectionMode && entries.isNotEmpty;
        final selectedCount = _selectedIndices.length;
        final allSelected =
            entries.isNotEmpty && selectedCount == entries.length;
        return Scaffold(
          backgroundColor: c.bg,
          appBar: AppBar(
            backgroundColor: c.surface,
            foregroundColor: c.textPrimary,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: selecting
                ? IconButton(
                    tooltip: '退出多选',
                    onPressed: _exitSelection,
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  )
                : null,
            title: Text(
              selecting
                  ? '已选 $selectedCount 项'
                  : '当前队列 · ${entries.length} 项',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            actions: selecting
                ? [
                    IconButton(
                      tooltip: allSelected ? '取消全选' : '全选',
                      onPressed: () => _toggleSelectAll(entries.length),
                      icon: Icon(
                        allSelected
                            ? Icons.deselect_rounded
                            : Icons.select_all_rounded,
                        color: c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '添加选中到播放列表',
                      onPressed: selectedCount == 0 || widget.playlistRepo == null
                          ? null
                          : () => unawaited(
                                _addItemsToPlaylist(<MediaItem>[
                                  for (final i in _selectedIndices.toList()
                                    ..sort())
                                    if (i >= 0 && i < entries.length)
                                      entries[i].item,
                                ]),
                              ),
                      icon: Icon(
                        Icons.playlist_add_rounded,
                        color: selectedCount == 0 || widget.playlistRepo == null
                            ? c.textTertiary
                            : c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '从队列移除选中项',
                      onPressed: selectedCount == 0
                          ? null
                          : () => _confirmRemoveSelected(context),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: selectedCount == 0
                            ? c.textTertiary
                            : c.danger,
                      ),
                    ),
                  ]
                : [
                    IconButton(
                      tooltip: '多选',
                      onPressed: entries.isEmpty
                          ? null
                          : () => setState(() => _selectionMode = true),
                      icon: Icon(
                        Icons.checklist_rounded,
                        color: entries.isEmpty
                            ? c.textTertiary
                            : c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '清空队列',
                      onPressed: entries.isEmpty
                          ? null
                          : () => _confirmClear(context),
                      icon: Icon(
                        Icons.delete_sweep_outlined,
                        color: entries.isEmpty
                            ? c.textTertiary
                            : c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '添加歌曲',
                      onPressed: () => _openAddSongs(context),
                      icon: Icon(Icons.add_rounded, color: c.textSecondary),
                    ),
                  ],
          ),
          body: entries.isEmpty
              ? _buildEmpty(c, context)
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Row(
                        children: [
                          PopupMenuButton<PlayMode>(
                            tooltip: '播放模式',
                            color: c.surfaceElevated,
                            initialValue: st.queue.mode,
                            onSelected: playback.setMode,
                            itemBuilder: (_) => PlayMode.values
                                .map(
                                  (m) => PopupMenuItem<PlayMode>(
                                    value: m,
                                    height: 40,
                                    child: Text(m.label),
                                  ),
                                )
                                .toList(),
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: c.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _modeIcon(st.queue.mode),
                                    size: 16,
                                    color: c.accent,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    st.queue.mode.label,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 12.5,
                                    ),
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
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              selecting
                                  ? '点按条目勾选，右上角可批量移除（不会删除本地文件）'
                                  : '拖动左侧图标调整顺序，点条目切换播放，长按多选',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          ReorderableListView.builder(
                            scrollController: _scroll,
                            buildDefaultDragHandles: false,
                            padding: const EdgeInsets.only(bottom: 16),
                            itemCount: entries.length,
                            onReorder: selecting
                                ? (oldIndex, newIndex) {}
                                : (oldIndex, newIndex) {
                                    var target = newIndex;
                                    if (target > oldIndex) target -= 1;
                                    if (target == oldIndex) return;
                                    unawaited(
                                      playback.moveQueueItem(oldIndex, target),
                                    );
                                  },
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              final item = entry.item;
                              final current = index == st.queue.currentIndex;
                              final selected = _selectedIndices.contains(index);
                              final sub = current && st.duration > Duration.zero
                                  ? '${st.isPlaying ? '正在播放' : '已暂停'} · ${formatDuration(st.position)} / ${formatDuration(st.duration)}'
                                  : (item.durationMs != null &&
                                            item.durationMs! > 0
                                        ? formatDuration(
                                            Duration(
                                              milliseconds: item.durationMs!,
                                            ),
                                          )
                                        : item.fileName);
                              return Container(
                                key: ValueKey<String>(
                                  'mq-$index-${item.id}-${item.uri.hashCode}',
                                ),
                                height: 72,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? c.accentContainer.withValues(
                                          alpha: 0.55,
                                        )
                                      : (current
                                            ? c.accentContainer.withValues(
                                                alpha: 0.4,
                                              )
                                            : Colors.transparent),
                                  border: Border(
                                    bottom: BorderSide(color: c.border),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    if (selecting)
                                      IconButton(
                                        tooltip: selected ? '取消选择' : '选择',
                                        onPressed: () => _toggleSelection(index),
                                        icon: Icon(
                                          selected
                                              ? Icons.check_circle_rounded
                                              : Icons
                                                    .radio_button_unchecked_rounded,
                                          color: selected
                                              ? c.accent
                                              : c.textTertiary,
                                        ),
                                      )
                                    else
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 12,
                                          ),
                                          child: Icon(
                                            Icons.drag_indicator_rounded,
                                            size: 20,
                                            color: c.textTertiary,
                                          ),
                                        ),
                                      ),
                                    if (item.type == MediaType.video &&
                                        item.uri.startsWith('content://')) ...[
                                      MediaThumb(
                                        uri: item.uri,
                                        width: 40,
                                        height: 40,
                                        fallbackIcon: Icons.movie_rounded,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: InkWell(
                                        onTap: () {
                                          if (selecting) {
                                            _toggleSelection(index);
                                          } else {
                                            unawaited(
                                              playback.jumpTo(index),
                                            );
                                          }
                                        },
                                        onLongPress: () {
                                          if (selecting) {
                                            _toggleSelection(index);
                                          } else {
                                            _enterSelection(index);
                                          }
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  if (current) ...[
                                                    Icon(
                                                      Icons.graphic_eq_rounded,
                                                      size: 15,
                                                      color: c.accent,
                                                    ),
                                                    const SizedBox(width: 5),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      item.title,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: current
                                                            ? c.accent
                                                            : c.textPrimary,
                                                        fontSize: 15,
                                                        fontWeight: current
                                                            ? FontWeight.w600
                                                            : FontWeight.w400,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                sub,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: current
                                                      ? c.accent
                                                      : c.textTertiary,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (!selecting)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (widget.playlistRepo != null)
                                            IconButton(
                                              tooltip: '添加到播放列表',
                                              onPressed: () => unawaited(
                                                _addItemsToPlaylist(
                                                  <MediaItem>[item],
                                                ),
                                              ),
                                              icon: Icon(
                                                Icons.playlist_add_rounded,
                                                size: 20,
                                                color: c.textTertiary,
                                              ),
                                            ),
                                          IconButton(
                                            tooltip: '从队列移除',
                                            onPressed: () => unawaited(
                                              playback.removeQueueItem(index),
                                            ),
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 20,
                                              color: c.textTertiary,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          if (_showLocate && st.current != null)
                            Positioned(
                              right: 16,
                              bottom: 16,
                              child: FloatingActionButton.small(
                                tooltip: '定位正在播放',
                                backgroundColor: c.accent,
                                foregroundColor: c.onAccent,
                                onPressed: () => unawaited(_locateCurrent()),
                                child: const Icon(Icons.my_location_rounded),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildEmpty(SuonaColors c, BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.queue_music_rounded, size: 60, color: c.textTertiary),
            const SizedBox(height: 14),
            Text(
              '播放队列是空的',
              style: TextStyle(color: c.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 6),
            Text(
              '可以从媒体库添加歌曲或视频到队列',
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => _openAddSongs(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('添加歌曲'),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _modeIcon(PlayMode mode) => switch (mode) {
    PlayMode.single => Icons.looks_one_rounded,
    PlayMode.singleLoop => Icons.repeat_one_rounded,
    PlayMode.sequential => Icons.playlist_play_rounded,
    PlayMode.sequentialLoop => Icons.repeat_rounded,
    PlayMode.shuffle => Icons.shuffle_rounded,
  };
}

/// 从媒体库（MediaStore）分页搜索并多选；确认后追加到当前播放队列或播放列表。
class AddSongsToQueuePage extends StatefulWidget {
  const AddSongsToQueuePage({
    super.key,
    this.playback,
    this.onConfirm,
    this.confirmLabel = '添加到队列',
    this.initialType = MediaType.audio,
    this.lockType = false,
    this.clearSelectionOnTypeChange = false,
    this.description = '从媒体库选择音频 / 视频加入当前播放队列',
  }) : assert(playback != null || onConfirm != null);

  final PlaybackService? playback;

  /// 自定义确认逻辑；返回实际添加数量（用于播放列表）。未提供时追加到 [playback] 队列。
  final Future<int> Function(List<MediaItem> items)? onConfirm;
  final String confirmLabel;
  final MediaType initialType;

  /// 为 true 时固定 [initialType]（例如播放列表已有音频时只能继续加音频）。
  final bool lockType;

  /// 切换音频/视频页签时清空已选项，避免混合选择。
  final bool clearSelectionOnTypeChange;
  final String description;

  @override
  State<AddSongsToQueuePage> createState() => _AddSongsToQueuePageState();
}

class _AddSongsToQueuePageState extends State<AddSongsToQueuePage> {
  static const int _pageSize = 80;
  late MediaType _type;
  final List<MediaItem> _items = <MediaItem>[];
  final Map<String, MediaItem> _selected = <String, MediaItem>{};
  final ScrollController _scroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _query = '';
  int _offset = 0;
  int _gen = 0;
  bool _loading = false;
  bool _hasMore = true;
  bool _permissionChecked = false;
  bool? _hasPermission;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) unawaited(_loadMore());
    });
    unawaited(_initPermission());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initPermission() async {
    if (!AndroidBridge.isSupported) {
      if (mounted) setState(() => _permissionChecked = true);
      return;
    }
    final ok = await AndroidBridge.hasMediaPermissions();
    if (!mounted) return;
    setState(() {
      _permissionChecked = true;
      _hasPermission = ok;
    });
    if (ok) await _reload();
  }

  Future<void> _requestPermission() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    final ok = await AndroidBridge.requestMediaPermissions();
    if (!mounted) return;
    setState(() {
      _requesting = false;
      _hasPermission = ok;
    });
    if (ok) await _reload();
  }

  void _onSearchChanged(String value) {
    _query = value.trim();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) unawaited(_reload());
    });
  }

  Future<void> _reload() async {
    if (_hasPermission != true) return;
    final gen = ++_gen;
    setState(() {
      _items.clear();
      _offset = 0;
      _hasMore = true;
      _loading = true;
    });
    try {
      final page = await AndroidBridge.queryLibrary(
        _type,
        offset: 0,
        limit: _pageSize,
        search: _query.isEmpty ? null : _query,
      );
      if (!mounted || gen != _gen) return;
      setState(() {
        _items.addAll(page.items);
        _offset = page.items.length;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted) _toast('读取媒体库失败：$e');
    } finally {
      if (mounted && gen == _gen) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || _hasPermission != true) return;
    final gen = _gen;
    setState(() => _loading = true);
    try {
      final page = await AndroidBridge.queryLibrary(
        _type,
        offset: _offset,
        limit: _pageSize,
        search: _query.isEmpty ? null : _query,
      );
      if (!mounted || gen != _gen) return;
      setState(() {
        final seen = _items.map((e) => e.id).toSet();
        _items.addAll(page.items.where((e) => seen.add(e.id)));
        _offset += page.items.length;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted) _toast('加载更多失败：$e');
    } finally {
      if (mounted && gen == _gen) setState(() => _loading = false);
    }
  }

  Future<void> _confirmAdd() async {
    final picked = _selected.values.toList(growable: false);
    if (picked.isEmpty) return;
    int added;
    if (widget.onConfirm != null) {
      added = await widget.onConfirm!(picked);
    } else {
      await widget.playback!.appendToQueue(picked);
      added = picked.length;
    }
    if (mounted) Navigator.of(context).pop(added);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    final selected = _selected.length;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: TextField(
          controller: _searchCtrl,
          onChanged: _onSearchChanged,
          textInputAction: TextInputAction.search,
          style: TextStyle(color: c.textPrimary, fontSize: 16),
          decoration: InputDecoration(
            hintText: _type == MediaType.audio ? '搜索要添加的音频…' : '搜索要添加的视频…',
            hintStyle: TextStyle(color: c.textTertiary, fontSize: 15),
            prefixIcon: Icon(Icons.search_rounded, color: c.textSecondary),
            border: InputBorder.none,
            isDense: true,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                if (widget.lockType)
                  Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _type == MediaType.audio
                              ? Icons.music_note_rounded
                              : Icons.movie_rounded,
                          size: 15,
                          color: c.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _type == MediaType.audio ? '音频' : '视频',
                          style: TextStyle(color: c.textPrimary, fontSize: 12),
                        ),
                      ],
                    ),
                  )
                else
                  SegmentedButton<MediaType>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: WidgetStateProperty.all(
                        const TextStyle(fontSize: 12),
                      ),
                    ),
                    segments: const <ButtonSegment<MediaType>>[
                      ButtonSegment<MediaType>(
                        value: MediaType.audio,
                        icon: Icon(Icons.music_note_rounded, size: 15),
                        label: Text('音频'),
                      ),
                      ButtonSegment<MediaType>(
                        value: MediaType.video,
                        icon: Icon(Icons.movie_rounded, size: 15),
                        label: Text('视频'),
                      ),
                    ],
                    selected: <MediaType>{_type},
                    onSelectionChanged: (v) {
                      final next = v.first;
                      if (next == _type) return;
                      setState(() {
                        _type = next;
                        if (widget.clearSelectionOnTypeChange) {
                          _selected.clear();
                        }
                      });
                      unawaited(_reload());
                    },
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    selected == 0
                        ? '点击选择要${widget.onConfirm != null ? '加入播放列表' : '加入队列'}的文件'
                        : '已选 $selected 项',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textTertiary, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(c)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: selected == 0 ? null : _confirmAdd,
              icon: const Icon(Icons.playlist_add_rounded, size: 19),
              label: Text(
                selected == 0
                    ? widget.confirmLabel
                    : '${widget.confirmLabel}（$selected）',
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(SuonaColors c) {
    if (!_permissionChecked) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_hasPermission != true) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.folder_shared_rounded,
                size: 58,
                color: c.textTertiary,
              ),
              const SizedBox(height: 14),
              Text(
                '允许 Suona 访问本机媒体',
                style: TextStyle(color: c.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                widget.description,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textTertiary, fontSize: 12),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _requesting ? null : _requestPermission,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: const Text('允许访问媒体库'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      if (_loading) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            _query.isEmpty ? '媒体库里没有找到可添加的内容' : '没有找到匹配的内容',
            style: TextStyle(color: c.textSecondary, fontSize: 14),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 12),
      itemExtent: 72,
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index >= _items.length) {
          return Center(
            child: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : _hasMore
                ? TextButton(
                    onPressed: () => unawaited(_loadMore()),
                    child: const Text('加载更多'),
                  )
                : Text(
                    '已加载全部',
                    style: TextStyle(color: c.textTertiary, fontSize: 12),
                  ),
          );
        }
        final item = _items[index];
        final isSelected = _selected.containsKey(item.id);
        final sub = switch (_type) {
          MediaType.audio => <String>[
            (item.artist?.trim().isEmpty ?? true)
                ? '未知艺术家'
                : item.artist!.trim(),
            if (item.album?.trim().isNotEmpty ?? false) item.album!.trim(),
            if (item.durationMs != null && item.durationMs! > 0)
              formatDuration(Duration(milliseconds: item.durationMs!)),
          ].join(' · '),
          MediaType.video => <String>[
            if (item.durationMs != null && item.durationMs! > 0)
              formatDuration(Duration(milliseconds: item.durationMs!))
            else
              '视频',
            if (item.sizeBytes != null) formatBytes(item.sizeBytes),
          ].join(' · '),
          MediaType.image => '',
        };
        return DecoratedBox(
          decoration: BoxDecoration(
            color: isSelected
                ? c.accentContainer.withValues(alpha: 0.3)
                : Colors.transparent,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: ListTile(
            onTap: () => setState(() {
              if (isSelected) {
                _selected.remove(item.id);
              } else {
                _selected[item.id] = item;
              }
            }),
            leading: Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected ? c.accent : c.textTertiary,
            ),
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isSelected ? c.accent : c.textPrimary,
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
            subtitle: Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
            trailing:
                _type == MediaType.video && item.uri.startsWith('content://')
                ? MediaThumb(
                    uri: item.uri,
                    width: 54,
                    height: 42,
                    fallbackIcon: Icons.movie_rounded,
                  )
                : null,
          ),
        );
      },
    );
  }
}
