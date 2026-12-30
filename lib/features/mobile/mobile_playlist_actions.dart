import 'package:material_ui/material_ui.dart';

import '../../core/media/media_classifier.dart';
import '../../core/models/media_item.dart';
import '../../app/theme/suona_theme.dart';
import '../../data/db/playlist_repository.dart';
import '../playlists/playlist_name_dialog.dart';

/// “添加到播放列表”操作结果。
class AddToPlaylistResult {
  const AddToPlaylistResult({
    required this.playlist,
    required this.added,
    required this.total,
  });

  final PlaylistSummary playlist;
  final int added;
  final int total;
}

/// 手机端统一的“添加到播放列表”底部弹层：
/// - 支持加入已有播放列表；
/// - 支持新建播放列表并顺便把当前条目加入；
/// - 音频与视频分开，不允许混入同一个播放列表。
Future<AddToPlaylistResult?> showAddToPlaylistSheet({
  required BuildContext context,
  required PlaylistRepository repo,
  required List<MediaItem> items,
}) async {
  final playable = <MediaItem>[];
  final seen = <String>{};
  for (final item in items) {
    if (item.type != MediaType.audio && item.type != MediaType.video) {
      continue;
    }
    if (seen.add(item.id)) playable.add(item);
  }
  if (playable.isEmpty) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('只能把音频或视频添加到播放列表'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    return null;
  }
  final kinds = playable.map((e) => e.type).toSet();
  if (kinds.length > 1) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('音频和视频需要分开添加，请只选择同一种类型的条目'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    return null;
  }
  final kind = kinds.first;
  final result = await showModalBottomSheet<AddToPlaylistResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddToPlaylistSheet(
      repo: repo,
      items: playable,
      kind: kind,
    ),
  );
  return result;
}

class _AddToPlaylistSheet extends StatefulWidget {
  const _AddToPlaylistSheet({
    required this.repo,
    required this.items,
    required this.kind,
  });

  final PlaylistRepository repo;
  final List<MediaItem> items;
  final MediaType kind;

  @override
  State<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends State<_AddToPlaylistSheet> {
  late List<PlaylistSummary> _playlists;
  final Map<String, Set<MediaType>> _types = <String, Set<MediaType>>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _playlists = widget.repo.list();
    _types
      ..clear()
      ..addEntries(
        _playlists.map(
          (pl) => MapEntry(pl.id, widget.repo.playableTypes(pl.id)),
        ),
      );
  }

  String get _kindLabel => widget.kind == MediaType.audio ? '音频' : '视频';

  bool _compatible(PlaylistSummary pl) {
    final types = _types[pl.id] ?? const <MediaType>{};
    if (types.isEmpty) return true;
    return types.length == 1 && types.first == widget.kind;
  }

  List<PlaylistEntry> _drafts() =>
      widget.items.map(widget.repo.draftFromMediaItem).toList(growable: false);

  void _finish(PlaylistSummary pl, int added) {
    if (!mounted) return;
    Navigator.of(context).pop(
      AddToPlaylistResult(
        playlist: pl,
        added: added,
        total: widget.items.length,
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _addToExisting(PlaylistSummary pl) {
    if (_busy || !_compatible(pl)) return;
    setState(() => _busy = true);
    try {
      final added = widget.repo.addItems(pl.id, _drafts());
      final updated = widget.repo.find(pl.id) ?? pl;
      _finish(updated, added);
    } on PlaylistException catch (e) {
      setState(() => _busy = false);
      _showError(e.message);
    } catch (e) {
      setState(() => _busy = false);
      _showError('添加到播放列表失败：$e');
    }
  }

  Future<void> _createAndAdd() async {
    if (_busy) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const PlaylistNameDialog(
        title: '新建播放列表',
        action: '创建并添加',
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final id = widget.repo.create(trimmed);
      final added = widget.repo.addItems(id, _drafts());
      final updated = widget.repo.find(id);
      if (updated == null) {
        if (mounted) setState(() => _busy = false);
        _showError('新建播放列表失败');
        return;
      }
      _finish(updated, added);
    } on PlaylistException catch (e) {
      if (mounted) setState(() => _busy = false);
      _showError(e.message);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _showError('新建播放列表失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '添加到播放列表',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_kindLabel · ${widget.items.length} 项（音频和视频分开存放）',
                    style: TextStyle(color: c.textTertiary, fontSize: 12),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: FilledButton.tonalIcon(
                onPressed: _busy ? null : _createAndAdd,
                icon: const Icon(Icons.playlist_add_rounded, size: 19),
                label: const Text('新建播放列表并添加'),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _playlists.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '还没有播放列表，点击上方“新建播放列表并添加”即可创建并加入。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textTertiary, fontSize: 13),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: _playlists.length,
                      itemExtent: 64,
                      itemBuilder: (context, index) {
                        final pl = _playlists[index];
                        final compatible = _compatible(pl);
                        final types = _types[pl.id] ?? const <MediaType>{};
                        final String meta;
                        if (!compatible) {
                          meta =
                              '含${types.contains(MediaType.audio) ? '音频' : ''}${types.length > 1 ? '和' : ''}${types.contains(MediaType.video) ? '视频' : ''}，不能与$_kindLabel混合';
                        } else {
                          meta = '${pl.itemCount} 项 · 空列表可添加$_kindLabel';
                        }
                        return ListTile(
                          enabled: compatible && !_busy,
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: compatible
                                  ? c.accentContainer
                                  : c.surfaceVariant,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.playlist_play_rounded,
                              color: compatible ? c.accent : c.textTertiary,
                              size: 22,
                            ),
                          ),
                          title: Text(
                            pl.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.textPrimary, fontSize: 15),
                          ),
                          subtitle: Text(
                            compatible
                                ? '${pl.itemCount} 项'
                                : meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: compatible ? c.textTertiary : c.warning,
                              fontSize: 12,
                            ),
                          ),
                          trailing: compatible
                              ? Icon(
                                  Icons.add_rounded,
                                  color: c.accent,
                                  size: 22,
                                )
                              : Icon(
                                  Icons.block_rounded,
                                  color: c.textTertiary,
                                  size: 18,
                                ),
                          onTap: compatible
                              ? () => _addToExisting(pl)
                              : null,
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '只会加入播放列表，不会复制或移动本地文件',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textTertiary, fontSize: 11.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
