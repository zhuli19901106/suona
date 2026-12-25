# 模块 10 · 平台集成（Windows / Android）

> 负责：桌面窗口/托盘/单实例/文件关联/启动参数/拖放；Android Manifest 权限与组件、MediaStore/SAF 原生通道、音频服务接线、通知权限、生命周期；两端共享的退出流程、存储路径、日志与崩溃处理、诊断导出。  
> 播放后台会话细节见模块 04；快捷键见模块 09；拖放打开的业务规则见模块 02。

## 一、技术需求

### 1.1 功能需求

| 编号 | 需求 | Win | And | 优先级 |
| --- | --- | --- | --- | --- |
| FR-PLT-01 | 窗口：无边框 + 自绘标题栏（模块 01）；最小 960×600；启动按设置恢复矩形/最大化；多显示器变化时越界回退居中；窗口位置尺寸变化节流 500ms 写回设置 | ✅ | — | P0 |
| FR-PLT-02 | 托盘：设置 `trayEnabled=true` 时显示托盘图标（品牌图标），提示文字 “Suona”；菜单：显示/隐藏 Suona、播放/暂停（随状态变化）、上一首、下一首、退出 Suona；左键单击切换窗口显示；`closeToTray=true` 时点关闭按钮隐藏到托盘且播放不中断，托盘点“退出 Suona”才退出 | ✅ | — | P0 |
| FR-PLT-03 | 单实例：第二次启动（含关联文件/命令行带文件）不创建新实例；已有实例窗口恢复显示并置前；携带的文件参数转发给已有实例打开（规则见模块 02） | ✅ | — | P0 |
| FR-PLT-04 | 启动参数：`suona.exe [文件或文件夹...]` 或 Explorer 双击关联文件（文件路径作为参数）→ 启动后按规则打开（模块 02 的 `OpenRequestHandler`）；参数数量多时逐一处理并合并 | ✅ | — | P0 |
| FR-PLT-05 | 文件关联注册（安装时）：为视频/音频/图片常用扩展名注册 `Suona.<type>` ProgID、`Applications\Suona.exe`、`OpenWithProgids`、`RegisteredApplications` 能力项；不强制篡改用户默认应用；设置“文件关联”页显示当前已注册状态说明 + [打开 Windows 默认应用设置]（`ms-settings:defaultapps`）+ [重新检查] 按钮 | ✅ | — | P0 |
| FR-PLT-06 | 拖放：`desktop_drop` 接收文件/文件夹路径交给模块 02；拖入过程中显示提示层；取消/离开清除提示 | ✅ | — | P0 |
| FR-PLT-07 | 全局热键（P1，设置项默认关闭）：注册 播放/暂停、停止、上一首、下一首；失败给出可读提示不崩溃；退出/关闭开关时注销 | ✅ | — | P1 |
| FR-PLT-08 | Windows 任务栏/系统媒体控制（SMTC）与桌面歌词不做（P2） | — | — | P2 |
| FR-PLT-09 | Android Manifest 只声明本版本所需权限与组件（见 1.2）；**Release 构建合并后的 Manifest 不得包含 `android.permission.INTERNET`**（debug 可有，用于 Flutter 热重载）；CI/构建脚本加自动校验 | — | ✅ | P0 |
| FR-PLT-10 | 媒体权限按类型按需申请：进入音频/视频/图片且需要 MediaStore 数据时申请对应权限（Android 13+ 细粒度；12 及以下合并为存储读权限）；拒绝一次后不反复弹，展示说明卡与 [去授权]（可再次请求；永久拒绝时跳系统应用设置） | — | ✅ | P0 |
| FR-PLT-11 | 通知权限（Android 13+）：首次开始播放音频前申请 `POST_NOTIFICATIONS`；拒绝不阻止播放；设置“存储/权限”页显示状态与 [去开启] | — | ✅ | P0 |
| FR-PLT-12 | MediaStore 通道（Kotlin）：按类型查询音频/视频/图片元数据与 URI；保存图片/截图到相册；检查 content URI 是否可访问/存在；读取图片字节；目录（SAF tree）扫描；将 uri 写入文件/删除临时文件不做 | — | ✅ | P0 |
| FR-PLT-13 | SAF 授权持久化：`ACTION_OPEN_DOCUMENT_TREE` 得到的 tree URI 调用 `takePersistableUriPermission(READ)`；重启后可用；权限被撤销（打开失败 SecurityException）时提示重新授权并标记条目失效 | — | ✅ | P1 |
| FR-PLT-14 | Android 接收系统“打开方式”：Manifest intent-filter 支持 `ACTION_VIEW`（音视频/图片常见 MIME）与 `ACTION_SEND`（单文件 EXTRA_STREAM）→ 冷启动 `getIntent()` / 热启动 `onNewIntent()` 取出 URI 交给打开处理；多文件 SEND_MULTIPLE 接收为 P1 | — | ✅ | P1（基础 VIEW 随 P0 一起声明） |
| FR-PLT-15 | Android 生命周期：`AppLifecycleState.paused/inactive` → 保存进度/队列，视频暂停，音频继续（audio_service 持有引擎）；`resumed` → UI 重新同步状态、刷新权限页/存储页；根页面返回退到后台不杀进程（模块 01） | — | ✅ | P0 |
| FR-PLT-16 | 应用退出（桌面任何退出路径：关闭窗口且不驻留托盘、托盘退出、菜单退出）：① 保存进度与队列 ② flush 设置 ③ 按设置清空历史 ④ 释放播放器/视频控制器、注销托盘与热键、关闭数据库；退出流程带 3 秒超时保护，不卡死 | ✅ | ✅ | P0 |
| FR-PLT-17 | 存储路径：集中 `StoragePaths` 管理（见 2.3）；首次使用自动创建目录；用户目录不可写时合理回退并提示 | ✅ | ✅ | P0 |
| FR-PLT-18 | 日志：本地按天滚动（单文件 ≤2MB，保留 7 天）；记录启动、退出、版本、平台、关键操作与错误（含堆栈）；不记录媒体内容与完整用户路径（仅文件名）；设置里可导出诊断日志（P1：桌面生成 zip 并提示位置；Android 通过系统分享保存/发送 P1） | ✅ | ✅ | P0（导出 P1） |
| FR-PLT-19 | 全局错误捕获：FlutterError.onError、PlatformDispatcher.onError、runZonedGuarded → 写日志；致命错误可展示错误提示但尽量不闪退；数据库/设置损坏自愈（备份损坏文件用默认重建） | ✅ | ✅ | P0 |
| FR-PLT-20 | 缓存管理：缩略图与封面缓存默认上限 500MB（可改为 200/500/1000/无限制？→ 默认 500，设置存储页可清理）；日志清理；清理不删设置/数据库/播放列表/历史/用户文件 | ✅ | ✅ | P0 |
| FR-PLT-21 | 开机自启、右键菜单扩展、桌面歌词、多窗口、DLNA 投屏、Windows SMTC、Android 小窗/画中画 | — | — | 不做 / P2 |

### 1.2 Android Manifest / Gradle 基线

| 项 | 值 |
| --- | --- |
| `applicationId` | `app.suona.player`（示例，按最终签名/包名约定；与 Kotlin 包名一致） |
| `minSdk` | 24（Android 7.0） |
| `targetSdk` / `compileSdk` | 构建时最新稳定 API（≥35）；验证 Android 13/14/15 权限与前台服务行为 |
| ABI | `arm64-v8a` 为主，可选 `armeabi-v7a`（`--split-per-abi`） |
| 权限（Release） | `READ_MEDIA_AUDIO`、`READ_MEDIA_VIDEO`、`READ_MEDIA_IMAGES`（API 33+）；`READ_MEDIA_VISUAL_USER_SELECTED`（API 34+ 可选）；`READ_EXTERNAL_STORAGE`（maxSdkVersion=32）；`WRITE_EXTERNAL_STORAGE`（maxSdkVersion=28，仅保存截图/图片到公共目录）；`POST_NOTIFICATIONS`；`FOREGROUND_SERVICE`；`FOREGROUND_SERVICE_MEDIA_PLAYBACK`；`WAKE_LOCK`；**不含 `INTERNET`** |
| 需要的组件 | `MainActivity`（FlutterActivity / audio_service 兼容基类，`launchMode=singleTask`，`onNewIntent` 转发；`android:exported=true` + VIEW/SEND filters）；`com.ryanheise.audioservice.AudioService`（foregroundServiceType=mediaPlayback）；`MediaButtonReceiver`；`FileProvider`（若需分享日志/文件，P1） |
| 不要声明 | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 等敏感权限；不引导用户关闭电池优化（最多在设置页文字建议） |
| 自适应图标 | `mipmap-anydpi-v26/ic_launcher.xml`：前景 = 唢呐图形（安全区 66dp），背景 = 品牌绿渐变/纯色，单色图层 = 唢呐剪影；`roundIcon` 同步 |
| 屏幕方向 | 应用默认 `unspecified`（跟随系统），看视频时运行时通过 `SystemChrome.setPreferredOrientations` 控制；不写死横竖屏 |
| 主题 | 启动页/窗口背景用 `#0E1211` 或浅色 `#F5F7F5` 防白闪（按 launch theme 资源） |
| 签名 | 自有 keystore（本机保存，不入库）；release 开启 R8/资源收缩（audio_service 自定义图标 keep.xml） |
| 应用名 | `Suona` |

> Release Manifest 校验：Gradle 任务或 `scripts/check_manifest.(ps1|sh)` 检查合并后 `android.permission.INTERNET` 不存在，作为发布前必跑项。

### 1.3 验收标准
- 桌面：二次启动带一个视频路径 → 不新开窗口，已运行实例置前并播放该视频；`closeToTray=true` 时关闭窗口后托盘仍在、音频继续，托盘“退出”后进程结束且再次启动能续播。
- 安装包安装后，资源管理器右键“打开方式”出现 Suona；在 Windows 设置中将某扩展名默认改为 Suona 后双击可用 Suona 打开；设置→文件关联页按钮能打开系统默认应用设置。
- 拖入 10 个文件后拖放提示消失；取消拖放不留下半透明层。
- Android：release APK 安装后 `aapt dump permissions`（或 `apkanalyzer`）无 INTERNET；Android 13 首次只弹通知/对应媒体权限；拒绝后继续使用不崩溃；从文件管理器“打开方式”选 Suona 打开 MP4 能播放。
- 锁屏播放 30 分钟；后台切回 UI 状态一致；杀进程后再开恢复队列（暂停态）与位置。
- 退出流程：播放到 01:23 退出后重开恢复 01:23；开启“退出时清空播放记录”退出后历史为空；退出后无残留托盘图标/热键/后台服务。
- 日志目录存在当天文件、上限内滚动；人为触发解码错误后有记录可查；损坏 `settings.json` 启动不崩溃。

## 二、技术设计

### 2.1 桌面（Windows）

**窗口（`platform/desktop/window_service.dart`）**
- `window_manager`：`WindowOptions(size: Size(1280,800), minimumSize: Size(960,600), center: true, titleBarStyle: TitleBarStyle.hidden, title: 'Suona', backgroundColor: Colors.transparent? )`；标题栏自绘，注意窗口透明会带来性能/圆角问题 → 使用系统标准窗口背景不透明，自绘 40px 标题栏贴顶；最大化时注意 Windows 最大化边框溢出（window_manager 默认处理）。
- 启动防闪：`main` 中创建窗口时 `skipTaskbar:false`，`windowManager.hide()` + `waitUntilReadyToShow(options, () async { restoreBounds(); await show(); focus(); })`；`backgroundColor` 设 `#0E1211` 减少白闪。
- 矩形记忆：`WindowState { x, y, w, h, maximized }` 存 `settings.general.window`（新增字段或独立 `window` 节；加入 2.1 数据模型）；读取时 `Display` 校验：与任一 `screen_retriever` 显示器 workArea 相交 ≥ 100×50 才采用，否则居中默认；`setBounds` 用 `Rect.fromLTWH`；`WindowListener.onWindowMove/onWindowResize`（节流 500ms）与最大化事件写回。
- 关闭拦截：`WindowListener.onWindowClose` → 若 `closeToTray && trayEnabled`：`windowManager.hide()` 并 `setPreventClose(true)`；否则执行共享退出流程后 `windowManager.destroy()`。用 `setPreventClose(true)` 统一接管，避免默认关闭绕过保存。
- 全屏：`windowManager.setFullScreen(bool)`；`isFullScreen` 状态同时由 `stageFullscreenProvider` 控制外壳隐藏；进入全屏前记录窗口矩形（window_manager 自行处理还原）。置顶：`setAlwaysOnTop(settings.general.alwaysOnTop)`。
- 单实例与启动参数：候选方案 `windows_single_instance`（M0 验证）或自写本地原生插件（Win32 命名 Mutex `Local\Suona.SingleInstance` 检测；已存在实例时通过 `WM_COPYDATA` 或命名管道发送 UTF-8 参数并退出；新实例在窗口创建后处理首次参数）。封装为 `SingleInstanceService { Future<List<String>> acquire(); Stream<List<String>> onOpenRequests; }`；参数解析：`args` 包或手写：跳过可执行路径，`.` 开头的旗标忽略（除未来 `--enqueue`），其余视为路径列表。

**托盘（`tray_service.dart`）**
- `tray_manager`：`setIcon('assets/branding/tray_icon.ico')`（安装时生成多尺寸 `.ico`，Windows 托盘用 16/32）；`setToolTip('Suona')`；`setContextMenu(Menu(items:[MenuItem(key:'toggle', label: 显示/隐藏), MenuItem.separator, MenuItem(key:'playPause', label:...), ...]))`；菜单标签随播放状态更新（重建菜单并 `setContextMenu`，节流）；`onTrayIconMouseDown`（左键）→ 窗口可见且前台 ? hide : show+focus（`windowManager.show(); windowManager.focus();`）；右键由 tray_manager 弹菜单；`onTrayMenuItemClick` → 派发 `AppActionDispatcher`/退出流程。退出：`trayManager.destroy()`。若 `trayEnabled=false`：不创建托盘；`closeToTray` 强制无效（设置页禁用并提示）。

**文件关联（安装器侧）**
- Inno Setup 脚本（`packaging/windows/suona.iss`）：
  - 定义 ProgID：`Suona.Video`（FriendlyTypeName=“Suona 视频文件”）、`Suona.Audio`、`Suona.Image`；各自 `DefaultIcon` = 安装目录 `suona.exe,0`，`shell\open\command` = `"{app}\suona.exe" "%1"`。
  - 扩展名：视频 `mp4 m4v mkv webm avi mov wmv flv ts m2ts mpg mpeg 3gp ogv rmvb`；音频 `mp3 flac aac m4a m4b wav ogg oga opus wma ape aiff`；图片 `jpg jpeg png webp gif bmp tif tiff avif`。每项写入 `HKCU\Software\Classes\.ext\OpenWithProgids`（REG_NONE 值 `Suona.Video` 等）；同时写 `HKCU\Software\Classes\Applications\suona.exe\SupportedTypes` 与 `shell\open`，确保“打开方式”列表出现。
  - `HKCU\Software\Suona\Capabilities`（ApplicationName、ApplicationDescription、FileAssociations）+ `HKCU\Software\RegisteredApplications` → `Suona`；调用 `SHChangeNotify(SHCNE_ASSOCCHANGED)`。
  - 卸载：只删除自己写入的键值，不删除用户设置为默认的 UserChoice（由 Windows 管理）；安装/升级保留用户数据目录不动。
  - 应用内“文件关联”页：通过注册表读取 `RegisteredApplications\Suona` 是否存在显示“已注册（通过安装包）”；按钮 `url_launcher`/`Process.run('cmd', ['/c','start','ms-settings:defaultapps'])` 打开系统默认应用设置（Win10 用 `ms-settings:defaultapps`，Win11 同）。不做运行时强行改默认。

**拖放**：`DropTarget` 在桌面壳根部（`platform/desktop/drop_service.dart` 包装）；`onDragDone: e.files.map((f) => f.path).whereType<String>()` → `openRequestProvider.addPaths`。

**全局热键（P1）**：`hotkey_manager` 注册：`HotKey(key: LogicalKeySet(...), scope: HotKeyScope.system)`；保存 `HotKey` 引用用于 `unregister`；失败捕获异常提示；开关关闭时全部注销。

### 2.2 Android 原生通道与系统接线（Kotlin）

**通道 1：`suona/media_store`（MethodChannel）**

| 方法 | 入参 | 返回 | 实现要点 |
| --- | --- | --- | --- |
| `queryMedia` | `type` ("audio"/"video"/"image"), `updatedAfterSec?` | `List<Map>`：id, uri, displayName, title, artist, album, durationMs, sizeBytes, width, height, dateAddedSec, dateModifiedSec, bucketId, bucketName | `ContentResolver.query` 对应 `MediaStore.Audio/Video/Images.Media.EXTERNAL_CONTENT_URI`；投影常量列；Android 10+ 用 `RELATIVE_PATH`/`BUCKET_DISPLAY_NAME`；按 `DATE_MODIFIED` 升序分页/全量（分批返回：每次最多 2000 行分页 load 全部再由 Dart 汇总）；线程：`Dispatchers.IO`；捕获 SecurityException 返回错误码 `PERMISSION_DENIED` 给 Dart |
| `queryTree` | `treeUri` (SAF) | `List<Map>`：uri, name, mime, sizeBytes, lastModifiedMs, isDirectory | 用 `DocumentsContract.buildChildDocumentsUriUsingTree` + 递归 `DocumentFile`/`DocumentsContract`；先确认 `takePersistableUriPermission` 已持有（Dart 侧用 SAF intent 获取）；深度/数量上限（10000 条/深度 32）防失控 |
| `saveImage` | `displayName`, `mimeType`, `relativePath`（如 `Pictures/Suona/Screenshots`）, `bytes`(ByteArray) | `uri: String` | API 29+：MediaStore insert（DISPLAY_NAME, MIME_TYPE, RELATIVE_PATH, IS_PENDING=1）→ openOutputStream 写 → IS_PENDING=0；API ≤28：写公共 Pictures 路径 + `MediaScannerConnection.scanFile`（权限由 Dart 侧先申请 `WRITE_EXTERNAL_STORAGE`）；重名时（API 29+ 系统可能自动改名）把最终 displayName 一并返回 |
| `readBytes` | `uri`, `maxBytes?` | `ByteArray` | `ContentResolver.openInputStream` 读取；仅用于图片查看/编辑（大小上限如 256MB 保护） |
| `contentExists` | `uri` | `bool` | 尝试 `openAssetFileDescriptor(uri, "r")`（关闭之）或查询 `DocumentsContract.isDocumentUri`；SecurityException → false（可带 reason） |
| `contentInfo` | `uri` | `{displayName, sizeBytes, mime, lastModifiedMs?}` | 用于信息面板/图片字节；按 URI 查询 OpenableColumns |
| `takeTreePermission`（如用原生 SAF intent 则不需要） | — | — | 若使用 `ACTION_OPEN_DOCUMENT_TREE` 自写 ActivityResult，则 takePersistableUriPermission 在同一处做 |

- 权限请求封装：通道 2 `suona/permissions`：`requestMedia(type)`（内部 `ActivityResultContracts.RequestMultiplePermissions`，挂起等待回调）、`requestNotifications()`、`openAppSettings()`、`hasPermissions(type)`；返回 `granted/denied/permanentlyDenied`。Dart 侧 `PermissionService` 映射到 UI 状态机。
- **URI 读取策略**：播放交给 media_kit（`content://` → fd）；图片读取用 `readBytes`；SAF 文档（非 MediaStore）同样通过 `readBytes`/Media(uri) 处理；不存在“直接拼 /storage 路径”的依赖。
- **SAF 选择**：文件用 `file_picker`（`FileType.custom` 扩展名过滤；返回 content URI 或缓存路径 —— 注意部分插件会把文件复制到缓存，媒体播放应优先原生 URI：移动端用 `file_picker` 时通过 `withData:false` 取 uri 并直接交给 Media；M0 核对返回 `.uri` 是否为 content URI）；目录用 `file_picker.getDirectoryPath()` 或自写 `ACTION_OPEN_DOCUMENT_TREE`（推荐自写以拿 tree URI 持久权限；M0 决定）。

**Intent 接收（P1 全面；P0 基础）**
- Manifest `MainActivity`：`android:launchMode="singleTask"`、`exported="true"`；`<intent-filter>`：`ACTION_VIEW` + `DEFAULT/BROWSABLE` + MIME 类型 `video/*`、`audio/*`、`image/*` 及常见具体 MIME（`application/x-subrip` 字幕暂不作为入口），`ACTION_SEND` + `image/*`/`video/*`/`audio/*`，`ACTION_SEND_MULTIPLE`（P1）。
- `MainActivity` 继承 audio_service 提供的基类（`AudioServiceActivity` 或自定义 `FlutterActivity` 配合 `provideFlutterEngine` —— M0 以 audio_service 文档为准选定），在 `onCreate`（冷启动）与 `onNewIntent`（热启动）提取 `intent.data`（VIEW）或 `IntentCompat.getParcelableExtra(EXTRA_STREAM)`（SEND）→ 通过 MethodChannel `suona/intent.getInitialUri` / EventChannel `suona/intent.onNewUri` 发给 Dart → `OpenRequestHandler`。
- 冷启动只消费一次（`intent` 处理后可 `setIntent(Intent(Intent.ACTION_MAIN))` 防重复）。

**通知/后台**（详见模块 04）：`audio_service` 服务与 receiver 声明；`MediaKit.ensureInitialized()`（bootstrap 第 1 步）→ `PlaybackService` 构造（第 3 步）→ `AudioService.init`（第 4 步）；MainActivity 共享引擎；`POST_NOTIFICATIONS` 运行时请求。

**授权常量/结构**：所有权限、通道名称集中 `platform/android/constants.dart` 与 Kotlin `SuonaChannel.kt`；`MethodChannel` 调用统一异常码（`PERMISSION_DENIED`, `NOT_FOUND`, `IO_ERROR`, `UNSUPPORTED`）。

### 2.3 存储路径与 URI 工具

```dart
class StoragePaths {
  final String appSupportDir;   // settings.json, suona.db, logs/
  final String cacheDir;        // thumbs/, artwork/
  Future<String> defaultScreenshotDir();  // Win: Pictures/Suona/Screenshots; And 使用 MediaStore 不返回本地路径
  Future<String> editedPicturesDir();     // Win: Pictures/Suona/Edited（回退用）
  String get logDir;
}
```

| 平台 | appSupport | cache | 截图/编辑副本 |
| --- | --- | --- | --- |
| Windows | `getApplicationSupportDirectory()`（`%APPDATA%\Suona` 或 `%LOCALAPPDATA%\Suona`，M0 确认实际路径并统一；优先 `SHGetKnownFolderPath(FOLDERID_RoamingAppData)\Suona`） | 同根 `cache/`（或 `%LOCALAPPDATA%\Suona\cache`） | 默认 `%USERPROFILE%\Pictures\Suona\Screenshots` / `Edited`；用户可改截图目录 |
| Android | `getApplicationSupportDirectory()`（`/data/user/0/<pkg>/files/...`） | `getTemporaryDirectory()` 或 `cacheDir/thumbs`（系统可回收，清理缓存入口也清它） | MediaStore `Pictures/Suona/Screenshots`、`Pictures/Suona/Edited` |

- `UriUtils`：路径 ↔ `file://` URI（Windows 盘符/空格/中文编码；`Uri.file(path, windows: true)`）；文件名清理（非法字符 `<>:"/\|?*` 与控制字符 → `_`，Windows 保留名 CON/PRN 等加前缀）；时间戳命名工具 `suona_yyyyMMdd_HHmmss`。

### 2.4 生命周期与退出流程

**桌面退出流程（`AppExitCoordinator.run()`，由关闭窗口/托盘退出/菜单退出调用）**

```
async exit():
  if (_exiting) return; _exiting = true;
  try {
    await playback.flushBeforeExit().timeout(1.5s);     // 进度落盘 + 队列保存
    if (settings.general.clearHistoryOnExit) await history.clearAll();
    await settingsController.flushNow().timeout(0.5s);
    await thumbnailService.trimIfNeeded/close?           // 可选，不阻塞
  } catch (e) { log.error('exit flush', e); }            // 超时/失败仍继续退出
  finally {
    await hotkeyService.unregisterAll(); await tray.destroy();
    await playback.disposeBackend().timeout(1s);
    await database.close();
    await windowManager.destroy();
    exit(0);   // 最后兜底（若 window destroy 未退出）
  }
```

- PlaybackService 中 `flushBeforeExit` = flush 当前进度 + 保存队列快照（含 shuffle 顺序）+ 设置写回。
- 应用被系统关机/注销：Windows 触发 `onWindowClose`? 不保证；已有 5 秒节流落盘限制最坏丢失。
- 恢复会话在 bootstrap 中读取 `queue_state`；如果 Android 上队列文件/媒体已失效，保留条目仍可显示占据位，播放失败按模块 03 处理。

**Android 生命周期**

| 状态/事件 | 处理 |
| --- | --- |
| `inactive`/`paused`（切后台、锁屏、多任务面板） | `PlaybackService.onAppBackgrounded()`：视频播放中 → `pause()`；保存进度/队列（节流）；释放 wakelock；不清理界面状态 |
| `resumed` | UI 重建/刷新（`playbackState` 仍在内存）；刷新权限状态（用户可能刚从系统设置返回）；恢复视频页 wakelock（若在播放——视频已暂停则不加） |
| `detached` | 不主动做磁盘写（已保存）；由系统回收 Activity；音频服务继续持有引擎；下次启动恢复队列与进度 |
| 根页面返回键 | `moveTaskToBack(true)`（平台通道）或由 audio_service 持有引擎；保持音频后台服务；从最近任务划掉应用：音频服务按系统行为可能停止（调用 `PlaybackService.saveNow`，P1 处理 `onTaskRemoved`：音频继续/停止由设置决定，默认停止前台服务并保存） |
| 低内存/系统杀进程 | 无特殊处理；依赖已落盘数据恢复 |
| 旋转/配置变化 | Flutter 处理；视频页方向由运行时设置控制；不重建引擎 |

**权限状态机（Dart `PermissionGate`）**：`unknown → granted | denied(可再问) | permanentlyDenied(只能去设置)`；进入媒体页时：若 `unknown` 且该来源需要权限 → 请求一次；`denied` 状态仍显示“授权读取音频”按钮（点击再请求一次；若 `permanentlyDenied` 按钮变“去系统设置”并尝试 `openAppSettings()`）。Android 14 部分照片选择（`READ_MEDIA_VISUAL_USER_SELECTED`）：若仅授予部分图片，仍可读取已选集合；M0 确认查询行为，不支持时提示。

### 2.5 日志与崩溃

- `AppLogger`：`LogOutput` 写文件（异步队列 + 启动时同步建目录）；格式 `2026-12-25 01:23:45.678 I [Playback] message`；轮转：按天文件 `suona-YYYYMMDD.log`（UTC+本地），超过 2MB 新建 `-2`；启动清理 >7 天；敏感信息规避（只记文件名、URI scheme+末段，不记完整用户目录/账号）。级别：ERROR/WARN/INFO；debug 构建可输出更详细到控制台；libmpv 日志级别在诊断模式（设置里隐藏长按版本号开启？不必要）warning。
- 全局捕获安装于 `bootstrap` 最早阶段：
  ```dart
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) { FlutterError.presentError(d); logger.errorWithStack(d.exceptionAsString(), d.stack); };
    PlatformDispatcher.instance.onError = (e, st) { logger.errorWithStack(e, st); return true; };
    bootstrap();
  }, (e, st) => logger.errorWithStack(e, st));
  ```
- 数据库/设置损坏恢复：drift 打开失败 → 重命名 `suona.db` 为 `suona.corrupt-<ts>.db` 并重建空库（提示日志）；`settings.json` 解析失败同上（架构 7.2）。
- 诊断导出（P1）：收集当天与前一天日志 + 设备摘要（OS/版本/显示分辨率/设置快照去掉路径与热键以外敏感项）→ 桌面写 `%TEMP%\suona-diag-<ts>.zip`? 更友好：写用户选择的路径；Android 用 `ACTION_CREATE_DOCUMENT` 或 `share_plus` 分享文本附件（若引入 share_plus）。首版至少提供“打开日志目录”（桌面）与复制最近日志到剪贴板（双端？Android 剪贴板可）。

### 2.6 测试点

- 桌面手动：窗口记忆（移动第二显示器后拔掉显示器启动 → 居中）；关闭到托盘/托盘退出；二次启动转发参数；拖放；右键/文件关联安装后生效；全局热键（P1）；退出时进度/队列落盘；模拟数据库/设置损坏自愈。
- Android 真机（≥2 台，覆盖 Android 10/13/14 或 15）：权限首问/拒绝/永久拒绝三态；通知权限；MediaStore 查询 5000+；SAF 目录授权重启后访问；content URI 播放/截图保存/图片另存/覆盖；发送到 Suona（VIEW/SEND）；锁屏 30 分钟；来电/耳机；旋转；后台杀进程后恢复；`aapt` 确认无 INTERNET。
- 通道单测（Kotlin JUnit 可做纯逻辑部分：文件名/查询游标映射；或 Dart 侧 mock MethodChannel 测试错误映射）。
