# 模块 08 · 播放列表与历史记录

> 负责：命名播放列表（创建/重命名/删除/条目增删/排序/去重/失效清理/队列另存/导入导出）与播放历史（分组、续播显示、单条删除、清空、退出清空）。  
> 队列与播放模式在模块 03；列表/历史面板的桌面布局在模块 01；续播/进度写入规则在模块 03。

## 一、技术需求

### 1.1 用户故事
- 我把常听的一个课程文件夹的音频整理成一个播放列表“法律课”，下次直接从列表点“播放全部”或“随机播放”。
- 我当前队列排得不错，想把它保存成一个播放列表，不用再选一次文件。
- 我删掉了一个播放列表，但文件还在——列表只是列表，不能动我的文件。
- 我的移动硬盘拔了，列表里那些条目显示为失效，我可以一键清理失效项；没失效的照常播放。
- 我能从播放记录里接着上次的地方继续看；不想要记录时能单条删或一键清空；我也可以设置退出时自动清空播放记录。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-PL-01 | 播放列表集合页（桌面右侧面板“播放列表”标签；移动抽屉→播放列表）：按最近更新倒序显示名称、条目数、总时长（估算）；空状态提示；入口：新建、导入（P1） | ✅ | ✅ | P0 |
| FR-PL-02 | 新建列表：输入名称（去首尾空格、非空、最大 100 字符、可与已有重名？——不允许重名，提示“已存在同名播放列表”，忽略大小写/全半角简单 trim 比较）；创建后自动进入该列表页（空） | ✅ | ✅ | P0 |
| FR-PL-03 | 重命名（同一校验规则）；删除（确认对话框：“删除播放列表「名称」？列表中的文件不会被删除。”）；删除当前正在播放来源的列表时播放不中断，只解除来源关联（队列仍保留条目） | ✅ | ✅ | P0 |
| FR-PL-04 | 列表详情页：顶栏 返回、名称（可点击重命名菜单）、条目数；顶部/底部操作：播放全部（顺序从头）、随机播放、添加文件、添加文件夹、导入、更多（重命名/删除/排序/去重/清理失效/清空列表/导出 P1）；桌面列表页显示于主内容区，右侧面板高亮当前列表 | ✅ | ✅ | P0 |
| FR-PL-05 | 列表条目操作（单条）：播放（重建队列并从此条开始）、从列表移除、在文件夹中显示（桌面可定位时）；条目显示：类型图标/缩略图、标题、时长或大小、缺失标记（“文件不存在”灰显/删除线样式）；右键桌面 / 长按或尾部 ⋮ 移动端 | ✅ | ✅ | P0 |
| FR-PL-06 | 添加来源：添加文件（文件选择器多选，仅媒体文件）；添加文件夹（扫描其下媒体，忽略图片？——列表可包含图片吗？定义：播放列表仅收录音频/视频（可播放媒体），图片不入列表并提示忽略数量；在支持“图片列表”前保持语义简单）；从媒体库/目录多选“添加到播放列表”（P1，移动/桌面多选后选择目标列表） | ✅ | ✅ | P0（多选入口 P1） |
| FR-PL-07 | 拖拽重排：桌面拖拽列表项手柄/行重排；移动长按拖动重排（ReorderableListView）；顺序持久化 | ✅ | ✅ | P0 |
| FR-PL-08 | 排序：按 名称、添加时间、时长、文件大小；升/降序；排序作用于列表当前条目并持久化（确认？排序直接改变列表顺序，作为一次显式操作不提供撤销，弹确认仅对 >1 项时提示“排序将改变当前顺序”） | ✅ | ✅ | P0（基础排序；大小/时长为 P1 可选） |
| FR-PL-09 | 去重：保留每组重复（按 uri 规范化后比较）第一次出现的条目，移除其余；提示“已移除 N 个重复项” | ✅ | ✅ | P1 |
| FR-PL-10 | 失效条目：`invalid` 标记（桌面 file:// 不存在/不可读；Android content:// 无法访问/文件不存在）；详情页顶部提示条“N 个条目已失效 [清理]”；清理前确认；播放时自动跳过失效条目（不阻塞其他条目），连续全部失效时提示“列表中没有可播放的文件”；扫描失效为异步并带结果提示 | ✅ | ✅ | P0 |
| FR-PL-11 | 清空列表（确认，保留列表本身）；删除列表（确认） | ✅ | ✅ | P0 |
| FR-PL-12 | 队列另存为列表：队列面板菜单/移动队列页“另存为播放列表…” → 输入名称（默认 `队列 yyyy-MM-dd HH:mm`）→ 以当前队列顺序与条目快照创建新列表，不改动播放 | ✅ | ✅ | P0 |
| FR-PL-13 | 从当前播放/正在播放的媒体“添加到播放列表”：菜单列出所有列表 + “新建播放列表…”；已存在同一 URI 时提示/去重跳过 | ✅ | ✅ | P0（入口可先放队列/列表右键与详情页更多） |
| FR-PL-14 | M3U/M3U8 导入（P1）：选择 `.m3u/.m3u8` 文件（桌面/Android 文件选择），解析 `#EXTINF:duration,title`、`#EXTM3U`；相对路径相对 m3u 文件所在目录解析（桌面）；绝对路径/`file://`（桌面）、`content://` URI（Android 保留）；不支持的条目跳过并计数；导入为新播放列表（默认名 = 文件名去扩展名），导入后标记失效项；PLS 导入 P1 基础（`FileN=`、`TitleN=`、`LengthN=`） | ✅ | ✅ | P1 |
| FR-PL-15 | M3U8 导出（P1）：导出当前列表为 UTF-8 M3U8（`#EXTM3U`、`#EXTINF:duration,title`、路径行）；桌面写文件选择位置；Android 通过 SAF `ACTION_CREATE_DOCUMENT` 写文件；图片不入列表 | ✅ | ✅ | P1 |
| FR-PL-16 | 历史页（桌面右侧面板“历史”标签 / 移动抽屉→历史记录）：按 今天 / 更早 分组；行内容：类型图标/缩略图、标题、状态标签（`已播完` / `播到 mm:ss` / `播放过`）、相对时间（今天内：`刚刚`、`N 分钟前` 或 `HH:mm`；更早：`昨天`? 简化按参考：只显示时间/日期 `M月D日`）；按最近播放时间倒序；当前正在播放（且未结束）的条目高亮 accent 并显示“正在播放” | ✅ | ✅ | P0 |
| FR-PL-17 | 历史条目点击：按该条单条播放（video 进播放页、audio 进播放页/保持页面；自动续播，规则见模块 03）；桌面右键：播放、从历史移除、在文件夹中显示；移动长按/尾部 ⋮：播放、从历史移除 | ✅ | ✅ | P0 |
| FR-PL-18 | 从历史移除单条（同时清除该条续播进度）；清空全部历史（确认：“清空全部播放记录？续播进度也会一并清除。”）；清空当前正在播放条目的记录后，继续播放的进度保存会重新写入新记录（正常） | ✅ | ✅ | P0 |
| FR-PL-19 | 退出时清空播放记录：设置项（默认关），桌面历史面板底部复选框与设置页同步；开启后应用正常退出时清空全部 `playback_progress`（不弹确认）；异常崩溃/强杀不保证清空 | ✅ | ✅ | P0 |
| FR-PL-20 | 历史不记录图片查看（只看图片不写播放历史）；被自动跳过的损坏文件不写入“播放过”历史（更新历史在确认可播放后再落库——见设计） | ✅ | ✅ | P0 |
| FR-PL-21 | 历史最多保留最近 N 条？（不设上限，随续播进度表只保留每个媒体一条记录；清空手动） | ✅ | ✅ | P0 |
| FR-PL-22 | 从播放列表播放：列表详情点“播放全部”→ 以列表顺序重建队列（`originPlaylistId` 记录），当前模式保持设置默认/上次模式？—— 定义：播放全部使用顺序播放/顺序循环按当前 `PlayMode`（若当前为 shuffle 则仍随机，提示？简化：播放全部调用 `playQueue(mode: 当前 mode)`；随机播放按钮显式设为 shuffle 并开始随机）。详见设计 | ✅ | ✅ | P0 |
| FR-PL-23 | 列表卡片/详情头部展示：名称、条目数、总时长（可播条目时长求和，未知时长忽略）；更新 `updated_at` 于任何条目/名称变化 | ✅ | ✅ | P0 |
| FR-PL-24 | 不做的：跨端同步播放列表、云端列表、在线列表分享、自动从文件夹生成列表（P2）、图片列表/图集、播放列表封面自定义 | — | — | 不做/P2 |

### 1.3 验收标准
- 新建同名（忽略大小写与首尾空格）列表被拒绝并提示；名称超长截断/拒绝按规则；删除列表后其快照/条目无残留，但媒体文件仍在，历史仍在。
- 添加 20 个文件 + 1 个文件夹（内含 5 个音频、2 个视频、2 张图片）→ 列表增加 27 条可播条目，提示忽略 2 张图片；条目顺序：文件按选择/自然顺序在前、文件夹扫描结果在后（规则固定并测试）。
- 列表 30 条拖到第 2 位 → 重启后顺序保持；排序按名称升序后顺序正确且重启保持。
- 移走列表中某一个文件 → 重新进入列表/点清理失效：该条标“文件不存在”，可清理掉；从这里点播放全部自动跳过它且其余正常。
- 当前队列 5 条“另存为播放列表” → 新列表 5 条顺序一致；继续播放不受影响。
- 导入含 3 条相对路径 + 1 条不存在路径 + 1 条不支持扩展名的 M3U → 新列表包含 3 条有效 + 1 条失效（标记），跳过 1 条并提示；导出再导入条目一致（路径解析正确）。
- 历史：播放 A 到 02:00 后切到 B，A 显示“播到 02:00”，B 显示“正在播放”（若在播）；播完 B 显示“已播完”；点 A 从 02:00 续播；删除 A 后列表消失且重新打开 A 从头开始；清空全部后历史为空且所有续播点消失；开启退出清空后重启历史为空。
- 今天/更早分组按本地时区午夜切分，跨午夜后旧记录落入“更早”。

## 二、技术设计

### 2.1 数据模型与存储（对应架构 7.1）

```dart
class Playlist {
  final String id;            // uuid v4
  final String name;
  final int createdAtMs, updatedAtMs;
  final int itemCount;        // 查询聚合
  final int totalDurationMs;  // 聚合（忽略 null/0）
}

class PlaylistItem {
  final String playlistId;
  final int position;
  final String uri;           // 规范化 URI（file:///... 或 content://...）
  final String mediaKey;      // sha1(normalizedUri)
  final String title;
  final MediaType type;       // 仅 audio | video
  final int? durationMs;
  final int addedAtMs;
  // 运行时补充（不落库）：invalid: bool?
}

enum HistoryStatus { played, inProgress, completed }
class HistoryEntry {
  final String mediaKey, uri, title;
  final MediaType type;
  final Duration position, duration;
  final DateTime playedAt;
  final bool completed;
  HistoryStatus get status => completed ? HistoryStatus.completed : (position >= 5s ? HistoryStatus.inProgress : HistoryStatus.played);
}
```

- 表结构沿用架构 7.1；`playlist_items` 以 `(playlist_id, position)` 主键，删除/重排时在事务内重写该列表的 position（0..n-1）；`playlists.name` 唯一性由应用层校验（不建 DB UNIQUE 以避免大小写/空白差异的迁移麻烦，也可建 `name COLLATE NOCASE` 唯一索引，设计采用应用层校验 + 单测）。
- 所有写操作在 drift `transaction` 中，并更新 `playlists.updatedAtMs = now`；列表查询按 `updatedAtMs DESC, name COLLATE NOCASE ASC`。
- URI 规范化：桌面 `file://` 由绝对路径生成，统一 `/` 分隔与盘符大写；Android `content://` 原样；`mediaKey = sha1(utf8(normalizedUri))`。本地路径比较用于去重/失效检测。

### 2.2 仓储接口

```dart
abstract interface class PlaylistRepository {
  Stream<List<Playlist>> watchPlaylists();
  Stream<PlaylistWithItems?> watchPlaylist(String id);
  Future<Playlist> create(String name);
  Future<void> rename(String id, String name);
  Future<void> delete(String id);
  Future<AddResult> addItems(String id, List<PlaylistItemDraft> items); // 去重：已存在同 uri 跳过；返回 added/skipped
  Future<void> removeAt(String id, int position);
  Future<void> reorder(String id, int oldIndex, int newIndex);
  Future<void> sort(String id, PlaylistSort sort, {required bool ascending});
  Future<int> dedupe(String id);
  Future<int> removeInvalid(String id, List<int> positionsOrUris);
  Future<void> clearItems(String id);
  Future<Playlist> duplicateQueueAsPlaylist(String name, List<QueueEntry> queue);
  Future<List<ImportedItem>> importM3u(File/bytes, {String? baseDir}); // 返回草稿，由调用方创建列表
  Future<String> exportM3u8(String playlistId); // 生成 M3U8 文本
}
```

- 名称校验纯函数 `validatePlaylistName(name, existingNames, {excludeId})` → `ok | empty | tooLong | duplicate`，中文错误文案由 UI 层映射。
- 队列另存：直接使用 `QueueState.entries` 顺序与快照字段（title/type/duration/uri）；空队列禁用入口。
- 失效检测：`PlaylistInvalidChecker.check(items)` 30 条并发限流：
  - 桌面：`File.fromUri(path).exists()`（不在主 isolate 做大量 I/O；批量 `Future.wait` 限并发 8；10k 条目时逐条流式节流）。
  - Android：`content://` 通过 `FileAccessService.exists(uri)`（Kotlin `ContentResolver.openAssetFileDescriptor`/`openFileDescriptor` 或 `DocumentsContract` 查询；SAF 目录文件需目录授权有效，捕获 SecurityException → invalid）。
  - 结果只存在内存（`invalidUrisProvider` / 列表页局部状态），不写库；进入列表详情/手动清理/播放前检查时计算；清理时调用 `removeInvalid` 按 uri 集合删除。
  - 播放时跳过失效：`PlaybackService` 在 `_openCurrent` 失败时自动跳过（模块 03）已覆盖“播放中发现失效”；列表页“播放全部”前不预检全部（避免慢），直接播放，遇到失效由模块 03 跳过并提示（“已跳过 N 个”聚合提示可在队列/列表层监听错误事件累加，P1）。P0 依赖模块 03 自动跳过即可。

### 2.3 导入导出格式

**M3U/M3U8 解析（P1）**：`M3uParser.parse(String text, {String? baseDir})` → `List<M3uEntry { duration, title, pathOrUri }>`
- 按行 trim，忽略空行；`#EXTM3U` 忽略；`#EXTINF:<seconds>,<title>` 保存到下一路径条目；`#` 其他注释忽略；支持 `#EXTGRP` 忽略。
- 路径解析：`content://`、`file://` 保留（file:// 转本地路径）；Windows 绝对路径 `C:\...` 或 `C:/...` 识别；`/abs/path` 桌面直接；相对路径相对 baseDir；`http(s)://` 不支持（跳过并计数）。
- 条目类型由模块 02 的扩展名分类决定；图片/不支持扩展名跳过并计数；缺失文件仍导入（后续标失效）。
- `M3uWriter.write(items)`：输出 `#EXTM3U\n`，每条 `#EXTINF:{seconds},{title}\n{uri}\n`；桌面导出写入规范路径（绝对路径；若原为 file:// 则输出本地路径便于其他播放器使用）；Android 输出 content URI；UTF-8 无 BOM（兼容 VLC/PotPlayer 等）。
- PLS 解析（P1）：INI 风格 `[playlist]`、`FileN=`、`TitleN=`、`LengthN=`、`NumberOfEntries=`，按编号排序导入；不支持相对路径导出 PLS。

### 2.4 播放列表 UI 与操作流

- **桌面右侧面板（PlaylistsPanel）**：列表目录（名称、`N 项 · 总时长`、右键菜单：重命名/删除/播放全部/随机播放/导出(P1)）；点击进入详情（面板内二级页，顶部返回 + 标题 + ⋮ 更多）。主内容区也有完整列表详情页（`/playlists/:id`），面板点击条目时主区同步导航；入口一致性由共享 `PlaylistActions` 服务完成。
- **移动**：列表目录页 + 详情页（路由推入），详情页顶部信息（名称、条目数、总时长）+ 操作按钮行（播放全部 / 随机 / 添加）放 AppBar 下方或折叠头；条目 `ReorderableListView`（长按拖动手柄）；尾部 `⋮`/长按 BottomSheet 操作。
- **操作定义集中** `PlaylistActions`（Riverpod service）：`createInteractive`, `renameInteractive`, `deleteWithConfirm`, `addFilesInteractive`, `addFolderInteractive`, `playAll(playlist, {shuffle})`, `playItem(playlist, index)`, `saveQueueAsPlaylist`, `sortInteractive`, `cleanInvalidInteractive`, `importInteractive`, `exportInteractive`。
  - `addFilesInteractive`：文件选择（类型 audio+video）→ 生成草稿快照（title=文件名去扩展名，duration 未知暂 null，后续可更新/播放时补全）→ `addItems`；不把图片纳入（忽略并提示）。
  - `addFolderInteractive`：模块 02 扫描得到音视频并按自然排序 → 草稿批量追加（一次事务）。
  - `playAll(playlist, {shuffle=false})`：
    - 读取当前条目快照（保持列表顺序）→ 构造 `QueueEntry` 列表（`originPlaylistId = playlist.id`）。
    - `mode`：若 `shuffle=true` → `setMode(shuffle)` 后 `playQueue` 随机；否则使用当前 `PlaybackState.queue.mode`（若当前是 shuffle，则“播放全部”也会随机，这是用户当前模式选择，不静默改模式；UI tooltip “随机播放”单独按钮始终显式随机）。
    - 起始项：播放全部从第 0 项；随机从洗牌后首项。
    - 调用 `PlaybackService.playQueue(entries, startIndex, sourceKind: 'playlist', sourceId: playlist.id)`；桌面导航 `/now-playing`（视频）或保持；移动进入 `/player`（视频/音频由用户点播放全部时进入播放页；若当前暂停？—— `playAll` 即开始播放并进入 `/player` 或保持当前页 + 迷你条。移动端：列表页点一项或播放全部 → 推入 `/player`）。
  - `playItem(playlist, index)`：若该条已在当前队列（`originPlaylistId == playlist.id` 且条目 uri 匹配当前队列）→ 直接 `jumpTo`；否则以整个列表为上下文重建队列并定位到 index（可预期：队列 = 列表，上一首/下一首沿列表走）。
- **拖拽重排**：桌面 `ReorderableListView`（长按/拖动手柄均可）；移动 `ReorderableListView` 拖动手柄（`ReorderableDragStartListener`）。新索引换算注意从下往上拖时 Flutter `newIndex` 需减 1；调用 `reorder` 后以 DB 流刷新为准（乐观更新可选）。
- **列表条目无效标记**：进入详情页触发 `invalidUris` 计算，行样式灰显 + 副标题“文件不存在”；失效扫描完成后若 >0 显示顶部 MaterialBanner/内联提示条 + [清理]；清理确认后 `removeInvalid`，SnackBar 显示移除数量。
- **队列另存**：入口在桌面队列面板更多菜单与移动 `/player` 更多/队列页；对话框输入名称（预填“队列 yyyy-MM-dd HH:mm”），创建后 SnackBar “已保存为播放列表「名称」[查看]”。
- **当前播放列表关联**：`QueueState.sourceKind/sourceId` 持久化；列表详情页 header 可显示“正在从此列表播放”（可选）。

### 2.5 历史记录 UI 与逻辑

- **数据来源**：`PlaybackProgressRepository.watchHistory()` 按 `playedAt DESC`；不再单独建历史事件表（每个媒体一条最近记录，见架构 ADR/表说明）。
- **分组纯函数**：`groupHistory(List<HistoryEntry> entries, DateTime now)` → `List<HistoryGroup { label: '今天' | '更早', entries }>`：`playedAt` 与 `now` 同一本地日期 → 今天，其余 → 更早（更早内部仍按时间倒序，行上显示 `M月d日` 或 `yyyy年M月d日` 跨年）。单测跨午夜、跨年、时区本地化。
- **行渲染**：标题（单行省略）、副标题组合：状态标签 + 时间（今天内 `HH:mm` 或相对？统一：今天行显示 `HH:mm`，更早显示 `M月d日`；状态标签 `播到 mm:ss` 取整秒（向下取整）；`completed` → `已播完`；position<5s → 不显示位置或“播放过”）。当前播放高亮：`current?.id == entry.mediaKey && status is playing/paused/loading` → accent 标题 + “正在播放”标签（参考 Gee）。
- **操作**：
  - 点击 → `PlaybackService.playItem(item)` 单条队列（`sourceKind: 'history'`）并导航（视频 → 播放页；音频移动 → `/player`，桌面保持当前页/底栏）。若该条在历史上但文件缺失 → 按模块 03 错误处理（提示并保留历史行，不自动删除）。
  - 删除单条：`repository.remove(mediaKey)`（即删除该进度行）；若删除的是当前播放中条目，播放继续；稍后的进度保存（每 5 秒）会 `UPSERT` 重新创建一条新记录（playedAt=now）——这是预期行为，UI 上 5 秒内它会重新出现；文档记录。
  - 清空：确认 → `clearAll()`；当前播放继续，下一次保存重新记录当前条。
  - 退出时清空：`SettingsController` 的 `general.clearHistoryOnExit`（默认 false）；bootstrap 退出钩子（模块 10 的退出流程）若为 true → `repository.clearAll()` 后再退出；桌面历史面板底部复选框双向绑定设置。
- **写入时机调整（与模块 03 对齐）**：为避免“损坏文件被记为播放过”，`PlaybackService` 在 `backend.open` 成功（opened 事件）后才调用 `progressRepo.touchPlayed(item)`；失败不写。`touchPlayed` 保留已有 position（除非 completed=true 则新播放保留 completed 直到首次进度保存/seek？定义：开始播放成功即 `UPDATE ... SET played_at_ms=now, completed=0, title=..., duration_ms=COALESCE(duration_ms,?)`；position_ms 保留原值）。完成时 `completed=1, position_ms=0`。这个细节覆盖模块 03 描述中的顺序（以本节为准）。
- **时间格式**：`formatDuration(Duration)` 统一 `mm:ss`（≥1 小时 `h:mm:ss`）；`播到` 文案在 `position >= 5s` 且 `!completed`。

### 2.6 测试点

- 单测：`validatePlaylistName`；`M3uParser`（EXTINF 缺省、相对/绝对路径、content URI、注释、空行、不支持协议、扩展名过滤）；`M3uWriter` 往返；PLS 解析；`groupHistory`；`HistoryStatus` 计算；去重/排序/重排索引换算（纯函数）；`addItems` 去重规则与事务回滚（drift 内存数据库测试）。
- 集成（内存 DB）：创建→添加→重排→移除→排序→去重→清空→删除全流程后状态与持久化一致；队列另存快照完整；失效清理只删指定 uri。
- Widget：空列表/空历史/失效标记/清理提示条/当前播放高亮；“另存为播放列表”对话框校验错误提示。
- 手动：桌面/移动拖拽重排手感；M3U 导入导出在桌面与 Android 文件选择器；跨午夜分组（改系统时间或注入 now）。
