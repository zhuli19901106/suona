# 模块 09 · 设置与快捷键

> 负责：设置项全集与默认值、设置面板信息架构、即时生效与持久化、恢复默认、设置文件 schema 与迁移、桌面快捷键默认表/自定义/作用域/冲突检测、全局热键（P1）。  
> 存储位置与原子写入见架构 7.2；平台集成动作见模块 10。

## 一、技术需求

### 1.1 用户故事
- 我希望改任何设置都立刻生效，不需要点“应用/确定”，下次启动还记得。
- 我希望桌面上的快捷键能按自己的习惯改，改错了能恢复默认，冲突时明确告诉我哪个键被占用了。
- 我希望设置分得清楚：常规、播放、列表、画面、字幕与歌词、声音；桌面还有热键、关联；手机有存储。
- 我手滑改了乱七八样，能一键恢复某一页或全部默认。

### 1.2 界面与交互需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-SET-01 | 桌面设置以居中弹窗覆盖层打开（720×560，圆角 16，`surfaceElevated`；小窗口下自适应缩放不溢出）；左侧分类导航：常规、播放、列表、画面、字幕与歌词、声音、热键、文件关联、关于；右侧内容滚动区；底部左侧“恢复默认设置”，右侧“完成”（关闭）；所有修改即时生效并持久化，无“应用/取消” | ✅ | — | P0 |
| FR-SET-02 | 移动设置是推入式页面：列表（分区）→ 子页；包含：常规、播放、列表、画面、字幕与歌词、声音、存储、关于；控件使用开关、选择行（底部弹层单选）、滑杆、跳转行；修改即时生效 | — | ✅ | P0 |
| FR-SET-03 | 每项设置展示：标题、必要的一句说明（阴影/次要色）；需要下次生效的项显示标签“下次打开视频生效”（如硬件加速） | ✅ | ✅ | P0 |
| FR-SET-04 | 恢复默认：桌面底部“恢复默认设置”与移动设置页底部入口；弹确认“恢复全部设置为默认值？”（可选按分区恢复：子页右上“恢复本页默认”）；恢复后立即生效并保存；不删除播放列表/历史/媒体库/缩略图缓存 | ✅ | ✅ | P0 |
| FR-SET-05 | 设置值非法（如损坏 JSON/越界数字）→ 读取时回落默认并记日志，不崩溃；`schemaVersion` 迁移见设计 | ✅ | ✅ | P0 |
| FR-SET-06 | 设置导入/导出（JSON 备份）（P1）：导出到文件；导入校验 schema 版本与字段，危险覆盖前确认 | ✅ | ✅ | P1 |
| FR-SET-07 | 只读/用户修改后需重启的项：本版本仅“硬件加速（下次打开视频生效）”；窗口/托盘类设置立即作用于当前窗口 | ✅ | — | P0 |
| FR-SET-08 | 设置中显示当前版本号、构建号、开源许可（可滚动）、导出诊断日志、图标与名字；关于页不做检查更新与官网链接 | ✅ | ✅ | P0 |

### 1.3 设置项全集

> 标注 **Win** / **And** 的项只在对应平台显示与生效；`⚙` 表示由运行时状态写回（用户不能直接编辑，但持久化在同一文件）。

#### A. 常规 general

| 键 | 类型/选项 | 默认 | 平台 | 说明/生效 |
| --- | --- | --- | --- | --- |
| `themeMode` | system / light / dark | 首次：Win 置 dark；And 为 system | 双端 | 主题切换即时；system 跟随系统深浅色 |
| `animations` | bool | true | 双端 | 关闭后页面切换/控制层动效仅保留必要淡入 |
| `startPage` | recent / audios / videos / images | recent | And | 移动启动进入的页面（抽屉入口高亮） |
| `rememberWindowBounds` | bool | true | Win | 记忆窗口位置、大小、最大化状态 |
| `sidePanelVisible` ⚙ | bool | true | Win | 右侧面板显隐（F3 同步写回） |
| `sidePanelWidth` ⚙ | int 260–420 | 320 | Win | 面板宽度（拖拽写回，clamp） |
| `sidePanelTab` ⚙ | queue / playlists / history | queue | Win | 面板当前标签 |
| `trayEnabled` | bool | true | Win | 运行期间显示系统托盘图标（关掉后只能通过窗口控制） |
| `closeToTray` | bool | false | Win | 点关闭按钮时最小化到托盘而不是退出（托盘菜单“退出 Suona”才真正退出） |
| `alwaysOnTop` ⚙ | bool | false | Win | 窗口置顶（菜单同步写回） |
| `restoreLastSession` | bool | true | 双端 | 启动恢复上次队列/当前项/模式/位置（暂停态，不自动播放） |
| `clearHistoryOnExit` | bool | false | 双端 | 正常退出时清空全部播放记录与续播进度（历史面板复选框同步写回） |
| `startupAutoPlay` | bool | false | 双端 | 恢复会话后自动开始播放（仅当 `restoreLastSession=true` 且恢复出当前媒体；默认关以免打扰） |

#### B. 播放 playback

| 键 | 类型/选项 | 默认 | 平台 | 说明 |
| --- | --- | --- | --- | --- |
| `defaultMode` | single / singleLoop / sequential / sequentialLoop / shuffle | sequentialLoop | 双端 | 默认播放模式（当前会话模式由用户切换后即时使用并在队列中持久化；本项影响“重置默认”与空会话首次） |
| `seekStepSeconds` | 5 / 10 / 15 / 30 | 10 | 双端 | 移动快退/快进按钮与桌面普通跳转步长（桌面方向键固定 ±5s，Shift ±30s；本项仅影响“快退/快进”按钮动作） |
| `resumeEnabled` | bool | true | 双端 | 关闭后续播规则始终从头，已有续播点不再生效（不清除历史） |
| `skipInvalid` | bool | true | 双端 | 自动播放中遇到打不开的文件自动跳下一个 |
| `rememberSpeed` | bool | false | 双端 | 关闭=切媒体类型重置 1.0；打开=同类型切歌保持速度；重启仍回 1.0（P1 可扩展跨重启记忆） |
| `resumeToast` | bool | true | 双端 | 打开有续播位置的媒体时显示“已从 mm:ss 继续 [从头播放]”提示 |
| `sleepTimerDefaultMinutes` | 5–180 int | 30 | 双端 | 定时停止默认时长（P1） |

#### C. 列表与浏览 list

| 键 | 类型/选项 | 默认 | 平台 | 说明 |
| --- | --- | --- | --- | --- |
| `showExtensions` | bool | false | 双端 | 列表标题显示文件扩展名 |
| `recursiveFolderOpen` | bool | true | 双端 | 打开文件夹/添加到列表/扫描时递归子目录 |
| `includeHidden` | bool | false | Win | 桌面扫描与目录浏览包含 `.` 开头目录/隐藏属性文件（系统/回收站目录始终忽略） |
| `defaultViewMode.audio/video/image` | list / grid | list / list / grid | 双端 | 媒体库默认视图 |
| `sort.audio/video/image` ⚙ | `{by: name|dateModified|size|duration|dateAdded, asc: bool}` | `{by:name, asc:true}` | 双端 | 媒体库/文件夹默认排序；在界面改排序时写回（“按分区记忆”） |
| `rememberSort` | bool | true | 双端 | 关=每次进入恢复默认名称升序，不写回 |
| `showFolderCounts` | bool | true | 双端 | 文件夹行显示“N 首/个” |
| `imageViewerSwipe` | bool | true | And | 图片查看器在适应屏幕时支持左右滑切换（P1 开关也可用于桌面触屏） |

#### D. 画面 video

| 键 | 类型/选项 | 默认 | 平台 | 说明 |
| --- | --- | --- | --- | --- |
| `hwAccel` | auto / off（bool） | true（auto） | 双端 | 硬件加速；**下次打开视频生效**（界面显示标签）；关闭=软件解码 |
| `autoLandscape` | bool | true | And | 进入移动视频播放页自动横屏（返回恢复竖屏） |
| `overlayAutoHideSeconds` | 2–10 int | 3 | 双端 | 播放中控制层自动隐藏延时（秒） |
| `mouseWheelVolume` | bool | true | Win | 视频区域滚轮调音量 ±5 |
| `defaultAspect` | fit / crop / ratio16x9 / ratio4x3 | fit | 双端 | 新打开视频的画面比例（会话内改动不回写） |
| `screenshotFormat` | png / jpeg | png | 双端 | 截图格式（JPEG 质量固定 92） |
| `screenshotDir` | path? | null（默认 图片/Suona/Screenshots） | Win | 自定义截图目录；无效/不可写自动回退默认并提示 |
| `autoLoadSiblingSubtitles` | bool | true | Win | 打开视频自动发现同目录同名字幕 |
| `pauseOnBackground` | bool（只读说明，不提供开关） | true | And | 视频切后台自动暂停（固定行为，仅说明） |

#### E. 字幕与歌词 subtitle

| 键 | 类型/选项 | 默认 | 平台 | 说明 |
| --- | --- | --- | --- | --- |
| `subtitleSize` | small / medium / large | medium | 双端 | 字幕字号（16 / 22 / 30 逻辑像素） |
| `subtitleColor` | white / yellow / green | white | 双端 | 字幕颜色 |
| `subtitleOutline` | bool | true | 双端 | 描边/阴影提升可读性 |
| `subtitleBackground` | bool | true | 双端 | 半透明黑底条 |
| `subtitleDelayStep` | 0.1 / 0.5 | 0.1 | 双端 | 延迟微调按钮步长（滑杆与 ±按钮） |
| `lyricsEnabled` | bool | true | 双端 | 是否尝试读取并显示歌词（P1 歌词解析；关闭则始终“暂无歌词”） |
| `lyricsAutoScroll` | bool | true | 双端 | 歌词随播放滚动（P1） |

#### F. 声音 audio

| 键 | 类型/选项 | 默认 | 平台 | 说明 |
| --- | --- | --- | --- | --- |
| `volume` ⚙ | 0–100 | 80 | 双端 | 当前音量（底栏/手势/快捷键修改后写回） |
| `muted` ⚙ | bool | false | 双端 | 当前静音状态 |
| `pauseOnHeadphoneUnplug` | bool | true | And | 拔出耳机/蓝牙断开时暂停 |
| `resumeOnInterruption` | bool | false | And | 短暂音频打断结束后自动恢复（P1；永久抢占始终暂停） |
| `audioFocusDuck` | bool | true | And | 导航播报等短暂压低音量而非暂停（P1，由音频焦点策略决定） |
| 音频输出设备 / 均衡器 / 音频延迟默认值 | — | — | — | P2，不在本版本设置中 |

#### G. 热键 hotkeys（仅桌面）

| 键 | 说明 |
| --- | --- |
| `bindings` | `Map<ActionId, Chord>`，未绑定的 Action 不存或存 null；默认见 1.4 |
| `global.enabled` | bool，默认 false；启用系统级全局热键 |
| `global.bindings` | `Map<ActionId, Chord>`，默认空（P1） |

- 记录：点击某行进入录制态（“请按下新的快捷键… Esc 取消 / Backspace 清除”）；只按修饰键忽略；Esc 取消；Backspace/Delete 清空绑定；同一作用域内冲突时提示“与「播放/暂停（Space）」冲突”并拒绝保存；跨作用域允许同键。每行右侧重置单项按钮。
- 作用域：`app`（始终，非输入/非模态）、`player`（外壳与视频/音频播放页，图片查看器/编辑器打开时暂停）、`viewer`（图片查看器，覆盖全局）、`editor`（图片编辑器）。`global` 为系统级（P1，仅 播放/暂停、停止、上一首、下一首 可注册）。
- 热键管理页底部：[恢复默认快捷键]。

**1.4 默认快捷键表**

| 作用域 | Action | 默认键 | 行为 |
| --- | --- | --- | --- |
| app | `openFile` | Ctrl+O | 打开文件（模块 02） |
| app | `openFolder` | Ctrl+Shift+O | 打开文件夹 |
| app | `toggleSidePanel` | F3 | 桌面右侧面板显隐 |
| app | `openSettings` | F2 | 打开设置（参考 Gee） |
| player | `playPause` | Space | 播放/暂停（completed 时重播） |
| player | `stop` | （未绑定） | 停止 |
| player | `next` | N | 下一首 |
| player | `previous` | P | 上一首 |
| player | `seekBack5` | ← | 后退 5 秒 |
| player | `seekForward5` | → | 前进 5 秒 |
| player | `seekBack30` | Shift+← | 后退 30 秒 |
| player | `seekForward30` | Shift+→ | 前进 30 秒 |
| player | `volumeUp` | ↑ | 音量 +5 |
| player | `volumeDown` | ↓ | 音量 −5 |
| player | `toggleMute` | M | 静音切换 |
| player | `toggleFullscreen` | F | 视频全屏切换（F11 始终等效，不占用绑定） |
| player | `screenshot` | S | 视频截图 |
| player | `speedDown` | [ | 倍速 −0.25× |
| player | `speedUp` | ] | 倍速 +0.25× |
| player | `seekPercent0…9` | 0…9 | 跳转到 0%、10%…90% |
| viewer | `prevImage` | ← | 上一张 |
| viewer | `nextImage` | → | 下一张 |
| viewer | `zoomIn` | = | 放大（也响应 +） |
| viewer | `zoomOut` | - | 缩小 |
| viewer | `zoomFit` | 0 | 适应屏幕 |
| viewer | `zoomActual` | 1 | 实际大小 |
| viewer | `rotateImage` | R | 顺时针旋转 90° |
| viewer | `imageInfo` | I | 信息面板 |
| viewer | `editImage` | E | 进入编辑 |
| viewer | `toggleFullscreen` | F | 窗口全屏（F11 始终等效） |
| editor | `undo` | Ctrl+Z | 撤销 |
| editor | `redo` | Ctrl+Shift+Z | 重做（Ctrl+Y 固定别名） |
| editor | `save` | Ctrl+S | 打开发出面板（导出） |
| editor | `compare`（按住） | \ | 按住显示原图，松开恢复（key down/up） |

- 固定不可改键：Esc（退全屏/关面板/关弹层）、Enter（确认）、F11（全屏）、编辑器 Ctrl+Y（重做别名）、方向键在菜单/列表内的导航。
- 编辑器/查看器打开时 `player` 作用域暂停响应（正在播放的音频不受影响）。

### 1.5 验收标准
- 修改主题、自动隐藏秒数、字幕大小等立即反映；强杀并重启后仍保持；修改“硬件加速”显示“下次打开视频生效”标签，切换的视频在重新打开后体现。
- 恢复默认：确认后所有可编辑项回到默认（播放列表/历史/库不受影响）；按分区恢复只影响当前分区；主题/音量/窗口等也即时应用。
- 快捷键：把 `playPause` 改为 `K` 后 Space 不再控制播放、K 生效，重启保持；与同作用域已有键冲突时弹出冲突提示且不保存；Backspace 清除后该动作无快捷键；恢复本页默认恢复全表；录制中 Esc 退出录制不改原值。
- 在搜索框/重命名对话框输入“n”“p”“s”不会触发下一首/上一首/截图；查看器打开时方向键只切图不 seek 后台音频；编辑器里 Ctrl+Z 撤销编辑而非全局操作。
- Android 设置页不出现热键、文件关联、窗口/托盘相关项；桌面不出现存储权限页；旧版本 `settings.json`（schemaVersion 更低）读取后自动迁移并保存新版本；损坏 JSON 不会导致启动失败。

## 二、技术设计

### 2.1 设置模型与持久化

```dart
class AppSettings {
  final GeneralSettings general;
  final PlaybackSettings playback;
  final ListSettings list;
  final VideoSettings video;
  final SubtitleSettings subtitle;
  final AudioSettings audio;
  final HotkeySettings hotkeys;
  // 平台状态（不持久化）：window state 写回 general；缓存统计实时计算
  AppSettings copyWith({...});
  Map<String, dynamic> toJson();
  factory AppSettings.fromJson(Map<String, dynamic> json, {required int fromVersion});
}
```

- 文件：应用支持目录 `settings.json`（Windows 通常 `%APPDATA%\Suona\settings.json`，Android `files/suona/settings.json`）。顶层 `{"schemaVersion": 1, ...sections}`。
- **读取**：启动时 `SettingsStore.load()`：文件不存在 → `AppSettings.platformDefaults(Platform)`（Windows `themeMode=dark`，Android `system`）+ 其余默认；解析失败 → 备份为 `settings.corrupt-<ts>.json`，日志记录，使用默认值；字段缺失/类型不符 → 逐字段回落默认（健壮解析器：每节一个 `fromJson`，内部对每个字段做 `as bool? ?? default` 与范围 clamp）。
- **写入**：`SettingsController.update((s) => s.copyWith(...))` 同步更新内存状态（Riverpod `Notifier<AppSettings>`），通知监听者（theme、playback、windowManager 等）立即反应；防抖 300ms 写盘：序列化 → `settings.json.tmp` → flush → rename 覆盖（Windows rename 覆盖已存在文件失败时：删除旧文件前先保留 `.bak`，或使用 `File.replace` 语义：tmp → 先写 `settings.bak` 再替换）；退出时强制 `flushNow()`。
- **迁移**：`SettingsMigrator.migrate(json, fromVersion)` 逐版本链式纯函数；当前 v1；每个迁移有单测（使用 fixture JSON）。新增字段必须提供默认值；删除字段在迁移中忽略。
- **与运行时状态的双向写回**：`volume/muted` 通过 `PlaybackService` 写回（节流 300ms）；`sort.*`、`sidePanel*`、`alwaysOnTop` 通过各自控制器写回；读取时设置变化再同步到运行时（如 `volume` 外部导入后应用到播放器）。注意避免回环：写回时值相同则不触发。
- **平台可见性**：`SettingsCatalog` 声明每项的 `platforms`（win/android）与分组；桌面/移动设置页由同一份 catalog 生成行，自动隐藏不属于当前平台的项。每个设置项元数据：`key, section, title, subtitle?, platforms, type, defaultValue, requiresRestart?, range/enum`；控件按类型渲染（Switch / 下拉选择 / 分段 / 滑杆 / 路径选择 / 动作行）。这样新增设置项只改模型+默认+界面由 catalog 驱动（特殊行可自定义 builder）。
- **恢复默认**：`AppSettings.defaultsFor(platform, section?)`；确认后 `controller.replace(defaultsFor(section))`（保留其他分区），写盘并通知。

### 2.2 设置页信息架构（与设计系统一致）

- 桌面弹窗（`SettingsDialog`）：`Dialog` 720×560 最大 `MediaQuery.size - 48` 限制；左导航 180 宽（分类列表，选中 accent 底/文字）；右内容 `ListView`（分组标题 + `SettingRow`，行高约 56–64，说明 12 号 secondary）；底部条：左“恢复默认设置”（文字按钮 danger？次级），右“完成”（accent 主按钮）。打开时默认选中上次分区（不持久化亦可）；路由 overlay 用 `showDialog` 或 `settingsDialogProvider`；Esc/点外部/完成 关闭；关闭前若正在录制热键则先取消录制。
- 移动设置（`SettingsPage`，路由 `/settings`）：`ListView` 分区列表（常规/播放/列表/画面/字幕与歌词/声音/存储/关于）→ 子页 `/settings/:section`；子页 `AppBar` 标题 = 分区名 + 行列表；底部“恢复本页默认”；存储页为信息行（权限状态、缓存大小、清理缓存、通知权限、跳系统设置）。
- 关于页：图标（glyph）、`Suona`、版本 `0.1.0 (build N)`、一句 slogan“只给自己用的本地播放器”、[查看开源许可]（`showLicensePage` 自定义风格 + libmpv/FFmpeg LGPL 声明文本）、[导出诊断日志]（P1；桌面写 zip 到下载/文档目录并提示；移动分享/复制到可访问目录）、[打开日志目录]（桌面）。

### 2.3 快捷键系统设计

```dart
enum ShortcutScope { app, player, viewer, editor, global }
enum HotkeyAction { openFile, openFolder, toggleSidePanel, openSettings, playPause, stop, next, previous,
  seekBack5, seekForward5, seekBack30, seekForward30, volumeUp, volumeDown, toggleMute, toggleFullscreen,
  screenshot, speedDown, speedUp, seekPercent0, /*…9*/ prevImage, nextImage, zoomIn, zoomOut, zoomFit,
  zoomActual, rotateImage, imageInfo, editImage, undo, redo, save, compare }

class HotkeyChord {
  final LogicalKeyboardKey key; final bool ctrl, shift, alt, meta;
  String toStorage();   // 规范化: "Ctrl+Shift+ArrowLeft" / "Space" / "["
  static HotkeyChord? tryParse(String);
  SingleActivator toActivator(); // 旧版 Flutter 用 SingleActivator；如需长按(compare)另用 RawKeyboard/HardwareKeyboard
}
```

- 默认表以 `HotkeyAction → (scope, HotkeyChord?)` 的纯 Dart catalog 定义；`settings.hotkeys.bindings` 仅保存与默认不同或全部保存（选择保存全量 `ActionId → chord|null` 简化；缺省回退默认）。
- 注册两种方式：
  1. **Flutter `Shortcuts` + `Actions`（主方式，作用域内按键）**：根 `Focus` 内为当前活跃作用域构建 `ShortcutManager` 映射；快捷方式激活时先经 `ShortcutGate.shouldHandle(context, action)`：`primaryFocus` 是否为 `EditableText`、是否有模态路由/菜单、当前 overlay（查看器/编辑器/对话框）是否允许该作用域；不允许则返回 `KeyEventResult.ignored`。用 `CallbackAction` 调 `AppActionDispatcher.run(action)`。
  2. **`HardwareKeyboard.instance.addHandler`（用于 compare 按住 / key-up 语义与特殊键如 `[`/`]`/`\`）**：仅编辑器 compare 使用按下/松开状态；其余统一用 Shortcuts。M0 验证 `SingleActivator` 对 `[`、`\`、`,` 等标点键以及 Shift+Arrow 的匹配（必要时统一改用 HardwareKeyboard 处理器并按作用域分派，代码封装在 `HotkeyRouter` 中，不影响设置模型）。
- **作用域激活**：`activeScopesProvider`：始终 `app`；当顶层路由为 ShellRoute 或 `/player` 且无对话框/菜单时含 `player`；查看器路由为栈顶时 `viewer`（并排除 `player`）；编辑器为栈顶时 `editor`（并排除 `player`）。`HotkeyRouter` 在 `activeScopes` 变化时重建映射，避免查看器里按 ← 触发后台音频 seek。
- **冲突检测**：`findConflict(scope, chord, action, bindings)` 比较同作用域内其他 action 的生效 key set（`SingleActivator` 等价性按 key+modifiers 归一化：Ctrl/Shift/Alt/Meta 顺序无关；Shift+标点与标点符号的差异：记录时取 `LogicalKeyboardKey`，统一按物理键处理）。冲突时返回占用者用于文案。
- **录制**：`HotkeyRecorderDialog`（或行内态）用 `KeyboardListener`/`HardwareKeyboard` 捕获原始 key down：忽略纯修饰键；Esc 取消；Backspace/Delete 清空；构造 `HotkeyChord` 并校验冲突 → 通过则 `settings.updateHotkeys(action, chord)`；显示当前绑定的键帽（`KeyCap` 组件）。录制期间暂停全局 Shortcuts（Focus 在对话框内，`ShortcutGate` 自动禁止玩家作用域）。
- **全局热键（P1）**：`hotkey_manager` 在设置启用时注册映射（仅 `HotkeyAction.playPause/stop/next/previous`）；注册失败（被其他程序占用）→ SnackBar 报错并回滚该项为未绑定；退出时 `unregisterAll`；`global.enabled` 默认 false 不注册任何东西。
- **AppActionDispatcher**：把 `HotkeyAction` 映射到业务动作（与菜单/按钮同源）：
  - `playPause` → `playback.togglePlayPause()`；`next/previous/stop`；`seekBack/Forward` → `playback.seekBy(±Duration)`（clamp 0..duration）；`seekPercentN` → `seek(duration * N/10)`（无媒体 no-op；仅当前媒体可 seek 时）；音量 ±5、静音；`speedDown/Up` → `setRate(clamp(rate∓0.25))` 并显示倍速 OSD（若在视频页通过 `OsdBus` 全局事件显示）；`screenshot` → 若当前为视频且视频页/播放中 → `ScreenshotController.capture()`（不在视频页也可截图当前视频帧？——仅当前媒体为视频时可用）；`toggleFullscreen` → 若在视频页/舞台切换全屏，若在查看器切换窗口全屏，否则忽略；`openFile/openFolder/toggleSidePanel/openSettings` → 对应服务/路由；查看器/编辑器动作 → 通过 `ViewerController`/`ImageEditController` 的当前实例 Provider（`currentViewerControllerProvider`）执行，实例不存在则忽略。

### 2.4 测试点

- 单测：`AppSettings.fromJson` 健壮性（缺字段、错误类型、越界值 clamp、旧版本 fixture 迁移、未知字段忽略）；`HotkeyChord.toStorage/tryParse` 往返与修饰键顺序归一化；`findConflict` 同作用域冲突/跨作用域不冲突；默认表每个 action 的默认键均能解析且无同作用域重复；`ShortcutGate` 在 EditableText 聚焦、模态打开、查看器/编辑器打开时的判定矩阵。
- Widget：桌面设置弹窗 9 个分类切换与“恢复默认”确认；设置项按平台过滤（Windows 不出现存储、Android 不出现热键/关联）；录制对话框 Esc/Backspace/冲突提示。
- 手动：全部默认快捷键逐项回归；自定义后立即生效与重启保持；F2/F3/Esc 在页面/对话框层级正确；I ME 中文输入下输入框不被快捷键截获。
