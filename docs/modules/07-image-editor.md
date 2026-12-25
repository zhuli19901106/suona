# 模块 07 · 图片编辑（轻编辑）

> 定位：覆盖最高频的图片微调，**不做 PS**。只做：裁剪、旋转 90°、水平/垂直翻转、亮度/对比度/饱和度/色温调整、7 个预设滤镜、撤销/重做、重置、前后对比、另存/复制/覆盖、JPEG/PNG 导出。  
> 查看器入口见模块 06；文件写入与 Android MediaStore 见模块 10；包依赖 `image`（纯 Dart）。

## 一、技术需求

### 1.1 用户故事
- 我拍了一张歪的/太暗的照片，打开编辑 → 旋转 90° 或裁剪掉多余边缘 → 拉一点亮度、色温 → 另存副本，原图不动。
- 我裁错/调过头了，可以连续撤销/重做，或者一键重置回原图。
- 我想看看调色前后差别，按住“对比”就能看到原图，松手回到编辑结果。
- 我选了“复古”滤镜觉得太黄，还能再拉一点亮度/饱和度微调；或者直接换“黑白”。
- 保存时我可以选“另存副本”或“覆盖原图”，覆盖会先问我确认；JPEG 可以调质量，PNG 无损。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-EDT-01 | 入口：图片查看器顶部“编辑”/快捷键 E；仅对静态图（JPEG/PNG/WebP/BMP；TIFF/AVIF 若可解码 P1）；动图（GIF/动态 WebP）禁用编辑并提示 | ✅ | ✅ | P0 |
| FR-EDT-02 | 编辑器全屏覆盖层，中性深色画布（`#0B0D0C`），顶部栏：返回（未保存修改时确认）、撤销、重做、对比（按住显示原图）、重置（可撤销）；桌面快捷键 Ctrl+Z / Ctrl+Shift+Z 或 Ctrl+Y / Ctrl+S / Esc | ✅ | ✅ | P0 |
| FR-EDT-03 | 工具入口：移动底部工具栏 4 项——裁剪、旋转翻转、调整、滤镜，点击某工具后其选项面板以上滑面板出现在工具栏上方（同屏仅展开一个，可再次点击收起）；桌面左侧竖向工具栏 + 右侧 320dp 选项面板 | ✅ | ✅ | P0 |
| FR-EDT-04 | 裁剪：进入裁剪模式显示裁剪框（四角拖动柄 + 内部拖动 + 框外遮罩），九宫格参考线（三等分，拖动时显示）；比例选项：自由、1:1、4:3、3:4、16:9、9:16；拖角保持所选比例；裁剪框最小 32dp/对应像素；选择比例后围绕当前中心按最大可容纳比例矩形初始化；“应用”（确认）提交为一次历史记录，“取消”退出裁剪不改动；支持裁剪后继续旋转/再裁剪（按顺序叠加） | ✅ | ✅ | P0 |
| FR-EDT-05 | 旋转翻转：顺时针 90°、逆时针 90°、水平翻转、垂直翻转，点击立即生效并记入历史；按钮在“旋转翻转”工具面板与直接快捷操作中 | ✅ | ✅ | P0 |
| FR-EDT-06 | 调整：亮度、对比度、饱和度、色温四条滑杆，范围 -100…+100（步进 1，默认 0），实时预览，数值显示在滑杆右侧；滑杆拖动过程不刷历史，松手后合并为一条历史；每条滑杆旁可双击/点数值复位为 0；“重置调整”恢复四项为 0（可撤销） | ✅ | ✅ | P0 |
| FR-EDT-07 | 滤镜：预设 7 个：原图（无）、黑白、复古、暖阳、冷调、鲜艳、褪色、反色——即 8 个选项含原图；横向可滚动缩略图/胶囊列表，带当前选中高亮与即时预览；滤镜可与调整叠加（先滤镜后调整）；选择滤镜即时生效并记入一条历史 | ✅ | ✅ | P0 |
| FR-EDT-08 | 撤销/重做：撤销栈最多 50 条状态；新操作会截断重做栈；无操作时按钮禁用；重置回原图也作为一次可撤销操作；撤销/重做后撤销/重做按钮状态正确；快捷键 Ctrl+Z / Ctrl+Shift+Z（Ctrl+Y） | ✅ | ✅ | P0 |
| FR-EDT-09 | 前后对比：按住“对比”按钮或桌面按住 `\` 键显示未编辑原图（已按 EXIF 方向摆正），松手/松开恢复当前编辑预览；对比期间禁止编辑输入 | ✅ | ✅ | P0 |
| FR-EDT-10 | 预览与导出一致：预览的几何变换（裁剪/旋转/翻转）与颜色变换（滤镜+调整）必须与最终导出图片一致（颜色允许 JPEG 压缩误差；几何与 EXIF 方向必须完全一致） | ✅ | ✅ | P0 |
| FR-EDT-11 | 导出面板（点“保存”）：保存方式单选 另存副本（默认）/ 覆盖原图；格式 JPEG/PNG（默认：原图为 PNG 且含透明通道→PNG，否则 JPEG）；JPEG 质量滑杆 60–100（默认 92）；显示输出分辨率；[取消][保存] | ✅ | ✅ | P0 |
| FR-EDT-12 | 另存副本：桌面默认写入原图同目录，文件名 `<原名>_edited.<ext>`（已存在则 `_edited_2`、`_edited_3`…）；同目录不可写时回退到系统图片目录 `Suona/Edited/`；Android 写入 MediaStore `Pictures/Suona/Edited/`（显示文件名同上）；保存成功显示 SnackBar（含保存位置，桌面提供“打开位置”）；编辑状态标记为已保存（dirty=false），编辑器保留当前结果 | ✅ | ✅ | P0 |
| FR-EDT-13 | 覆盖原图：必须先弹确认对话框（标题“覆盖原图？”，主按钮“另存副本”，危险按钮“覆盖原图”，说明原图将被修改且无法撤销）；桌面以“临时文件+原子替换”写入原路径，保留扩展名对应格式；Android 原图为自身可写 MediaStore 条目或 SAF 文档时直接覆盖；无写权限时尝试系统授权（P1）或明确提示“无写入权限，请另存副本”并禁用确认；覆盖成功后原图更新、dirty=false，查看器返回时刷新；导出格式与原扩展名冲突时：覆盖仅允许同格式（如原 jpg 只能 JPEG；想存 PNG 需另存副本） | ✅ | ✅ | P0 |
| FR-EDT-14 | 大图保护：预览基于降采样（最长边约 2048px）；导出按原始分辨率；像素总数 > 80MP 时拒绝导出并提示“图片过大（超过 80MP），暂不支持编辑导出”，仍可查看；导出/解码在后台 isolate 执行，不冻结 UI；OOM/失败时保留当前编辑状态并提示错误 | ✅ | ✅ | P0 |
| FR-EDT-15 | 透明通道：PNG/WebP 带 alpha 的图在预览与编辑中保留透明（画布显示棋盘格），导出 PNG 保留 alpha；导出 JPEG 时透明区域铺白（#FFFFFF）；调色/滤镜对 alpha 不改变（保持原 alpha，JPEG 无 alpha） | ✅ | ✅ | P0 |
| FR-EDT-16 | 元数据：读取时按 EXIF Orientation 摆正（预览与导出均摆正，导出不保留 Orientation 标签）；导出默认剥离 EXIF/位置等元数据；不写入新元数据 | ✅ | ✅ | P0 |
| FR-EDT-17 | 放弃确认：有未保存修改时点返回/系统返回/Esc 弹出“放弃修改？”[继续编辑][放弃]；无修改直接返回；保存副本/覆盖成功后不再提示；从查看器进入编辑失败（解码失败）显示错误并可返回 | ✅ | ✅ | P0 |
| FR-EDT-18 | 文字、贴纸、涂鸦、马赛克、透视校正、图层、蒙版、批量编辑、AI 功能 | — | — | 不做 / P2 |
| FR-EDT-19 | 旋转任意角度（拉直）、裁剪翻转？——旋转仅 90° 步进；自由角度拉直为 P2；亮度/对比度/饱和度/色温之外的高光/阴影/锐化 P2 | ✅ | ✅ | P2 |

### 1.3 验收标准
- 对同一张 JPEG 依次执行：裁剪 16:9 → 顺时针 90° → 复古 → 亮度 +20 → 保存副本：输出文件尺寸与预览一致、颜色视觉一致、无方向错误；原文件字节未变。
- 撤销/重做序列 10 步（含裁剪、滤镜、滑杆提交）状态与预期完全一致；第 10 步撤销后重做可用，执行新操作后重做清空；撤销栈超过 50 时最旧状态被丢弃。
- 重置后显示原图（按方向摆正）；继续撤销可回到重置前状态；重置后再保存副本输出等于原图（JPEG 重编码允许）。
- 按住对比：显示原图；松手恢复；期间滑杆不可操作。
- 另存副本到只读目录（桌面模拟）回退到图片目录并成功提示；同名文件存在生成 `_edited_2`。
- 覆盖原图：先弹出确认；取消则不写；确认后文件被替换且无残留临时文件；Android 从相册选的只读图片覆盖入口禁用并显示说明。
- 带透明 PNG 导出 PNG 保留透明；导出 JPEG 透明处为白色；带 EXIF 旋转标记的手机照片预览与导出均方向正确。
- 40MP 图片编辑预览加载 < 3s（桌面中端机），滑杆拖动预览流畅（≥ 30fps 观感，GPU 着色）；导出 10s 内完成（桌面）并给出进度指示；导出过程 UI 可取消（取消后不写文件）。
- GIF 点击编辑被禁用并提示；损坏图片显示错误占位。

## 二、技术设计

### 2.1 模块结构

```
features/image_editor/
├── image_editor_page.dart        # 页面骨架（顶栏/画布/工具栏/选项面板/导出面板）
├── image_edit_controller.dart    # 状态：document、EditState、历史栈、dirty、busy、preview
├── edit_state.dart               # EditState / GeometryOp / ColorParams / FilterPreset（纯数据）
├── geometry_ops.dart             # 纯函数：对 package:image Image 应用几何操作（预览与导出共用）
├── color_matrix.dart             # 纯函数：根据 ColorParams+FilterPreset 生成 4x5 矩阵、矩阵合成、逐像素应用
├── image_codec_service.dart      # isolate 解码/摆正/缩放预览/导出编码
├── crop_overlay.dart             # 裁剪交互控件
├── panels/                       # crop_panel / rotate_panel / adjust_panel / filter_panel / export_sheet
└── image_export_service.dart     # 保存副本/覆盖（平台实现见 platform/）
```

### 2.2 状态模型

```dart
enum FilterPreset { none, mono, vintage, warm, cool, vivid, faded, invert }

class ColorParams {            // 用户滑杆值 -100..100
  final double brightness, contrast, saturation, temperature;
  static const zero = ColorParams(0, 0, 0, 0);
}

sealed class GeometryOp {}
class RotateOp extends GeometryOp { final bool clockwise; }
class FlipOp extends GeometryOp { final bool horizontal; }
class CropOp extends GeometryOp { final Rect normalized; } // 相对于“当时”图像的 [0,1] 坐标

class EditState {
  final List<GeometryOp> ops;
  final FilterPreset filter;
  final ColorParams color;
  bool get isIdentity => ops.isEmpty && filter == FilterPreset.none && color == ColorParams.zero;
}

class ImageDocument {
  final MediaItem item;
  final Uint8List originalBytes;   // 原文件字节（用于导出；内存占用考虑：只保路径，导出时重新读取也可以）
  final int pixelWidth, pixelHeight;   // EXIF 方向归一后的原始尺寸
  final ui.Image basePreview;      // 已摆正并降采样的预览底图（最长边 ≤2048；保留原始像素用于反复几何渲染）
  final Uint8List previewPng;      // 底图 PNG 字节（用于 isolate 重放几何）
  final bool hasAlpha;
}

class ImageEditController {
  ImageDocument? doc;
  EditState state = EditState.empty;   // 当前
  List<EditState> undoStack = [];
  List<EditState> redoStack = [];      // 从当前撤销出来的状态
  Uint8List? previewBytes;             // 当前几何预览（已应用 ops，未应用颜色）
  bool busyPreview;                    // 几何重算中
  bool dirty => state != savedState;
  bool showOriginal;                   // 对比按住
}
```

- **历史**：`_commit(newState)`：若 `newState == state` 忽略；`undoStack.push(state)`（上限 50，丢弃最旧）；`state = newState`；`redoStack.clear()`。撤销：`redoStack.push(state); state = undoStack.removeLast()`。滑杆：拖动中只更新 `state.color`（不入栈）；`onChangeEnd` 时与拖动开始前状态比较，不同则提交一条历史（把拖动前状态放入 undo 栈）。滤镜/翻转/旋转即点即提交；裁剪点“应用”提交；重置定义为提交 `EditState.empty`（若已是 empty 则忽略）；重置调整只把 `color=zero` 提交（保留 filter）。
- **预览分两层**：几何层 + 颜色层。
  - 颜色层：`ColorFiltered(colorFilter: ColorFilter.matrix(colorMatrixFor(filter, color)))` 包裹几何预览图。滑杆/滤镜只改颜色层 → GPU 实时更新，不入 isolate。
  - 几何层：任何 `ops` 变化（裁剪应用/旋转/翻转/撤销/重做/重置）→ 用 isolate 对 `doc.previewPng`（降采样底图）重放 `ops` → 返回 PNG 字节 → 当前几何预览。用 `_geomToken` 取消过期结果。绝大多数操作在 2048 底图上 copyCrop/copyRotate/copyFlip，耗时约 20–80ms。
  - 对比：直接显示 `doc.basePreview`（未调色未裁剪？原图=仅摆正底图）——用 `Image.memory(doc.previewPng, fit: contain)`，不套 ColorFilter。
- **裁剪交互**：进入裁剪模式时以“当前几何预览的完整画面”为底，初始裁剪框 = 当前画面（自由比例）。面板选择比例 → 按中心最大化比例矩形重置裁剪框；用户拖动角点时按比例约束（自由时无约束）。裁剪框用归一化坐标（相对于当前几何预览 `Rect(0,0,1,1)`），应用时生成 `CropOp(normalized: cropRect)` 追加到 `ops`——注意 `ops` 中之前的几何操作已经被渲染进当前预览，因此 `CropOp` 只需相对当前帧归一化即可；`geometry_ops` 按顺序对原图执行（旋转改变后续 CropOp 的坐标系，归一化坐标相对当时图像尺寸，实现中每次先应用 op 再计算尺寸）。裁剪框 UI 用 `Stack` 覆盖层：黑色半透明遮罩（裁剪框外四块或 `ColorFilter` 挖洞）+ 白色边框 + 四角手柄（触控热区 32dp，视觉 14dp）+ 九宫格线（拖动时可见），坐标换算按 `BoxFit.contain` 的预览显示矩形计算，注意页面横竖屏与不同窗口尺寸下预览显示区域变化时裁剪框保持归一化位置。
  - 预览底图在裁剪后保持原底图 + 重放，因此取消裁剪无需回滚；裁剪应用后 `ops` 追加。
- **EXIF 方向**：解码使用 `img.bakeOrientation(decoded)`（对 JPEG 等）；`pixelWidth/Height` 取摆正后的尺寸；预览底图与导出入口都走同一路径。`hasAlpha` 由解码结果 `image.hasAlpha` 或通道检查决定；`decodePreview` 与 `bakeOrientation` 都在 isolate 中执行。

### 2.3 颜色矩阵（`color_matrix.dart`，单测覆盖）

4×5 仿射矩阵，按行主序 20 个 `double`，偏移量为 0–255 空间（与 Flutter `ColorFilter.matrix` 一致）：

```dart
const double lr = 0.2126, lg = 0.7152, lb = 0.0722; // 亮度权重

List<double> brightnessMatrix(double b)        // b: -100..100 → offset = b (各通道 +b)
List<double> contrastMatrix(double c)          // f = (100+c)/100；R' = f*R + 128*(1-f)
List<double> saturationMatrix(double s)        // f = 1 + s/100；m_ij = (1-f)*lum_j + (i==i?f:0)
List<double> temperatureMatrix(double t)       // rGain = 1 + 0.25*t/100；bGain = 1 - 0.25*t/100；gGain = 1.0
List<double> filterMatrix(FilterPreset p);     // 见表
List<double> multiply(List<double> a, List<double> b); // 先 b 后 a（a ∘ b）
List<double> totalMatrix(FilterPreset p, ColorParams c) =>
    multiply(brightnessMatrix(c.brightness),
      multiply(contrastMatrix(c.contrast),
        multiply(saturationMatrix(c.saturation),
          multiply(temperatureMatrix(c.temperature), filterMatrix(p)))));
```

- 矩阵乘法按 `P' = A * (B * P)` 的齐次 4×5 组合实现（偏移列 `A * b_offset + a_offset`），单测用已知向量校验。
- 应用：`outR = clamp(m0*R + m1*G + m2*B + m3*A + m4, 0, 255)`；alpha 行保持 `A' = A`（所有矩阵 alpha 行恒等），JPEG 无 alpha；RGB 顺序按 `image` 包的通道（注意 package:image 内部像素可能为 RGBA 或调色板/RGB，导出前统一 `convert(numChannels: 4)`）。
- 滤镜定义（均由基本参数组合，不手写散乱矩阵）：
  | 滤镜 | 定义（先于用户调整） |
  | --- | --- |
  | none | 恒等 |
  | mono 黑白 | saturation = -100，contrast = +8 |
  | vintage 复古 | saturation = -25，temperature = +30，contrast = -8，brightness = +6 |
  | warm 暖阳 | temperature = +45，saturation = +10，brightness = +4 |
  | cool 冷调 | temperature = -45，saturation = +6，brightness = +2 |
  | vivid 鲜艳 | saturation = +35，contrast = +15，brightness = +2 |
  | faded 褪色 | saturation = -30，contrast = -20，brightness = +12 |
  | invert 反色 | 矩阵 diag(-1,-1,-1) + offset 255 |
- 性能：导出时按像素字节缓冲（`Uint8List` RGBA）逐像素乘 20 系数，纯 Dart 单线程对 24MP ≈ 几秒级；在 isolate 中执行并分段汇报进度/检查取消 token。若实测过慢，后续可换 `image` 的 `ColorFilter`? 自研循环可控；保持 isolate。
- 一致性：Widget 测试/单测生成一张小图（含边缘与透明），对 `totalMatrix` 的 Dart 像素结果与 `ColorFilter.matrix` 在 Flutter golden 下对比抽样颜色（容差 ±2）；导出路径包含 JPEG 编码误差，不作为字节一致要求。

### 2.4 几何操作（`geometry_ops.dart`，供预览与导出共用）

- 输入 `img.Image src` + `List<GeometryOp> ops` → 返回新 `img.Image`（按序）：
  - `RotateOp(clockwise)`：`img.copyRotate(src, angle: cw ? 90 : -90)`；
  - `FlipOp(horizontal)`：`img.flipHorizontal(src)` / `img.flipVertical(src)`；
  - `CropOp(normalized)`：`x = (left * src.width).round().clamp(0, w-1)`，`y` 同理，`w' = (rect.width * src.width).round().clamp(1, w - x)`，`h'` 同理；`img.copyCrop(src, x:, y:, width: w', height: h')`。裁剪框 UID 最小裁剪尺寸保证 w',h' ≥ 1 像素；UI 限制归一化矩形不超出 [0,1]。
- 预览：`previewPng` 是底图（≤2048）的 PNG；每次几何变化在 isolate 中 `img.decodePng(previewPng)` → apply ops → `img.encodePng`。空 ops 直接返回底图 PNG，不再编码。
- 导出：读取原文件字节（避免长期占内存；若原文件已被改动则用读取时的字节快照——保存副本时以打开时的原图为准，文档记录：编辑期间外部修改原文件不会影响本次导出；覆盖时以当前编辑结果覆盖）→ isolate：`img.decodeImage(bytes)` → `img.bakeOrientation` → 记录使用完整分辨率应用 ops → 转 4 通道 → 逐像素 `totalMatrix` → `img.encodeJpg(quality:)` 或 `img.encodePng`。需要 `hasAlpha` 时 PNG 保留通道；JPEG 先把透明底色合成白色（`R = R*A/255 + 255*(1-A/255)` 或 package:image `flatten`? 自实现）。
- 编解码支持：`img.decodeImage` 支持 JPEG/PNG/GIF/WebP/BMP/TIFF/AVIF（依 image 包版本能力）；导出 `encodeJpg(quality: 60..100)`、`encodePng`。动图仅首帧——编辑入口已禁用。
- 取消：isolate 无法中途强制终止（`Isolate.kill` 可以终止，但需注意资源），导出任务用 `SendPort` 汇报进度；用户取消时 `Isolate.kill(priority: immediate)` 并丢弃结果，临时文件不落盘（先编码到内存再写）。导出期间禁用其他编辑操作但允许看结果；busy 状态 UI 显示进度对话框（indeterminate 或阶段文本“解码→处理→编码”）。

### 2.5 导出与落盘

`ImageExportService`：
```dart
enum SaveMode { copy, overwrite }
class ExportRequest { item, bytes, mime, ext, fileName, saveMode, ... }
Future<ExportResult> saveCopy(bytes, {required String fileNameWithExt, required String mime});
Future<ExportResult> overwriteOriginal(MediaItem item, bytes, {required String mime}); // 仅同格式
Future<ExportCapabilities> capabilitiesFor(MediaItem item); // overwriteSupported, reason
```

- **桌面**：
  - 副本：目标目录 = 原文件所在目录（若是本地 `file://`），否则 `Pictures/Suona/Edited`；若目录不可写（捕获异常/尝试创建）回退到 `Pictures/Suona/Edited`；文件名冲突循环 `_edited_2…`（最多 999 后加时间戳）；写文件 `writeAsBytes(flush: true)`。
  - 覆盖：校验原文件扩展名与导出格式一致（jpg/jpeg↔JPEG，png↔PNG）；写同目录临时文件 `.<name>.suona.tmp` → `File.rename` 原子替换原文件（Windows 上目标存在时可先 `rename` 覆盖已存在；若失败用 `File.copy` 覆盖 + 删除临时）；失败清理临时并报错。
- **Android**：
  - 副本：Kotlin `saveImage(displayName, mimeType, bytes, relativePath='Pictures/Suona/Edited')` → MediaStore Images insert + write + clear IS_PENDING（API 29+）；API 24–28 写入 `Environment.getExternalStoragePublicDirectory(DIRECTORY_PICTURES)/Suona/Edited`（需 `WRITE_EXTERNAL_STORAGE`，按需申请）并 `MediaScannerConnection.scanFile`。
  - 覆盖：先 `capabilitiesFor(item)`：仅当 item.uri 为 `content://media/external/images/media/...` 且是我方可写（尝试 `openOutputStream(uri, "wt")` 成功）或 `file://` 且可写；只读/外部/SD 卡 SAF 文档 → `overwriteSupported=false, reason='没有写入权限'`。执行时以 `"wt"` 截断写入；捕获 `SecurityException`：若 API ≥ 30 可用 `MediaStore.createWriteRequest` 请求系统授权（P1，弹出系统对话框）；拒绝/失败则返回失败并保留编辑状态。无法确认原扩展名时：若原 MIME 为 image/png 则只允许 PNG 覆盖，否则 JPEG 覆盖。
  - API 24–28 若走 `file://` 路径覆盖需要写外存权限；media_kit 打开的 MediaStore URI 为 content://，走 MediaStore 写入。
- 保存成功后返回 `ExportResult { uri/path, mode, fileName }`；`controller.markSaved()`（`savedState = state`，`dirty=false`）；SnackBar 的“打开位置”：桌面 `explorer /select,`；Android 不做或打开相册不实现。
- 尺寸守卫：`outPixels = pixelWidth * pixelHeight`；> 80,000,000 → 禁用保存并提示（预览仍可用，裁剪减少输出后如何计算？按 `ops` 计算最终输出尺寸：对归一化 CropOp 依次乘宽高；导出的输出像素 = 最终尺寸 w×h；超过 80MP 禁用保存）。输出分辨率显示在导出面板。

### 2.6 界面与交互细节

- **顶栏**：左侧 返回（44/48 命中区）、标题“编辑图片”；右侧 撤销、重做、对比、重置、保存（accent 文字按钮/主按钮）。桌面在右侧显示快捷键提示于 tooltip。
- **画布**：`LayoutBuilder` 计算可用区域（扣除顶栏、底部工具栏/面板），`Center` + `ConstrainedBox` 内展示当前预览（`Image.memory(previewBytes, gaplessPlayback: true)` 包 `ColorFiltered`，`BoxFit.contain`），透明图衬棋盘格（固定 8dp 深灰格）。加载/几何重算中显示小进度指示但不替换画面（保留上一帧）。
- **移动工具面板**：底部 `Column`：上方为可滚动选项面板（`AnimatedSize` 或 `AnimatedSwitcher`），下方为 4 个工具的 `NavigationBar` 风格工具栏（图标+文字，48dp+）。调整面板 4 行滑杆（行高 44，每行 label 52 + slider + 数值 44）；滤镜面板为横向缩略图列表（用当前预览小图实时生成缩略图或统一小预览，64×64 圆角 8 + 名称）；裁剪面板：比例 Chips 横排 + [取消][应用]；旋转面板 4 个方形操作按钮。面板最大高度约 240dp，画布空间不足时可压缩，保持画布至少 200dp。
- **桌面对应布局**：左侧 72dp 宽竖向工具条（裁剪/旋转翻转/调整/滤镜，激活 accent）；右侧 320dp 选项面板（内容同移动，裁剪底部 [取消][应用]）；画布居中。窗口最小 960×600 下可用。
- **裁剪交互实现**：自定义 `CropOverlay`（`GestureDetector`/`Listener` 命中四角 32dp 区域优先，其他在框内拖动整体、框外不处理）——纯逻辑 `CropRectController` 处理比例约束与越界（单测：拖动角点在 1:1 下宽高相等、不越界、最小尺寸、中心固定整体移动）。绘制用 `CustomPainter`（遮罩、边框、手柄、九宫格）。
- **对比**：`Listener`/`GestureDetector` onTapDown/onTapUp/onTapCancel 或 `Shortcuts` 的 `\` 按键 down/up；状态 `showOriginal` 为 true 时画布渲染 `Image.memory(doc.previewPng)`（无裁剪无调色）。
- **返回确认**：`PopScope(canPop: !dirty)` + 确认对话框；桌面 Esc 在无对话框时走同一逻辑。

### 2.7 设置与文件

- 本模块无独立设置项；导出默认值固定（副本、JPEG 92、格式按原图），不记忆上次选择（保持可预期）。
- 图片输出目录回退路径：`Pictures/Suona/Edited`（两端一致命名规则）。

### 2.8 测试点

- 单测：`totalMatrix` 与手动像素计算一致（含 invert/mono/复古）；矩阵乘法结合律与恒等；`brightness/contrast/saturation/temperature` 端点（-100/+100）行为；`geometry_ops` 组合顺序（裁剪→旋转→翻转）与尺寸计算；`CropRectController` 比例/边界/最小尺寸；历史栈（提交/撤销/重做/截断/50 上限/滑杆合并）；输出像素估算与 80MP 守卫；文件名冲突与扩展名匹配规则（纯函数）。
- 集成/手动：一张带 EXIF 旋转的手机照片完整流程（预览方向、裁剪坐标、导出方向）；透明 PNG 棋盘格与导出；Read-only 原图覆盖禁用；导出过程取消；大图（40MP/60MP）耗时与内存；桌面原子替换后无 `.tmp` 残留；Android 相册可见副本。
- 一致性：同一编辑状态导出结果与预览截图在抽样点色差在 JPEG 容差内；几何边界逐像素一致（对比导出图与预览缩小后的尺寸与边缘）。
