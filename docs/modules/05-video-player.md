# 模块 05 · 视频播放

> 负责：视频舞台与全屏、播放控制层（桌面覆盖式全屏 + 移动全屏播放页）、手势、OSD、画面调整与预设、比例/旋转/缩放、字幕与音轨交互、外挂字幕、截图、屏幕常亮。  
> 引擎属性透传与生命周期在模块 03；底栏/外壳在模块 01；字幕样式设置存储见模块 09。

## 一、技术需求

### 1.1 用户故事
- 我在 PC 上点开一个 MKV，画面在窗口主区域黑底居中显示，底栏直接控制；双击画面或按 F 进入全屏，鼠标一动出现控制条，3 秒不动隐藏，拖动进度时左上角显示分辨率、缩放比例与目标时间。
- 我在手机上横屏看视频，单击出控制，双击左右快退/快进 10 秒，手指在屏幕上横滑精确定位（而不是只能点进度条），左边上下滑调亮度、右边上下滑调音量，双指放大画面。
- 这个片子有点暗/颜色发灰，我打开“画面调整”拉亮度、对比度、饱和度，或者直接点一个“鲜艳/黑白”预设；看下一个片时自动恢复默认。
- 片子有两条音轨和一条内嵌字幕，我可以切换；字幕太小/太晚，我想调大一点、提前 0.5 秒；桌面同目录的 `.srt` 自动挂上。
- 看到名场面我点截图，图片存到我的截图目录/相册，并提示保存位置。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-VID-01 | 桌面：视频渲染在 `/now-playing` 主区域，纯黑底、默认等比适应（黑边不丢画面）；外层标题栏/侧栏/底栏保持；无视频轨媒体（纯音频）自动显示音频页 | ✅ | — | P0 |
| FR-VID-02 | 移动：`/player` 全屏沉浸（隐藏系统栏），视频黑底等比居中；进入页面自动尝试横屏（设置 `video.autoLandscape` 默认开），返回时恢复竖屏与系统栏；旋转按钮可在 横屏锁定/竖屏 间切换 | — | ✅ | P0 |
| FR-VID-03 | 桌面全屏：F / 双击画面 / 底栏按钮进入；全屏时隐藏外壳仅留覆盖控制层；Esc / 双击 / 退出按钮退出；支持 F11 同效；全屏状态下鼠标 3 秒不动隐藏控制层与光标，移动鼠标/点击重新显示 | ✅ | — | P0 |
| FR-VID-04 | 控制层自动隐藏：播放中 3 秒无操作隐藏；暂停、加载、播完、错误时保持可见；点击画面/按钮/移动鼠标重置计时 | ✅ | ✅ | P0 |
| FR-VID-05 | 移动覆盖控制层：顶部（返回、标题、更多）；底部（进度条+缓冲条+拖动时间气泡、当前/总时间、播放/暂停、上一首/下一首、倍速、字幕、音轨、画面调整、比例、截图、旋转屏幕/锁定手势）；按钮 48dp；参考设计系统第 7 节 | — | ✅ | P0 |
| FR-VID-06 | 桌面视频专属按钮置于底栏右侧与“画面/字幕”菜单：画面调整、比例、旋转、字幕选择、音轨选择、截图、全屏；右键画面弹出快捷菜单（播放/暂停、全屏、画面调整、比例、字幕、音轨、截图） | ✅ | — | P0 |
| FR-VID-07 | 桌面鼠标：单击画面 播放/暂停；双击画面切换全屏；右键菜单；滚轮 音量 ±5（可设置关闭，默认开） | ✅ | — | P0 |
| FR-VID-08 | 移动手势（手势锁定关闭时）：单击显隐控制层；双击左 1/3 区域快退 10 秒、右 1/3 快进 10 秒（界面短暂显示 `-10s`/`+10s` 与目标时间）；水平拖动精确 seek 并显示目标时间与相对变化；左半屏垂直拖动调画面亮度遮罩（0–100%，仅当前播放会话）；右半屏垂直拖动调音量（0–100%，显示百分比与图标）；双指捏合缩放画面 1.0×–3.0×（居中，松手保留，再次双击画面中心可恢复？不，保留在比例菜单“重置缩放”）；任何拖动取消 3 秒隐藏计时，松手后重新计时 | — | ✅ | P0 |
| FR-VID-09 | 手势锁定：控制层“锁定”按钮进入锁定态（仅保留一个可点击的解锁按钮，其余点击/手势无效），再次点击解锁 | — | ✅ | P0 |
| FR-VID-10 | 桌面/移动 seek 时左上 OSD：`宽×高 (缩放%)`，例 `1920×1080 (100%)`；目标时间与百分比，例 `02:00 (26%)`；1.2 秒后淡出；百分比 = target / duration 四舍五入；缩放% = 当前实际显示尺寸比例（适应=100%，全屏播放器按视频像素/显示像素估算，文档示例口径固定） | ✅ | ✅ | P0 |
| FR-VID-11 | 倍速变化时右上短暂 OSD 显示 `1.5×`；快退/快进显示 `-10s`/`+10s` 与目标时间；音量/亮度手势/滚轮显示对应百分比 OSD | ✅ | ✅ | P0 |
| FR-VID-12 | 画面调整面板：亮度、对比度、饱和度、伽马（-100…+100，默认 0）、色相（-180…+180，默认 0）滑杆；实时生效；显示当前数值；一键“重置”；预设（P1）：原画、鲜艳、柔和、黑白、暖色、冷色；调整仅当前视频会话有效，换片/停止/退出播放后恢复默认（不写入设置） | ✅ | ✅ | P0（预设 P1） |
| FR-VID-13 | 画面比例：自动适应（等比，默认）、铺满裁剪（panscan 1.0）、16:9、4:3；画面旋转 0°/90°/180°/270°；捏合缩放（移动）1.0–3.0×；比例/旋转/缩放换片或停止后恢复默认；全屏时保持当前选择 | ✅ | ✅ | P0 |
| FR-VID-14 | 音轨切换：列出内嵌音轨（标题/语言/序号），选择即生效并持久到当前会话；提供“自动选择”；无音轨（纯视频）正常播放并隐藏/禁用音轨项 | ✅ | ✅ | P0 |
| FR-VID-15 | 字幕轨切换：列出内嵌字幕与已加载外挂字幕，提供“关闭字幕/自动”；选择即生效；切换后保持 | ✅ | ✅ | P0 |
| FR-VID-16 | 外挂字幕：桌面打开视频后自动发现同目录 `视频同名.srt/.ass/.ssa/.vtt` 与 `视频同名.*.srt/...` 并加载（默认选与视频完全同名者，否则排序第一，仅当内嵌无中文字幕时？——简化：自动选同名字幕，否则保留内嵌默认，用户可手动切换）；桌面“加载字幕…”文件选择多支持上述格式；移动“加载字幕…”通过文件选择器（SAF/内容 URI）加载；加载失败提示“字幕加载失败/格式不支持” | ✅ | ✅（手动） | P0 |
| FR-VID-17 | 字幕样式（基础）：字号 小/中/大（默认中）、颜色 白/黄/绿（默认白）、描边/阴影开关（默认开）、背景条半透明开关（默认开）；修改立即对当前字幕生效；桌面用 `Video` 的 `SubtitleViewConfiguration` 映射 | ✅ | ✅ | P0（完整样式 P1） |
| FR-VID-18 | 字幕延迟与音频延迟：-5.0s…+5.0s，步进 0.1s（滑杆与 ±0.1/±0.5 微调按钮）；显示当前值；一键归零；换片/停止重置为 0 | ✅ | ✅ | P0 |
| FR-VID-19 | 截图：播放中当前帧导出 PNG（`video.screenshotFormat=png` 默认）或 JPEG（质量 92 固定）；桌面保存到 `video.screenshotDir`（默认 `我的图片/Suona/Screenshots`，可改；目录不存在自动创建，不可写时提示）；文件命名 `{视频名}_{yyyyMMdd_HHmmss}.png`（同秒冲突加 `_1`）；移动写入 MediaStore `Pictures/Suona/Screenshots`；成功后 SnackBar 提示，桌面带“打开所在位置”动作；保存失败提示原因；加载中/无画面/音频时截图按钮禁用或提示 | ✅ | ✅ | P0 |
| FR-VID-20 | 硬件加速：设置项 自动（默认）/关闭；变更提示“下次打开视频生效”；自动时使用 media_kit 默认硬件解码（Win 视 GPU/驱动，Android MediaCodec），关闭时软件解码 | ✅ | ✅ | P0 |
| FR-VID-21 | 屏幕常亮：移动端视频页可见且正在播放时保持常亮；暂停/离开页面释放；桌面不干预系统休眠 | — | ✅ | P0 |
| FR-VID-22 | 后台行为：移动端视频切后台自动暂停（模块 03）；回前台画面保留在暂停帧；桌面最小化/托盘继续播放（模块 03） | ✅ | ✅ | P0 |
| FR-VID-23 | 小窗/画中画（PiP）、投屏、在线字幕下载、视频滤镜 LUT、逐帧步进、3D 字幕 | — | — | P2 / 不做 |
| FR-VID-24 | 桌面快捷键（模块 09）：Space 播放/暂停、←/→ ±5s、Shift+←/→ ±30s、↑/↓ 音量、M 静音、F/F11 全屏、S 截图、N/P 上/下一首、`[`/`]` 或 `-`/`+` 调整倍速、Esc 退出全屏/关闭菜单、数字键 1–9 跳转到 10%–90%（0=开头） | ✅ | — | P0 |

### 1.3 验收标准
- 播放 1920×1080 视频，桌面窗口模式下按比例显示且无拉伸；进入全屏后画面等比铺满（不变形），退出恢复；全屏播放 3 秒后控制层与鼠标指针消失，移动鼠标立即出现。
- 拖动进度到 25% 时左上 OSD 显示 `02:00 (26%)` 类信息（时间取整规则固定：四舍五入到秒；百分比四舍五入整数）；松手后继续。
- 画面调整：亮度 +50 明显变亮；把饱和度拉到 -100 画面黑白；点重置恢复；切到下一视频后滑杆与画面均恢复默认；预设“鲜艳”可一键应用且重置能清除。
- 铺满裁剪模式下画面填满舞台无黑边且不拉伸变形（裁剪边缘）；16:9 在 4:3 视频上拉伸到 16:9（按用户选择覆盖比例）；旋转 90° 后画面方向正确且适应尺寸重新计算。
- 移动手势：双击左/右区域精确跳 ±10s；横滑时画面跟随/OSD 显示目标时间，松手后跳转误差 < 0.5s；左侧竖滑 0→100% 亮度遮罩变化线性；右侧竖滑音量变化与底栏/系统音量一致；锁定后所有手势无效仅解锁有效；在控制按钮上滑动不会触发手势。
- 多音轨/字幕切换：切到第二音轨声音改变；切到外挂字幕显示；关闭字幕生效；延迟 +0.5s 字幕出现时间顺延 0.5s（M0 核对方向：正值=字幕延后）。
- 截图：文件生成且内容为当前画面（非黑屏）；连续两次截图文件名不覆盖；桌面“打开所在位置”打开包含该文件的资源管理器；Android 相册能看到截图。
- 打开无音轨视频正常；打开纯音频文件配置为视频入口时自动转到音频页（或按音频页显示），不出现黑屏空白。

## 二、技术设计

### 2.1 页面与组件拆分

```
features/video_player/
├── video_stage.dart            # 桌面 /now-playing 的视频舞台（含全屏切换）
├── video_player_page.dart      # 移动顶层全屏页（视频+手势+控制层）
├── video_controls_overlay.dart # 移动/桌面全屏共享覆盖控制层（由 VideoControlsConfig 控制显示项）
├── video_gesture_layer.dart    # 移动手势识别（seek/亮度/音量/缩放/双击/单击）
├── video_osd.dart              # 左上信息 OSD / 右上倍速 OSD / 手势 OSD
├── video_adjustments.dart      # VideoEnhancementController + VideoAdjustment（不可变模型）
├── video_adjust_panel.dart     # 画面调整 BottomSheet（移动）/ 侧滑面板（桌面）
├── track_menu.dart             # 音轨/字幕轨菜单（桌面 SuonaMenu / 移动 BottomSheet）
├── subtitle_style_sheet.dart   # 字幕样式设置（复用设置页控件）
├── subtitle_finder.dart        # 纯函数：同目录字幕自动发现
└── screenshot_controller.dart  # 截图编排（后端截图 → Saver → 提示）
```

- 视频画面由 `media_kit_video` 的 `Video(controller: videoController, controls: NoVideoControls, fit: BoxFit.contain)` 渲染，**不使用**其自带控制条（需要与设计系统一致、与共享底栏一致）。
- `videoController` 由 `PlaybackBackend.ensureVideoController()` 提供；`Video` 放在 `ClipRect` + `Center` 中；移动捏合缩放用 `Transform.scale(scale: pinchZoom)` 包住画面层（不改 mpv 参数，控制层与 OSD 不缩放）。桌面不提供捏合，但菜单保留缩放重置入口（仅当 zoom≠1 时）。
- `VideoEnhancementController`（`AutoDisposeNotifier`，按当前媒体 id 监听重置）：

```dart
class VideoAdjustment {
  final double brightness, contrast, saturation, gamma; // -100..100
  final double hue;                                     // -180..180
  final int rotationQuarter;                            // 0..3 → 0/90/180/270
  final AspectMode aspect;                              // fit | crop | ratio16x9 | ratio4x3
  final double zoom;                                    // 1.0..3.0（仅移动）
  final double subtitleDelay, audioDelay;               // -5..+5 秒
}
```

- 任何字段变化 → `PlaybackBackend.setProperty(...)`（16ms 节流合并）；`reset()` 写回默认值并重置对应 mpv 属性；监听 `PlaybackState.current?.id` 变化与 status∈{stopped, idle} → 自动 `reset()`（静默，不发多个 setProperty）。

### 2.2 mpv 属性映射表（M0 核对属性名与取值）

| 功能 | UI 范围 / 默认 | mpv 属性 | 值映射 | 备注 |
| --- | --- | --- | --- | --- |
| 亮度 | -100…100 / 0 | `brightness` | 原值 | |
| 对比度 | -100…100 / 0 | `contrast` | 原值 | |
| 饱和度 | -100…100 / 0 | `saturation` | 原值（-100 为灰度） | |
| 伽马 | -100…100 / 0 | `gamma` | 原值 | |
| 色相 | -180…180 / 0 | `hue` | 原值 | |
| 旋转 | 0/90/180/270 | `video-rotate` | 度数 | 重置 0 |
| 铺满 | fit/crop | `panscan` | fit=0, crop=1 | 配合 aspect auto |
| 比例覆盖 | auto / 16:9 / 4:3 | `video-aspect-override` | `-1` / `16:9` / `4:3` | fit/crop 使用 auto |
| 字幕延迟 | -5…+5 s / 0 | `sub-delay` | 秒字符串 | 正值字幕延后（M0 实测确认方向） |
| 音频延迟 | -5…+5 s / 0 | `audio-delay` | 秒字符串 | 正值音频延后 |
| 倍速 | 0.25…4.0 / 1.0 | `speed`（经 `Player.setRate`） | 值 | 音调校正开启 |
| 捏合缩放 | 1.0…3.0 / 1.0 | —（UI `Transform.scale`） | — | 仅移动 |
| 硬件解码 | auto / off | 重建 `VideoController` 的 `enableHardwareAcceleration` | bool | 下次打开视频生效 |

- 调用方式：优先 `NativePlayer.setProperty(name, value)`（FFI），失败记录日志并尝试 media_kit 高层 setter；M0 验证 `NativePlayer` 访问路径（`player.platform is NativePlayer`）可用。
- 预设（P1）映射：原画=全 0；鲜艳 saturation +25、contrast +12、brightness +4；柔和 contrast −12、saturation −8、gamma +8；黑白 saturation −100、contrast +10；暖色 hue +12、saturation +8、brightness +3；冷色 hue −12、saturation +5。预设应用后滑杆值同步为预设数值，可继续微调。

### 2.3 桌面舞台与全屏

- `VideoStage`（在 Shell 内容区）：`Stack`：
  1. 背景黑 `Container(color: Colors.black)`；
  2. `Center(Video(...))` 按当前比例/旋转/素材尺寸显示（fit/crop 由 mpv 输出到固定纹理；`Video` 默认 `fit: BoxFit.contain`）；
  3. 左上 `OsdLayer`（只在 OSD 激活时淡入）；
  4. 加载中/缓冲中覆盖层（居中小圆形进度，不出控制层）；
  5. 鼠标手势层：单击播放/暂停、双击切换全屏、右键弹出 `VideoContextMenu`（复用 `SuonaMenu` 项定义）、监听鼠标移动重置控制层计时并显示全屏控制层；
  6. 全屏模式：由 `stageFullscreenProvider` 控制，`window_manager.setFullScreen(true)`；桌面 Shell 监听该状态，全屏时隐藏 TitleBar/SidePanel/PlayerBar，内容区占满整窗；`VideoControlsOverlay` 浮在底部（深色渐变 scrim + 进度条 + 播放/暂停/上一首/下一首/时间/音量/倍速/字幕/音轨/画面/比例/截图/退出全屏）；鼠标 3 秒无移动 → 控制层与光标隐藏（`MouseRegion` + `SystemMouseCursors.none` 覆盖层）。
- 非全屏模式不显示覆盖控制层，使用全局底部 `PlayerBar`；视频专属按钮通过 `PlayerBar` 的 `videoActions` 插槽显示（画面、字幕、音轨、比例、截图、全屏）。桌面音频页不显示这些按钮。
- 进入 `/now-playing` 时若当前为视频自动调用 `ensureVideoController()`（若尚未创建）并绑定 `Video`；音频页不构建 `Video`。
- 切换视频文件时只改 `Player.open` 与重置调整，不重建 `Video` widget/Controller（除非 hwAccel 设置变化或 controller 为空）。

### 2.4 移动视频页与手势

**层级**：`PopScope` 页面 → `SystemChrome` 沉浸 → 黑底 `Stack`：
1. 视频渲染层（带 pinch zoom `Transform.scale`）；
2. 亮度遮罩层（`IgnorePointer` 黑色 `Opacity(1 - brightness)`，锁定时不显示）；
3. 手势层（`GestureDetector`，`behavior: HitTestBehavior.opaque`，锁定状态由 `_GestureLockController` 控制）；
4. OSD 层；
5. 控制层（`VideoControlsOverlay`，`AnimatedOpacity` + `IgnorePointer`）；
6. 锁定态的独立解锁按钮（右侧中部小锁图标）。

**手势识别（单一 `GestureDetector`，避免多识别器冲突）**：

```dart
onTapUp: toggleControls; onDoubleTapDown: record position; onDoubleTap: seek ±10s by zone;
onScaleStart/Update/End:
  details.pointerCount >= 2 → pinchZoom (record startZoom; newZoom = clamp(startZoom * details.scale, 1, 3))
  pointerCount == 1:
     lock 或控制层可见?（控制层按钮有自己命中区，不会到这里）:
     dx/dy 累计；若 |dx| > k && |dx| > |dy| → seekMode；若 |dy| > k && |dy| > |dx| → zone(left half: brightness, right half: volume)
     seekMode: target = startPos + dx / width * seekWindow; seekWindow = clamp(duration*0.5, 60s, 600s);
              节流 100ms 调用 backend.seek(target)（实时画面跟随）；更新 OSD `target / duration (xx%)  (+/-Ns)`；松手（onScaleEnd）做最终 seek 并启动隐藏计时。
     vertical: brightness = clamp(startBrightness - dy / (height*0.6), 0, 1)；volume = clamp(startVolume - dy / (height*0.6) * 100, 0, 100)；更新 OSD（亮度/音量百分比 + 图标）；松手结束。
```

- 手势判定阈值 `k = 8 logical px`；双击与单击区分用 `onTapUp` 延迟 250ms 等待双击判定（或使用 `onTap` 与 `onDoubleTap` 共存由 Flutter 处理；实现时以不产生双触发为准，M0 验证）。
- 拖动中暂停自动隐藏计时器；松手重置 3 秒计时。
- 亮度为会话级 UI 遮罩 0–100%（初始 1.0=无遮罩，对应 100%）；不改系统亮度（不申请权限）。若 M0 希望用窗口级亮度可在后续替换实现，模型不变。
- 旋转：`SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])`（锁横屏）/ `[portraitUp]`（锁竖屏）/ `[]`（跟随系统）；进入页面默认若 `video.autoLandscape=true` 且当前非横屏 → 允许横屏并尝试切到 `landscapeLeft`？设计：进入全屏时调用 `setPreferredOrientations([landscapeLeft, landscapeRight])`（自动横屏开），返回时恢复 `[portraitUp]`（应用其他页面竖屏）；设置关时保持跟随系统。全屏页顶栏/控制层按横屏布局（矮高度场景下控件压缩，见下）。
- 控制层布局：`LayoutBuilder` — 高度 < 420（横屏手机）时：顶部栏紧凑（高 44 + 状态栏避开），底部控制层两行（进度行 + 按钮行），画面调整/字幕用 BottomSheet；竖屏时可用三行。安全区：使用 `SafeArea` 的左右/底部 insets 防止挖孔遮挡（横屏左右刘海）。
- 屏幕常亮：`WakelockPlus.enable()` in `initState` 或播放状态变 playing；pause/后台/dispose 时 `disable()`。
- 后台自动暂停由 `PlaybackService` 统一处理（模块 03）；页面 `didChangeAppLifecycleState` 只负责释放 wakelock 与隐藏控制层计时。

### 2.5 OSD

```dart
class OsdMessage { final String? title; final String? subtitle; final Duration ttl; }
```

- `VideoOsdController`（per-page `ValueNotifier<OsdMessage?>` + `Timer`）：`showSeek(width,height,fitRatio,target,duration)`、`showRate(rate)`、`showJump(±10s, target)`、`showVolume(%)`、`showBrightness(%)`。
- 左上 OSD 样式：黑色 55% 圆角 8 内边距 10×12，第一行 `1920×1080 (100%)` 13/500，第二行 `02:00 (26%)` 13；移动字号略小（12）。倍速 OSD 右上同风格 `1.5×`。
- 显示时间 1.2s（进度拖动期间持续显示并在松手后 1.2s 隐藏）。

### 2.6 字幕与音轨

- 自动发现（桌面）：`SubtitleFinder.siblingsFor(videoPath, List<DirEntry>)`：取视频 basename `b`；候选文件扩展名 ∈ {srt, ass, ssa, vtt} 且文件名（无扩展）满足 `lower == lower(b)` 或 `lower.startsWith(lower(b) + '.')`；排序：完全同名优先，其次 `.*.zh*`/`.*.chs*` 中文标记优先（P1 可配语言偏好），其余按名称。结果在 `_openCurrent` 成功后异步附加（不阻塞播放），默认选中第一条（仅当用户未在该媒体会话中手动选择过字幕）。
- 手动加载：`file_selector`（桌面）/`file_picker`（移动）过滤字幕扩展名；`backend.addExternalSubtitle(uri, title: fileName)` → 后端重新查询 tracks 并通过媒体轨道选择器选中新字幕；失败提示。
- 字幕渲染：`Video(subtitleViewConfiguration: SubtitleViewConfiguration(style: TextStyle(fontSize: map(size), color: map(color), fontWeight: FontWeight.w600, backgroundColor: bgOn ? Colors.black.withOpacity(0.45) : Colors.transparent, shadows: outlineOn ? [Shadow(offset: Offset(0, 1), blurRadius: 2, color: Colors.black), Shadow(...)] : null), textAlign: TextAlign.center, padding: EdgeInsets.fromLTRB(24, 0, 24, bottomSafe + 24)))`。字号映射：小=16/中=22/大=30（移动竖屏可略小，以设计走查为准）；颜色白/黄(#FFE066)/绿(#7CFC9A)。
- 音轨/字幕选择调用 `PlaybackBackend.setAudioTrack/setSubtitleTrack`；轨 `id` 变化（换片）时 UI 从 `PlaybackState.tracks` 重新读取；`selected*TrackId` 由后端 `tracks`/`track` 流同步；外部字幕条目使用 `TrackInfo(id:'ext:$index', title: fileName)` 并映射到后端的 `SubtitleTrack`。
- 延迟：由 `VideoEnhancementController.subtitleDelay/audioDelay` → 属性映射；换片重置为 0。方向在 M0 用测试字幕实际确认并在代码注释写明。

### 2.7 截图

```
ScreenshotController.capture():
  if (!state.hasVideo || !state.isReady) → toast('当前画面不可截图')
  busy = true
  bytes = await backend.screenshot(format: settings.video.screenshotFormat)  // 'image/png'|'image/jpeg'
  if bytes == null → toast('截图失败，请稍后重试')
  name = sanitize('{videoTitle}_{yyyyMMdd_HHmmss}') + ext
  result = await ScreenshotSaver.save(bytes, name, format)  // 平台实现：桌面写目录；Android MediaStore
  toast('截图已保存' + 位置, action: 桌面 '打开位置')
  catch e → toast('保存失败：${humanize(e)}')
  finally busy = false
```

- 平台实现：
  - 桌面：`ScreenshotSaverDesktop` 用 `video.screenshotDir`（默认 `getApplicationDocumentsDirectory` 不合适 → 用 Windows `KnownFolder` 图片目录 + `/Suona/Screenshots`，通过 path_provider `getDownloadsDirectory` 不适用；M0 选定 `path_provider_windows` 或 `win32` KnownFolder API，或 `platform` 默认 `%USERPROFILE%\Pictures\Suona\Screenshots`；提供目录选择器修改）。写入前 `create(recursive:true)`；同名文件存在时追加 `_1`、`_2`。
  - Android：Kotlin 通道 `suona/media_store.saveImage(displayName, mimeType, bytes)` → `MediaStore.Images.Media.EXTERNAL_CONTENT_URI` insert（`RELATIVE_PATH=Pictures/Suona/Screenshots`, `IS_PENDING=1` → 写流 → 清 pending）；返回 uri；Android 10+ 无需存储写权限；minSdk 24–28 需要 `WRITE_EXTERNAL_STORAGE`（仅 API≤28 时申请，或统一用 MediaStore 兼容路径，M0 验证 API 24–28 行为）。
- 桌面“打开位置”：`explorer /select,"<path>"`（Windows）。

### 2.8 测试点

- 单测：`SubtitleFinder` 命名匹配与排序；`VideoAdjustment` 预设与范围 clamp；属性值格式化（百分比、OSD 文案、时间取整）；`ScreenshotController` 文件名冲突处理。
- Widget：`VideoControlsOverlay` 在 640×360 / 800×360 / 360×640 无溢出、按钮禁用状态；`VideoAdjustPanel` 滑杆写入控制器并触发 setProperty（mock backend）。
- 手动/集成：全屏进出与鼠标隐藏；双击/手势矩阵；画面属性逐项生效与切歌重置；外挂字幕自动发现与手动加载；截图存盘/相册；hwaccel 开关重开生效；连续拖动 30 次无卡死/状态错乱。
