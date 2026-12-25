# 模块 04 · 音频播放

> 负责：音频全屏播放页（桌面/移动）、封面与歌词区、移动迷你条的内容规范、Android 后台播放/通知卡片/锁屏/耳机按键/音频焦点。  
> 播放状态与队列逻辑在模块 03；迷你条/底栏布局在模块 01；本文只定义音频相关的界面与系统会话。

## 一、技术需求

### 1.1 用户故事
- 我在手机上点开一首歌/一段课程音频，能看到标题、艺术家/专辑（或“未知艺术家 - 未知专辑”式回退）、大封面或占位，有歌词就滚动显示，没有就简单写“暂无歌词”。
- 我锁屏后它继续放；通知栏和锁屏卡片能暂停/继续/上一首/下一首；我戴耳机双击/三击能控制。
- 我回到 App，底部迷你条显示当前曲目，点一下回到全屏页。
- 在 PC 上我不需要打开大页面也能在底栏控制；想专注听时可以进音频页看封面和歌词。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-AUD-01 | 移动全屏音频页：背景（浅色=白色/极淡封面氛围，深色=bg）；顶部返回按钮 + 可选“更多”；封面区（圆角 16，内嵌封面或占位图标；无封面用品牌渐变/类型占位）；标题（最多两行）、艺术家与专辑（缺失显示“未知艺术家/未知专辑”或仅文件名） | — | ✅ | P0 |
| FR-AUD-02 | 歌词区：占据封面下方中下区域，居中/左对齐滚动；无歌词时居中显示“暂无歌词”（参考 OPlayer）；有歌词时当前行高亮（accent、加粗），其余 textSecondary；用户手动滚动后 3 秒内不强制跟随，松手后恢复/提供“回到当前行” | ✅ | ✅ | P0（嵌入式 P1） |
| FR-AUD-03 | 移动底部控制（两行，参考 OPlayer）：功能行 = 随机、循环模式、倍速、定时（P1，置灰/隐藏到更多）、更多；进度行 = 当前时间、滑杆、总时长（等宽数字，拖动时时间随手指变化）；主控行 = 上一首、快退 N 秒、播放/暂停大圆（64dp）、快进 N 秒、下一首；全部命中区 ≥48dp | — | ✅ | P0 |
| FR-AUD-04 | 桌面音频页（`/now-playing` 且当前为音频）：左侧大封面（最大 360，随窗口缩小自适应）/右侧标题+艺术家/专辑+歌词滚动区+操作提示；或上下布局（小窗口）；背景 bg 纯色或极弱渐变；右侧面板/底栏保持 | ✅ | — | P0 |
| FR-AUD-05 | 快退/快进步长跟随设置 `playback.seekStepSeconds`（默认 10s，可选 5/10/15/30）；点击按钮即 seek ±N 并显示短暂 OSD（可选）；到边界 clamp | ✅ | ✅ | P0 |
| FR-AUD-06 | 倍速按钮打开选择（0.5/0.75/1.0/1.25/1.5/2.0 + 自定义 0.25–4.0），当前值高亮；变速保持音调；切换媒体类型或重启回到 1.0（规则见模块 03 FR-PB-12） | ✅ | ✅ | P0 |
| FR-AUD-07 | 循环/随机按钮循环切换 5 种播放模式（与模块 03 同一状态）：图标与 tooltip/文案明确当前模式；长按或点击展开菜单直接选择（P1 展开菜单，P0 单击切换 + tooltip/提示） | ✅ | ✅ | P0 |
| FR-AUD-08 | 移动迷你条内容由模块 01 定义；音频/视频通用。迷你条不展示歌词 | — | ✅ | P0 |
| FR-AUD-09 | 嵌入式歌词解析（P1）：从音频标签读取 LRC（USLT/SYLT 或同名 `.lrc` 文件）→ 按时间戳逐行滚动；支持 `[mm:ss.xx]`、多时间戳行、`[offset:]`；仅纯文本歌词无时间戳时静态显示 | ✅ | ✅ | P1 |
| FR-AUD-10 | 音频 Android 后台播放：切后台/锁屏继续；前台服务保活；通知卡片显示封面、标题、艺术家、进度，按钮 播放/暂停、上一首、下一首、关闭（stop）；点击通知回到 App 播放页；Android 13+ 首次播放前请求 POST_NOTIFICATIONS 权限（拒绝仍可播放，仅无通知） | — | ✅ | P0 |
| FR-AUD-11 | 锁屏/系统媒体控件：专辑封面、标题、艺术家、进度、播放/暂停/切歌可操作，与 App 状态双向同步 | — | ✅ | P0 |
| FR-AUD-12 | 耳机/蓝牙媒体按键：播放/暂停、上一首、下一首映射到同一服务；有线/蓝牙断开自动暂停 | — | ✅ | P0 |
| FR-AUD-13 | 音频焦点：来电/其他媒体永久抢占 → 暂停；短暂提示音 → 按系统配置压低或暂停后恢复；播放开始前按 music 场景配置 AudioSession | — | ✅ | P0 |
| FR-AUD-14 | 视频不在后台继续（模块 03 FR-PB-19）；当前为视频时不应残留音频通知卡片 | — | ✅ | P0 |
| FR-AUD-15 | 定时停止入口（P1）：功能行/更多菜单内；激活后显示剩余时间；到点暂停（默认）或停止；退出全屏页仍计时 | ✅ | ✅ | P1 |
| FR-AUD-16 | AB 复读（P1）：入口在更多菜单/功能行；设置 A、B，循环区间显示 accent 标记在进度条上，显示“A-B 循环”胶囊按钮；到 B 自动回 A；再点清除 | ✅ | ✅ | P1 |
| FR-AUD-17 | 歌词获取不做联网；不做桌面歌词浮窗；不做音频可视特效 | — | — | 不做 |

### 1.3 验收标准
- 播放无封面音频：封面区显示占位（无破图/不空白崩）；标题/艺术家/专辑缺失时按回退文案显示；拖进度条时间实时变化、松手后 300ms 内跳转。
- 无歌词文件：歌词区居中显示“暂无歌词”；LRC 文件（P1）：播放到对应时间行高亮并滚动到视野中部，拖动进度后同步更新。
- Android：锁屏 30 分钟仍播放；通知卡片按钮与实际状态一致；在 App 内暂停，通知同步为暂停；通知点关闭后播放停止、通知消失、迷你条隐藏/显示当前已停止？——停止后保留当前媒体但迷你条显示播放按钮，状态 stopped。
- Android 13 首次播放弹出通知权限请求；拒绝后仍可播放但无通知（设置/存储页可再次引导）。
- 快退/快进 10 秒在 00:03 与结尾前边界正确 clamp；倍速切换音调正常；循环/随机图标随模块 03 状态更新。
- 当前为视频时切到桌面/后台，Android 不出现音频通知；视频暂停。

## 二、技术设计

### 2.1 界面结构

**移动全屏音频页（`AudioPlayerPage`）**

```
Column
├─ SafeArea top: TransparentAppBar (back, spacer, overflow "更多")
├─ Expanded(flex 42):  ArtworkCard (AspectRatio 1, max 300, Hero 'artwork')
├─ TitleBlock: 标题（Title 20/600, 2行省略, 居中）、艺术家 - 专辑（14, secondary, 居中）
├─ Expanded(flex 58): LyricsView（无时间戳歌词/“暂无歌词”）
├─ TransportSection:
│   Row(随机图标, 循环模式图标, 倍速文字按钮, 定时(若启用/P1), 更多)  // 48dp 命中区
│   Row(当前时间, Expanded Slider(带 buffered), 总时长)
│   Row(上一首, 快退N秒, PlayPauseBig(64), 快进N秒, 下一首)
└─ SafeArea bottom
```

- 布局自适应：屏幕高度 < 640 时封面区缩小至 32% 或隐藏封面改为顶栏小图（首版：封面区高度用 `Expanded(flex: 34)` vs 歌词 `flex: 66`；小屏通过 `LayoutBuilder` 将封面限制为 `min(width*0.58, 220)`）。横屏：左右分栏（左封面+标题，右歌词+控制）。
- 背景：浅色 `surface`；可选极淡封面氛围图（模糊 60、透明度 0.10，P1），首版纯色即可。
- 状态订阅：`ref.watch(playbackServiceProvider.select(...))` 或拆分小组件，进度只重建时间/滑杆/歌词高亮。
- 拖动进度时使用本地 `_dragValue`，不跟随外部 position；松手调用 `seek`。
- 进度条带 A/B 标记（P1）与 buffered 段；无 duration 时禁用拖动。
- 播放/暂停主按钮：状态 loading/buffering 显示 24dp 环形进度；error 显示重试图标并点击重开；completed 显示重播（seek 0 + play）。

**桌面音频页（`AudioStage`）**

- `LayoutBuilder`：宽 ≥ 900 → 居中 `Row[Artwork(320) + 48 gap + Expanded(Column[Title, Artist·Album, LyricsView, shortcuts hint])]`，整体最大宽 980；宽 < 900 → 上下布局（封面 200，歌词区固定高度可滚动）。
- 底色 `bg`，封面圆角 16 + 轻阴影；歌词与移动共用 `LyricsView`。
- 不重复放置播放控制（底栏已有）；页面可加“在文件夹中显示”等次要操作（P1）。

### 2.2 元数据与封面解析

- 当前音频的显示信息来自 `MediaItem`（title、artist、album、artworkPath）；缺失字段：`artist ?? '未知艺术家'`、`album ?? '未知专辑'`。
- 封面来源优先级（`ArtworkService.resolve(item)`）：
  1. 同目录 `cover.jpg/jpeg/png/webp`、`folder.jpg`、`front.jpg`、`album.jpg`（桌面缓存目录扫描结果；Android 由 MediaStore `album_id` 对应专辑封面或媒体自身 artwork，M0 确认可用字段/接口）；
  2. 内嵌封面（`metadata_god` 读取 `picture`，P1 若桌面未集成则跳过）；
  3. 占位：`surfaceVariant` 底 + 品牌音符/唢呐 glyph（根据主题明暗）。
- 封面文件缓存到 `thumbs/artwork/<mediaKey>.jpg`，避免每次解码原始大图；加载失败静默回退占位。
- 歌词解析（P1）：`LyricsParser.parse(String content)` → `List<LyricLine(time: Duration?, text)>`：
  - LRC：识别 `[mm:ss.xx]` / `[mm:ss.xxx]` / `[mm:ss]`，一行多时间戳展开为多行；读取 `[offset:ms]`（正值提前/负值延后，按 LRC 惯例：显示时间 = 时间戳 − offset，单测锁定）；忽略 `[ti:][ar:][al:]` 元数据标签。
  - 文件来源：同名 `.lrc`（桌面同目录；Android 同目录不可枚举，优先标签内嵌，P1）；标签内嵌 LRC 经 `MetadataService` 读取。
  - 时间定位：当前行 = 最后一个 `time <= position` 的行；`LyricsView` 用 `ScrollablePositionedList` 或 `ScrollController` 计算偏移动画滚动 250ms；用户拖动后 3 秒内暂停自动滚动，再次播放/拖动进度后恢复。
  - 无时间戳文本按行静态居中显示。

### 2.3 Android 后台播放（audio_service 适配）

```dart
class SuonaAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final PlaybackService playback;
  final ArtworkResolver artwork;

  SuonaAudioHandler(this.playback) {
    // 1) 订阅 PlaybackService 状态 → 映射 mediaItem / queue / playbackState
    // 2) 实现回调 → 调 playback.play()/pause()/seek()/next()/previous()/stop()
  }
  @override Future<void> play() => playback.play();
  @override Future<void> pause() => playback.pause();
  @override Future<void> skipToNext() => playback.next();
  @override Future<void> skipToPrevious() => playback.previous();
  @override Future<void> seek(Duration position) => playback.seek(position);
  @override Future<void> stop() => playback.stop();
}
```

- 启动（bootstrap 第 4 步，`PlaybackService` 构造完成后）：`AudioService.init(builder: () => SuonaAudioHandler(playback, artworkResolver), config: AudioServiceConfig(androidNotificationChannelId: 'com.suona.player.audio', androidNotificationChannelName: '音频播放', androidNotificationOngoing: false, androidStopForegroundOnPause: false, ...))`。`androidStopForegroundOnPause: false` 保证暂停后通知仍可恢复且 Android 12+ 后台恢复不抛 `ForegroundServiceStartNotAllowedException`（见 audio_service 文档）；用户点通知“关闭/stop”才停止服务。`MediaKit.ensureInitialized()` 必须先于 `AudioService.init`（bootstrap 第 1 步）。
- 状态映射：

| PlaybackService | audio_service `PlaybackState` |
| --- | --- |
| current 为音频且 status ∈ {loading, ready, buffering, playing, paused, stopped, completed} | `processingState`: loading/buffering/ready；`playing`: status==playing；`completed`: 仅当自然播完且不会自动切歌时置 completed，其余保持 ready |
| `controls` | `[skipToPrevious, play/pause 或重播, skipToNext, stop]`；`androidCompactActionIndices` 选中间三项 |
| `systemActions` | `{seek}`（通知/锁屏可拖动进度，Android 10+） |
| `queue` / `queueIndex` | 仅当当前队列来源为音频集合时填充音频条目；混合队列时只保留当前项（简化：音视频混合队列在会话中只暴露当前音频单条，切到下一首由服务回调控制；M0 验证 audio_service 对 queueIndex 的约束，必要时用 `ConcatenatingAudioSource` 思路仅映射音频条目） |
| `mediaItem` | id=mediaKey；title、artist、album、duration、artUri=缓存封面文件（`file://`）或 `content://`；无封面不传 artUri |
| `speed` | rate |

- **只在当前媒体为非视频时激活会话**：切到视频/图片或队列为空时向 handler 发送 idle/stop 状态并清空 mediaItem（清除通知）。音频切回前台不重建播放器。
- **UI 同步**：App 前台时 UI 直接订阅 `PlaybackService`（不依赖 audio_service 流）；audio_service 只负责系统侧镜像与外部控制入口。
- **音频焦点**（`audio_session`）：启动时 `session.configure(AudioSessionConfiguration.music())`；监听 `interruptionEventStream`（duck → 降音量或忽略；pause → playback.pause；若需恢复由 `audio_session` 事件类型决定，首版默认不自动恢复）与 `becomingNoisyEventStream`（→ pause）。每次开始播放前 `session.setActive(true)`（失败则提示或保持暂停）。
- **通知权限**：Android 13+ 在首次开始音频播放前请求 `POST_NOTIFICATIONS`；拒绝时仍开始播放（前台服务仍可运行但通知不可见，系统可能限制可见性/后台；在设置页提供“通知权限未开启”提示与跳转系统设置）。
- **前台服务声明**（Manifest，见模块 10）：`AudioService` 服务、`MediaButtonReceiver`、`FOREGROUND_SERVICE_MEDIA_PLAYBACK`、`WAKE_LOCK`、`POST_NOTIFICATIONS` 等；MainActivity 继承 `AudioServiceActivity` 以共享引擎（或自写 provideFlutterEngine，M0 选定）。
- **返回根页面不杀进程**：通过 `moveTaskToBack`（或 Activity finish 但服务存活；M0 真机验证后台 30 分钟不被系统回收；必要时引导关闭电池优化，不强制）。依赖 `audio_service` 共享 FlutterEngine 的机制使 Dart 播放逻辑继续运行。

### 2.4 音频控制状态与图标规范

- 播放模式图标与文案：`single` → `repeat_one` 带“单个播放”（或 `arrow_forward` 单曲？为避免与单曲循环混淆：单个播放用 `play_arrow`+角标/`filter_1`，单个循环用 `repeat_one`；更清晰方案：统一 `repeat` 系列图标 + 顶部/长按提示文案）；建议实现：
  | 模式 | 图标（Material Symbols） | 文案 |
  | --- | --- | --- |
  | single | `repeat`（未激活样式）+ 小“1”/`looks_one` 叠加？ | 单个播放 |
  | singleLoop | `repeat_one`（accent） | 单个循环 |
  | sequential | `repeat`（textSecondary，无斜线）| 顺序播放 |
  | sequentialLoop | `repeat`（accent） | 顺序循环 |
  | shuffle | `shuffle`（accent） | 随机播放 |
  为避免“顺序播放”和“单个播放/单个循环”的图标歧义，实际实现用图标 + 点击后显示 1.5s 胶囊提示文案（如“顺序循环”），并在桌面 hover tooltip 中显示。图标资源集中 `PlayModeIcon` 组件维护。
- 快退/快进按钮标签显示当前步长（如 `10` 放在 icon 下方小字或使用 `replay_10`/`forward_10` 图标集按 5/10/15/30 切换）。
- AB 复读（P1）：`ABRepeatState { Duration? a, Duration? b }` 保存在 `PlaybackService` 会话中；`position` 更新时若 a/b 均设置且 position ≥ b → `seek(a)`；设置 A 时若 position ≥ 现有 B 则清空 B；UI 进度条上用两个细竖线标出 A/B。
- 定时停止（P1）：`SleepTimerController`（Riverpod）保存 deadline 与动作（pause/stop）；使用单一 `Timer` 到点调用；UI 在音频页功能行和桌面“播放”菜单展示剩余（分钟取整），可取消。

### 2.5 测试点

- Widget：`AudioPlayerPage` 在 360×640、412×915、横屏 800×400 无溢出；无封面/无歌词/无时长（duration 0）状态正常；拖动进度后松手调用 seek 一次。
- 单测：`LyricsParser`（多时间戳、offset、毫秒位数、元数据行、空内容）；`A/B Repeat` 触发条件；模式图标映射。
- 集成（Android 真机，M0 起）：后台 30 分钟播放、锁屏控制、通知按钮、耳机拔出、来电中断、切到视频通知消失、Android 13 通知权限拒绝路径。
