# 模块 06 · 图片查看

> 负责：图片/动图查看全屏覆盖层、缩放/平移/旋转/适应、上一张下一张、信息面板、全屏与快捷键、大图加载策略、进入编辑器的入口。  
> 编辑能力见模块 07；图片文件选择/索引见模块 02；保存路径见模块 10。

## 一、技术需求

### 1.1 用户故事
- 我在媒体库或文件夹里点一张图，全屏黑底打开；双指/滚轮放大看细节，拖拽平移，双击在“适应屏幕”和“放大 2×”之间切换，点旋转把照片转正。
- 我在看图时左右滑/按方向键能接着看同一文件夹里的下一张，顶部显示“3 / 12”。
- 有的图是 GIF/动态 WebP，能正常动起来；信息面板里能看到尺寸、格式、文件大小和路径。
- 看完想修一下，点“编辑”进入编辑器，返回后还在原来的图与原位置。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-IMG-01 | 打开：从视频/目录浏览/图片库/最近/搜索结果点图片 → 全屏查看器；打开图片组时带入同组列表与当前索引；从图片组进入时以“组”为导航范围（目录、桶、列表或打开的一批图片） | ✅ | ✅ | P0 |
| FR-IMG-02 | 支持格式：JPEG、PNG、WebP、GIF（静/动）、BMP、ICO；TIFF 与 AVIF 为 P1 尽力而为（`image` 包解码，失败降级提示）；HEIC 不支持（提示“不支持的图片格式”，P2 再评估）；损坏/0 字节文件显示错误占位与原因，不崩溃 | ✅ | ✅ | P0（扩展格式 P1） |
| FR-IMG-03 | 缩放：桌面鼠标滚轮以光标为中心缩放、`+`/`-` 按钮或 Ctrl+滚轮；移动双指捏合以双指中心缩放；范围 适应屏幕×0.25 至 适应屏幕×8（超出回弹）；缩放百分比 OSD 短暂显示（相对“适应屏幕”=100%） | ✅ | ✅ | P0 |
| FR-IMG-04 | 平移：放大超出视口后可拖拽（移动单指/桌面左键拖动）平移；到图片边缘有约束不拖出空白（允许 0 边距）；适应屏幕状态拖拽不移动（移动端改为切换图片手势） | ✅ | ✅ | P0 |
| FR-IMG-05 | 双击（桌面双击左键/移动双指双击或双击）：适应屏幕 ↔ 2× 适应（以点击位置为中心）；带 180ms 动画 | ✅ | ✅ | P0 |
| FR-IMG-06 | 旋转：按钮/快捷键 R 顺时针旋转 90°（可连续 4 次回正），逆时针 90° 入口在更多菜单；旋转后自动重新适应屏幕并更新缩放基准；仅查看器内有效，不修改原文件 | ✅ | ✅ | P0 |
| FR-IMG-07 | 适应屏幕/实际大小：按钮或快捷键 `0`（适应）/`1`（实际大小 100% = 1 图片像素对 1 逻辑像素，按旋转后方向）；双击默认切换适应↔2× 适应 | ✅ | ✅ | P0 |
| FR-IMG-08 | 切换上一张/下一张：同一组内循环？——组首/尾不回绕（到头禁用/提示），保持简单可预期；桌面 ←/→、悬停左右箭头、底部缩略胶片条（P1，桌面可先做按钮）；移动在适应屏幕状态下左右滑（阈值 80dp 或快速滑动）或点底部/两侧浮动箭头（始终可用，P1 可只做滑动+顶栏小按钮），放大时单指拖动优先用于平移，不切图 | ✅ | ✅ | P0 |
| FR-IMG-09 | 顶部悬浮栏：返回、文件名（可截断）、索引 `3 / 12`、编辑、旋转、信息、更多；背景黑色渐变半透明；单击画面切换工具栏显隐（隐藏后仅保留返回手势/系统返回） | ✅ | ✅ | P0 |
| FR-IMG-10 | 信息面板：右侧抽屉（桌面）/底部弹层（移动）：文件名、格式、像素宽×高、文件大小、修改时间、完整路径（桌面；移动显示展示名与来源，不暴露私有路径可选）、EXIF（P1：相机、拍摄时间、光圈/快门/ISO）；点击面板外关闭 | ✅ | ✅ | P0（EXIF P1） |
| FR-IMG-11 | 全屏/沉浸：查看器本身为全屏覆盖层；桌面可用系统窗口全屏（F/F11，隐藏整个窗口边框）；移动默认隐藏系统栏，单击显隐；Esc/返回键关闭查看器回到进入前页面 | ✅ | ✅ | P0 |
| FR-IMG-12 | 幻灯片（P1）：从当前图开始自动切换下一张，间隔设置 3/5/10 秒；最后一张停止或循环（设置项）；任意点击/按键退出；仅当组内 >1 张 | ✅ | ✅ | P1 |
| FR-IMG-13 | 编辑入口：顶部“编辑”按钮或快捷键 E → 打开编辑器（模块 07）；未保存返回后查看器保持当前图片/缩放；若在编辑器中覆盖了原图，返回后查看器刷新该图（绕过图片缓存） | ✅ | ✅ | P0 |
| FR-IMG-14 | 更多菜单：在文件夹中显示（桌面）、幻灯片（P1）、实际大小/适应、旋转（逆时针）、设为…（不做）、删除（不做，避免查看器误删）、分享（Android P2） | ✅ | ✅ | P0（子项按优先级） |
| FR-IMG-15 | 大图与性能：按目标显示尺寸降采样解码（最长边 ≤ min(原图, 4096) 且 ≥ 视口像素×DPR×2，上限 4096）；50MP JPEG 打开不 OOM，缩放超出解码精度时显示柔和放大（不崩溃）；连续切换 50 张图片内存稳定（及时释放上一张） | ✅ | ✅ | P0 |
| FR-IMG-16 | 动图 GIF/动态 WebP：自动循环播放；不因缩放/信息面板切换而重置（保持 widget 实例 key）；不参与编辑（编辑入口对动图禁用并提示“动图暂不支持编辑”或只编辑首帧？→ 禁用编辑） | ✅ | ✅ | P0 |
| FR-IMG-17 | 桌面：点击左右箭头/方向键切换时若已加载则即时显示，加载中显示轻量占位 | ✅ | — | P0 |
| FR-IMG-18 | 来自 Android `content://` 图片：通过 ContentResolver 读取字节流并解码，不要求直接文件路径；SAF 权限失效时显示错误并提示重新授权 | — | ✅ | P0 |

### 1.3 验收标准
- 打开 4032×3024 JPEG：首次适应屏幕显示完整不裁剪；滚轮/捏合到 800% 有效，拖到边缘不出现超过 0px 的空白；缩放 OSD 显示 `200%` 等。
- 双击任意点：适应→以该点为中心 2×；再次双击回到适应且居中。
- 旋转 90°：画面顺时针旋转、适应屏幕、缩放读数回到 100%（或按新基准）；连续 4 次回正；原文件修改时间/内容不变。
- 组内 12 张：第 1 张按 ← 无动作/禁用反馈，第 3 张 ← 到第 2 张、→ 到第 4 张；从第 12 张 → 无动作；移动端滑动切图与放大后拖动平移互不误触。
- 信息面板字段正确（尺寸与系统属性一致）；Esc/返回层级为先关面板/退出全屏再关查看器。
- GIF 正常动画循环；切到下一张再回来动画重新播放；损坏文件显示错误占位而非白屏/闪退。
- 从第 2 张进入编辑并另存副本 → 返回查看器仍显示第 2 张；若覆盖原图则查看器显示更新后的图片（不是缓存旧图）。

## 二、技术设计

### 2.1 入口与数据模型

```dart
class ImageGroup {
  final String label;              // 文件夹名/相册名
  final List<MediaItem> items;
}
class ImageViewerArgs {
  final ImageGroup group;
  final int initialIndex;
}
```

- 打开：`ImageOpenService.open(context, items, initialIndex)` → 顶层路由 `/image`（`PageRouteBuilder(opaque: true, transition: fade 120ms)` 或透明覆盖在桌面壳上；移动用淡入+缩放 Hero，从缩略图 `Hero(tag: item.id)` 可选 P1）。
- 组构建规则：
  - 从目录页/媒体库列表点击 → 使用当前列表已加载的同一排序的图片条目（若分页未加载完，先加载本组全部图片 id 列表，最多 5000 条；展示索引基于完整组）。
  - 从“打开文件/拖放”一批图片 → 这批图片按文件名自然排序。
  - 从其他页面（最近/搜索）→ 以当前展示列表为该组。
- 查看器不修改全局播放队列；若当前有音频播放，继续播放不中断（查看图片不停止音乐）。
- 返回：路由携带 `ViewerResult?`（无或 `{reloadKey}`）；不要求回传缩放状态，保持简单。
- 编辑器返回：`await context.push('/image/edit', extra: ImageEditorArgs(item: current))` 返回 `EditResult { saved: bool, overwritten: bool, newUri? }`；若 `overwritten || saved` 且当前 item 仍是原图：`evict` 该项的 `ImageCache` key 并重建当前 `Image`（`setState` 递增 `reloadToken`），若另存副本不改变原组。

### 2.2 图片加载管线

```dart
Future<ImageProvider> resolveImageProvider(MediaItem item, {required int? cacheWidth, required int? cacheHeight}) async {
  if (item.uri.startsWith('content://')) {
    final bytes = await fileAccess.readBytes(item.uri);       // 压缩字节，通常几百 KB~几 MB
    return MemoryImage(bytes);                                 // 解码尺寸由 cacheWidth/cacheHeight 控制
  }
  return ResizeImage(FileImage(File(pathFromUri(item.uri))), width: cacheWidth, height: cacheHeight, policy: ResizeImagePolicy.fit);
}
```

- `targetCacheEdge`：`min(4096, max(2048, (max(viewportW, viewportH) * devicePixelRatio * 2).ceil()))`；对 GIF 不传 cacheWidth/cacheHeight（保留动画帧）。
- 读取内容 URI 的字节在主 isolate 异步执行（文件 I/O 由 Android 完成），解码在引擎图片线程；`Image` 的 `frameBuilder` 用 120ms 渐显，`errorBuilder` 显示错误占位 + 文件名 + 重试按钮。
- GTK 类似的大图不阻塞：`ImageProvider.resolve` 本身异步；不做额外 isolate 解码（引擎内部解码线程）。
- 内存：查看器只保留当前、前后各一张预加载（`precacheImage` 下一张，带同样 cache 尺寸）；切换后对远离的图片调用 `PaintingBinding.instance.imageCache.evict(provider)`（或依赖 `ImageCache` 上限 100MB/1000 张 + 显式 evict 旧图）。

### 2.3 变换控制器（纯逻辑，可单测）

```dart
class ViewerTransformState {
  final double scale;      // 屏幕像素 / 图片像素（旋转后坐标系）
  final Offset offset;     // 图片中心相对视口中心的偏移（屏幕逻辑像素）
  final int quarterTurns;  // 0..3 顺时针
}
```

- 几何：`fitScale(view, imageSize, quarterTurns) = min(viewW / dispW, viewH / dispH)`，`dispW/H` 为按 quarterTurns 交换宽高后的尺寸（旋转 90/270 交换）；`minScale = fitScale * 0.25`，`maxScale = fitScale * 8`，`actualScale = 1.0`。
- 约束：`_clampOffset`：`maxX = max(0, (dispW*scale - viewW)/2)`，`offset.dx ∈ [-maxX, maxX]`，y 同理；当缩放 ≤ fit 时缩放值本身被 clamp 到 minScale，视口内居中留边可接受。
- 缩放（以焦点 P，相对视口中心坐标）：`offset' = P - (P - offset) * (newScale / oldScale)`，再 clamp；`newScale = clamp(oldScale * factor, minScale, maxScale)`。
- 平移：`offset += delta` 后 clamp。
- 旋转 90°：`quarterTurns = (quarterTurns + dir) mod 4`；`scale = fitScale(新朝向)`；`offset = Offset.zero`（简单可预期）。
- 适应：`scale = fitScale; offset = zero`；实际大小：`scale = clamp(1.0, minScale, maxScale)` 并 clamp offset。
- 双击：若 `scale > fitScale * 1.05` → 动画到适应；否则目标 `scale = fitScale * 2`，以双击点为焦点计算 offset（同缩放公式）并 clamp；动画 180ms `Curves.easeOutCubic`（用 `AnimationController` 对 scale/offset 插值，或 `Matrix4Tween` 经 `AnimatedBuilder` + `Transform`；旋转即时无需动画）。
- 渲染：`ClipRect(child: Transform(transform: _matrix4(), alignment: Alignment.center, child: SizedBox(width: dispW*scale, height: dispH*scale, child: RotatedBox(quarterTurns: quarterTurns, child: Image(fit: BoxFit.fill)))))` 或直接用 `Transform` 矩阵 `translate(viewCenter + offset) * scale * rotate * translate(-imgCenter)`；文档推荐后者以减少布局跳动（图片按固有比例显示，使用 `RawImage` 或 `Image(fit: BoxFit.contain)` 作为子节点）。
- 缩放读数：`percent = (scale / fitScale * 100).round()`；变更后 OSD 显示 1s。
- 视口/旋转变化（窗口 resize、横竖屏）：重新计算 `fitScale`；若之前处于适应态（`scale ≈ oldFit`）则自动保持适应，否则保持相对适应倍数并 clamp。
- 手势接入：
  - 移动：`GestureDetector(onScaleStart/Update/End, onDoubleTapDown, onDoubleTap, onTap)`；`onScaleUpdate`：`details.pointerCount >= 2` → 捏合缩放（以 `details.localFocalPoint` 为焦点）；单指 → 若 `scale > fitScale*1.02` 则平移；否则累积水平位移作为切换手势（超过 80dp 或速度 >700 px/s 且方向明确 → 切上一张/下一张；拖动过程轻微 translate + fade）。
  - 桌面：`Listener(onPointerSignal: PointerScrollEvent)` → 缩放因子 `exp(-scrollDelta.dy * 0.0025)`（或每格 1.1×），焦点为鼠标位置；`GestureDetector(onPanUpdate)` 左键拖拽；`onDoubleTapDown/onDoubleTap`；`MouseRegion` 显示左右悬浮箭头（延迟 200ms/固定可见 0.35 透明度，hover 变亮）。

### 2.4 界面结构

```
ImageViewerPage (Scaffold backgroundColor #0B0D0C)
└─ Stack
   ├─ Center: _ImageView (Transform + ClipRect + Image + loading/error placeholder)
   ├─ 左/右悬浮箭头（桌面 hover；移动 P1 可与滑动并存，默认只在桌面显示）
   ├─ 单击手势层（切换 chrome）
   ├─ AnimatedOpacity: 顶部渐变栏（SafeArea）：[返回] 文件名 … 3 / 12  [编辑][旋转][信息][更多]
   ├─ AnimatedOpacity: 底部缩略胶片条（P1；桌面可先不做）
   ├─ 缩放 OSD（居中偏下胶囊“200%”，短暂）
   ├─ 信息面板（桌面：右侧 320 宽滑入 surfaceElevated；移动：BottomSheet）
   └─ 幻灯片/切换过渡（P1 可加淡入）
```

- 工具栏隐藏状态：点击画面切换；隐藏时顶部/底部仅 180ms 淡出，返回手势/系统返回仍有效。
- 快捷键（桌面，仅查看器在栈顶时生效）：`Esc` 关闭（先关信息面板/退出全屏再到关闭查看器）、`←/→` 切换、`+/-` 或 `=` 缩放、`0` 适应、`1` 实际大小、`R` 旋转、`I` 信息、`F/F11` 全屏、`E` 编辑、`Space` 下一张（幻灯片时暂停/继续不做）。输入框不存在于此页面，无需额外判断。
- 返回键层级：信息面板开 → 关；桌面全屏 → 退出全屏；否则关闭查看器。
- 信息面板数据：`ImageMetadata { format, pixelWidth, pixelHeight, sizeBytes, modified, path, exif? }`，从 `FileStat`/`MediaItem` + 解码宽高（`decodeImageFromList` 或 `ImageStream` 获取 `ImageInfo.image.width/height`）；EXIF（P1）用 `image` 包读取 `exif` map 提取 Make/Model/DateTimeOriginal/ExposureTime/FNumber/ISO。

### 2.5 性能与边界

- 相邻预加载：`precacheImage` 下一张（及上一张若已在缓存）；快速连续切换用 `switchToken` 丢弃过期解码回调。
- 极端图片：文件 > 200MB 或像素 > 200MP → 直接拒绝并提示（避免解码 OOM）；非图片/解码失败 → 错误占位。
- 动图：`Image.memory(bytes, gaplessPlayback: true)` 不降采样；`filterQuality: FilterQuality.medium`。
- 平台返回：Android 系统返回由 `PopScope` 处理面板层级；桌面 Esc 同理。

### 2.6 测试点

- 单测 `ViewerTransformController`：fitScale 在横/竖图与旋转下正确；缩放以焦点为不动点（P 对应图片点坐标在缩放前后不变）；offset clamp 边界（图片小于视口时居中、大于视口时边缘对齐）；旋转重置；双击目标计算；适应/实际大小。
- Widget：加载中占位 → 图片显示；错误占位；单击隐藏/显示工具栏；信息面板；切换上一张/下一张禁用态与索引显示。
- 手动：大图（50MP）打开内存观察；GIF 动画；移动捏合/平移/滑动互不冲突；桌面滚轮以鼠标为中心缩放；编辑返回刷新。
