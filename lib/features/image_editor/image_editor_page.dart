import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/theme/suona_theme.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/hotkeys.dart';
import '../../core/models/media_item.dart';
import '../../platform/android/android_bridge.dart';
import '../../platform/desktop/hotkey_keymap.dart';
import 'color_matrix.dart';
import 'crop_rect_controller.dart';
import 'geometry_ops.dart';

// ───────────────────────── isolate helpers ─────────────────────────

class _LoadedEditor {
  const _LoadedEditor({
    required this.basePreviewPng,
    required this.width,
    required this.height,
  });
  final Uint8List basePreviewPng;
  final int width;
  final int height;
}

Future<_LoadedEditor> _decodeForEditor(Uint8List bytes) {
  return Isolate.run(() {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw '无法解码图片';
    final oriented = img.bakeOrientation(decoded);
    final w = oriented.width;
    final h = oriented.height;
    var preview = oriented;
    const maxEdge = 2048;
    if (w > maxEdge || h > maxEdge) {
      final scale = maxEdge / (w > h ? w : h);
      preview = img.copyResize(
        oriented,
        width: (w * scale).round().clamp(1, maxEdge),
        height: (h * scale).round().clamp(1, maxEdge),
        interpolation: img.Interpolation.average,
      );
    }
    return _LoadedEditor(
      basePreviewPng: Uint8List.fromList(img.encodePng(preview)),
      width: w,
      height: h,
    );
  });
}

Future<Uint8List> _renderGeometryPreview(
  Uint8List basePreviewPng,
  List<GeometryOp> ops,
) {
  return Isolate.run(() {
    if (ops.isEmpty) return basePreviewPng;
    final base = img.decodePng(basePreviewPng);
    if (base == null) throw '预览解码失败';
    return Uint8List.fromList(img.encodePng(applyGeometryOps(base, ops)));
  });
}

class _ExportResult {
  const _ExportResult(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

Future<_ExportResult> _renderExport({
  required Uint8List originalBytes,
  required List<GeometryOp> ops,
  required FilterPreset filter,
  required ColorParams color,
  required bool jpeg,
  required int quality,
}) {
  return Isolate.run(() {
    final decoded = img.decodeImage(originalBytes);
    if (decoded == null) throw '无法解码原图';
    final oriented = img.bakeOrientation(decoded);
    final geo = applyGeometryOps(oriented, ops);
    final raster = img.Image.from(geo).convert(numChannels: 4);
    final matrix = ColorMatrices.total(filter, color);
    final rgba = raster.getBytes(order: img.ChannelOrder.rgba);
    final filtered = (filter == FilterPreset.none && color.isZero)
        ? rgba
        : ColorMatrices.applyToRgba(Uint8List.fromList(rgba), matrix);
    if (jpeg) {
      final rgb = ColorMatrices.flattenOnWhite(filtered);
      final rgbImg = img.Image.fromBytes(
        width: raster.width,
        height: raster.height,
        bytes: rgb.buffer,
        bytesOffset: rgb.offsetInBytes,
        order: img.ChannelOrder.rgb,
        numChannels: 3,
      );
      return _ExportResult(
        Uint8List.fromList(img.encodeJpg(rgbImg, quality: quality)),
        raster.width,
        raster.height,
      );
    }
    final outImg = img.Image.fromBytes(
      width: raster.width,
      height: raster.height,
      bytes: filtered.buffer,
      bytesOffset: filtered.offsetInBytes,
      order: img.ChannelOrder.rgba,
      numChannels: 4,
    );
    return _ExportResult(
      Uint8List.fromList(img.encodePng(outImg)),
      raster.width,
      raster.height,
    );
  });
}

@visibleForTesting
Future<(Uint8List bytes, int width, int height)> debugRenderExportForTest({
  required Uint8List originalBytes,
  required List<GeometryOp> ops,
  required FilterPreset filter,
  required ColorParams color,
  required bool jpeg,
  required int quality,
}) async {
  final r = await _renderExport(
    originalBytes: originalBytes,
    ops: ops,
    filter: filter,
    color: color,
    jpeg: jpeg,
    quality: quality,
  );
  return (r.bytes, r.width, r.height);
}

// ───────────────────────── editor page ─────────────────────────

enum _EditorTool { crop, rotate, adjust, filter }

class _Snapshot {
  const _Snapshot({
    this.ops = const <GeometryOp>[],
    this.color = ColorParams.zero,
    this.filter = FilterPreset.none,
  });
  final List<GeometryOp> ops;
  final ColorParams color;
  final FilterPreset filter;
  bool get isDefault =>
      ops.isEmpty && color.isZero && filter == FilterPreset.none;
}

class ImageEditorPage extends StatefulWidget {
  const ImageEditorPage({
    super.key,
    required this.item,
    this.hotkeyBindings,
    this.onClose,
    this.onToggleFullscreen,
    this.isFullscreen = false,
  });

  final MediaItem item;

  /// 生效的快捷键绑定（`effectiveHotkeyBindings(...)`）；缺省使用默认绑定。
  /// 图片编辑作用域：撤销 / 重做 / 保存 / 按住对比原图。
  final Map<HotkeyAction, HotkeyChord?>? hotkeyBindings;

  /// 嵌入主窗口显示时的关闭回调（参数：是否覆盖了原图需要刷新）；
  /// 缺省为路由模式，直接 `Navigator.pop(overwritten)`（移动端用）。
  final ValueChanged<bool>? onClose;

  /// 嵌入桌面外壳时由外壳统一切换全屏；全屏下 Esc 优先退出全屏。
  final VoidCallback? onToggleFullscreen;
  final bool isFullscreen;

  @override
  State<ImageEditorPage> createState() => _ImageEditorPageState();
}

class _ImageEditorPageState extends State<ImageEditorPage> {
  Uint8List? _originalBytes;
  _LoadedEditor? _doc;
  Uint8List? _basePreviewPng;
  Uint8List? _previewPng;

  _EditorTool _tool = _EditorTool.adjust;
  _Snapshot _state = const _Snapshot();

  /// 最近一次成功保存（另存副本）时的状态对象；与当前状态同一实例且非默认时不算未保存修改。
  _Snapshot? _savedSnapshot;
  final List<_Snapshot> _undo = <_Snapshot>[];
  final List<_Snapshot> _redo = <_Snapshot>[];
  _Snapshot? _sliderStart;
  int _previewToken = 0;
  bool _busy = false;
  bool _comparing = false;
  bool _saving = false;

  // crop
  CropRectController? _cropCtrl;
  double? _cropAspect; // pixel aspect ratio
  CropHandle? _cropDragHandle;
  Map<HotkeyChord, HotkeyAction> _chordActions =
      const <HotkeyChord, HotkeyAction>{};

  @override
  void initState() {
    super.initState();
    _rebuildChordActions();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _load();
  }

  @override
  void didUpdateWidget(covariant ImageEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.hotkeyBindings, widget.hotkeyBindings)) {
      _rebuildChordActions();
    }
  }

  void _rebuildChordActions() {
    final bindings = widget.hotkeyBindings ?? defaultHotkeyBindings();
    _chordActions = chordActionsFromBindings(
      bindings,
      scopes: const <HotkeyScope>{HotkeyScope.editor},
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final token = hotkeyTokenForLogicalKey(event.logicalKey);
    if (token == null) return false;
    final kb = HardwareKeyboard.instance;
    final chord = HotkeyChord(
      token,
      ctrl: kb.isControlPressed,
      shift: kb.isShiftPressed,
      alt: kb.isAltPressed,
      meta: kb.isMetaPressed,
    );
    if (event is KeyDownEvent &&
        chord.key == 'Escape' &&
        !chord.ctrl &&
        !chord.shift &&
        !chord.alt &&
        !chord.meta) {
      // 全屏时 Esc 优先退出全屏；否则返回上一级（有未保存修改时先弹确认）。
      if (widget.isFullscreen && widget.onToggleFullscreen != null) {
        widget.onToggleFullscreen!();
        return true;
      }
      unawaited(_leaveEditor());
      return true;
    }
    final action = _chordActions[chord];
    if (action == null) return false;
    if (action == HotkeyAction.compare) {
      // 按住对比原图：按下显示原图，松开恢复编辑预览。
      if (event is KeyDownEvent && !_comparing) {
        setState(() => _comparing = true);
      } else if (event is KeyUpEvent && _comparing) {
        setState(() => _comparing = false);
      }
      return true;
    }
    if (event is! KeyDownEvent) return false;
    switch (action) {
      case HotkeyAction.undo:
        unawaited(_undoAction());
      case HotkeyAction.redo:
        unawaited(_redoAction());
      case HotkeyAction.save:
        if (!_saving && _doc != null) unawaited(_openSaveDialog());
      default:
        return false;
    }
    return true;
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final path = filePathFromMediaUri(widget.item.uri);
      if (path == null) throw '仅支持本地文件图片（当前平台）';
      final bytes = await File(path).readAsBytes();
      final doc = await _decodeForEditor(bytes);
      if (!mounted) return;
      setState(() {
        _originalBytes = bytes;
        _doc = doc;
        _basePreviewPng = doc.basePreviewPng;
        _previewPng = doc.basePreviewPng;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
      });
      _toast('无法打开图片：$e');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
  }

  bool get _dirty => !_state.isDefault && !identical(_state, _savedSnapshot);

  Future<void> _applyState(_Snapshot next, {bool pushUndo = true}) async {
    if (pushUndo) {
      _undo.add(_state);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
    }
    final opsChanged = !listEquals(next.ops, _state.ops);
    setState(() {
      _state = next;
      _comparing = false;
    });
    if (opsChanged) await _refreshPreview();
  }

  Future<void> _refreshPreview() async {
    final doc = _doc;
    if (doc == null) return;
    final token = ++_previewToken;
    final ops = _state.ops;
    setState(() => _busy = true);
    try {
      final png = await _renderGeometryPreview(_basePreviewPng!, ops);
      if (!mounted || token != _previewToken) return;
      setState(() {
        _previewPng = png;
        _busy = false;
      });
    } catch (e) {
      if (!mounted || token != _previewToken) return;
      setState(() => _busy = false);
      _toast('预览更新失败：$e');
    }
  }

  Future<void> _undoAction() async {
    if (_undo.isEmpty || _busy) return;
    final prev = _undo.removeLast();
    _redo.add(_state);
    final opsChanged = !listEquals(prev.ops, _state.ops);
    setState(() {
      _state = prev;
      _comparing = false;
    });
    if (opsChanged) await _refreshPreview();
  }

  Future<void> _redoAction() async {
    if (_redo.isEmpty || _busy) return;
    final next = _redo.removeLast();
    _undo.add(_state);
    final opsChanged = !listEquals(next.ops, _state.ops);
    setState(() {
      _state = next;
      _comparing = false;
    });
    if (opsChanged) await _refreshPreview();
  }

  Future<void> _resetAll() async {
    if (_state.isDefault) {
      _toast('当前没有可重置的修改');
      return;
    }
    await _applyState(const _Snapshot());
    if (_tool == _EditorTool.crop) _initCrop();
    if (mounted) _toast('已重置全部修改');
  }

  void _selectTool(_EditorTool tool) {
    if (_busy) return;
    setState(() {
      _tool = tool;
      _comparing = false;
      if (tool == _EditorTool.crop) _initCrop();
    });
  }

  void _initCrop() {
    final doc = _doc;
    if (doc == null) return;
    final dims = computeOutputDimensions(doc.width, doc.height, _state.ops);
    _cropAspect = null;
    _cropCtrl = CropRectController(
      imageWidth: dims.width,
      imageHeight: dims.height,
      aspectRatio: _cropAspect,
      minNormalizedSize: 0.04,
    );
  }

  void _close(bool overwritten) {
    final cb = widget.onClose;
    if (cb != null) {
      cb(overwritten);
    } else {
      Navigator.of(context).pop(overwritten);
    }
  }

  Future<void> _leaveEditor() async {
    if (!_dirty) {
      _close(false);
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '放弃修改？',
          style: TextStyle(
            color: SuonaColors.dark.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          '当前图片有未保存的修改，退出后这些修改将丢失。',
          style: TextStyle(color: SuonaColors.dark.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) _close(false);
  }

  // ───────────────────────── save / export ─────────────────────────

  Future<void> _openSaveDialog() async {
    final doc = _doc;
    if (doc == null || _saving) return;
    final outDims = computeOutputDimensions(doc.width, doc.height, _state.ops);
    if (outDims.pixels > 80000000) {
      _toast(
        '图片过大（${(outDims.pixels / 1000000).toStringAsFixed(0)}MP，超过 80MP 上限），暂不支持导出',
      );
      return;
    }
    final origExt = extensionFromName(widget.item.fileName) ?? 'jpg';
    final origIsPng = origExt == 'png';
    var jpeg = !origIsPng;
    var quality = 92.0;
    var overwrite = false;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final c = SuonaColors.dark;
            return AlertDialog(
              backgroundColor: c.surfaceElevated,
              title: Text(
                '保存图片',
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '输出分辨率：${outDims.width} × ${outDims.height}',
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '保存方式',
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('另存副本'),
                          selected: !overwrite,
                          onSelected: (_) =>
                              setDialogState(() => overwrite = false),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('覆盖原图'),
                          selected: overwrite,
                          onSelected: (v) =>
                              setDialogState(() => overwrite = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '格式',
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('JPEG'),
                          selected: jpeg,
                          onSelected: (_) {
                            setDialogState(() => jpeg = true);
                            if (overwrite && origIsPng)
                              setDialogState(() => overwrite = false);
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('PNG'),
                          selected: !jpeg,
                          onSelected: (_) => setDialogState(() => jpeg = false),
                        ),
                        const SizedBox(width: 8),
                        if (overwrite &&
                            ((jpeg && origIsPng) || (!jpeg && !origIsPng)))
                          Expanded(
                            child: Text(
                              '覆盖仅支持与原图相同的格式',
                              style: TextStyle(color: c.danger, fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                    if (jpeg) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'JPEG 质量',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: quality,
                              min: 60,
                              max: 100,
                              divisions: 40,
                              onChanged: (v) =>
                                  setDialogState(() => quality = v),
                            ),
                          ),
                          Text(
                            '${quality.round()}',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      overwrite
                          ? '将修改原图且无法撤销。'
                          : AndroidBridge.isSupported
                          ? '将保存到系统相册 Pictures/Suona。'
                          : '默认保存到原图目录（不可写时回退到 图片/Suona/Edited）。',
                      style: TextStyle(color: c.textTertiary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result != true || !mounted) return;
    // overwrite needs explicit confirm + format must match original
    if (overwrite) {
      if ((jpeg && origIsPng) || (!jpeg && !origIsPng)) {
        _toast('覆盖原图时格式需要与原图一致');
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            '覆盖原图？',
            style: TextStyle(
              color: SuonaColors.dark.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Text(
            '原图将被修改且无法撤销，建议另存副本。',
            style: TextStyle(color: SuonaColors.dark.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('另存副本'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: SuonaColors.dark.danger,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('覆盖原图'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _doExport(overwrite: overwrite, jpeg: jpeg, quality: quality.round());
  }

  Future<void> _doExport({
    required bool overwrite,
    required bool jpeg,
    required int quality,
  }) async {
    final doc = _doc;
    final original = _originalBytes;
    if (doc == null || original == null) return;
    setState(() => _saving = true);
    try {
      final res = await _renderExport(
        originalBytes: original,
        ops: _state.ops,
        filter: _state.filter,
        color: _state.color,
        jpeg: jpeg,
        quality: quality,
      );
      final ext = jpeg ? 'jpg' : 'png';
      final origPath = filePathFromMediaUri(widget.item.uri);
      if (origPath == null) throw '原图路径不可用';
      // Android 另存副本：写入系统相册 Pictures/Suona（MediaStore，无需存储权限）。
      if (!overwrite && AndroidBridge.isSupported) {
        final now = DateTime.now();
        String two(int v) => v.toString().padLeft(2, '0');
        final stamp =
            '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
        final name =
            '${p.basenameWithoutExtension(origPath)}_edited_$stamp.$ext';
        final saved = await AndroidBridge.saveImageToGallery(
          bytes: res.bytes,
          name: name,
          mime: jpeg ? 'image/jpeg' : 'image/png',
        );
        if (saved != null) {
          if (!mounted) return;
          _toast('已保存到相册 Pictures/Suona（${res.width}×${res.height}）');
          setState(() {
            _saving = false;
            _savedSnapshot = _state;
          });
          return;
        }
        // 相册写入失败时继续回退到原图（缓存副本）所在目录。
      }
      String? savedPath;
      if (overwrite) {
        final dir = p.dirname(origPath);
        final tmp = File(p.join(dir, '.${p.basename(origPath)}.suona.tmp'));
        await tmp.writeAsBytes(res.bytes, flush: true);
        try {
          await tmp.rename(origPath);
        } catch (_) {
          await tmp.copy(origPath);
          await tmp.delete();
        }
        savedPath = origPath;
      } else {
        var dir = Directory(p.dirname(origPath));
        var baseName = p.basenameWithoutExtension(origPath);
        try {
          await dir.create(recursive: true);
          final probe = File(p.join(dir.path, '.suona_write_test'));
          await probe.writeAsString('ok');
          await probe.delete();
        } catch (_) {
          final home =
              Platform.environment['USERPROFILE'] ??
              Platform.environment['HOME'] ??
              Directory.systemTemp.path;
          dir = Directory(p.join(home, 'Pictures', 'Suona', 'Edited'));
          baseName = p.basenameWithoutExtension(origPath);
          await dir.create(recursive: true);
        }
        var candidate = File(p.join(dir.path, '${baseName}_edited.$ext'));
        var n = 2;
        while (await candidate.exists()) {
          candidate = File(p.join(dir.path, '${baseName}_edited_$n.$ext'));
          n++;
        }
        await candidate.writeAsBytes(res.bytes, flush: true);
        savedPath = candidate.path;
      }
      if (!mounted) return;
      _toast('已保存（${res.width}×${res.height}）：$savedPath');
      if (overwrite) {
        _close(true);
        return;
      }
      // 另存副本后当前编辑结果视为已保存：记住该状态实例，退出时不再提示“未保存修改”。
      // 之后任何新的编辑都会生成新的状态对象，再次退出仍会提示；撤销回到该状态也不再提示。
      setState(() {
        _saving = false;
        _savedSnapshot = _state;
      });
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _toast('保存失败：$e');
    }
  }

  // ───────────────────────── build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.dark;
    final doc = _doc;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leaveEditor();
      },
      child: Theme(
        data: buildSuonaTheme(Brightness.dark),
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0D0C),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 720;
                return Column(
                  children: [
                    _buildTopBar(c, doc, narrow: narrow),
                    Expanded(
                      child: doc == null
                          ? Center(
                              child: _busy
                                  ? const CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                    )
                                  : Text(
                                      '无法加载图片',
                                      style: TextStyle(color: c.textSecondary),
                                    ),
                            )
                          : narrow
                          ? Column(
                              children: [
                                _buildMobileToolTabs(c),
                                Expanded(child: _buildCanvas(c, doc)),
                                SizedBox(
                                  height: 252,
                                  child: _buildToolPanel(c, doc, mobile: true),
                                ),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildToolRail(c),
                                Expanded(child: _buildCanvas(c, doc)),
                                SizedBox(
                                  width: 292,
                                  child: _buildToolPanel(c, doc),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(
    SuonaColors c,
    _LoadedEditor? doc, {
    bool narrow = false,
  }) {
    final dims = doc == null
        ? null
        : computeOutputDimensions(doc.width, doc.height, _state.ops);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回',
            onPressed: _leaveEditor,
            icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
          ),
          if (!narrow) ...[
            const SizedBox(width: 4),
            Text(
              '编辑图片',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${widget.item.title}${dims == null ? '' : '  ·  ${dims.width}×${dims.height}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
            ),
          ] else
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '编辑图片',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${widget.item.title}${dims == null ? '' : ' · ${dims.width}×${dims.height}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            tooltip: narrow ? '撤销' : '撤销 (Ctrl+Z)',
            onPressed: _undo.isEmpty || _busy ? null : _undoAction,
            icon: Icon(
              Icons.undo_rounded,
              color: _undo.isEmpty ? c.textTertiary : c.textPrimary,
            ),
          ),
          IconButton(
            tooltip: narrow ? '重做' : '重做 (Ctrl+Shift+Z)',
            onPressed: _redo.isEmpty || _busy ? null : _redoAction,
            icon: Icon(
              Icons.redo_rounded,
              color: _redo.isEmpty ? c.textTertiary : c.textPrimary,
            ),
          ),
          if (!narrow) ...[
            Tooltip(
              message: '按住对比原图',
              child: Listener(
                onPointerDown: (_) => setState(() => _comparing = true),
                onPointerUp: (_) => setState(() => _comparing = false),
                onPointerCancel: (_) => setState(() => _comparing = false),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _comparing ? c.accentContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.compare_rounded,
                        size: 16,
                        color: _comparing ? c.accent : c.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '对比',
                        style: TextStyle(
                          color: _comparing ? c.accent : c.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: _busy || _state.isDefault ? null : _resetAll,
              child: Text(
                '重置',
                style: TextStyle(
                  color: _state.isDefault ? c.textTertiary : c.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          FilledButton.icon(
            onPressed: _saving || doc == null ? null : _openSaveDialog,
            style: narrow
                ? FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  )
                : null,
            icon: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_rounded, size: 16),
            label: const Text('保存'),
          ),
        ],
      ),
    );
  }

  /// 窄屏（手机竖屏）工具页签行：四个工具 + 按住对比 + 重置。
  Widget _buildMobileToolTabs(SuonaColors c) {
    Widget tab(_EditorTool tool, IconData icon, String label) {
      final selected = _tool == tool;
      return Expanded(
        child: InkWell(
          onTap: () => _selectTool(tool),
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              color: selected
                  ? c.accentContainer.withValues(alpha: 0.55)
                  : Colors.transparent,
              border: Border(
                bottom: BorderSide(
                  color: selected ? c.accent : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? c.accent : c.textSecondary,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? c.accent : c.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          tab(_EditorTool.crop, Icons.crop_rounded, '裁剪'),
          tab(_EditorTool.rotate, Icons.rotate_90_degrees_cw_rounded, '旋转'),
          tab(_EditorTool.adjust, Icons.tune_rounded, '调整'),
          tab(_EditorTool.filter, Icons.filter_vintage_rounded, '滤镜'),
          InkWell(
            onTap: () => setState(() => _comparing = !_comparing),
            child: Container(
              width: 52,
              height: 48,
              color: _comparing
                  ? c.accentContainer.withValues(alpha: 0.55)
                  : Colors.transparent,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.compare_rounded,
                    size: 19,
                    color: _comparing ? c.accent : c.textSecondary,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '对比',
                    style: TextStyle(
                      color: _comparing ? c.accent : c.textSecondary,
                      fontSize: 11,
                      fontWeight: _comparing
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: _busy ? null : _resetAll,
            child: Container(
              width: 52,
              height: 48,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.restart_alt_rounded,
                    size: 20,
                    color: _state.isDefault ? c.textTertiary : c.textSecondary,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '重置',
                    style: TextStyle(
                      color: _state.isDefault
                          ? c.textTertiary
                          : c.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolRail(SuonaColors c) {
    Widget item(_EditorTool tool, IconData icon, String label) {
      final selected = _tool == tool;
      return InkWell(
        onTap: () => _selectTool(tool),
        child: Container(
          width: 64,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? c.accentContainer : Colors.transparent,
            border: Border(
              left: BorderSide(
                color: selected ? c.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: selected ? c.accent : c.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      width: 64,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 8),
          item(_EditorTool.crop, Icons.crop_rounded, '裁剪'),
          item(_EditorTool.rotate, Icons.rotate_90_degrees_cw_rounded, '旋转'),
          item(_EditorTool.adjust, Icons.tune_rounded, '调整'),
          item(_EditorTool.filter, Icons.filter_vintage_rounded, '滤镜'),
        ],
      ),
    );
  }

  Widget _buildCanvas(SuonaColors c, _LoadedEditor doc) {
    final png = _previewPng;
    if (png == null) return const SizedBox.shrink();
    final imageWidget = Image.memory(
      png,
      key: ValueKey<Object>(_previewPng ?? 0),
      gaplessPlayback: true,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    if (_tool == _EditorTool.crop && _cropCtrl != null) {
      return _buildCropCanvas(c, png);
    }
    return Container(
      color: const Color(0xFF0B0D0C),
      padding: const EdgeInsets.all(24),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: _comparing
                ? Image.memory(
                    _basePreviewPng!,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  )
                : ColorFiltered(
                    colorFilter: ColorFilter.matrix(
                      ColorMatrices.total(_state.filter, _state.color),
                    ),
                    child: imageWidget,
                  ),
          ),
          if (_comparing)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: c.accentContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '原图对比中 · 松开或再点“对比”返回',
                    style: TextStyle(
                      color: c.accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCropCanvas(SuonaColors c, Uint8List png) {
    final dims = computeOutputDimensions(_doc!.width, _doc!.height, _state.ops);
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = 32.0;
        final availW = (constraints.maxWidth - pad * 2).clamp(
          1.0,
          double.infinity,
        );
        final availH = (constraints.maxHeight - pad * 2).clamp(
          1.0,
          double.infinity,
        );
        final scale = (availW / dims.width) < (availH / dims.height)
            ? availW / dims.width
            : availH / dims.height;
        final dispW = dims.width * scale;
        final dispH = dims.height * scale;
        final ctrl = _cropCtrl!;
        final rect = ctrl.rect;
        return Center(
          child: SizedBox(
            width: dispW,
            height: dispH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColorFiltered(
                  colorFilter: ColorFilter.matrix(
                    ColorMatrices.total(_state.filter, _state.color),
                  ),
                  child: Image.memory(
                    png,
                    key: ValueKey<Object>(_previewPng ?? 0),
                    gaplessPlayback: true,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) {
                    final pos = d.localPosition;
                    final l = rect.left * dispW,
                        t = rect.top * dispH,
                        r = rect.right * dispW,
                        b = rect.bottom * dispH;
                    const hit = 26.0;
                    CropHandle? handle;
                    if ((pos - Offset(l, t)).distance <= hit)
                      handle = CropHandle.topLeft;
                    else if ((pos - Offset(r, t)).distance <= hit)
                      handle = CropHandle.topRight;
                    else if ((pos - Offset(l, b)).distance <= hit)
                      handle = CropHandle.bottomLeft;
                    else if ((pos - Offset(r, b)).distance <= hit)
                      handle = CropHandle.bottomRight;
                    else if (pos.dx >= l &&
                        pos.dx <= r &&
                        pos.dy >= t &&
                        pos.dy <= b)
                      handle = CropHandle.move;
                    if (handle != null) {
                      ctrl.beginDrag(handle);
                      _cropDragHandle = handle;
                    } else {
                      _cropDragHandle = null;
                    }
                  },
                  onPanUpdate: (d) {
                    final h = _cropDragHandle;
                    if (h == null) return;
                    setState(() {
                      ctrl.drag(
                        h,
                        Offset(d.delta.dx / dispW, d.delta.dy / dispH),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    ctrl.endDrag();
                    _cropDragHandle = null;
                  },
                  child: CustomPaint(
                    painter: _CropPainter(rect: rect, accent: c.accent),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildToolPanel(
    SuonaColors c,
    _LoadedEditor doc, {
    bool mobile = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: mobile
            ? Border(top: BorderSide(color: c.border))
            : Border(left: BorderSide(color: c.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: switch (_tool) {
          _EditorTool.crop => _cropPanel(c),
          _EditorTool.rotate => _rotatePanel(c, doc),
          _EditorTool.adjust => _adjustPanel(c),
          _EditorTool.filter => _filterPanel(c),
        },
      ),
    );
  }

  Widget _panelTitle(SuonaColors c, String title, [String? hint]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              hint,
              style: TextStyle(color: c.textTertiary, fontSize: 11.5),
            ),
          ),
      ],
    ),
  );

  List<Widget> _cropPanel(SuonaColors c) {
    final ctrl = _cropCtrl;
    if (ctrl == null) return const <Widget>[];
    final ratios = <String, double?>{
      '自由': null,
      '1:1': 1.0,
      '4:3': 4 / 3,
      '3:4': 3 / 4,
      '16:9': 16 / 9,
      '9:16': 9 / 16,
    };
    return [
      _panelTitle(c, '裁剪', '拖动四角调整范围，拖动内部移动；应用后可用撤销恢复'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final e in ratios.entries)
            ChoiceChip(
              label: Text(e.key, style: const TextStyle(fontSize: 12)),
              selected: _cropAspect == e.value,
              onSelected: (_) => setState(() {
                _cropAspect = e.value;
                ctrl.setAspectRatio(e.value);
              }),
            ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _tool = _EditorTool.adjust),
              child: const Text('取消'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final r = ctrl.rect;
                      final full =
                          (r.left.abs() < 0.002 &&
                          r.top.abs() < 0.002 &&
                          (r.right - 1).abs() < 0.002 &&
                          (r.bottom - 1).abs() < 0.002);
                      if (full) {
                        setState(() => _tool = _EditorTool.adjust);
                        return;
                      }
                      final next = _Snapshot(
                        ops: [..._state.ops, CropOp(r)],
                        color: _state.color,
                        filter: _state.filter,
                      );
                      setState(() => _tool = _EditorTool.adjust);
                      await _applyState(next);
                    },
              child: const Text('应用裁剪'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        '裁剪框将作为一次操作加入历史，可用 Ctrl+Z 撤销。',
        style: TextStyle(color: c.textTertiary, fontSize: 11.5),
      ),
    ];
  }

  List<Widget> _rotatePanel(SuonaColors c, _LoadedEditor doc) {
    Future<void> add(GeometryOp op) async {
      if (_busy) return;
      await _applyState(
        _Snapshot(
          ops: [..._state.ops, op],
          color: _state.color,
          filter: _state.filter,
        ),
      );
    }

    Widget btn(IconData icon, String label, VoidCallback onTap) =>
        OutlinedButton.icon(
          onPressed: _busy ? null : onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
        );

    return [
      _panelTitle(c, '旋转与翻转', '立即生效并记入历史'),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.6,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          btn(
            Icons.rotate_90_degrees_cw_rounded,
            '顺时针 90°',
            () => add(const RotateOp(clockwise: true)),
          ),
          btn(
            Icons.rotate_90_degrees_ccw_rounded,
            '逆时针 90°',
            () => add(const RotateOp(clockwise: false)),
          ),
          btn(
            Icons.flip_rounded,
            '水平翻转',
            () => add(const FlipOp(horizontal: true)),
          ),
          btn(
            Icons.flip_rounded,
            '垂直翻转',
            () => add(const FlipOp(horizontal: false)),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        '当前输出尺寸：${computeOutputDimensions(doc.width, doc.height, _state.ops).width} × ${computeOutputDimensions(doc.width, doc.height, _state.ops).height}',
        style: TextStyle(color: c.textTertiary, fontSize: 11.5),
      ),
    ];
  }

  Widget _colorSlider(SuonaColors c, String label, String field, double value) {
    ColorParams apply(ColorParams p, double v) => switch (field) {
      'brightness' => p.copyWith(brightness: v),
      'contrast' => p.copyWith(contrast: v),
      'saturation' => p.copyWith(saturation: v),
      _ => p.copyWith(temperature: v),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: c.textSecondary, fontSize: 12),
                ),
              ),
              Text(
                value.round().toString(),
                style: TextStyle(color: c.textPrimary, fontSize: 12),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: value.clamp(-100, 100).toDouble(),
              min: -100,
              max: 100,
              onChangeStart: (_) {
                _sliderStart = _state;
              },
              onChanged: (v) {
                setState(() {
                  _state = _Snapshot(
                    ops: _state.ops,
                    filter: _state.filter,
                    color: apply(_state.color, v),
                  );
                });
              },
              onChangeEnd: (v) {
                final before = _sliderStart;
                _sliderStart = null;
                if (before != null && (before.color != _state.color)) {
                  _undo.add(before);
                  if (_undo.length > 50) _undo.removeAt(0);
                  _redo.clear();
                }
                setState(() {});
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _adjustPanel(SuonaColors c) {
    final params = _state.color;
    return [
      _panelTitle(c, '调整', '实时预览；松开滑杆后记入历史'),
      _colorSlider(c, '亮度', 'brightness', params.brightness),
      _colorSlider(c, '对比度', 'contrast', params.contrast),
      _colorSlider(c, '饱和度', 'saturation', params.saturation),
      _colorSlider(c, '色温', 'temperature', params.temperature),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: params == ColorParams.zero || _busy
            ? null
            : () => _applyState(
                _Snapshot(
                  ops: _state.ops,
                  filter: _state.filter,
                  color: ColorParams.zero,
                ),
              ),
        child: const Text('重置调整'),
      ),
    ];
  }

  List<Widget> _filterPanel(SuonaColors c) {
    return [
      _panelTitle(c, '滤镜', '点击即时预览并记入历史，可继续叠加调整'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final preset in FilterPreset.values)
            ChoiceChip(
              label: Text(preset.label, style: const TextStyle(fontSize: 12)),
              selected: _state.filter == preset,
              onSelected: (_) {
                if (_busy) return;
                if (_state.filter == preset) return;
                _applyState(
                  _Snapshot(
                    ops: _state.ops,
                    filter: preset,
                    color: _state.color,
                  ),
                );
              },
            ),
        ],
      ),
    ];
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({required this.rect, required this.accent});

  final Rect rect;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final crop = Rect.fromLTRB(
      rect.left * size.width,
      rect.top * size.height,
      rect.right * size.width,
      rect.bottom * size.height,
    );
    final mask = Paint()..color = Colors.black.withValues(alpha: 0.56);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, crop.top), mask);
    canvas.drawRect(
      Rect.fromLTRB(0, crop.bottom, size.width, size.height),
      mask,
    );
    canvas.drawRect(Rect.fromLTRB(0, crop.top, crop.left, crop.bottom), mask);
    canvas.drawRect(
      Rect.fromLTRB(crop.right, crop.top, size.width, crop.bottom),
      mask,
    );

    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(crop, line);

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.7;
    for (var i = 1; i <= 2; i++) {
      final x = crop.left + crop.width * i / 3;
      final y = crop.top + crop.height * i / 3;
      canvas.drawLine(Offset(x, crop.top), Offset(x, crop.bottom), grid);
      canvas.drawLine(Offset(crop.left, y), Offset(crop.right, y), grid);
    }

    final handle = Paint()..color = Colors.white;
    const r = 6.0;
    for (final pt in [
      crop.topLeft,
      crop.topRight,
      crop.bottomLeft,
      crop.bottomRight,
    ]) {
      canvas.drawRect(Rect.fromCircle(center: pt, radius: r), handle);
    }
    final border = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRect(crop, border);
  }

  @override
  bool shouldRepaint(covariant _CropPainter oldDelegate) =>
      oldDelegate.rect != rect || oldDelegate.accent != accent;
}
