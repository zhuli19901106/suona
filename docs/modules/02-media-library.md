# 模块 02 · 媒体库与文件浏览

> 负责：所有媒体入口（打开文件/文件夹/拖放/关联启动）、媒体来源与索引（桌面目录 + Android MediaStore + SAF）、目录浏览、搜索/排序/视图、元数据与缩略图、格式识别。  
> 不负责：播放本身（模块 03）、列表业务（模块 08）。

## 一、技术需求

### 1.1 用户故事
- 我打开或拖入一个视频/音频/图片，Suona 直接开始播放或查看，并把同来源的其他文件放进队列。
- 我在手机抽屉点“音频”，看到 MediaStore 里的音频文件夹（文件夹名 + 数量），点进去是文件列表；不需要手动导入。
- 我在 PC 上把常看的课程/音乐目录加到媒体库，之后在“视频/音频/图片”页直接浏览，不用每次重新找文件。
- 我想搜索某个文件名，或按修改时间/名称/大小排序。
- 载入 10000 个条目的目录时，列表滚动依然顺滑，缩略图不会一次性全部加载。

### 1.2 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-LIB-01 | 打开文件：文件选择框（按媒体类型过滤），可多选，可跨类型多选（如同时选视频和音频）；按文件名自然排序加入队列并播放第一个 | ✅ | ✅ | P0 |
| FR-LIB-02 | 打开文件夹：桌面选择目录；扫描其下媒体文件（默认递归，可在设置关闭）；确认弹层可选“播放（顺序）/随机/加入队列/加入播放列表”；移动端为 SAF 选择目录授权后浏览 | ✅ | ✅ | P0 |
| FR-LIB-03 | 拖放：桌面拖入混合文件得到按类型分区的列表（视频、音频、图片；图片不进入播放队列，而是打开查看器浏览该组），拖入文件夹按 FR-LIB-02 处理 | ✅ | — | P0 |
| FR-LIB-04 | 媒体库分区：`视频`、`音频`、`图片`、`最近添加`（按添加/修改时间倒序）；桌面来源为用户添加的媒体目录（支持多个、可移除、可重新扫描、可设递归/排除）；移动来源为 MediaStore（自动）+ SAF 授权目录 | ✅ | ✅ | P0 |
| FR-LIB-05 | 移动 MediaStore 浏览：按文件夹/媒体桶分组，显示名称与媒体数量；进入桶为文件列表；按音频/视频/图片类型分别查询，进入对应分区时按需申请权限 | — | ✅ | P0 |
| FR-LIB-06 | 目录浏览页：显示当前目录下子文件夹与媒体文件；面包屑（桌面）/返回上级（移动）；支持按当前目录搜索；只显示受支持媒体类型（可切换“显示全部文件”，不可播放的灰显或点击提示） | ✅ | ✅ | P0 |
| FR-LIB-07 | 搜索：媒体库与当前目录内按文件名/标题不区分大小写包含匹配（中文按字面）；桌面 `Ctrl+F` 聚焦搜索，移动点击搜索图标进入搜索态并自动弹出键盘；输入防抖 200ms | ✅ | ✅ | P0 |
| FR-LIB-08 | 排序：名称、修改时间、大小、时长（列表可见类型）、添加时间；升/降序；排序选择持久化（按分区记忆） | ✅ | ✅ | P0 |
| FR-LIB-09 | 列表项内容：类型图标/缩略图、标题、副标题（时长 · 大小 / 分辨率 / 文件夹名）、菜单按钮/右键菜单；播放中或查看中的条目高亮 | ✅ | ✅ | P0 |
| FR-LIB-10 | 多选操作（P1）：移动端点 ⋮ → 选择进入多选，桌面 Ctrl/Shift 多选；支持 播放/加入队列/加入播放列表/从库移除/清理失效 | 部分 | 部分 | P1 |
| FR-LIB-11 | 元数据：音频读 标题/艺术家/专辑/时长（MediaStore 字段或标签解析），视频读时长/分辨率，图片读宽高；缺失时回退文件名（去扩展名）/目录名 | ✅ | ✅ | P0 |
| FR-LIB-12 | 缩略图：视频首帧或 10% 处截图（桌面默认 5 秒或 10% 中较早者），图片按显示尺寸降采样，音频封面（内嵌或同目录 cover/folder.jpg），无封面用类型占位；磁盘 LRU 缓存，上限默认 500MB；按需生成并限制并发 | ✅ | ✅ | P0 |
| FR-LIB-13 | 格式矩阵：按扩展名 + 可选 MIME 识别类型；未知扩展名不进入媒体列表；播放失败时给出行内失效处理 | ✅ | ✅ | P0 |
| FR-LIB-14 | 失效处理：路径不存在的库条目在下次扫描时移除（或标灰）；播放/查看不存在的文件提示“文件不存在或已移动”，支持移除/清理 | ✅ | ✅ | P0 |
| FR-LIB-15 | 最近打开：桌面空状态显示最近 5 条；移动“最近添加”按文件添加/修改时间倒序（非播放历史） | ✅ | ✅ | P0 |
| FR-LIB-16 | 扫描性能：后台 isolate 完成；2 万文件目录首次扫描不阻塞 UI；增量扫描按 mtime+size 跳过未变文件 | ✅ | ✅ | P0 |
| FR-LIB-17 | 移动 SAF 目录授权持久化：重启后仍可访问；权限被撤销时列表给出重新授权入口 | — | ✅ | P1 |
| FR-LIB-18 | 列表/网格视图切换（图片默认网格，音视频默认列表），网格列数随宽度自适应 | ✅ | ✅ | P1 |

### 1.3 格式矩阵（识别用，实际可播以后端为准）

| 类型 | 扩展名（不区分大小写） | 备注 |
| --- | --- | --- |
| 视频 | `mp4 m4v mkv webm avi mov wmv flv f4v ts m2ts mpg mpeg mpe 3gp 3g2 ogv rmvb rm vob asf` | RMVB/ASF 尽力而为；无视频轨的音频容器按音频处理由引擎决定 |
| 音频 | `mp3 flac aac m4a m4b alac wav ogg oga opus wma ape aiff aif aifc amr dsf dff mid midi` | mid/midi 不保证可播（P2，不入默认列表或灰显）；DSF/DFF P2 |
| 图片 | `jpg jpeg jpe png webp gif bmp dib ico tif tiff avif heic heif` | TIFF/AVIF 最佳努力（P1），HEIC P2；无法解码时提示“不支持的图片格式” |
| 播放列表（导入） | `m3u m3u8 pls` | 见模块 08 |
| 字幕（外挂） | `srt ass ssa vtt` | 自动发现规则见模块 05 |

统计/扫描目录时忽略隐藏目录（`.` 开头）与系统目录（Windows `$RECYCLE.BIN`、`System Volume Information`；Android `Android/data`、`Android/obb`）；符号链接目录默认不跟随以防循环；最大递归深度默认 16。

### 1.4 验收标准
- 拖入 3 个视频 + 2 个音频到桌面窗口：队列为视频 3 条（按文件名自然排序）+ 音频 2 条（或按分区顺序，规则固定并提示），第一项开始播放；图片若混入则打开图片查看器浏览这几张图片，不打断/不进入队列。
- Android 首次进入“音频”页：只申请音频读取权限；授权后列出文件夹桶（名称 + 数量）并按需加载缩略/元数据，滚动 5000 首无明显掉帧。
- 桌面媒体库添加一个含 5000 文件的目录：扫描期间 UI 可操作、有进度提示；完成后按类型分区可见，重启后无需重扫（仅增量检查）。
- 搜索“finance”在当前目录 300ms 内出结果；清空搜索恢复完整列表。
- 删除/移走一个文件后再次扫描该目录：条目消失或标记缺失；点击缺失条目提示文件不存在，不崩溃。
- 缩略图缓存目录超过上限时自动清理最久未用项，UI 无感知。

## 二、技术设计

### 2.1 数据来源模型

```dart
enum LibraryRootKind { folder, safTree, mediaStore } // mediaStore 仅 Android

class LibraryRoot {
  final String id;           // 'ms' 或 sha1(uri)
  final LibraryRootKind kind;
  final String uri;          // folder: file:///...; safTree: content://...; mediaStore: 'mediastore://'
  final String displayName;
  final bool recursive;
  final int? lastScanMs;
}
```

- **桌面**：媒体库 = 用户添加的目录（`library_roots`）。`/videos` 等页查询 `media_items`（按 root 关联）。打开单个文件（未入库）也直接可用，不强制加入媒体库；可以“添加所在文件夹到媒体库”的右键操作（P1）。
- **Android**：
  - `MediaStoreRoot`（伪根）覆盖系统扫描的音频/视频/图片；`media_items` 缓存 MediaStore 查询结果（title、duration、size、date_added/modified、width/height、bucket 名、contentUri）。桶分组由 `bucket_id/bucket_name` 字段生成。
  - 用户通过 SAF 添加的目录为 `safTree` 根，扫描其 document tree。
  - 打开文件得到的 `content://` 单一文件也可直接播放/查看（不要求入库）。
- **数据库仍只存索引**：MediaStore 查询结果在每次进入分区时可增量刷新（`date_modified > last_sync` 或整页刷新策略）；文件被删除时对账移除。

### 2.2 数据库字段补充（对应架构 7.1）

`media_items` 额外列：`root_id`, `bucket_id`, `bucket_name`, `source`(folder/mediaStore/saf), `playable INT`（扩展名不支持或探测失败时 0）。`library_roots` 额外 `kind`。  
索引：`(type, date_added_ms DESC)`、`(type, title COLLATE NOCASE)`、`(root_id, bucket_id)`。

### 2.3 各端文件访问实现

**桌面（Windows）**
- 选择器：`file_selector` 的 `openFiles(acceptedTypeGroups)` / `getDirectoryPath()`；文件对话框过滤常用扩展名；支持长路径（media_kit 内部已加 `\\?\` 前缀，自研文件操作使用 `\\?\` 处理 >260 字符）。
- 目录扫描：`Directory.list(recursive: false)` 逐层遍历（自己控制递归、深度、忽略规则），`FileStat` 取 size/mtime；在 `Isolate.run` 中执行；每批 200 条发送回主 isolate 并写入 DB（批量事务）。扫描可取消（版本号/token）。
- 拖放：`desktop_drop` 的回调给出路径；`OpenRequestHandler.handlePaths(list)` 分类处理（文件/目录/混合）。

**Android**
- 运行时权限（按类型懒申请）：API 33+：`READ_MEDIA_AUDIO` / `READ_MEDIA_VIDEO` / `READ_MEDIA_IMAGES`；API 34+ 可选 `READ_MEDIA_VISUAL_USER_SELECTED`（用户只选部分照片时降级为已选集合）；API ≤32：`READ_EXTERNAL_STORAGE`（写图片需要 `WRITE_EXTERNAL_STORAGE` 仅 API ≤28）。使用 `permission_handler` 或在 Kotlin 通道内用 `ActivityResultContracts.RequestMultiplePermissions`（推荐后者，权限请求与 MediaStore 通道同一处管理）。
- `MediaStoreChannel`（Kotlin，`MethodChannel('suona/media_store')`）：
  - `query(type, updatedAfterMs?)` → 返回列表（id、uri=`content://media/external/{audio|video|images}/media/{id}`、displayName、title、artist、album、durationMs、sizeBytes、width、height、dateAddedSec、dateModifiedSec、bucketId、bucketName）。使用 `ContentResolver.query` + `MediaStore` 列；排序交给 Dart 侧或直接 SQL 缓存后排序。
  - `queryBuckets(type)`（可由 Dart 用缓存表 GROUP BY 计算，避免额外通道方法）。
  - `saveImage(...)` / `scanFile` 见模块 10。
  - 所有查询在 Kotlin 协程/线程池执行，不阻塞主线程；大结果集分批返回或一次性（1 万条 JSON 可接受，M0 实测）。
- 播放/查看 `content://`：`Media(uri)` 直接传给 media_kit（内部 `fd://`）；图片查看通过 `ContentResolver.openInputStream` 读取字节（大图降采样见模块 06）；SAF Document URI 同理，且需要先 `takePersistableUriPermission`（`READ`）后才能跨重启访问。
- SAF 目录选择：`file_picker` 的 `getDirectoryPath`（Android 返回 tree URI）或自写 `ACTION_OPEN_DOCUMENT_TREE`；保存 tree URI → 遍历 `DocumentsContract.buildChildDocumentsUriUsingTree` 查询文档（Kotlin 通道 `scanTree(treeUri)` 返回文件列表 contentUri、名称、mime、size、lastModified；或使用 `saf` 相关插件，M0 评估后择一，自写通道控制力更强）。写入另存副本到 SAF 目录时通过 `createDocument`（P1）。
- 存储说明：Android 11+ 不能直接按路径读 `/storage/emulated/0/Android/data` 等，不在支持范围；MediaStore 中 `DATA` 路径不作为播放依赖，统一用 `content://` URI 保证可用性。

### 2.4 打开请求处理（`OpenRequestHandler`）

输入：`List<OpenRequest>`，其中 `OpenRequest = fileUri | dirUri | contentUri`（来自文件框、拖放、启动参数、关联启动）。

1. 分类：每个路径/URI 解析出 `MediaType`（按扩展名/MIME；目录先扫描出媒体集合）。目录扫描在 isolate/Kotlin 侧异步完成，显示加载中提示。
2. 得到 `videos`, `audios`, `images` 三组，各自按自然文件名排序。
3. 决策：
   - 若存在图片且没有音视频，或用户从图片上下文打开：进入图片查看器，浏览该图片组（来自其他类型文件仍可入队）。
   - 音视频组：按 `视频在前、音频在后` 合并成播放队列（同一组按自然排序）；若存在图片组且同时有音视频，则只把音视频入队，提示“已忽略 N 张图片（可单独打开）”。
   - 调用 `PlaybackService.playQueue(entries, mode: 当前模式, startIndex: 0)`（若是拖放且用户选择随机则随机）；桌面导航 `/now-playing`（视频）或保持页面（音频），移动推入 `/player`；用户设置“打开文件夹默认动作”为 播放/随机/仅加入队列 时按设置。
   - 系统关联/命令行启动的单个文件：优先播放（若当前正在播放则替换队列，符合启动即打开预期）；`--enqueue` 类扩展不实现。
4. 同一秒内的多个打开请求合并防抖（例如双击/多选启动两次）。
- 结果提示：不支持的扩展名计入“跳过 N 个不支持的文件”。

### 2.5 扫描与索引流程

```
触发：启动后对已授权根检查 / 用户手动刷新 / 进入媒体库页 / 添加新根 / 文件监听（桌面 P1）
  → LibraryScanner.scan(root):
      desktop: isolate 遍历目录（忽略规则/深度/递归）→ 产出 FileRecord 流
      android: MediaStoreChannel.query 或 SAF scanTree
  → 对账：按 uri 查已有 media_items
      - 新文件 insert（解析基础元数据：size/mtime；时长/宽高可延迟）
      - 已有且 size+mtime 未变：跳过
      - 已变：update 并清缩略图缓存
      - 库中该 root 下不再出现的 uri：删除（若该 uri 在播放列表/历史/队列中有引用，它们保存快照不受影响）
  → 批量事务写入（每 200 条或 500ms flush）
  → 发出 libraryRevision 通知，UI 查询刷新
```

- 元数据延迟解析：列表查询只取 DB 已有字段；缺失 duration/width/height/artist 的条目入队 `MetadataService` 后台补全（每次 20 条），完成后更新行并刷新可见项。Android 音频/视频的 duration 由 MediaStore 直接提供，无需补全。
- 桌面标签解析：`MetadataService` 接口，多实现按优先级：① 评估 `metadata_god`（TagLib 绑定，覆盖 mp3/flac/m4a/ogg/wav 等；M0 验证 Windows 可用性）② 兜底 `LibMpvProbe`：用一个后台 `Player` 依次 `open(play:false)` 读取 duration/width/height/tags，串行队列限速，失败不重试。图片宽高由 `instantiateImageCodec`/`image` 头部解析；视频宽高/时长在首次打开后回写缓存。
- 缩略图服务：`ThumbnailService.get(item, size)` 返回 `File?`（缓存文件）。key = sha1(uri + mtime + size + kind)。生成器：图片用 `ImageProvider`/`image` 包降采样写 JPEG/WebP；视频用独立 `Player`（`MediaKit` 初始化后的轻量实例）打开 → seek 到 min(5s, duration*0.1) → `screenshot(format:'image/jpeg')` → 写文件 → dispose（串行，最多 2 并发；失败返回 null，UI 显示占位）。音频封面：先查同目录 `cover.jpg/folder.jpg/front.jpg` 等（缓存目录扫描结果），P1 再读内嵌封面。缓存清理：启动时及每次新增前检查目录大小，超出上限按最近访问时间删除到 80%。

### 2.6 查询与列表性能

- 查询分页：`libraryItemsProvider(FilterQuery)` 用 drift `select` + `limit/offset`（每页 150）配合 `ListView.builder` 的无限滚动；排序/过滤在 SQL；搜索用 `LIKE '%q%' ESCAPE '\'` 对 `title` 与 `file_name`，转义 `% _ \`。
- 列表 key：`ValueKey(item.id)`；`MediaTile` 拆分为 `const` 子组件，只有播放中状态变化时用 `select` 精确重建当前行。
- 滚动中缩略图按可见区域预加载（提前 1 屏），使用 `ScrollCacheExtent`；离开页面可取消未开始的生成任务。
- 文件夹视图（Android 桶）：`SELECT bucket_id, bucket_name, COUNT(*) AS count, MIN(thumb_ready)... FROM media_items WHERE type=? GROUP BY bucket_id ORDER BY bucket_name COLLATE NOCASE`；点击进入按 `bucket_id` 过滤的列表。

### 2.7 搜索与排序规则

- 自然排序：把文件名切分为数字段与非数字段逐段比较（`naturalCompare`，纯函数单测）；中文按 Unicode 码点，不做拼音（P2）。
- 默认排序：媒体库与文件夹按名称升序（文件夹在前）；最近添加按时间倒序；历史时间倒序（模块 08）。
- 排序偏好：`settings.list.sortBy[type]` / `sortAsc[type]`。

### 2.8 测试点

- 单测：`classifyByExtension` 覆盖格式矩阵与大小写；`naturalCompare`；`OpenRequestHandler` 对混合输入的分组/队列/忽略结果；`ResumePolicy` 无关。
- 单测/集成：扫描对账（新增/未变/变更/删除）；忽略规则（隐藏目录、回收站、symlink 循环）。
- Widget：5000 条虚拟数据列表的构建与滚动；空状态/无权限/空文件夹；搜索防抖。
- 真机：Android 13/14 首次权限流程；SAF 目录持久化重启后可读；MediaStore 5000 音频滚动；content URI 播放/查看。
