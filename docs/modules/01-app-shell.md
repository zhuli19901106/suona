# 模块 01 · 应用外壳与导航

> 负责：窗口/页面框架、标题栏与菜单、侧栏与底栏、移动抽屉与迷你播放条、路由与返回层级、响应式布局选择。  
> 不负责：播放控制逻辑（模块 03）、各页面内部内容（对应模块）。

## 一、技术需求

### 1.1 用户故事
- 作为桌面用户，我希望打开 Suona 就看到一个干净的深色窗口，能拖文件进来，或点“打开文件/打开文件夹”，右侧随时看到队列，底部随时控制播放。
- 作为桌面用户，我希望拖拽标题栏移动窗口、双击最大化、记住上次的窗口大小和位置，并且只能开一个实例。
- 作为手机用户，我希望从左侧抽屉直接进入视频/音频/图片/列表/历史，任何列表页底部都能看到当前播放并一键回到全屏播放页。
- 作为两端用户，我希望应用外壳与视觉统一，但桌面用鼠标/键盘、手机用触控都顺手。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-SHELL-01 | 桌面无边框窗口：自绘标题栏（40px），可拖拽移动、双击最大化/还原；右上最小化/最大化/关闭；窗口最小 960×600，默认 1280×800；关闭按钮行为受“关闭到托盘”设置影响 | ✅ | — | P0 |
| FR-SHELL-02 | 记忆窗口正常/最大化状态、位置、大小；启动时校验目标矩形在任一显示器可见区域内，否则居中 | ✅ | — | P0 |
| FR-SHELL-03 | 顶部菜单：文件/播放/画面/声音/字幕/视图/设置/帮助，项按当前媒体状态启用/禁用；支持鼠标悬停展开子菜单、Esc 关闭 | ✅ | — | P0 |
| FR-SHELL-04 | 右侧面板：分段标签 队列 / 播放列表 / 历史；可折叠（F3 或按钮）、可拖宽 260–420；开合、宽度、标签记忆 | ✅ | — | P0 |
| FR-SHELL-05 | 底部播放栏：存在当前媒体（含暂停恢复的会话）时显示，高 72；包含进度、媒体信息与完整播放控制；无媒体时隐藏 | ✅ | — | P0 |
| FR-SHELL-06 | 空状态：三张入口卡片 打开文件 / 打开文件夹 / 最近播放（最近 5 条）；整个主区域可接收拖放 | ✅ | — | P0 |
| FR-SHELL-07 | 主内容区展示：空状态、媒体库列表、目录浏览、播放列表详情、历史、设置、桌面播放舞台（音频/视频）；切换页面不打断播放 | ✅ | — | P0 |
| FR-SHELL-08 | 设置桌面以居中弹窗覆盖层展示（返回键/Esc 关闭），含左侧分类；移动为路由推入页面 | ✅ | ✅ | P0 |
| FR-SHELL-09 | 移动左侧抽屉：品牌行 + 媒体（视频/音频/图片）+ 列表（最近添加/播放列表/历史）+ 设置/关于；分组可折叠；选中项高亮；返回键关闭抽屉 | — | ✅ | P0 |
| FR-SHELL-10 | 移动迷你播放条：有当前媒体时固定于安全区底部，高 64；显示封面、标题、艺术家/来源、播放/暂停、下一首、顶部进度；点击进入全屏播放页 | — | ✅ | P0 |
| FR-SHELL-11 | 移动全屏播放页 `/player`：按当前媒体类型显示音频/视频布局；打开时隐藏迷你条；下滑/返回收起回上一页；播放不中断 | — | ✅ | P0 |
| FR-SHELL-12 | 移动返回键层级：关闭弹层/抽屉 → 关闭全屏页/看图/编辑（编辑有未保存修改时确认）→ 退回上级页面 → 根页面退到后台（不杀进程，保持播放） | — | ✅ | P0 |
| FR-SHELL-13 | 响应式：`compact <600dp`、`medium 600–959dp`、`expanded ≥960dp`；移动外壳在 `medium+` 横屏/平板时抽屉可常驻或使用导航栏（P1 完整适配，P0 保证不溢出） | ✅ | ✅ | P0 |
| FR-SHELL-14 | 拖放文件/文件夹到桌面窗口：高亮投放区，松手后加入并播放（规则见模块 02） | ✅ | — | P0 |
| FR-SHELL-15 | 单实例：再次启动（含双击关联文件）不新开进程，唤醒已有窗口并打开文件 | ✅ | — | P0 |
| FR-SHELL-16 | 窗口置顶开关（画面/标题栏菜单）；移动端横屏/全屏状态正确隐藏系统栏与处理安全区 | ✅ | ✅ | P0 |
| FR-SHELL-17 | 图片查看/编辑以全屏覆盖层展示（深色画布），不显示底栏与侧栏 | ✅ | ✅ | P0 |
| FR-SHELL-18 | 界面切换动效遵循设计系统，支持“减少动画” | ✅ | ✅ | P0 |
| FR-SHELL-19 | 全局快捷键与焦点管理：菜单/对话框/输入框聚焦时不误触发播放快捷键；Esc 逐层关闭 | ✅ | — | P0 |
| FR-SHELL-20 | 迷你模式（仅保留小型悬浮控制条）：P2，不进入 v1.0 | ✅ | — | P2 |

### 1.3 验收标准
- 桌面：拖动标题栏可移动窗口；双击标题栏最大化/还原；关闭后再开恢复上次位置大小（若显示器数量变化则落到可见区域）。
- 桌面：F3 或按钮可收起/展开右侧面板；拖拽面板边缘改变宽度，重启后保持；在“队列”页右键条目菜单完整可用。
- 桌面：从文件管理器拖入多个文件到窗口任意位置 → 按规则构建队列并开始播放；拖入文件夹 → 扫描其媒体并播放。
- 桌面：无媒体启动时底栏不出现，主区空状态可见；通过“打开文件”播放后底栏出现且切换页面不中断播放；停止并清空队列后底栏隐藏。
- 移动：播放后返回列表页，迷你条显示并随切歌更新；点击迷你条进入全屏页；按返回键回到原列表页且播放继续。
- 移动：在根页面按返回键应用退到后台而非退出进程；通知/后台行为符合模块 04。
- 桌面窗口缩到最小 960×600 时，标题栏、侧栏（260）、底栏、内容区无溢出或遮挡；移动字体放大 1.3× 时顶栏/迷你条/全屏页不溢出。
- 路由：从历史/列表/关联文件打开媒体均正确进入对应页面；图片查看/编辑退出后回到打开前页面。

## 二、技术设计

### 2.1 外壳选择与布局状态

```dart
enum FormFactor { compact, medium, expanded } // 由 MediaQuery.size.width 得出
// 外壳：PlatformCapabilities.isDesktop → DesktopShell；isMobile → MobileShell
```

```dart
class ShellLayoutState {
  final bool sidePanelVisible; // 默认 true
  final double sidePanelWidth; // 默认 320，clamp 260..420
  final SidePanelTab sidePanelTab; // queue | playlists | history
  final bool sidePanelUserCollapsed; // 记忆用户主动收起
}
```

- `shellLayoutProvider` 持久化 sidePanel 字段到设置（`general.sidePanel` 或独立 `windowState` 节）。
- 桌面布局：`Scaffold` → `Column[ TitleBar(40), Expanded(Row[ Expanded(ContentRouterOutlet), if(visible) SidePanel ]), if(hasMedia) PlayerBar(72) ]`。`FocusTraversalGroup` 包裹各区域。
- 全屏（视频/图片）时不走这套布局：视频全屏用独立 Overlay/路由隐藏窗口外壳；图片查看器为顶层覆盖层。

### 2.2 桌面标题栏与菜单

- `WindowManager` 配置：`TitleBarStyle.hidden`，`minimumSize` 960×600，`setAsFrameless`（Windows 下使用 window_manager 的 hidden title bar + 自绘 40px 条）。
- 拖拽：`DragToMoveArea(child: ...)`；双击最大化：标题栏背景 `GestureDetector(onDoubleTap: toggleMaximize)`；自绘按钮调用 `windowManager.minimize()/maximize()/unmaximize()/close()`。按钮 46×40，关闭按钮 hover `danger` 底。
- 启动隐藏防闪烁：`windowManager.waitUntilReadyToShow(WindowOptions(...), () async { restoreBounds(); show(); focus(); })`。
- 菜单数据由 `DesktopMenuBuilder` 根据 `PlaybackState` 构建（可用性、勾选态：置顶、全屏、播放模式单选、字幕/音轨子菜单），通过统一 `AppAction` 枚举分发到 `PlaybackService` / 路由 / 设置控制器；菜单与快捷键、右键菜单共用 `AppAction`，保证行为一致。
- 菜单组件：自绘 `SuonaMenuBar`（避免 Flutter 原生菜单栏样式不可控、与深色主题不一致）；点击展开第一层，hover 切换同层其他菜单，子菜单向右展开；键盘：←/→ 切菜单、↑/↓ 选项、Enter 执行、Esc 逐层关闭；点击外部关闭。

### 2.3 右侧面板

- `SidePanel` 顶部：SegmentedTab（队列/播放列表/历史）+ 操作区（当前标签对应：队列→随机/循环指示或清空；播放列表→新建/导入；历史→清空）+ 折叠按钮。
- 宽度拖拽：面板左缘 `MouseRegion(cursor: resizeColumn)` + `GestureDetector(onHorizontalDragUpdate)`，拖动中即时更新，松手写入设置；双击分隔线恢复默认 320。
- 内容：
  - `QueuePanel`：消费 `PlaybackState.queue`，`ReorderableListView` 支持拖拽（仅用户拖拽，不因播放切歌重建 key），右键菜单由 `QueueItemActions` 生成；当前项滚动到可见（首次打开面板时 `ensureVisible`，切歌不强制滚动，除非设置为跟随）。
  - `PlaylistsPanel`：列表目录 + 进入详情；操作见模块 08。
  - `HistoryPanel`：按日期分组、`播到 mm:ss` 标签、勾选“退出时清空播放记录”、清空按钮；见模块 08。
- 空态：队列空 → “还没有播放内容”；历史空 → “暂无播放记录”。

### 2.4 底部播放栏（桌面）

- 结构：顶部通栏进度条（高 4 常规，hover/拖动 8）→ 下方 68px 三栏：左（封面/视频缩略图 40×40 + 标题 + 艺术家/文件名 + 时间，点击标题跳 `/now-playing`）、中（上一首、播放/暂停 40 圆形按钮、下一首、停止）、右（音量按钮+滑杆 96、倍速按钮、字幕/音轨/画面按钮仅视频时显示、截图可选、队列面板开关）。
- 播放/暂停按钮：根据 `status` 显示播放/暂停/重试/加载；加载中显示 16px 进度环覆盖。
- 进度条：拖动时只更新本地 `dragValue` 并显示悬浮气泡（时间）；松手调用 `seek`；`position` 流仍 4Hz 更新非拖动状态。缓冲段用 `buffered`。
- 时间显示等宽数字；时长未知显示 `--:--`。
- 所有按钮 `tooltip` 显示名称与快捷键（如 `播放/暂停 (Space)`）。
- 复用：视频页底部覆盖控制条使用同一组 `PlaybackControls` 无状态组件，仅布局/配色不同。

### 2.5 主内容区与路由落点

- 桌面路由（ShellRoute 内）：`/` HomePage；`/videos` `/audios` `/images` `/recent` `/browse` `/playlists` `/playlists/:id` `/history` `/now-playing`。`/settings` 路由不作为页面而是打开设置弹窗（由 `settingsDialogOpenProvider` 控制 Overlay）；直接访问 `/settings` 时自动打开弹窗并停留在当前页。
- `/now-playing` 渲染 `NowPlayingStage`：`current.type == video` → `VideoStage`；音频 → `AudioStage`；无当前媒体 → 重定向 `/`。桌面点击队列/列表项播放后，路由行为：
  - 视频：若当前不在图片编辑/查看，导航到 `/now-playing`；若用户在全屏视频中切歌，保持全屏。
  - 音频：不强制跳转，保持当前页面（音乐继续）；底栏更新；用户可主动进 `/now-playing`（标题栏菜单“查看正在播放”或点击底栏标题）。
  - 图片：打开图片查看器，不改变播放队列（音频可继续播放）。
- 移动路由：ShellRoute（`/`、媒体库、浏览、列表、历史、设置子页）+ 顶层 `/player`（音频/视频全屏）、`/image/:id`、`/image/:id/edit`。抽屉是 Shell 的 `Drawer`；进入设置/子页用 `push`。
- 深链/启动参数：`LaunchRequest { List<String> files, String? action }` → 由 `FileLaunchCoordinator` 在路由就绪后执行打开（见模块 10）。

### 2.6 移动外壳

- `MobileShell`：`Scaffold(drawer: SuonaDrawer, body: Stack[ SafeArea(top:false, child: content), if (miniPlayerVisible) Positioned(bottom: safeBottom, left:0,right:0, child: MiniPlayerBar) ])`。
- `miniPlayerVisible = playback.current != null && !isFullPlayerRouteOpen`；位于 Shell 构建的底层，当有迷你条时内容列表底部增加 64+safeBottom 的 padding，避免最后一行被遮挡。
- 迷你条：高 64，背景 `surface`，顶部 1px border + 2px accent 进度线（宽度比例按 position/duration，拖动不可）；点击 `context.push('/player')`；播放/暂停与下一首按钮直接调用 `PlaybackService`（不进入全屏页）；Hero 过渡：封面 tag `mini-artwork` → 全屏页封面。
- 顶栏：每页 `SuonaAppBar`（Leading 菜单或返回；Title；Actions 按页面注入）。状态栏使用透明/主题色；非全屏页不隐藏状态栏。
- 全屏播放页：顶层路由，进入时 `SystemChrome.setEnabledSystemUIMode(immersiveSticky)`（视频；音频仅隐藏导航栏或保持状态栏，按设计），退出恢复 `edgeToEdge`；视频页锁定/解锁方向见模块 05。`PopScope(canPop: true)` + 下滑手势用 `GestureDetector` 只从顶部安全区开始拖拽（避免与视频手势冲突）或依赖系统返回；简化：**只用系统返回/左上返回按钮**，不做下滑关闭（减少与视频手势冲突），转场用自底向上滑入。
- 退出到后台：根页面返回 → `SystemNavigator.pop()` 会把 Activity 结束但音频前台服务继续（Android 前台服务独立于 Activity，FlutterEngine 由 audio_service 持有）——需在 M0 验证；若不稳，则调用 `moveTaskToBack` 插件行为（`android_intent` 或平台通道）。设计目标：**在根页面返回 = 退回后台，不销毁播放**。
- 编辑未保存时返回：`PopScope(canPop: false)` → 弹确认“放弃修改？”[继续编辑/放弃]。

### 2.7 焦点、快捷键与返回键

- 桌面根节点包 `Shortcuts(shortcuts: mapFromSettings(hotkeys), child: Actions(actions: AppActions...))`；每个 `AppAction` 绑定到统一 `AppActionDispatcher.execute(action, context)`（与菜单共用）。
- 文本输入（`EditableText` 有焦点）或任何 `ModalRoute` 弹窗/菜单打开时，除 Esc/Enter 外不响应全局播放快捷键；实现：在 `AppActionDispatcher` 检查 `FocusManager.instance.primaryFocus?.context?.widget is EditableText` 及 `modalOpen` 状态。
- 移动 `PopScope` 只在需要拦截的页面使用（编辑页、全屏播放页可选）。抽屉打开时系统返回由 `Scaffold` 自动关闭。

### 2.8 拖放与单实例接入（外壳侧）

- `DropTarget` 包住桌面根 `Stack`：`onDragEntered/Exited/Done` 维护 `isDragging`，显示半透明描边 + “松手播放”提示层（`IgnorePointer`）。`onDragDone` 将 `XFile.path` 列表交给 `OpenRequestHandler`（模块 02）。
- 单实例与命令行参数：见模块 10；`LaunchRequest` 通过全局 `launchRequestProvider` 事件队列进入 `OpenRequestHandler`。

### 2.9 测试点

- Widget 测试：`DesktopShell` 在 960×600 / 1280×800 / 1920×1080 下无溢出；`hasMedia=false` 底栏隐藏、`true` 显示；侧栏收起后内容区扩展。
- Widget 测试：`MobileShell` 在 360×640 与字体缩放 1.3 下迷你条与内容不重叠；`/player` 打开时迷你条不可见。
- 单元测试：路由重定向（无当前媒体访问 `/now-playing` → `/`）；窗口矩形越界校验函数；菜单项启用规则。
- 手动：双击标题栏、拖拽面板宽度、F3、拖入文件夹、双开实例、移动返回层级（抽屉→子页→全屏页→根页退后台）。
