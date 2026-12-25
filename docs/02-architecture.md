# 02 · 技术总体架构

## 1. 约束与目标

| 约束 | 对架构的影响 |
| --- | --- |
| 一套代码同时跑桌面与移动 | 选跨端 UI/逻辑框架；业务与数据层 100% 共享；平台能力走窄接口 + 适配器 |
| 通用媒体格式支持要好 | 播放内核选成熟、带 FFmpeg 级别解复用的方案，而不是依赖系统/WebView 解码 |
| 个人自用、长期可维护 | 依赖少而稳、版本锁定、模块边界清晰、核心逻辑可单测、不引入重型后端/服务 |
| 离线、无广告、无遥测 | 无服务端；发布版 Android 不需要网络权限；日志/崩溃仅本地 |
| 两端交互差异大（键鼠 vs 触摸） | 共享设计系统与内容组件，外壳布局与交互模式分开实现 |
| 交付节奏快（单人开发） | 先做 Windows + Android；单工程单代码库，不过度拆包 |

## 2. 技术选型

### 2.1 结论

| 层次 | 选型 | 说明 |
| --- | --- | --- |
| 语言 / UI 框架 | **Flutter（stable）+ Dart 3** | 单代码库覆盖 Windows/Android（后续 macOS/Linux/iOS），自绘 UI 便于一套设计语言同时适配桌面与移动 |
| 状态管理 | **Riverpod** | 编译期安全、易测试、不依赖 BuildContext；控制器与提供者边界清晰 |
| 路由 | **go_router** | 声明式路由、ShellRoute、移动全屏播放页与桌面内嵌页可分别配置 |
| 播放内核 | **media_kit** + `media_kit_video` + `media_kit_libs_video`（内置 libmpv/FFmpeg） | 音频与视频共用一套引擎；格式/字幕/音轨/变速/硬件解码/截图能力完整；Windows 与 Android 均为一等支持 |
| 后台音频（Android） | **audio_service** + **audio_session** | 前台服务、MediaSession 通知、锁屏/耳机按键、音频焦点与 noisy 事件 |
| 本地数据库 | **drift**（SQLite） | 媒体索引、播放列表、进度/历史、队列持久化；类型安全查询与迁移 |
| 设置存储 | 自有 **JSON 设置文件**（原子写入） | 单文件可备份、版本化迁移、即时保存；比键值库更易管理复杂嵌套设置 |
| 桌面集成 | **window_manager / tray_manager / hotkey_manager / desktop_drop / file_selector / screen_retriever** | 窗口、托盘、热键、拖放、文件选择 |
| 图片处理 | Flutter 解码与 `ColorFilter` 实时预览；**image**（纯 Dart）在 isolate 中执行导出 | 预览用 GPU，导出逐像素与预览共用同一组颜色矩阵定义，保证一致 |
| 元数据/歌词 | Android 用 MediaStore 字段；桌面用轻量标签读取（候选 `metadata_god`，M0 验证）+ libmpv 探测兜底；LRC 自研解析 | 避免重依赖；具体见模块 02/04 |
| 日志 | 自研文件日志（按天滚动、体积上限） | 本地排障，不上报 |
| 测试 | `flutter_test` + `mocktail` + 手动测试矩阵 | 逻辑单测优先；端到端冒烟按里程碑手动执行 |

> 版本策略：在 M0 技术验证时确定具体版本并写入 `pubspec.yaml` 锁定；本文档提到的包均为经过 pub.dev 核实的主版本/能力（核实时间：2026-12，media_kit 1.2.x、media_kit_video 2.0.x、audio_service 0.18.x）。

### 2.2 为什么是 Flutter + media_kit

- **Flutter**：唯一能同时做到“真正一套 UI + 逻辑代码跑 Windows/Android（未来 iOS/macOS/Linux）”“成熟桌面支持”“丰富自绘能力（播放器覆盖层、手势、图片编辑画布）”的主流方案。Dart 单线程 + Isolate 模型适合把扫描/缩略图/图片编码挪出 UI 线程。
- **media_kit**：对 libmpv 的 100% Dart FFI 封装，具备宽格式支持、硬件解码、字幕/音轨选择、变速/音调、画面属性透传、截图、Android `content://` 支持（media_kit 内部用 `fd://` 文件描述符加载）。桌面端 libmpv 随包分发，不依赖系统编解码器；手机端不依赖厂商 ROM 自带播放器。
- **audio_service**：与播放引擎解耦，只需在我们的播放控制器外实现 `AudioHandler` 回调即可接入通知卡片、锁屏、耳机按键。

### 2.3 备选方案与放弃原因

| 方案 | 评估 | 结论 |
| --- | --- | --- |
| Electron + Web 播放器（`<video>`/hls.js） | 包体大；Chromium 对 MKV/HEVC/AC3/DTS/字幕样式支持差；移动端仍需另做一套（Capacitor 体验与文件访问弱） | 否决：无法满足“通用格式 + 两端一套” |
| Tauri 2 + Web 前端 | 桌面壳轻，但移动端成熟度/生态不足；同样受 WebView 解码能力限制 | 否决 |
| Kotlin Multiplatform + Compose Multiplatform | 同样可共享 UI/逻辑到 Android+Desktop；但桌面播放与后台音频（iOS/Android）生态零散，libmpv 封装需自建，图片编辑/媒体生态不如 Flutter 成熟 | 否决：自研成本高 |
| React Native（+ Windows/Android） | 视频/后台音频/桌面窗口能力需大量原生桥接；性能与维护风险 | 否决 |
| 原生双端（Kotlin + WinUI/WPF）+ 共享核心 | 体验上限最高，但同一功能写两遍，违背“一套代码” | 否决 |
| Flutter + 系统播放器插件（video_player / media3 / Media Foundation） | 格式受系统约束，MKV/FLAC/APE/ASS 支持不齐，Windows 与 Android 行为分裂 | 否决为播放后端 |
| Flutter + VLC（flutter_vlc_player） | 移动端较成熟，Windows 桌面支持弱/维护不稳定；截图、画面属性控制弱 | 否决 |
| Flutter + media_kit（选定） | 两端一致、格式全、API 覆盖需求；风险是上游维护节奏与个别 mpv 属性需透传 | **采用** |

### 2.4 已知代价与应对

| 代价 | 应对 |
| --- | --- |
| media_kit 由社区维护，发布节奏不快（最新 1.2.6 为 2025-12） | 播放后端接口 `PlaybackBackend` 隔离，业务只依赖接口；M0 全面验证；必要时可 fork 修 bug 或替换后端不牵动 UI |
| 后台音频需把 media_kit 接到 audio_service | M0 做专项 spike；失败则音频路径改用 just_audio（同样被 audio_service 官方示例验证）+ 视频保留 media_kit，接口不变；或自写 Kotlin MediaSession 桥 |
| Flutter 桌面窗口/托盘/热键依赖社区插件 | 只选维护活跃、纯 Windows 端封装简单的插件；集中封装在 `platform/desktop/`，便于替换 |
| 包体（libmpv、Flutter 引擎） | 目标 APK ≤ 70MB/ABI、Win 安装包 ≤ 90MB，个人可接受 |
| 图片预览与导出像素一致性 | 预览与导出共用同一份颜色矩阵参数；导出有像素级单测 |

## 3. 总体架构

### 3.1 分层图

```
┌────────────────────────────── 表现层（Flutter Widgets） ──────────────────────────────┐
│  DesktopShell / MobileShell（模块 01）                                                 │
│  features: library · audio_player · video_player · image_viewer · image_editor ·        │
│            playlists · history · settings                                               │
│  共享组件: PlayerBar · QueueList · MediaTile · FilterPanel · CropOverlay · Sheet/Dialog  │
└───────────────▲──────────────────────────────────────────────────────▲─────────────────┘
                │ watch/read (Riverpod)                                │ Navigator
┌───────────────┴──────────────────────┐            ┌──────────────────┴─────────────────┐
│ 应用/领域层（纯 Dart，可单测）          │            │ 平台适配层 platform/                 │
│ PlaybackService + QueueController     │            │  Capabilities（构造期探测）          │
│ LibraryService · PlaylistRepository   │◄──────────►│  desktop: Window/Tray/Hotkey/Assoc  │
│ HistoryRepository · SettingsController│  接口调用   │  android: MediaStore/Saf/MediaSession│
│ ImageEditorController · ExportService │            │  shared: FileAccess · SystemUi · Log │
└───────────────▲──────────────────────┘            └──────────────────▲─────────────────┘
                │ 实现                                                  │ 实现
┌───────────────┴──────────────────────┐            ┌──────────────────┴─────────────────┐
│ 数据/基础设施层                         │            │ 原生/外部能力                         │
│ PlaybackBackend → media_kit/libmpv    │            │ window_manager · audio_service ·     │
│ drift DB · JsonSettingsStore          │            │ audio_session · MediaStore(Kotlin)   │
│ ThumbnailService · MetadataService    │            │ file_picker/SAF · screenshot saver   │
│ FileAccessService · ImageCodec        │            │                                      │
└──────────────────────────────────────┘            └──────────────────────────────────────┘
```

**依赖规则**
- `features/` 只依赖领域服务/Provider 与 `core/` 模型，不直接 `import 'package:media_kit/...'`，不直接调用平台插件。
- `playback/` 依赖 `PlaybackBackend` 接口与 `MediaItem`，不依赖 UI。
- `platform/` 不依赖 `features/`；只接收/返回 `core` 模型与简单参数。
- `data/` 实现 `core` 中的仓储接口；数据库行对象不泄漏到 UI（统一转换为领域模型）。
- 桌面与移动的差异要么在同一 Widget 内按 `formFactor` 分支渲染，要么是独立 Shell/页面文件；**业务逻辑只有一份**。

### 3.2 共享 vs 平台特有

| 内容 | 共享 | Windows 特有 | Android 特有 |
| --- | --- | --- | --- |
| 主题/设计令牌/基础组件 | ✅ | | |
| 媒体列表、播放列表、历史、设置页主体 | ✅ | | |
| 队列、播放模式、续播、历史逻辑 | ✅ | | |
| 音频/视频/图片业务控制器 | ✅ | | |
| 播放引擎调用（media_kit） | ✅ | | |
| 桌面外壳（标题栏/菜单/侧栏/底栏） | | ✅ | |
| 移动外壳（抽屉/迷你条/全屏播放页） | | | ✅ |
| 窗口/托盘/热键/单实例/文件关联 | | ✅ | |
| 后台服务/通知/音频焦点/MediaStore/SAF | | | ✅ |
| 文件打开/截图保存/图片导出落盘 | 接口共享 | 桌面实现 | Android 实现 |
| 快捷键绑定（逻辑） | ✅（动作路由共享） | 注册/键位存储 | 不启用 |

## 4. 工程结构

```
suona/
├── assets/
│   ├── branding/                 # 图标 SVG/PNG（已有）
│   ├── icons/                    # 可选：自定义图标
│   └── fonts/                    # Inter 可变字体（拉丁/数字）
├── docs/                         # 本设计文档
├── lib/
│   ├── main.dart                 # 入口：bootstrap + runApp
│   ├── app/
│   │   ├── bootstrap.dart        # 初始化顺序、依赖装配、启动参数
│   │   ├── router.dart           # go_router 配置
│   │   ├── theme/                # SuonaTheme、颜色/文本/间距令牌
│   │   └── app.dart
│   ├── core/
│   │   ├── models/               # MediaItem, Playlist, QueueEntry, PlaybackState, AppSettings...
│   │   ├── enums/                # MediaType, PlayMode, FormFactor, EditTool...
│   │   ├── result.dart           # AppResult / 错误类型
│   │   └── utils/                # 时间/路径/哈希/格式化
│   ├── data/
│   │   ├── db/                   # drift database, tables, DAOs, migrations
│   │   ├── settings/             # JsonSettingsStore, defaults, migrations
│   │   ├── repositories/         # Library/Playlist/History/Queue 仓储实现
│   │   └── services/             # MetadataService, ThumbnailService, LyricsParser
│   ├── playback/
│   │   ├── playback_backend.dart # 抽象
│   │   ├── media_kit_backend.dart
│   │   ├── playback_service.dart # 状态编排 + 模式 + 续播
│   │   ├── queue_controller.dart
│   │   ├── audio_handler.dart    # audio_service 适配（Android）
│   │   └── resume_policy.dart    # 纯函数：续播/完成判定
│   ├── features/
│   │   ├── shell/                # DesktopShell, MobileShell, PlayerBar, SidePanel...
│   │   ├── library/              # 视频/音频/图片/最近/浏览/搜索
│   │   ├── audio_player/
│   │   ├── video_player/
│   │   ├── image_viewer/
│   │   ├── image_editor/
│   │   ├── playlists/
│   │   ├── history/
│   │   └── settings/
│   ├── platform/
│   │   ├── capabilities.dart     # 平台能力探测
│   │   ├── file_access.dart      # 打开/选择/解析 URI/写入
│   │   ├── desktop/              # window, tray, hotkeys, single_instance, args, associations
│   │   ├── android/              # media_store channel, saf, media_session, permissions, system_ui
│   │   └── shared/               # paths, logging, screenshot_saver, image_export_saver
│   └── widgets/                  # 通用 UI：SuonaButton, SuonaSlider, Sheet, EmptyState...
├── android/                      # 原生：MainActivity, MediaStoreChannel, manifests, icons
├── windows/                      # CMake runner, Inno Setup 脚本放 packaging/
├── test/                         # 单测/widget 测试
├── integration_test/             # 小规模端到端冒烟
├── packaging/                    # Windows 安装脚本、图标转换脚本、许可证汇总
└── pubspec.yaml
```

> 不在首版拆多包 monorepo：单工程 + feature 目录足够，等确实出现独立发布需求再拆 `packages/`。

## 5. 状态管理与路由

### 5.1 Riverpod 提供者划分（约定）

| 层次 | Provider 类型 | 示例 |
| --- | --- | --- |
| 基础设施单例 | `Provider` | `databaseProvider`、`settingsStoreProvider`、`fileAccessProvider`、`platformCapabilitiesProvider` |
| 仓储/服务 | `Provider` | `playlistRepositoryProvider`、`historyRepositoryProvider`、`thumbnailServiceProvider` |
| 长生命周期控制器 | `NotifierProvider` / `AsyncNotifierProvider` | `playbackServiceProvider`、`settingsControllerProvider`、`libraryControllerProvider`、`shellLayoutProvider`（侧栏开合/当前面板 Tab） |
| 页面局部状态 | `AutoDisposeNotifierProvider` / StatefulWidget | 编辑文档（`ImageEditController`）、搜索框、设置子页临时状态 |
| 派生状态 | `Provider` | 当前媒体、是否有上一首/下一首、是否显示迷你条、过滤后的列表 |

- **单一播放真相源**：`PlaybackService` 持有 `PlaybackState`；UI 只读它并调用其方法。桌面底栏、视频页、音频页、迷你条、通知卡片全部订阅同一个状态。
- UI 不直接 `watch` media_kit 的流；由 `PlaybackService` 归一化为 `PlaybackState` 后暴露（位置节流 4 Hz；播放结束等事件即时）。
- 高频局部重建：进度/时间显示拆成独立 `Consumer` 小组件，避免整页刷新。

### 5.2 路由表

| 路径 | 所在路由组 | 桌面 | 移动 | 页面 |
| --- | --- | --- | --- | --- |
| `/` | ShellRoute | ✅ 主区空状态/默认页 | ✅ 默认入口（可设为最近/音频） | 首页 |
| `/videos` `/audios` `/images` | ShellRoute | ✅ | ✅ | 媒体库列表 |
| `/recent` | ShellRoute | ✅ | ✅ | 最近添加 |
| `/browse`（`?root=&path=`） | ShellRoute | ✅ | ✅ | 目录/文件夹浏览 |
| `/playlists` `/playlists/:id` | ShellRoute | ✅ | ✅ | 播放列表 |
| `/history` | ShellRoute | ✅ | ✅ | 播放历史 |
| `/settings` `/settings/:section` | ShellRoute | 桌面为弹窗式覆盖层 | 推入页面 | 设置 |
| `/now-playing` | 桌面 ShellRoute | 主内容区显示音频/视频舞台 | — | 桌面音频/视频页 |
| `/player` | **ShellRoute 之外顶层路由** | — | ✅ 全屏播放页（音频/视频共用，按当前媒体类型切换） | 移动全屏播放页 |
| `/image/:id` | ShellRoute 之上覆盖层 | 全屏看图（覆盖外壳） | 全屏看图 | 图片查看器 |
| `/image/:id/edit` | 顶部路由 | 覆盖层/全屏 | 全屏 | 图片编辑器 |

- 桌面：侧栏/底栏常驻；打开视频时主内容区切到 `/now-playing`（视频舞台），但外壳与右侧面板保留；全屏时隐藏外壳。
- 移动：底部迷你条位于 ShellRoute 的 `Scaffold` 底部；`/player` 为顶层路由（覆盖迷你条），关闭后回到原页面。
- 深链/启动参数（文件关联）解析为：打开文件 → 构建队列 → 导航 `/now-playing` 或 `/player`（按平台）。

## 6. 领域模型

```dart
enum MediaType { audio, video, image }

class MediaItem {
  final String id;            // mediaKey = sha1(normalizedUri)
  final MediaType type;
  final String uri;           // file:///... 或 Android content://...（预留网络 URL）
  final String title;         // 文件名去扩展名或元数据标题
  final String fileName;
  final String? mime;
  final int? sizeBytes;
  final Duration? duration;   // 音视频
  final int? width, height;   // 视频/图片
  final DateTime? dateAdded, dateModified;
  final String? artworkPath;  // 缓存封面
  final String? thumbnailPath;// 缓存缩略图
}

class QueueEntry {
  final MediaItem item;
  final String? originPlaylistId; // 仅追溯来源
}

enum PlayMode { single, singleLoop, sequential, sequentialLoop, shuffle }

class QueueState {
  final List<QueueEntry> entries;
  final int currentIndex;         // -1 表示空
  final PlayMode mode;
  final List<int>? shuffleOrder;  // 随机模式下的播放顺序（索引排列）
  final int? shuffleCursor;
  final bool dirty;               // 是否与来源列表不同（可提示保存）
}

enum PlaybackStatus { idle, loading, buffering, ready, playing, paused, completed, error }

class PlaybackState {
  final QueueState queue;
  final MediaItem? current;
  final PlaybackStatus status;
  final Duration position, duration, buffered;
  final double volume;            // 0..100
  final double rate;              // 0.25..4.0
  final bool hasVideo;            // 当前媒体是否含视频轨
  final String? errorMessage;
  final MediaTracks tracks;
  final SelectedTracks selectedTracks;
  final VideoParams? videoParams;
}
```

其他核心模型：`Playlist`、`PlaylistItem`、`HistoryEntry`、`AppSettings`、`EditState`、`ImageDocument`，在各模块文档展开。

## 7. 数据与持久化

### 7.1 SQLite（drift）表

| 表 | 关键列 | 说明 |
| --- | --- | --- |
| `library_roots` | `id PK`, `uri`, `kind`(folder/mediaStore), `display_name`, `recursive`, `added_at_ms`, `last_scan_ms` | 桌面=用户添加的目录；Android=MediaStore 伪根 + SAF 授权目录 |
| `media_items` | `id PK`(mediaKey), `root_id`, `uri UNIQUE`, `type`, `title`, `file_name`, `mime`, `size_bytes`, `duration_ms`, `width`, `height`, `date_added_ms`, `date_modified_ms`, `meta_json`, `thumb_key` | 媒体库索引（缓存）。文件系统/MediaStore 是真相源；扫描时对账，缺失则移除或标记 |
| `playlists` | `id PK`, `name`, `created_at_ms`, `updated_at_ms` | 命名播放列表 |
| `playlist_items` | `playlist_id`, `position`, `uri`, `title`, `type`, `duration_ms`, `added_at_ms`，PK(`playlist_id`,`position`) | **存快照**而非外键依赖 `media_items`：SD 卡拔出后仍能显示条目并标失效 |
| `playback_progress` | `media_key PK`(uri 哈希), `uri`, `type`, `title`, `position_ms`, `duration_ms`, `played_at_ms`, `completed` | 既是续播进度也是历史记录（按 `played_at_ms` 排序/分组） |
| `queue_state` | `id`(=1), `json`, `updated_at_ms` | 当前队列 + 模式 + 随机顺序 + 当前索引（JSON 快照，结构简单、整体读写） |

索引：`media_items(type, date_added_ms)`、`media_items(root_id)`、`playlist_items(playlist_id, position)`、`playback_progress(played_at_ms)`。
历史分组（今天/更早）由查询结果在内存按本地时区切分；清空历史 = 删除 `playback_progress` 全部行（同时清除续播进度，语义明确）。

### 7.2 设置文件

- 位置：应用支持目录 `settings.json`（Windows `%APPDATA%\Suona\` 或 `getApplicationSupportDirectory()`；Android 应用私有目录）。
- 结构：`{ "schemaVersion": 1, "general": {...}, "playback": {...}, "list": {...}, "video": {...}, "subtitle": {...}, "audio": {...}, "hotkeys": {...}, "associations": {...}, "storage": {...} }`，字段完整定义见模块 09。
- 写入：内存 `AppSettings` 不可变对象；修改 → 防抖 300ms 写临时文件 → 原子重命名替换；退出时强制 flush。读取失败/损坏则备份为 `settings.corrupt.json` 并用默认值。
- 迁移：`schemaVersion` 递增，逐版本纯函数 `migrate(old)`，有单元测试。

### 7.3 目录规划（逻辑路径）

| 用途 | Windows | Android |
| --- | --- | --- |
| 设置/数据库/日志 | `%APPDATA%\Suona\`（`settings.json`、`suona.db`、`logs/`） | 应用支持目录 `files/suona/`（私有，卸载随应用删除） |
| 缩略图/封面缓存 | `%LOCALAPPDATA%\Suona\cache\thumbs\` | `cacheDir/thumbs/`（系统可回收） |
| 截图输出 | 默认 `图片\Suona\截图\`（可设置） | `Pictures/Suona/Screenshots`（MediaStore） |
| 图片编辑另存 | 与原图同目录 `名称_edited.jpg`（不可写则回退到 `图片\Suona\Edited\`） | MediaStore `Pictures/Suona/Edited/`（或用户选择目录） |
| 图片编辑覆盖 | 原路径（需可写权限） | 原 MediaStore URI 覆盖（需要自身拥有写权限，否则“另存副本”） |

## 8. 关键接口（示意）

```dart
// 播放后端：只做引擎能力，不管队列/历史/模式
abstract interface class PlaybackBackend {
  Stream<BackendEvent> get events;       // opened/playing/buffering/position/duration/completed/error/tracks/props
  Future<void> open(MediaSource source, {bool play = false});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume); // 0..100
  Future<void> setRate(double rate);     // 保持音调
  Future<void> setPitch(double pitch);
  Future<void> setAudioTrack(String? trackId);
  Future<void> setSubtitleTrack(String? trackId);
  Future<void> setVideoTrack(String? trackId);
  Future<void> setProperty(String name, String value); // mpv 属性透传：brightness/contrast/saturation/gamma/hue/video-rotate/video-aspect-override/sub-delay/audio-delay/hwdec...
  Future<TracksInfo> queryTracks();
  Future<Uint8List?> screenshot({String format = 'image/png'});
  Future<VideoController> createVideoController(); // 懒创建，视频渲染用
}

// 平台能力
abstract interface class FileAccessService {
  Future<List<MediaItem>> pickFiles({required MediaType? type, bool multiple = true});
  Future<List<MediaItem>> pickFolder({bool recursive = true});
  Future<String> resolveReadableUri(String uri);   // Android content:// → fd:// 或可读路径
  Future<void> persistAccess(String uri);          // SAF 持久化授权
}

abstract interface class MediaSessionAdapter {     // Android 实现；桌面为 Noop
  void bind(PlaybackService service);
  Future<void> updateQueue(List<MediaItem> items, int index);
  Future<void> updateState(PlaybackState state);
  void dispose();
}

// 历史/进度
abstract interface class PlaybackProgressRepository {
  Future<Duration?> resumePositionFor(String mediaKey, {Duration? knownDuration});
  Future<void> touchPlayed(MediaItem item, {required DateTime playedAt}); // open 成功后调用
  Future<void> saveProgress({required MediaItem item, required Duration position, required Duration duration, bool completed = false});
  Future<void> clearResumePoint(MediaItem item);
  Future<void> clearAll();
  Stream<List<HistoryEntry>> watchHistory();
}
```

## 9. 关键流程

### 9.1 启动（Bootstrap）

1. `WidgetsFlutterBinding.ensureInitialized()`；`MediaKit.ensureInitialized()`。
2. 初始化路径、日志、打开数据库（含迁移）、读取设置（失败用默认）。
3. 构造 `PlaybackService`（含 `PlaybackBackend`、`QueueController`、仓储）：读取 `queue_state`，后台恢复上次队列与当前条目（**不自动播放**，恢复 status=paused 且位置为续播点；是否自动播放由 `startupAutoPlay` 设置决定，默认否）。
4. 平台初始化：
   - 桌面：创建/隐藏窗口 → 注册单实例（若已有实例则转发启动参数并退出）→ 应用窗口尺寸/位置 → 注册拖放/托盘/快捷键（按设置）。
   - 移动：`AudioService.init(builder: () => SuonaAudioHandler(playback, artworkResolver), config: …)` 注册媒体会话（依赖已构造好的 `PlaybackService`，见模块 04）；读取/缓存权限状态。
5. 解析启动参数/Intent 中的待打开文件；组装 Riverpod `ProviderScope` → `runApp` → 首帧后显示窗口（桌面 `waitUntilReadyToShow` 防白屏闪烁）；路由就绪后执行待打开请求。

### 9.2 播放一条媒体

```
UI 点击条目
  → PlaybackService.playItem(item, source: 队列来源)
  → QueueController 构建/替换队列（若来自列表/文件夹）
  → PlaybackService._openCurrent(resume: true)
       ├─ FileAccess 解析可播放 URI（Android content:// → media_kit Media 内部 fd）
       ├─ backend.open(source, play: false) → 等待 duration/ready 或超时
       ├─ 查询 resumePosition（5s < pos < duration-3s 且未完成）
       ├─ backend.seek(pos) → backend.play()
       ├─ 状态更新：loading → playing；通知/UI 同步
       └─ 启动进度落盘节流（每 5s 或暂停/切歌/退出时保存）
  → 路由：桌面主区进入 /now-playing；移动推入 /player（视频）或留在 /player（音频）
```

### 9.3 播放结束与自动切换

由 `PlaybackService` 自己监听 `completed` 事件（**不把队列交给 libmpv 的 Playlist**，后端每次只打开当前条目），按模式决策：

| 模式 | 播完当前条目后 |
| --- | --- |
| 单个播放 single | 停止，status=completed，位置置 0/保留末尾（UI 显示重播） |
| 单个循环 singleLoop | 同一媒体从头重新播放 |
| 顺序播放 sequential | 播放下一条；若已是最后一条 → 停止（completed） |
| 顺序循环 sequentialLoop | 播放下一条；最后一条之后回到第一条 |
| 随机播放 shuffle | 沿 `shuffleOrder` 播下一条；到末尾后重新洗牌（若队列 >1，避免新一轮第一条与刚播相同） |

- 手动“下一首/上一首”：顺序模式按索引；随机模式按洗牌顺序游标。
- 自动推进失败（下一条无效）：记录并继续下一条，最多连续尝试队列长度次，全部失败则停并提示。
- 这样设计的收益：队列、模式、随机顺序、续播、历史完全由 Dart 侧掌控并持久化，不依赖引擎的内部播放列表语义；代价是自动切歌有极小的加载间隔（可接受）。

### 9.4 进度与续播规则（纯函数 `ResumePolicy`）

- 保存：播放中每 5 秒、暂停时、切换条目时、应用退到后台/退出时。
- 续播条件：`position >= 5s` 且 `position <= duration - 3s` 且 `!completed`；否则从头。
- `completed`：位置到达末尾（±500ms）或后端 completed 事件；自动切歌时把旧条目标记完成、进度归零。
- 从头重播：`seek(0)`，清空续播点。
- 短视频/短音频（< 15 秒）不续播。

### 9.5 图片编辑与导出

```
打开编辑 → ImageCodec.decodePreview(path, maxEdge 2048, EXIF 方向归一) → 预览帧
操作 → ImageEditController 更新 EditState（几何 + 调整 + 滤镜）→ 压入撤销栈
预览 → 几何用 Widget 矩阵/裁剪框；颜色用 ColorFilter.matrix(composeMatrix(state))
导出 → 读取原图字节 → Isolate：package:image decode → 应用几何 → 应用同一颜色矩阵（逐像素）→ encode(JPEG/PNG)
     → ImageExportSaver(桌面文件 / Android MediaStore 或 SAF) → 返回结果
```

## 10. 平台适配与能力探测

```dart
class PlatformCapabilities {
  final bool isDesktop, isMobile;
  final bool hasWindowChrome;   // 自定义标题栏/置顶/全屏窗口
  final bool hasTray, hasGlobalHotkeys, hasFileDrop, hasFileAssociations;
  final bool hasBackgroundAudio, hasMediaStore, hasSaf;
}
```

- 由 `kIsWeb`/`Platform.isWindows/Android/...` 在 bootstrap 计算，并以 `Provider` 注入；UI 根据能力显示/隐藏功能入口，而不是到处写 `Platform.isAndroid`。
- 所有平台能力接口在桌面/移动各有实现；不支持的平台使用明确抛 `UnsupportedError` 的占位或 `Noop` 实现（如桌面 `MediaSessionAdapter` = Noop）。
- 交互适配：`InputMode`（pointer / touch）决定 hover 态、右键菜单 vs 长按菜单、tooltip、滚动条常驻（桌面）vs 细滚动条（移动）、按钮尺寸（桌面 36/移动 48）。

## 11. 线程与性能

- **UI isolate**：只做渲染、手势、短时状态计算。列表使用 `ListView.builder` + 分页查询（每页 100–200 条）；缩略图按需加载并缓存。
- **后台 Isolate**：桌面目录扫描、MediaStore 结果映射（数据量大时）、缩略图生成（libmpv 单实例截图队列，并发 1–2）、图片解码/编辑导出（`Isolate.run` 或长驻 worker）。数据库 drift 自带后台 isolate 执行查询。
- **原生线程**：libmpv 解码/渲染在 native 线程；Android 前台服务持有播放器，不依赖 UI isolate 存活。
- **进度节流**：后端位置流 → `PlaybackService` 合并到 4 Hz 通知 UI；进度落盘 5 秒一次；视频画面/字幕由 native 层渲染。
- **大列表**：搜索/过滤在 SQL 层做（`LIKE` 前缀/包含，标题与文件名）；桌面 10k 条目首屏 < 200ms。
- **内存**：图片预览降采样；缩略图限制并发与磁盘上限（默认 500MB，LRU 清理，可设置）；播放器单实例复用，不随页面创建新 Player。

## 12. 错误处理、日志与隐私

- 统一 `AppResult<T>` 或异常映射：`MediaNotFoundException`、`PermissionDeniedException`、`DecodeFailedException`、`UnsupportedFormatException`、`StorageFullException`。UI 用 SnackBar/Toast 显示可读中文信息，严重错误进错误页（带重试/详情）。
- 全局：`FlutterError.onError`、`PlatformDispatcher.instance.onError`、`runZonedGuarded` 捕获未处理异常 → 写日志；开发模式打印堆栈，发布模式不弹系统错误框。
- 日志：`logs/suona-YYYYMMDD.log`，单文件 ≤ 2MB，保留 7 天；字段含时间、级别、模块、消息；不记录媒体内容，只记录路径/ID/错误码（支持设置里“导出诊断日志”）。
- 隐私：无网络权限（Android release manifest 合并检查确保 `INTERNET` 未出现）；日志仅本地；启动参数文件路径不写日志明文（仅文件名）。
- 许可：随包附带 `THIRD_PARTY_NOTICES.md`（Flutter、media_kit、libmpv/FFmpeg LGPL、audio_service、drift 等），Windows 安装包与 Android 关于页可查看。

## 13. 关键技术决策记录（ADR 摘要）

| 编号 | 决策 | 理由 | 影响/风险 |
| --- | --- | --- | --- |
| ADR-01 | 采用 Flutter 单代码库 | 两端一套 UI/逻辑，生态成熟 | 依赖社区桌面插件；已以适配器隔离 |
| ADR-02 | 播放后端用 media_kit（libmpv）处理音频与视频 | 格式全、双端一致、能力齐 | 上游节奏慢；M0 验证并保留替换方案 |
| ADR-03 | 队列/模式/随机由 Dart 侧自管，后端只开单条媒体 | 可控、可持久化、可测试；避免 mpv playlist 状态同步问题 | 自动切歌有极小间隔；靠提前准备队列项规避 |
| ADR-04 | Android 后台音频用 audio_service 包装同一播放服务 | 官方成熟方案，通知/锁屏/耳机按键开箱即用 | media_kit 兼容性需 M0 spike；备选 just_audio 仅用于音频路径 |
| ADR-05 | 持久化：drift/SQLite 存索引与列表；JSON 文件存设置；队列 JSON 快照 | 查询灵活 + 设置可备份 + 队列整体读写 | 需维护 schema 迁移测试 |
| ADR-06 | 文件系统/MediaStore 为真相源，数据库只是索引与快照 | 避免数据不一致/丢文件 | 列表/历史需容错失效条目 |
| ADR-07 | Android 不用 SAF 强制全盘迁移，优先 MediaStore + 按需 SAF 目录 | MediaStore 覆盖绝大多数本地媒体，体验顺 | 非媒体目录文件需 SAF 授权 |
| ADR-08 | 图片编辑用“颜色矩阵预览 + 同参数 isolate 导出” | 实时预览与导出一致、实现可控 | 需像素级一致性测试；复杂效果不在此列 |
| ADR-09 | 主题/设计系统自研（Material 3 基础上定制），图标用 Material Symbols Rounded | 两端统一、轻量、风格可控 | 需维护一套组件规范 |
| ADR-10 | 首发只支持 Windows + Android，不承诺 Web/移动外平台 | 聚焦把两端打磨到能日用 | 其他平台走 P2 |
| ADR-11 | Release 版 Android 不申请 INTERNET 权限 | 隐私与“干净软件”承诺可验证 | 任何网络功能（P2）需显式改需求 |

## 14. 已知风险与验证计划（详见 04）

| 风险 | 等级 | 验证/缓解 |
| --- | --- | --- |
| media_kit 与 audio_service 后台共存（Android 切后台/锁屏被杀/回前台 UI 同步） | 高 | M0 第一优先级 spike，真机锁屏 30 分钟+切歌+通知操作；失败切备选方案 |
| Android content://（MediaStore/SAF）播放与 FD 生命周期 | 中高 | M0 用例覆盖 MediaStore 音频/视频、SAF 文件；观察 FD 泄漏与长时间播放 |
| Windows 下 media_kit 硬件解码/特定显卡花屏、4K/HEVC | 中 | M0/M3 在目标 PC 上测常见格式与 hwdec=auto/auto-safe/off；提供关闭开关 |
| 大图编辑内存峰值/OOM | 中 | 预览降采样；导出在 isolate、分步释放；对 >80MP 给出限制提示 |
| 第三方插件停更/API 破坏（window_manager 等） | 中 | 版本锁定 + 适配器包装；必要时 fork 修复 |
| libmpv/FFmpeg 许可证合规 | 低中 | 使用 media_kit 官方 LGPL 二进制；随包附许可证；不启用 GPL-only 组件 |
| 图片编辑预览与导出色彩偏差 | 中 | 共用矩阵定义 + 固定测试图对照；导出后回读像素比对 |
| 打包体积过大 | 低 | 分 ABI 构建；Windows 安装包用 LZMA 压缩；裁剪未用资源 |
