# 模块 03 · 播放核心（引擎、队列、模式、续播）

> 负责：唯一播放实例的生命周期、libmpv 能力封装、队列与 5 种播放模式、续播/进度/历史写入、音轨/字幕/画面属性透传、错误恢复、后台会话挂接点。  
> 不负责：各播放页 UI（模块 04/05）、播放列表业务（模块 08）、通知实现（模块 10）。

## 一、技术需求

### 1.1 用户故事
- 我双击一个视频/音频，它立刻开始播放；拖入一个文件夹，整个文件夹按顺序排进队列，右上/右侧能看到接下来是什么。
- 我听完一首，希望按我选的方式继续：单曲循环、顺序往下、列表循环或随机；随机时“上一首”能回到刚才那首。
- 我上次看到 02:00 关掉了，下次点开同一个视频能接着看，并且可以一键从头来。
- 我播到坏文件或拔掉的 SD 卡里的文件时，Suona 提示一下并自动跳下一个，而不是卡住或崩溃。
- 我在手机锁屏后音频还在放，通知栏能暂停/切歌；来电或拔耳机时自动停。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-PB-01 | 支持本地音频/视频播放（格式见 00-product 6.3 与模块 02）；未知/损坏文件报错不崩溃 | ✅ | ✅ | P0 |
| FR-PB-02 | 基本控制：播放、暂停、停止、上一首、下一首、跳转（seek）、音量（0–100）、静音；状态变化实时反映到全部界面 | ✅ | ✅ | P0 |
| FR-PB-03 | 状态：idle、loading、buffering、ready、playing、paused、stopped、completed、error；UI 可区分并正确展示 | ✅ | ✅ | P0 |
| FR-PB-04 | 队列：替换队列（从文件/文件夹/列表播放）、追加、移除、清空、拖动重排；队列持久化，重启后恢复（暂停状态） | ✅ | ✅ | P0 |
| FR-PB-05 | 5 种播放模式：单个播放、单个循环、顺序播放、顺序循环（默认）、随机播放；可随时切换且不打断当前播放 | ✅ | ✅ | P0 |
| FR-PB-06 | 播完自动推进按模式执行；手动上一首/下一首始终可用；随机模式下有稳定的洗牌顺序与前进/后退游标 | ✅ | ✅ | P0 |
| FR-PB-07 | 对队列/列表/历史中的单条媒体直接“播放”：若媒体已在当前队列中则跳到该条且不重建队列；否则按来源重建（规则见设计） | ✅ | ✅ | P0 |
| FR-PB-08 | 续播：记录每个媒体最后位置；重开时位置在 (5s, duration−3s) 内且未完成 → 自动续播并显示“已从 mm:ss 继续 [从头播放]”；否则从头 | ✅ | ✅ | P0 |
| FR-PB-09 | 进度保存时机：播放中每 5 秒、暂停、切歌、退后台、退出；异常退出最多丢 5 秒 | ✅ | ✅ | P0 |
| FR-PB-10 | 播完（自然结束）标记完成并清空续播点；停止（用户点停止）清空该条续播点；从头播放清空续播点 | ✅ | ✅ | P0 |
| FR-PB-11 | 历史写入：媒体成功打开（确认可播放）后即更新该媒体的最近播放时间；打不开/被跳过的文件不写入历史；自然播完/自动切歌后旧条目状态为“已播完”；清空历史同时清空续播进度与完成标记 | ✅ | ✅ | P0 |
| FR-PB-12 | 倍速：范围 0.25×–4.0×，UI 预设 0.5/0.75/1.0/1.25/1.5/2.0（可输入/滑杆选其他）；变速保持音调；切换媒体类型（音频↔视频）重置为 1.0，同类型切歌保持；应用重启回到 1.0 | ✅ | ✅ | P0 |
| FR-PB-13 | 轨选择：列出当前媒体的视频轨/音频轨/字幕轨；默认自动选择；可切换（多音轨、多字幕）；可关闭字幕 | ✅ | ✅ | P0 |
| FR-PB-14 | 外挂字幕：桌面自动发现同目录同名 `.srt/.ass/.ssa/.vtt` 并加入字幕轨列表（优先加载与视频同名的第一条）；手动选择任意外挂字幕文件并立即生效；移动端支持手动选择（SAF/文件选择），无自动同目录发现 | ✅ | 部分 | P0 |
| FR-PB-15 | 画面属性透传：亮度、对比度、饱和度、伽马、色相、旋转、画面比例、缩放（panscan）、字幕/音频延迟、hwdec（详见模块 05 映射表）；换片或停止后恢复默认 | ✅ | ✅ | P0 |
| FR-PB-16 | 截图：返回当前视频帧 PNG（默认）或 JPEG 字节；音频或加载中返回空并提示 | ✅ | ✅ | P0 |
| FR-PB-17 | 错误恢复：打开超时 10 秒视为失败；加载/播放出错显示可读提示；`skipInvalid=true`（默认）时自动尝试下一条，连续失败达队列长度则停止并提示；不崩溃 | ✅ | ✅ | P0 |
| FR-PB-18 | 失效文件：打开时校验可读性/存在性（本地路径）；失败归入 FR-PB-17 | ✅ | ✅ | P0 |
| FR-PB-19 | 移动后台：当前为音频时切后台继续播放（前台服务+通知）；当前为视频时切后台自动暂停；回到前台不自动恢复播放 | — | ✅ | P0 |
| FR-PB-20 | 音频焦点（Android，音频模式）：永久丢失焦点（来电/其他播放器启动）暂停；短暂打断（通知音）压低或暂停后恢复（按系统音频焦点策略）；拔出耳机/蓝牙断开自动暂停 | — | ✅ | P0 |
| FR-PB-21 | 桌面最小化/托盘时音频与视频均继续播放；系统锁屏不影响 | ✅ | — | P0 |
| FR-PB-22 | 启动恢复：上次会话有队列且非空 → 恢复队列、当前条目、模式、位置，状态为暂停（不自动出声），底栏/迷你条显示 | ✅ | ✅ | P0 |
| FR-PB-23 | 停止语义：保持队列与当前条目，停止播放、位置归零、清除续播点；再次播放从 0 开始 | ✅ | ✅ | P0 |
| FR-PB-24 | 单实例播放：任意时刻只有一个播放引擎/一条播放流；切换视频/音频时先停旧后开新，旧的画面资源释放 | ✅ | ✅ | P0 |
| FR-PB-25 | 定时停止（P1）：15/30/45/60/90 分钟/自定义、到时暂停或停止；可选“播完当前条目再停” | ✅ | ✅ | P1 |
| FR-PB-26 | AB 复读（P1）：设置 A/B 点（B>A），区间循环；到 B 跳回 A；清除/重设；仅在音频或开启时有效 | ✅ | ✅ | P1 |
| FR-PB-27 | 睡眠定时与 AB 复读状态在 UI 明确显示，退出播放/换片后重置 | ✅ | ✅ | P1 |

### 1.3 验收标准
- 顺序循环模式下播最后一条后自动回到第一条并继续；顺序播放播完最后一条停止且状态为 completed；单个循环一直重复当前；单个播放播完停止；随机一轮内不重复且手动上一首能回到刚才条目。
- 播放某视频到 02:00 点“停止”，再点播放从 00:00 开始；播放到 02:00 退出应用重开，恢复队列 paused 在 02:00（不自动出声），点播放从 02:00 继续且提示可从头。
- 队列含 3 个文件，第 2 个损坏/已删除：自动跳到第 3 个并提示跳过；若全部失败则停在 error/completed 并提示。
- 语音/课程音频在 Android 锁屏后继续播放 ≥30 分钟；通知卡片播放/暂停/上一首/下一首与 App 状态一致；来电后暂停，拔耳机暂停。
- 1.5× 播放 10 分钟后切回 1.0× 音画同步无明显漂移；变速时音调不变成“花栗鼠”。
- 多音轨 MKV 切换日语音轨/中文字幕立即生效；外挂 SRT 拖入/选择后字幕显示。

## 二、技术设计

### 2.1 组件关系

```
                      ┌────────────────────────────┐
   UI (bar/player/…) ──► PlaybackService ◄──────────► MediaSessionAdapter (Android audio_service)
                      │  - PlaybackState (Single)   │      OS 控制 → service.onPlay()/onPause()/…
                      │  - QueueController          │
                      │  - ResumePolicy / Progress   │
                      └───────┬─────────────┬───────┘
                              │             │
                  PlaybackBackend      PlaybackProgressRepository
                  (MediaKitBackend)    (SQLite playback_progress)
                              │
                      media_kit Player + VideoController（懒创建）
```

- `PlaybackService` 是唯一对外门面（`Notifier<PlaybackState>` 或 `ChangeNotifier` 的 Riverpod 包装），所有 UI、通知、快捷键都调用它。
- `QueueController` 是纯 Dart 逻辑类（不依赖 Flutter）：持有 `QueueState`，提供 `replace/append/removeAt/move/clear/next/previous/setMode/...`，输出新 `QueueState`；洗牌和模式决策用可注入随机种子以便单测。

### 2.2 `PlaybackBackend` 接口与 media_kit 映射

```dart
class MediaSource { final String uri; final String? title; final String? mime; }
class TrackInfo { final String id, title, language; final bool selected; /* + type */ }

abstract interface class PlaybackBackend {
  Stream<BackendEvent> get events;
  Future<void> open(MediaSource source, {bool play = false});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);      // 0..100 → Player.setVolume
  Future<void> setRate(double rate);          // → Player.setRate（pitch correction 默认开）
  Future<void> setAudioTrack(String? id);    // null/auto
  Future<void> setSubtitleTrack(TrackInfo? track); // null=关闭
  Future<void> addExternalSubtitle(String uri, {String? title});
  Future<void> setProperty(String name, String value); // NativePlayer.setProperty / 封装方法（M0 核实）
  Future<void> resetPlaybackProperties();
  Future<Uint8List?> screenshot({String format = 'image/png'});
  Future<VideoController?> ensureVideoController({required bool hardwareAcceleration});
  Future<void> releaseVideoController();     // 切换硬件加速/无视频时
  Future<void> dispose();
  Future<Duration?> probeDuration(String uri); // 独立轻量探测，供元数据补全用
}
```

- 引擎初始化：`MediaKit.ensureInitialized()`（bootstrap）；`Player(configuration: PlayerConfiguration(title: 'Suona', pitch: true))`；`libmpv` 日志接入应用日志（仅 debug/诊断）。
- `open`：`player.open(Media(source.uri, httpHeaders: …), play: false)`；`Media` 对 `content://` 自动解析为 `fd://`（M0 验证）。
- 事件归一化（后端内把 media_kit 多条流合并为 `BackendEvent`）：
  `opened(duration, videoParams, tracks)`、`playing(bool)`、`position(Duration)`、`buffered(Duration)`、`completed`、`buffering(bool)`、`tracksChanged`、`error(message)`。
  `opened` 判定：收到首个 `duration > 0`（或视频参数可用）且 `loading` 结束；若 10 秒仍无 duration/出错 → 超时错误。
- 截图：`player.screenshot(format: 'image/png' | 'image/jpeg')` 返回 `Uint8List?`（该 API 已由 media_kit 提供，见 pub 文档）。
- 画面属性：优先使用 media_kit 的公开封装（`setBrightness/Contrast/Saturation/Gamma/Hue` 若版本提供）；未提供则通过 `NativePlayer.setProperty` 透传（M0 确认可用性）。属性名映射见模块 05 表。
- 硬件加速：`VideoControllerConfiguration(enableHardwareAcceleration: settings.video.hwAccel)`；改设置后释放重建 VideoController 并重开当前视频（保留位置与播放状态）。仅在当前媒体含视频时创建；音频播放不创建控制器。
- 释放：切换条目不需要重建 Player；`stop` 清空播放但保留实例；应用退出 `dispose()`。后端所有 `open` 调用串行化（内部 `synchronized` 锁 + 代次号）。

### 2.3 `PlaybackService` 状态与打开流程

```dart
class QueueEntry { final MediaItem item; final String? originPlaylistId; }

class QueueState {
  final List<QueueEntry> entries;
  final int currentIndex;        // -1 空队列
  final PlayMode mode;           // 默认 sequentialLoop
  final List<int>? shuffleOrder; // shuffle 时：entries 索引的排列
  final int? shuffleCursor;
  final String? sourceKind;      // files | folder | playlist | history | single
  final String? sourceId;        // playlistId 等
}

class PlaybackState {
  final QueueState queue;
  final MediaItem? current;      // == entries[currentIndex].item
  final PlaybackStatus status;
  final Duration position, duration, buffered;
  final double volume; final bool muted;
  final double rate;             // 0.25..4.0
  final bool hasVideo;           // 当前是否视频（按类型或实际视频轨）
  final String? errorMessage;
  final List<TrackInfo> audioTracks, subtitleTracks, videoTracks;
  final String? selectedAudioTrackId, selectedSubtitleTrackId, selectedVideoTrackId;
  final String? externalSubtitleTitle;
  final bool resumeAvailable;    // 本次打开是否发生了续播（用于提示）
  final Duration? resumeFrom;
}
```

**打开/切换条目（核心串行流程）**

```
Future<void> _openCurrent({required bool autoPlay, Offset? resumeOverride, bool auto = false}) async {
  final gen = ++_generation;             // 使旧请求的回调失效
  _cancelAutoAdvanceGuard();
  setState(status: loading, clear error, position: 0, duration: 0, buffered: 0);
  final entry = queue.entries[currentIndex];
  // 1. 续播目标
  final saved = await progressRepo.resumePositionFor(entry.item.id, knownDuration: entry.item.duration);
  final target = resumeOverride ?? ResumePolicy.targetPosition(saved, knownDuration: entry.item.duration);
  // 2. 打开（本地路径不存在等错误在此抛出）
  try {
    await backend.open(MediaSource(...), play: false) → 等待 opened 或 timeout(10s);
    if (gen != _generation) return;
    // 3. 打开成功后才写入历史（损坏/缺失文件不算“播放过”，保留原有进度）
    await progressRepo.touchPlayed(entry.item, playedAt: now);
    if (target != null) await backend.seek(target);
    if (autoPlay) await backend.play();
    setState(status: autoPlay ? playing : paused, resumeAvailable: target != null, resumeFrom: target);
    _startProgressTicker();             // 每 5 秒落盘
  } catch (e) {
    if (gen != _generation) return;
    setState(status: error, errorMessage: humanize(e));
    _handleFailure(auto: auto);
  }
}
```

- `playItem(item, {QueueSource? source})`：
  - 若 `item` 已在当前队列（按 `item.id` 匹配，忽略重复条目时取第一个/当前之后最近）：仅 `jumpTo(index)`；
  - 否则：`source == null` → 单条队列（single 来源），直接替换；`source` 为列表/文件夹/历史等 → 用 `source.items` 构建新队列并定位到 item 索引（见模块 08 各入口传入的 items 列表）。
  - 历史里点某条：以该条为单条队列播放（或“在该文件夹上下文中播放”由页面决定传入）。
- `playQueue(entries, {startIndex, mode, sourceKind, sourceId, autoPlay=true})`：替换队列 → `_openCurrent(autoPlay:true)`。
- 播放/暂停/停止/跳转：
  - `play()`：若 `status == completed || stopped || error` → 如果 error 则重开当前条目；若 completed/stopped → seek(0) 后播放；否则 `backend.play()` → playing。
  - `pause()` → `backend.pause()` → paused；保存进度。
  - `stop()` → `backend.stop()`；position=0；status=stopped；清除该条续播点（`saveProgress(position: 0)` 但保留 playedAt？定义：`clearResumePoint(item)` 置 position_ms=0, completed=0，不改变历史顺序）。
  - `seek(pos)`：clamp 0..duration；若 status==completed 则 seek 后状态转 paused；调用后端 `seek`。
- `setVolume(v)` / `toggleMute()`：clamp 0..100；muted 时后端音量 0 但记住原音量；持久化到设置。
- `setRate(r)`：clamp 0.25..4.0；后端 setRate；记录 `lastRateType`；换类型时归 1.0。
- 状态更新来自后端事件：`playing` → playing/paused（当未在 loading 时）；`buffering` → buffering（保留上一个可恢复状态，如 playing）；`position/buffered` 存入 state（节流至 4Hz，但 seek 后立即刷新）；`completed` → `_onCompleted()`；`error` → error + `_handleFailure()`。

**代次号（generation）与串行**：每次打开/切歌自增；所有异步等待（open/tracks/seek）完成后校验代次，避免快速连点导致旧结果覆盖新状态。所有后端命令通过 `Future` 链串行执行。

### 2.4 队列与模式算法（纯 Dart，可单测）

**模式切换**：`setMode(mode)` 不打断播放。切入或离开 shuffle 时维护 `shuffleOrder`：
- 进入 shuffle：`order = shuffled([0..n-1])`，把当前索引移到 `order[0]`，`shuffleCursor = 0`；`currentIndex` 不变。
- 离开 shuffle：清空 `shuffleOrder/cursor`，`currentIndex` 不变。
- shuffle 中队列发生增删/移动：`currentIndex` 按新 entries 重新定位（按当前 item id），`order` 重建：当前索引在首位，其余重新洗牌；cursor = 0。

**自动推进决策**（`_onCompleted()` 调用）：

```dart
int? decideAutoNext(QueueState q, Random rng) {
  final n = q.entries.length; final i = q.currentIndex;
  if (n == 0 || i < 0) return null;
  switch (q.mode) {
    case PlayMode.single:      return null;            // 停止，completed
    case PlayMode.singleLoop:  return i;               // 从头重播
    case PlayMode.sequential:  return i + 1 < n ? i + 1 : null;
    case PlayMode.sequentialLoop: return (i + 1) % n;
    case PlayMode.shuffle:
      final nextCursor = (q.shuffleCursor ?? 0) + 1;
      if (nextCursor < n) return q.shuffleOrder![nextCursor];
      // 一轮结束：重新洗牌，且新順序第一条不能是当前条目（n>1 时）
      return reShuffleNext(q, rng);
  }
}
```

- 单个播放播完：标记当前完成（进度清零）、状态 `completed`，不自动跳。
- 单个循环播完：直接 `seek(0)+play()` 或重开当前（记一次进度完成前先不标完成）；不重建队列。
- 自动推进时对旧条目：清空续播点并标记 completed；对新条目按 `_openCurrent(autoPlay:true)`。
- 重新洗牌：生成新排列，若 n>1 且 `order[0] == i` 则交换 0 与 1，返回 `order[0]`，cursor=0。
- **手动 next/prev**：
  - `next()`：shuffle 时沿 cursor 前进（末尾重新洗牌）；其他模式 `currentIndex+1`，若越界：循环类模式（singleLoop/sequentialLoop）回绕，单次类模式（single/sequential）停在最后/不动作（若正在播放则保持）；若队列空无操作。**手动下一首无视“单个播放”的自动停止语义**。
  - `previous()`：若 `position > 5s` → `seek(0)`；否则在 shuffle 游标后退或索引回退（越界时：循环类回绕，否则停留在 0）；prev 后自动播放。
  - 自动切歌期间快速手动切歌：以最后一次请求为准（generation 保护）。
- 队列操作：`removeAt(i)`：若删的是当前 → 若队列非空则播放“删除后同位置/或前一条”并保持播放状态（暂停则暂停），若删空 → 停并清当前；`move(from,to)` 保持当前项为同一媒体并修正 currentIndex 与 shuffle 顺序；`append` 入队尾；`insertNext`（P1）插入当前位置之后；`clearQueue()` 停止并清空（保留音量/模式设置）。

**播放来源与队列替换规则**（供模块 08 调用）：
| 触发 | 队列构建 |
| --- | --- |
| 打开文件（多选） | 文件列表 → 新队列（`sourceKind=files`） |
| 打开文件夹 / 目录页“播放全部” | 目录内当前排序播放项 → 新队列（`folder`） |
| 列表内点播放/播放全部 | 该列表条目（排序后）→ 新队列（`playlist`, sourceId） |
| 列表内随机播放 | 该列表条目 → 新队列并把 mode 设为 shuffle（定位随机首条） |
| 列表面板中某条点击 | 若该条在当前队列 → 跳转；否则按该列表重建队列并定位 |
| 队列内点击 | 跳转 |
| 历史中点击 | 该条单条队列（`history`） |
| 打开单个图片 | 不进播放队列 |

### 2.5 随机算法

- Fisher–Yates 洗牌，随机源为 `Random()`（测试注入固定种子）。一轮内每个条目恰好出现一次；n>1 时新一轮首条不等于当前条（避免“洗完还是这首”的体感 bug）。
- `shuffleOrder` 与 `shuffleCursor` 随队列持久化，重启后随机顺序不变。

### 2.6 进度、续播与历史（`ResumePolicy` + `PlaybackProgressRepository`）

```dart
class ResumePolicy {
  static const minResume = Duration(seconds: 5);
  static const tailGuard = Duration(seconds: 3);
  static const shortMedia = Duration(seconds: 15);
  static Duration? targetPosition({required Duration? saved, required Duration? duration}) {
    if (saved == null || saved < minResume) return null;
    if (duration != null && duration < shortMedia) return null;
    if (duration != null && saved > duration - tailGuard) return null;
    return saved;
  }
}
```

- `touchPlayed(item, playedAt)`：**仅在 `backend.open` 成功后调用**（打不开/损坏的文件不写入，也不更新原进度）；UPSERT `playback_progress`：更新 `played_at_ms`、`title/uri/type`、`completed=0`、`duration_ms=COALESCE(duration_ms, newDuration)`（若该行原本 completed，position 已为 0，自然从头）。
- `saveProgress(item, position, duration, {completed})`：
  - 若 completed → position_ms=0, completed=1, duration_ms=duration；否则 position_ms=position.inMs, completed=0（仅当 position≥5s 或显式保存 0 时更新？为支持续播点失效：位置 <5s 时存 0 即可，读取端用 ResumePolicy 过滤）。
  - 更新 `played_at_ms = now`（播放过程中也刷新，使“今天”分组与排序跟当前播放一致）。
- `clearResumePoint(item)`：position_ms=0, completed=0（停止/从头播放），不动 played_at。
- `clearAll()`：删除全部行（清空历史，也会清除续播进度）。
- `watchHistory()`：按 `played_at_ms DESC` 流式查询；分组与标签由 UI 模块 08 处理。
- 保存节流：播放中每 5 秒一次（`position` 非拖动的最新值），暂停/切歌（打开新条目前 flush 旧条目）/后台/退出时立即 flush；写入在 drift 事务中；失败只记日志不阻塞播放。
- 退出流程：`AppLifecycleListener(onExitRequested)`（桌面）+ `WidgetsBindingObserver.didChangeAppLifecycleState`（移动 paused/detached）→ `PlaybackService.flushBeforeExit()`（flush 进度 + 保存队列）→ 允许退出。

### 2.7 错误分类与恢复

| 错误 | 来源 | 行为 |
| --- | --- | --- |
| `FileMissing` | 打开前校验（本地路径不存在/不可读；content uri 无法 open） | error + 提示“文件不存在或已移动”；自动跳过 |
| `OpenTimeout` | 后端 open 后 10 秒未就绪 | error + “打开超时”；自动跳过 |
| `DecodeFailed` | 后端 error 流（不支持的编码/损坏容器） | error + “无法播放：格式不支持或文件已损坏”；自动跳过 |
| `NoTrack`（可选） | 纯音频容器在视频页等 | 正常按音频播放 |
| `PermissionLost` | Android content uri 权限被撤销 | error + 提示重新授权；不自动跳过整个队列（停在错误态） |

`_handleFailure({required bool auto})`：
- 记录 `_consecutiveFailures++`；若 `settings.playback.skipInvalid && auto && _consecutiveFailures < queue.length` → 延迟 300ms 静默跳到下一条（`decideAutoNext` 同模式规则；若结果为 null 则停下）；UI 合并提示“已跳过无法播放的文件：{name}”。
- 成功打开 → `_consecutiveFailures = 0`。
- 手动播放失败不自动跳（避免用户困惑），只报错。

### 2.8 平台生命周期与后台

- **桌面**：窗口最小化/隐藏到托盘不触发暂停；退出时（用户关闭或托盘退出）保存并释放。锁屏/睡眠由系统挂起。
- **Android**：
  - `AppLifecycleState.paused/inactive`：若当前为视频 → `pause()` 并记录 `_pausedForBackground = true`（回到前台不自动恢复，用户点播放）；若当前为音频 → 保持。
  - 音频会话：`MediaSessionAdapter` 负责把 `PlaybackService` 的播放列表（仅音频）与状态镜像到 `audio_service`；切到视频时 `session.stop()` 移除通知并停止前台服务（或切 idle）。详见模块 04/10。
  - 音频焦点事件 → `PlaybackService.pause()`；是否恢复由 audio_session 配置决定（音乐类默认不自动恢复，P1 可加“短暂打断后恢复”设置）。
  - 拔出耳机 (`becomingNoisy`) → `pause()`。
- **通知/锁屏控制回调**：调用 `PlaybackService.play/pause/next/previous/stop/seek`，与 UI 同路径。

### 2.9 设置相关

- `playback.defaultMode`（默认 `sequentialLoop`）、`skipInvalid`（默认 true）、`resumeEnabled`（默认 true；关闭后 `ResumePolicy.targetPosition` 始终返回 null）、`rememberSpeed`（默认 false；true 时同类型切歌与重启保持速度，P1）、`autoPlayOnOpen`（默认 true）。
- `audio.resumeOnInterruption`（P1，默认 false）。

### 2.10 测试点

- 单测：`ResumePolicy` 全边界（5s/3s/15s/未知时长/已完成）；`decideAutoNext` 五模式 × 首/中/末/单条/空；手动 next/prev 在 shuffle 一轮边界与新一轮首条不等于刚播；`QueueController` 删除当前/移动/清空/插入；模式切换保持当前；`PlaybackProgressRepository` UPSERT/完成/清空。
- 后端集成（真机/桌面手动 + 可测脚本）：`content://` 打开、seek、倍速、音轨切换、外挂字幕、截图、错误文件。
- 稳定性：连续自动播放 200 条短音频检查无泄漏/卡死；连续快速点击切歌 30 次终态正确。
- 后台：Android 锁屏 30 分钟播放 + 通知操作 + 来电/耳机测试（M0/M2 实测清单）。
