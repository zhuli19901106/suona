# 04 · 路线图、质量保障与发布

## 1. 里程碑

单人开发，按“先验证风险 → 再用起来 → 再打磨”的顺序推进。工期为粗略估算，优先保证 M0 的验证结论和里程碑出口标准。

### M0 · 技术验证（2–4 个工作日）— 风险清零

目标：在所有重决策上拿到真机/真机（Windows + Android）实测结论，**不写正式业务 UI**。

| # | 验证项 | 通过标准 | 失败应对 |
| --- | --- | --- | --- |
| V1 | Flutter 工程在 Windows + Android 真机跑通；锁定版本 | debug/release 均可启动 | — |
| V2 | media_kit：两端播放 MP4(H.264/AAC)、MKV(HEVC/多音轨/ASS 字幕)、FLAC、MP3、APE/OGG 抽样；seek/倍速/切音轨/切换字幕/外挂字幕/截图 | 各类至少 1 个样本成功；seek 肉眼无卡死 | 记录不支持格式并更新矩阵；极端格式接受降级 |
| V3 | Android `content://`：MediaStore 视频/音频、SAF 选中文档直接播放；连续切歌/循环 30 分钟无 FD 泄漏崩溃 | 可稳定播放与 seek | 若 FD 有问题：播放前由 Kotlin 打开 fd 传给 media_kit 或缓存到私有目录（仅 SAF 场景） |
| V4 | 画面属性：`setProperty` 访问 `brightness/contrast/saturation/gamma/hue/video-rotate/video-aspect-override/panscan/sub-delay/audio-delay/video-zoom` 全部生效且换片可恢复 | 逐项实测通过 | 对不可用属性用 media_kit 高层方法或记录为已知限制；`hue` 等可降级隐藏 |
| V5 | 后台音频：media_kit Player + audio_service 在 Android 真机锁屏/切后台播放 ≥30 分钟、通知按钮、点击通知返回、来电/耳机中断 | 全部通过 | **方案 B**：音频路径改用 just_audio + audio_service（对 UI 暴露同一 `PlaybackService` 接口）；**方案 C**：自写 Kotlin MediaSession 前台服务桥接 media_kit。若 B/C 都不可行再重评选型 |
| V6 | 桌面窗口：无边框 + 自绘标题栏 + 拖动/双击最大化 + 记忆位置；托盘菜单；单实例参数转发（验证候选包或自写 Win32 插件） | 可用 | 改用自写最小 Win32 C++ 插件（只做 mutex + 管道），或改用标准标题栏 |
| V7 | Android MediaStore 通道：查询 5000 条耗时/内存可接受；`saveImage` 后相册可见；`readBytes` 读图片；SAF 目录授权重启后可枚举 | 可用 | 分页/缩窄列；放弃 SAF 目录自动枚举（P1 延后） |
| V8 | 图片管线：image 包在 isolate 中对 24MP/50MP 图解码→旋转/裁剪→JPEG 编码耗时与内存；ColorFilter.matrix 偏移量口径确认为 0–255；EXIF 摆正预览/导出方向一致 | 24MP 导出 ≤ 10s（目标 PC），50MP 不 OOM 或可控报错 | 预览改用 Flutter 引擎降采样解码 + 显式 EXIF 旋转；导出保留 image 包 |
| V9 | 后台音频与视频互斥：音频播放时打开视频，通知消失，视频正常 | 通过 | 调整会话镜像逻辑 |

**出口**：V1–V9 每项有实测记录（结论写入本文件“验证记录”附录或 M0 笔记）；全部包版本锁定；明确 V5 采用方案；图标各平台资源（ico/自适应图标）生成流程跑通。

### M1 · 工程骨架与媒体浏览（约 1 周）

- 工程目录、依赖注入、主题（深/浅令牌）、图标字体、基础组件库。
- 路由与桌面/移动外壳骨架：桌面标题栏/菜单/侧栏/底栏占位/空状态；移动抽屉/顶栏/迷你条占位/路由转场。
- 设置模型 + catalog + 持久化 + 迁移骨架 + 桌面弹窗/移动设置页（各分区行先接静态/基础项）。
- SQLite 表 + 迁移 + 仓库骨架；桌面目录扫描与媒体库分区；Android MediaStore 通道查询 + 权限三态流程 + 文件夹桶视图。
- `OpenRequestHandler`：打开文件/文件夹/拖放/启动参数（桌面）；图片组/视频/音频分流；尚未接播放时以 SnackBar 占位。
- 日志/崩溃捕获/退出钩子骨架。

**出口**：两端可浏览/搜索/排序媒体（或空库），设置可持久化，打开请求能分类并给出队列预览；桌面窗口可正常使用。

### M2 · 播放核心、音频与列表（约 1.5–2 周）

- `MediaKitBackend`（V2/V4 结论落地）、`PlaybackService`、`QueueController`、5 种模式/洗牌、续播/进度/历史、错误跳过、启动恢复。
- 桌面底栏 `PlayerBar`、右侧面板（队列/播放列表/历史）；移动迷你条 + 音频全屏页（不含歌词解析先显示“暂无歌词”）；桌面音频页。
- Android 后台会话（V5 选定方案落地）、通知权限、音频焦点/耳机事件；生命周期暂停视频。
- 播放列表全套 P0（CRUD、添加文件/文件夹、重排、排序、去重、失效清理、清空、队列另存、添加到列表）；历史 P0。
- 视频入口先用最简 `Video` 画面 + 底栏控制跑通（正式视频页在 M3）。

**出口**：两端完成“打开 → 播放/暂停/切歌/换模式 → 恢复续播 → 列表管理 → 历史”的完整闭环；Android 锁屏后台稳定；核心单测全绿。

### M3 · 视频体验（约 1 周）

- 桌面 `/now-playing` 视频舞台、覆盖全屏、鼠标自动隐藏、右键菜单、OSD、底栏视频按钮。
- 移动视频全屏页、控制层、手势全套、手势锁定、旋转/横屏、屏幕常亮、亮度遮罩/音量。
- 画面调整面板 + 预设（P1）、比例/旋转/捏合缩放、延迟调整。
- 字幕样式、外挂字幕（桌面自动发现 + 手动；移动手动）、音轨/字幕轨切换。
- 截图（PNG/JPEG、两端保存位置、打开位置）；硬件加速设置生效路径。
- 这一阶段补完所有视频相关快捷键。

**出口**：模块 05 验收标准全部通过；在目标 PC 和至少 1 台 Android 真机上完成手势/全屏/画面属性/字幕/截图回归。

### M4 · 图片查看与编辑（约 1–1.5 周）

- 图片查看器：变换控制器与手势、工具栏、信息面板、GIF、组内切换、桌面快捷键、大图加载策略。
- 编辑器：状态/历史栈、几何管线、颜色矩阵与滤镜、裁剪交互、调整/滤镜/旋转/翻转 UI、对比/重置/撤销重做、导出面板、预览/导出 isolate、桌面/Android 保存实现（副本/覆盖/权限回退）、返回确认。
- 查看器 ↔ 编辑器 ↔ 播放列表文件的完整衔接（覆盖后刷新查看器）。

**出口**：模块 06/07 验收标准通过；V8 的耗时/内存目标达成或已有明确限制说明；导出与预览一致性抽样通过。

### M5 · 打磨、P1 体验与交付（约 1 周）

- 设置补全所有项（热键录制/冲突/作用域、关联信息页、存储权限/缓存页、关于/许可/诊断日志）。
- 托盘/关闭到托盘、始终置顶、单实例参数转发、文件关联安装器注册、全局热键（P1）。
- P1 择优落地（按顺序）：Linux/Android 开工前先做——M3U/M3U8 导入导出、嵌入式歌词 LRC、定时停止、AB 复读、图片幻灯片/滑动切换、共享/打开方式完整支持、设置导入导出；未完成的留 v0.2。
- 性能优化与泄漏排查（长播、连续切图、万级列表、内存）；日志滚动/损坏恢复走查。
- 打包：Windows 安装包（Inno Setup）与 Android 签名 APK（split-per-abi）；Release Manifest 无 INTERNET 校验；许可证文件；版本号 0.1.0。
- 全量手动回归矩阵 + 文档同步更新 + 发布说明。

**出口**：验收总则全部 P0 条目通过；v0.1 安装包可在自己的 PC 与手机日常使用一周无阻断问题，发布 v0.1；随后迭代 v0.2（P1）。

### 后续（v0.2 / P2，不排期）
- v0.2：P1 未完成项、体验打磨、bug 修复。
- P2 候选（择机）：SMB/WebDAV、DLNA 投屏、PiP、均衡器、视频缩略图进度预览、macOS/Linux、多语言等（见 01-requirements 第 5 节）。

## 2. 测试策略

### 2.1 测试金字塔

| 层级 | 范围 | 工具/方式 |
| --- | --- | --- |
| 单元测试（最多） | 队列/模式决策/洗牌、续播规则、时间格式化、M3U 解析/写出、名称校验/失效清理纯函数、LRC 解析、颜色矩阵/几何操作、裁剪控制器、查看器变换数学、设置解析/迁移、热键解析/冲突、字幕匹配 | `flutter_test`；drift 用 `NativeDatabase.memory()` 做仓储测试 |
| Widget 测试 | 桌面/移动外壳在各尺寸与字体缩放下无溢出；播放条/迷你条/控制层状态；设置行控件；裁剪覆盖层几何；对话框/确认流程 | `flutter_test` + 固定尺寸 `tester.view.physicalSize`；关键页面 golden 可选 |
| 集成/手动（真机为主） | 播放格式矩阵、手势、后台音频、锁屏、来电/耳机、通知权限、MediaStore/SAF、截图/导出落盘、安装器、文件关联、托盘/单实例、长播稳定性 | 真机清单逐项执行并记录（本文件附录或 `docs/test-log.md`） |
| 构建/发布检查 | analyze/test 通过、Release Manifest 校验、版本号一致、许可证存在、安装包在干净环境安装/卸载 | 本地脚本（`scripts/check.ps1` 或 CI） |

### 2.2 测试数据与夹具（小而全，放 `test/fixtures` 或运行时生成）

- 视频：`h264_aac.mp4`（1080p 短片段）、`hevc_multi_audio_subs.mkv`（2 音轨 + ASS）、`vp9.webm`、`mpeg2.ts`、损坏文件 `broken.mp4`（截断字节）、无音轨视频。
- 音频：mp3（带 ID3 标签）、flac、m4a、ogg、wav、损坏文件；内嵌 LRC 的音频（P1）。
- 图片：普通 JPEG、带 EXIF Orientation=6 的 JPEG（手机照片模拟）、透明 PNG、动图 GIF、大图（生成 8000×6000 纯色/渐变 JPEG）、损坏图片、WebP；EXIF 解析样本。
- 文本：多格式 M3U/M3U8（BOM/无 BOM、相对/绝对路径、注释）、PLS、LRC（offset/多时间戳）。
- 小体积夹具可入库；大图/大视频用脚本生成（不提交大二进制）。

### 2.3 手动回归清单（每个里程碑出口与发布前执行）

**两端通用**：启动/退出恢复；打开 10 种格式；播放/暂停/停止/seek；五模式；倍速；队列重排/删除；列表 CRUD/拖拽/失效清理；历史分组/清理；错误文件跳过；续播提示；设置即时生效与重启保持；恢复默认。

**桌面**：标题栏拖拽/双击/最小化/最大化/关闭（两种 closeToTray）；托盘菜单；单实例带文件；拖放文件/文件夹；文件关联双击；F2/F3/Space/方向键/Shift+方向键/N/P/M/S/F/F11/[/]/0–9；全屏鼠标隐藏；右键菜单；音量滚轮；画面调整/预设/比例/旋转；字幕切换/外挂/样式/延迟；截图与打开位置；硬件加速开关；图片查看快捷键/Esc 层级/GIF/信息；编辑完整流程/只读回退/覆盖确认。

**Android**：首次进入各媒体页的权限流程（允许/拒绝/永久拒绝）；通知权限；MediaStore 桶 + 列表滚动；SAF 目录授权与重启；相册“打开方式”；后台 30 分钟/锁屏/通知/耳机/来电；视频手势全套/锁定/横竖屏；画面调整/字幕/延迟；截图相册可见；图片滑动/捏合/旋转；编辑保存到相册/覆盖/回退；返回层级（全屏/编辑/根页面退后台）；旋转屏幕；小内存/杀进程后重开。

## 3. 性能与资源指标（同 01-requirements 7.1，附测量方法）

| 指标 | 目标 | 测量方法 |
| --- | --- | --- |
| 冷启动可交互 | Win ≤ 2.5s；And ≤ 2.0s | release/profile 模式打点（开始启动→首帧后首屏可点）；`--profile` trace |
| 打开 1080p 本地视频出画 | ≤ 1.0s | 从调用 playItem 到首帧事件日志时间戳（5 次均值） |
| 拖动 seek 响应 | ≤ 300ms | 松手到 position 更新/出帧时间戳（1080p 本地） |
| 列表滚动 | 5000 条无持续掉帧（jank < 1%） | profile 模式 `flutter run --profile` + DevTools 帧耗时；肉眼复核 |
| 内存 | 空闲 Win < 250MB / And < 150MB；1080p 播放 Win < 700MB；图片编辑预览 < 400MB | 任务管理器 / `adb shell dumpsys meminfo`；DevTools memory |
| APK | arm64 ≤ 70MB；安装包 Win ≤ 90MB | 构建产物大小 |
| 长播稳定 | 连续 2 小时无崩溃、内存不持续增长 | 自动循环播放（或自动下一首）+ 每 15 分钟记录内存/PSS 与 FD 数（Android `lsof`/`dumpsys`） |
| 图片 | 24MP 导出 ≤ 10s（桌面目标机）；50MP 可预览不 OOM | 打点日志；DevTools memory/isolate 测试 |

- 回归触发：任何涉及播放引擎、native 通道、依赖升级、图片管线的改动都需重跑对应性能项与长播项。

## 4. 打包与发布

### 4.1 版本号与分支

- 语义化版本 `MAJOR.MINOR.PATCH`：v0.1.0 起；`pubspec.yaml version: 0.1.0+N`（Android versionCode 递增）。
- 分支：`main` 始终可构建；功能分支/直接小步提交均可（个人项目）；每次发布打 tag `v0.1.0` 并写简短 release note（新增/修复/已知问题）。

### 4.2 Windows 打包

1. `flutter build windows --release`（确认 `media_kit_libs_video` 的 libmpv DLL 随包复制：`mpv-2.dll` 等；检查输出目录完整）。
2. 图标资源：由 `suona_icon.svg` 生成 `assets/branding/suona.ico`（多尺寸）与安装器图标；脚本 `scripts/gen_icons.(ps1|py)` 记录生成方式（可用 Python Pillow/cairosvg 或 Node sharp；仅开发时依赖，产物入库）。
3. Inno Setup（`packaging/windows/suona.iss`）：
   - 安装到 `{localappdata}\Programs\Suona` 或 `{pf}`（个人用选 `{localappdata}\Programs\Suona` 免管理员权限；文件关联写 HKCU 也无需管理员）；开始菜单快捷方式 Suona、可选桌面快捷方式；卸载器。
   - 文件关联（HKCU，见模块 10 2.1）；卸载时移除自身注册的 ProgID/OpenWith/Applications/Capabilities 值。
   - 压缩 lzma2；附带 `THIRD_PARTY_NOTICES.md`/许可文本；版本信息（FileVersion/ProductName=Suona）。
   - 安装包命名 `Suona-Setup-0.1.1-x64.exe`；输出 `dist/windows/`。
4. 验证：在干净用户环境/另一台机器（或新建 Windows 用户）安装 → 启动 → 关联/托盘/卸载。

### 4.3 Android 打包

1. 自适应图标：前景/背景/单色图层（`mipmap-anydpi-v26` + 各 density PNG，脚本生成）。
2. `key.properties` 保存在仓库外（加入 `.gitignore`）；`android/app/build.gradle` release signingConfig。
3. `flutter build apk --release --split-per-abi`（主产物 `app-arm64-v8a-release.apk`，可选 `armeabi-v7a`）；产物重命名 `Suona-0.1.1-arm64-v8a.apk` 并放到 `dist/android/`。
4. 检查：
   - `apkanalyzer manifest permissions <apk>` 输出中**无 `android.permission.INTERNET`**（可写 `scripts/check-release-apk.ps1` 调 `aapt2 dump permissions` 或 `apkanalyzer`；无工具时用 `unzip`+`aapt` 流程记录在脚本里）。
   - 自适应图标/应用名/启动背景/版本号正确；`android:debuggable=false`。
   - 安装到真机覆盖升级（versionCode 递增）与全新安装均正常。
5. 初次安装后锁屏/后台/权限/相册权限全链路回归。

### 4.4 许可证与第三方声明

- 维护 `THIRD_PARTY_NOTICES.md`（或 `assets/licenses/`）：Flutter/Dart（BSD-3）、media_kit（MIT）、libmpv/FFmpeg（LGPL-2.1+，注明动态链接、随包附 LGPL 文本与源码获取说明）、audio_service/audio_session（MIT）、drift/sqlite3（MIT/BSD 等，随依赖实际核对）、window_manager 等桌面插件（MIT/BSD）、image（MIT）、Inter 字体（OFL 1.1）。
- 关于页“开源许可”可滚动查看；安装目录附文本文件。
- 依赖新增时在 PR/提交说明写用途与许可证，发布前跑一遍 `flutter pub deps` 人工核对。

### 4.5 本地检查脚本（替代重型 CI，可选接 GitHub Actions）

`scripts/check.ps1`（或 `.sh`）：
1. `flutter pub get`
2. `dart format --output=none --set-exit-if-changed lib test`
3. `flutter analyze`
4. `flutter test`
5. `flutter build apk --debug`（快）或按需 release（慢，手动触发）
6. 发布前额外：`dart run scripts/verify_licenses.dart`（检查 notices 覆盖直接依赖）、APK 权限校验、版本号匹配。

## 5. 风险登记册

| ID | 风险 | 概率 | 影响 | 触发信号 | 应对 | 负责阶段 |
| --- | --- | --- | --- | --- | --- | --- |
| R-01 | media_kit 与 audio_service 后台绑定不稳定（被杀、通知不同步、暂停后无法恢复） | 中 | 高 | M0 V5 失败/不稳 | 方案 B（音频用 just_audio）/C（自写 Kotlin 会话）；`PlaybackService` 抽象不变 | M0 |
| R-02 | Android `content://`/SAF 播放 FD 泄漏、部分设备无法打开 | 中 | 高 | 长播 FD 增长、特定机型失败 | M0 V3 长测；fd 自管/缓存到私有目录；降级只支持 MediaStore URI | M0 |
| R-03 | 画面属性或 `NativePlayer.setProperty` 在目标版本不可用/属性名不同 | 中 | 中 | M0 V4 失败 | 用媒体包高层 setter 或调整映射表；不可用项降级隐藏并在文档记录 | M0/M3 |
| R-04 | 图片导出耗时/内存不达标（大图/低端机） | 中 | 中 | V8 实测超目标 | 预览降采样；限制 >80MP；进一步用 isolates 分块/降低预览底图；明确告知限制 | M4 |
| R-05 | 预览与导出颜色/几何不一致 | 中 | 中 | 抽样对比偏差 | 共用参数/操作函数 + 一致性测试；JPEG 质量调优；必要时导出改用同一 Flutter Skia 出图（`RepaintBoundary` 高分辨率绘制的备选，仅当 matrix 路径不可控） | M4 |
| R-06 | Windows 无边框窗口/托盘/单实例/关联插件停更或行为异常 | 中 | 中 | M0 V6 失败 | 适配器隔离；自写最小 Win32 原生插件；安装器负责关联注册 | M0/M1/M5 |
| R-07 | 媒体库大目录扫描/元数据补全卡顿 | 中 | 中 | 万级目录卡 UI | 分页/批量事务/后台 isolate/串行补全限速；必要时延迟再补全 | M1/M2 |
| R-08 | 设置/数据库升级导致数据丢失 | 低 | 高 | 迁移测试失败/损坏恢复失效 | 版本化迁移 + fixture 单测；写入原子替换；损坏备份恢复 | M1 起持续 |
| R-09 | 上游依赖 breaking change（Flutter 大版本、插件） | 中 | 中 | 升级后编译失败 | 锁定版本；升级单独分支验证；适配器层限制改动面 | 持续 |
| R-10 | 包体超预算 | 低 | 低 | APK > 70MB/Win > 90MB | split-per-abi、裁剪资源；可接受时上调预算并记录 | M5 |
| R-11 | 版权/许可证合规遗漏（libmpv/FFmpeg） | 低 | 中 | 发布审查 | 使用官方 LGPL 构建，不启用 GPL 组件；附 notices 与许可证 | M5 |
| R-12 | P1 功能蔓延导致 v0.1 拖延 | 中 | 中 | M2/M3 延期 | 严守 P0 出口；P1 仅放入 M5 且按清单顺序，未完成顺延 v0.2 | 全程 |

## 6. 关键待验证清单（M0 必须给出结论）

1. 具体依赖版本：Flutter stable、media_kit/media_kit_video/libs、audio_service、audio_session、window_manager、tray_manager、desktop_drop、file_selector、file_picker、permission（或自写）、drift、sqlite3_flutter_libs、image、wakelock_plus、path_provider、screen_brightness（若不采用则不需要）、hotkey_manager（P1）、`metadata_god`（桌面标签）是否可用与维护状态。
2. media_kit 能力边界：`NativePlayer.setProperty` 的确切调用方式、视频属性名/取值、外部字幕添加方法、截图编码、`PlayerConfiguration.pitch` 音调保持、`VideoController` 硬件加速重建流程、`content://` FD 生命周期。
3. audio_service + media_kit 集成方式（共享引擎/通知 artwork/队列映射/切歌/停止后重播）；Android 13 通知权限拒绝后的行为；根页面 `moveTaskToBack` 后播放持续性与通知点击回前台行为。
4. Android MediaStore 在 API 24–34 的查询列差异（`BUCKET_DISPLAY_NAME`/`RELATIVE_PATH`/`DATE_ADDED` 时区秒）、`saveImage` 在 API 24–28 的权限与路径；SAF tree 枚举与持久授权；`file_picker` 返回 URI 形态。
5. Windows 无边框窗口的最大化边缘/多显示器 DPI、单实例实现、托盘图标 ico 生成与任务栏/托盘高清显示、`KnownFolder` 图片目录获取方式、长路径处理。
6. `image` 包版本对 EXIF 摆正/旋转/翻转/裁剪/JPEG 质量/PNG alpha/AVIF/TIFF 的实际能力与内存特性。
7. Flutter `ColorFilter.matrix` 偏移量口径与 `image` 像素空间对齐；预乘 alpha 行为（透明 PNG 调色）需实测一致。
8. `ReorderableListView` 在桌面鼠标拖动（非长按）与移动长按拖动的行为统一（自定义拖动手柄/`ReorderableDragStartListener`）。
9. 图标各尺寸实际观感（16/24/32/48/64/128/256）与浅色/深色托盘背景可读性；自适应图标安全区。

## 7. 验证记录（M0 进行中）

环境：Flutter 3.50.4 / Dart 3.14.4（`D:\tools\flutter`，pub 与 Flutter 存储使用 `*.flutter-io.cn` 镜像）；Windows 11 26H2；Visual Studio Community 2026 18.13.2（MSVC 14.52）+ Windows SDK 10.0.28000.0；Android SDK（platform 36、build-tools 36.0.0、cmdline-tools latest、NDK 30.0.16248370，JBR 25.0.4）。

| 项 | 结论 | 版本/设备 | 备注 |
| --- | --- | --- | --- |
| V1 | ✅ 部分 | Windows 11 x64 / Android SDK 36 + NDK 28.2 | Windows release 构建通过并运行；debug 构建因本机缺 `ucrtbased.lib`（Debug 动态 CRT）链接失败，暂用 release 构建验证。Android `flutter build apk --debug` 成功（`app-debug.apk` 约 214MB，含全部 ABI，未做 ABI 拆分；真机/模拟器运行待做）。 |
| V2 | ✅ Windows 部分 | `media_kit 1.2.6` / `media_kit_video 2.0.1` / `media_kit_libs_video 1.0.7`（实际解析到 libs_windows_video 1.0.11） | Windows：MP4(H.264/AAC 720p，打开约 0.87s)、MKV(多音轨 2 + 内嵌 SRT)、HEVC+FLAC MKV、MP3/FLAC/OGG/WAV 均可打开并播放；进度正常推进。Android 待验证。 |
| V3 | ⏳ 待验证 | — | 需 Android 真机/模拟器。 |
| V4 | ✅ Windows 部分 | mpv `setProperty` 通过 `NativePlayer.setProperty` | brightness/contrast/saturation/gamma/hue/video-rotate/video-aspect-override/panscan/sub-delay/audio-delay 全部设置成功；`video-rotate=90` 后视频分辨率事件由 1280×720 变为 720×1280；倍速 1.25 生效。需人工复核颜色/画面观感。 |
| V5 | ⏳ 待验证 | — | audio_service 尚未接线；需 Android 真机。 |
| V6 | ⏳ 待验证 | — | window_manager/tray/单实例尚未接入，当前为模板默认窗口。 |
| V7 | ⏳ 待验证 | — | MediaStore 原生通道尚未实现。 |
| V8 | ✅ Windows 部分 | `image 4.3.0`；`ColorFilter.matrix` 对照通过 | 颜色矩阵与 Skia `ui.ColorFilter.matrix` 在 5 组参数 × 5 种颜色上逐像素一致（容差 ±2）；几何操作单测通过。MP 性能实测待做。 |
| V9 | ⏳ 待验证 | — | 待后台音频接线。 |

### 关键发现 / 环境备注

- **正式桌面外壳第一版已替换 M0 验证台**（`lib/features/shell/desktop_shell.dart`）：`window_manager` 无边框窗口 + 自绘标题栏（文件/播放/视图菜单、最小化/最大化/关闭）、空状态、视频舞台、音频页、队列/历史侧栏、底部播放栏；通过 `PlaybackService` 驱动。已用 `sample_multi.mkv` 实测：视频出画、内嵌字幕显示、队列高亮、进度/时间/倍速/音量正常。
- **`PlaybackService`**（`lib/playback/playback_service.dart`）已实现并接入：队列、5 模式、续播、历史、自动跳过、倍速、音量/静音、进度定时落盘、队列编辑；16 个 fake-backend 单测通过。
- **持久化已接入**：`lib/data/db/suona_database.dart`（sqlite3 FFI，WAL，schema v1）提供 `SqliteQueueStore` / `SqlitePlaybackProgressStore`，实际运行验证数据落入 `%APPDATA%\app.suona\suona\suona.db`；`SettingsController` + `settings.json` 已接入主题/播放/画面开关并支持 300ms 防抖保存与恢复默认；新增 8 个单测通过。
- **桌面外壳增强**：文件/文件夹拖放打开；设置对话框；应用内快捷键走 `HardwareKeyboard` + `hotkeys` 模型（Space/N/P/方向键/Shift+方向键/音量/静音/M/F/S/[/]/0–9/Ctrl+O/Ctrl+Shift+O/F2/F3 等）；截图快捷键与底栏截图按钮；标题栏关闭、系统 WM_CLOSE 统一走退出流程（flush 播放进度与队列 → 按设置清空历史 → flush 设置 → 销毁窗口），实测 WM_CLOSE 后进程退出码 0、数据已落盘。
- **系统关闭拦截已修复**：`window_manager` 旧兼容层收不到系统 `WM_CLOSE`，已改为在 `windows/runner/flutter_window.*` 拦截 `WM_CLOSE` 并通过 `suona/window` MethodChannel 通知 Dart；Dart 决定隐藏到托盘，或调用 `allowClose` 放行后退出。实测：`closeToTray=true` 时 `WM_CLOSE` 后进程存活、窗口隐藏（`IsWindowVisible=false`）；`closeToTray=false` 时经 Dart 退出流程以退出码 0 结束。C++ 源文件注释保持 ASCII（中文注释触发 C4819，被 /WX 当错误）。
- **单实例**：`lib/platform/desktop/single_instance.dart` 本地回环端口 47821；第二个实例转发参数后退出码 0，主实例收到并切换播放，已实测。托盘（`tray_manager`）图标/菜单/设置开关已接入，`trayActive=true` 已由追踪日志确认，但托盘图标与菜单点击尚未做人工界面验证。
- **图片查看器第一版**（`lib/features/image_viewer/image_viewer_page.dart`）：从打开文件/文件夹/命令行参数自动进入，深色画布，滚轮缩放、双击 适应/200%、拖拽平移、捏合缩放、顶部工具栏（上一张/下一张、缩小/适应/放大、顺/逆时针旋转、编辑占位）；打开图片时暂停桌面播放器快捷键；实机截图验证 `sample_photo.png`（1600×900）显示正常。编辑器尚未接入。
- **图片编辑器第一版**（`lib/features/image_editor/image_editor_page.dart`）：从查看器“编辑”进入；裁剪（自由/1:1/4:3/3:4/16:9/9:16，四角拖动/内部移动/九宫格）、旋转 90°/水平/垂直翻转、亮度/对比度/饱和度/色温实时预览、8 种预设滤镜、撤销/重做（最多 50 步）、按住对比原图、重置、保存弹窗（副本/覆盖、JPEG 质量 60–100 或 PNG、80MP 上限）；导出在 isolate 中按原分辨率执行，覆盖原图后返回查看器自动刷新。3 个导出管线单测通过；已通过真实鼠标点击验证「查看器 → 编辑器」界面渲染（顶栏/左侧工具栏/调整面板/画布正常）；裁剪拖拽与保存弹窗尚未逐步点击回归。
- 图片查看器打开图片时：`sample_photo.png` 实机截图验证通过；编辑器尚未做完整界面回归。
- **Windows 安装脚本**：`packaging/windows/suona.iss`（Inno Setup 6，免管理员权限安装到 `%LOCALAPPDATA%\Programs\Suona`，写入 HKCU 的 Suona.Video/Audio/Image ProgID、OpenWithProgids、Applications、Capabilities，不强制改默认程序；引用 `THIRD_PARTY_NOTICES.md`）。本机未装 ISCC，脚本尚未实际编译验证。
- **播放列表管理界面**：右侧面板第三标签「列表」；播放列表目录（新建/导入 M3U8/右键重命名/导出/删除）；详情（播放全部、随机、添加文件、拖拽重排、移除、按名称/添加时间/时长排序、去重、清理失效、清空、重命名、导出 M3U8、删除）；队列面板「另存为列表」；历史面板新增「退出时清空播放记录」复选框。`lib/data/db/playlist_repository.dart` 基于 SQLite 实现，4 个仓储单测通过；实机截图验证列表空态与标签切换正常。导入导出文件选择对话框尚未点击回归。
- **Android 后台音频已接线（未真机验证）**：`lib/playback/audio_handler.dart`（`SuonaAudioHandler extends BaseAudioHandler`）把 `PlaybackService` 镜像到 audio_service（媒体项/队列/播放状态、播放/暂停/seek/上下一首/停止/倍速回调；非音频媒体时置 idle 清空通知）；`main.dart` 在 Android 上初始化 `AudioSessionConfiguration.music()`、监听音频焦点打断与耳机拔出自动暂停，并调用 `AudioService.init`；`MainActivity` 改为继承 `AudioServiceActivity`；`AndroidManifest.xml` 增加媒体读取、通知、前台服务（mediaPlayback）权限与 AudioService/MediaButtonReceiver 声明、VIEW/SEND intent-filter（主 Manifest 仍无 INTERNET）。`flutter build apk --debug` 成功（app-debug.apk 约 214MB）。真机锁屏/通知/焦点行为待验证；Android 端界面仍是 M0 页面。
- **Android 正式移动界面第一版（`lib/features/mobile/mobile_shell.dart`）已替换 M0 验证页**：`app.dart` 在非桌面平台显示 `MobileShell`；`AppBar` + 抽屉导航（视频/音频/图片/历史记录）、首次启动默认音频页、空状态、历史列表（完成进度/当前播放高亮）、底部迷你播放条（标题/模式、播放暂停、下一首）。`MobilePlayerPage`：视频用 `media_kit_video.Video(NoVideoControls)` 全黑背景 + 控件；音频页（Suona 图标卡片、标题/艺术家-专辑、暂无歌词、进度条、后退/前进 10 秒、上一首/播放暂停/下一首、模式菜单、倍速菜单）；`ListenableBuilder` 驱动。文件选择用 `file_picker 13.6.3` 静态 `FilePicker.pickFiles`，页面过滤扩展名并按 `AndroidPlatformFile.safHandle.uri` 生成稳定媒体键（`MediaItem.fromSource(id:)`），修复 file_picker 每次把文件复制到 `cache/file_picker/<uuid>/` 导致历史重复、续播失效的问题（实测同一文件选择两次仅一条历史）。图片走 `ImageViewerPage` → `ImageEditorPage`。
- **Android 视觉修复与适配**：查看器/编辑器包在 `Theme(buildSuonaTheme(Brightness.dark))` 里（系统浅色主题下 Material 按钮/弹窗文字与深色画布对比正常）；两者新增窄屏布局（<720dp）：查看器顶栏两行（标题/编辑 + 横向滑动工具按钮）与触屏提示；编辑器顶栏精简、工具页签行（裁剪/旋转/调整/滤镜 + 按住对比 + 重置）、画布在上 / 可滚动工具面板在下（高 252），窄屏隐藏工具栏常驻按钮；`MediaItem.fromSource` 增加可选 `id`；新增单元测试 1 个（200 通过）。Android `mipmap-*/ic_launcher.png` 换成 Suona 图标，新增 `drawable-*/ic_stat_suona.png` 通知小图标（`androidNotificationIcon: 'drawable/ic_stat_suona'`）。
- **Android 模拟器实测（API 37 `Medium_Phone_API_37.0`，AVD 1080×2400）**：`flutter build apk --debug` 通过。验证：App 启动约 2.7s、无崩溃；抽屉/历史/迷你播放条/音频播放页正常；从 DocumentsUI 选中 `sample_tone.wav` 播放（00:04/00:12、暂停按钮、模式/倍速）；按 Home 后通知栏出现 Suona 媒体卡片（应用小图标、标题、未知艺术家、上一首/暂停/下一首/停止），`dumpsys media_session` 为 `PLAYING`；点通知的暂停/播放后状态 `PAUSED` ↔ `PLAYING`；杀进程重开历史与迷你播放条从 SQLite 恢复；图片选择器只显示图片，查看器/编辑器/旋转/保存副本（PNG，写入 `cache/file_picker/<uuid>/sample_photo_edited.png` 14528 字节）均正常，另存副本后返回不再提示“放弃修改”（`_savedSnapshot` 同一实例判定）；旋转后输出尺寸 900×1600 正确。**未验证/限制**：① 模拟器上 mpv 无法创建 EGL 上下文（`vo/gpu/opengl` `Could not create EGL context for GLES 2.x +!` → `VO: [null]`），Android 视频解码/进度/字幕选择正常但**画面不出画**，属模拟器 GL 限制，真机待测（已分别试 `-gpu swiftshader_indirect` 与 `-gpu host` 窗口模式，均同样报错；试过临时关闭 Impeller、`hwdec=no` 均无效，已还原为默认配置）；② 另存副本写入应用缓存目录而非系统相册（未接 MediaStore），文件选择器缓存副本会占用空间；③ Android 端暂无媒体库扫描、播放列表、设置页；④ `VIEW/SEND` intent-filter 尚未接 Dart 侧参数；⑤ 首次启动文件选择器筛选扩展名在部分 DocumentsUI 上不生效，应用会按扩展名过滤并提示。
- **Android 系统“打开方式 / 分享”与相册保存已接通（模拟器实测）**：新增 `lib/platform/android/android_bridge.dart`（MethodChannel `suona/android`）与 `MainActivity.kt`：① `getInitialMedia` / `onNewIntent` 解析 `ACTION_VIEW` / `ACTION_SEND` 的 URI —— `content://` 经 ContentResolver 复制到 `cache/incoming/<显示名>` 后返回本地路径（mpv 不支持 content://；file:// 在应用沙箱外无权限时直接播放会报“无法播放”，真实系统分享均带授权走 content://），`MobileShell` 新增 `initialPaths` / `incomingPaths` 并直接进入播放页或图片查看器，且修复了 `_openingExternal` 在打开播放页期间未释放导致运行期新 Intent 被忽略的问题（`_openPlayer` 增加单例标记，不重复入栈）。实测：`am start -a VIEW -d content://media/external/audio/media/34 --grant-read-uri-permission` 冷启动直接进入音频播放页播放；播放页已打开时再 VIEW 视频（`.../video/media/35`）自动切到 sample_multi 播放页（00:05/00:14、内嵌字幕）；VIEW 图片（`.../images/media/36`）直接打开查看器。② `saveImageToGallery`：编辑器 Android「另存副本」改为写入 MediaStore `Pictures/Suona`（API 29+，无需权限；API <29 回退应用外部 Pictures 目录；失败回退原目录逻辑），弹窗提示改为“将保存到系统相册 Pictures/Suona。”。实测保存后 MediaStore 新增 `sample_photo_edited_20261225_064303.png`（relative_path=`Pictures/Suona/`，14528 字节），Toast 显示“已保存到相册 Pictures/Suona（900×1600）”。
- **Android release 构建与 release 专属问题修复**：`flutter build apk --release --split-per-abi` 成功：`app-arm64-v8a-release.apk` 34.9MB、`app-armeabi-v7a-release.apk` 32.0MB、`app-x86_64-release.apk` 39.3MB（首次约 10 分钟，增量约 1.5 分钟）。`aapt2 dump permissions` 确认三个包**均无 INTERNET**（仅 READ_MEDIA_* / READ_EXTERNAL_STORAGE(maxSdk 32) / WAKE_LOCK / FOREGROUND_SERVICE(_MEDIA_PLAYBACK) / POST_NOTIFICATIONS 及 AndroidX 的 DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION）。x86_64 release 安装到模拟器实测：VIEW content:// 音频 → 播放页 00:06/00:12；通知栏出现 Suona 媒体卡片，点通知暂停/播放状态在 PAUSED ↔ PLAYING 切换。**踩坑**：release 首次测试时媒体会话已创建但 `PlaybackState` 一直是 NONE、无通知卡片；logcat 显示 `System.err: IllegalArgumentException: You must specify an icon resource id to build a CustomAction ... com.ryanheise.audioservice.AudioService` —— R8 资源压缩删除了运行时按名称 `getIdentifier` 查找的 audio_service 控制图标（`drawable/audio_service_*`）以及通知小图标 `drawable/ic_stat_suona`。已新增 `android/app/src/main/res/raw/keep.xml`（`tools:keep="@drawable/audio_service_*,@drawable/ic_stat_suona"`）修复，`aapt2 dump resources` 确认保留，release 通知卡片恢复正常。**注意**：release 仍用 debug 签名（`android/app/build.gradle.kts` 中 TODO，正式发布前需换 keystore）。
- **Android 媒体库（MediaStore）第一版已接入并实测**：`MainActivity.kt` 新增 `hasMediaPermissions` / `requestMediaPermissions` / `openAppSettings` / `queryMedia(audio|video|image)` / `resolveMediaUri`；Manifest 增加 `READ_MEDIA_VISUAL_USER_SELECTED`（Android 14+ 部分授权选项）。`AndroidBridge` 对应新增 `hasMediaPermissions` / `requestMediaPermissions` / `openAppSettings` / `queryLibrary(type)` / `resolveMediaUri`（纯映射逻辑 `parseLibraryItems` 抽出便于单测）。媒体项以 `content://media/external/...` 为 URI、`mediaKeyForUri(contentUri)` 为稳定媒体键（`MediaItem.fromSource` 新增 `fileName` 可选参数以保留 MediaStore DISPLAY_NAME）。**播放解析**：`PlaybackService` 新增可选 `uriResolver`（`MediaUriResolver`），`_openCurrent` 在 `backend.open` 之前把 `item.uri` 解析为本地路径；队列/历史/续播仍保存原始 `content://`，只有打开时才经 `resolveMediaUri` 复制到 `cache/incoming/<显示名>`（同名且大小一致时复用，避免重复复制）；`main.dart` 在 Android 上注入该解析器。**移动端界面**：`MobileShell` 的视频/音频/图片页改为媒体库列表（缺少权限时显示“允许访问媒体库 / 选择文件 / 去系统设置”引导页；已授权时显示“本机音频 · N 项”+ 选择文件 + 刷新 + 下拉刷新；点条目播放当前项并以其完整列表为队列，图片先解析再进查看器）；历史记录页保留为单独抽屉入口（历史条目中的 `content://` 也经 `uriResolver` 重放）。**模拟器实测（API 37）**：全新安装启动显示权限引导 → 点“允许访问媒体库”→ 系统先询问音乐和音频（Allow）再询问照片和视频（Allow all）→ 音频页显示“本机音频 · 1 项 / sample_tone / 未知艺术家 · Suona · 00:12”；点条目后复制到 `cache/incoming/sample_tone.wav` 并进入播放页播放（00:04/00:12、媒体会话 PLAYING）；视频页“本机视频 · 1 项 / sample_multi / 00:14 · 1.5 MB”；图片页“本机图片 · 2 项”（`sample_photo_edited_…` 900×1600 14.2KB 与 `sample_photo` 1600×900 10.7KB），点 `sample_photo` 复制到缓存后打开查看器；历史页显示“sample_tone 播放过 · 00:12”，force-stop 后清空 `cache/incoming` 再冷启动点历史条目可重新复制并播放（00:05/00:12）；`pm revoke` 三个媒体权限后重启回到权限引导页。新增 3 个单测（`parseLibraryItems` 音频/视频/图片映射 + `uriResolver` 懒解析/原始 URI 保留），单测总数 203。**限制**：① 由于 mpv 不支持 `content://`，首次播放/查看前需整文件复制进应用缓存（大视频首次打开有等待，显示“正在准备播放”弹窗）；② 列表无缩略图/搜索/排序选项；③ 仅应用内选文件与媒体库两条来源，移动端播放列表/设置页尚未做；④ 模拟器 EGL 限制导致视频画面仍未验证（标题/进度/字幕/切换正常）。
- **Android 移动端播放列表 + 设置页已接入（模拟器实测）**：`MobileShell` 新增抽屉项「播放列表」「设置」（`database` 由 `app.dart` 传入，与桌面共用 `PlaylistRepository`/SQLite）：播放列表目录（新建、队列存为列表、重命名/清空/删除菜单、条目数+总时长）；详情页（播放全部、随机播放、加入当前队列、移除条目、失效缓存提示与清理；不可播放的条目置灰删除线；当前播放条目高亮）；`PlaylistEntry.toMediaItem()` 保留存储的 `mediaKey`（`MediaItem.fromSource` 仍接收 `id`），保证从播放列表播放时历史/续播键与来源一致（新增单测）。移动端设置页 `lib/features/mobile/mobile_settings_page.dart`：外观主题（跟随系统/浅色/深色，`app.dart` 在移动端也按 `settings.general.themeMode` 生效）、记住播放进度/跳过无效/记住倍速（即时同步 `PlaybackService`）、默认播放模式、拔出耳机暂停、打断结束后恢复播放（`main.dart` 记录本次打断是否由自己暂停，开启时打断结束自动 `play()`）、硬件加速解码、清空全部播放记录、恢复默认设置、关于。**实测（API 37 模拟器）**：新建列表 “Commute”→ 详情页 →「加入当前队列」写入 sample_tone（显示 “00:12 · 媒体库”）→ 播放全部进入播放页播放（复用 `cache/incoming/sample_tone.wav`，不重复复制）；设置页切换「深色」立即生效并写入 `settings.json`（`themeMode: "dark"`），force-stop 冷启动后主页/列表保持深色；此前撤销权限后点播放列表出现 `无法播放「sample_tone」：无法访问文件：34`，原因是 (a) 媒体权限被撤销，(b) 播放列表条目未保存文件名，调用 `resolveMediaUri` 时 `MediaItem.fileName` 退化成 content:// 末尾数字 id；已将 Kotlin `resolveToLocal` 改为优先用 ContentResolver 查询的真实显示名（含扩展名）、`preferredName` 仅作兜底，`pm grant` 恢复权限后重放正常。**踩坑修复**：在模拟器点“创建”后出现 Flutter 红色错误屏（`_dependents.isEmpty` 断言），本地用 widget 测试复现，根因是 `showDialog` 返回后立刻 `controller.dispose()`，而弹窗退出动画期间 TextField 仍在使用控制器；已抽出有状态弹窗 `lib/features/playlists/playlist_name_dialog.dart`（控制器由弹窗自行创建并在 `dispose` 释放），移动端与桌面端 `_promptPlaylistName` 均改用它；新增 `test/features/mobile_playlist_ui_test.dart` 覆盖「新建列表 → 加入当前队列 → 播放全部 → 返回 → 设置页切深色/关记住进度」。release split APK 重新构建（arm64 35.4MB / armv7 32.7MB / x86_64 39.9MB），均无 INTERNET。**仍缺**：移动端从文件选择器批量添加文件到播放列表、播放列表导入/导出 M3U8、播放队列编辑页（目前仅通过“加入当前队列”/“队列存为列表”间接管理）。
- **桌面快捷键自定义录制 + 全局热键已接入（Windows release 实机验证）**：`lib/features/settings/hotkey_settings_dialog.dart` 新增 `HotkeySettingsDialog`（分组列出「应用」「播放」作用域动作与「全局」动作：当前键位/未绑定 + 录制 + 覆盖项恢复默认/清除 + 全部恢复默认；全局区含「启用全局快捷键」开关）与 `HotkeyRecorderDialog`（直接监听 `HardwareKeyboard`，按 Esc 取消；按下修饰键实时预览 `Ctrl+Alt+…`；不支持的按键就地提示；全局模式要求至少一个修饰键或 F1–F12）。录制完成后用 `findHotkeyConflict` 检测同作用域冲突，冲突弹窗提供「替换（清除对方绑定）/ 重新录制 / 取消」。`lib/core/models/hotkeys.dart` 新增 `globalHotkeyActions`（播放/暂停、停止、上一首、下一首、音量±5、静音切换）、`effectiveGlobalHotkeyBindings`、`isValidGlobalHotkey`、`withHotkeyOverride`、`countHotkeyOverrides`（2 个新单测）。`lib/platform/desktop/global_hotkeys.dart` 用 `hotkey_manager 0.4.1` 新 API（`hotKeyManager.register(HotKey(key, modifiers, scope: HotKeyScope.system, identifier: 'suona.global.<action>'))`）串行同步注册项：注销不再需要/已变更项、注册新增项、单个失败（被占用等）收集到失败表而不抛出。`DesktopShell` 在启动/设置变化时 `_syncGlobalHotkeys()`（失败时 toast + trace），在 `_onKeyEvent` 中对已由系统级全局键处理的和弦返回 false 以避免前台重复触发；退出时注销全部。主设置弹窗新增「快捷键 | 全局快捷键已开启/关闭 | 自定义…」行（先关闭设置弹窗再打开快捷键弹窗——修复了直接连续打开时被 `_settingsDialogOpen` 拦截的 bug）。**实机验证（release + 模拟鼠标/键盘）**：F2 打开设置 → 自定义… → 快捷键弹窗渲染完整（应用 4 项 + 播放 24 项分组、弹窗内滚动）；播放/暂停点录制 → 按 Ctrl+Alt+P → 行内显示 `Ctrl+Alt+P` 且 `settings.json` 写入 `"bindings":{"playPause":"Ctrl+Alt+P"}`；再录制按 `P` 弹出冲突「「P」已经绑定给「上一首」…取消/重新录制/替换」；全局区打开开关、录制全局播放/暂停 = Ctrl+Alt+G → `"globalEnabled":true,"globalBindings":{"playPause":"Ctrl+Alt+G"}` 且无注册失败 toast/trace；关闭弹窗后按 Ctrl+Alt+G，底部播放栏由暂停图标（00:06 播放中）切为播放图标（00:06 暂停）→ 全局热键回调生效。测试后已把本机 `settings.json` 的 hotkeys 恢复为默认。新增 widget 测试 `test/features/hotkey_settings_dialog_test.dart`（弹窗渲染 + 全局面板开关）。**限制/说明**：① 录制 UI 只包含实际接入的「应用」「播放」作用域；目录中的图片查看/编辑作用域的键位仍写死在各自页面、未接入可配置；② 全局热键为系统级（未在最小化/其他窗口前台状态下做自动化按键，以避免向共享桌面其他程序注入输入；机制上由系统 WM_HOTKEY 触发，前台已实测）；③ 若和弦被其他程序占用会提示注册失败；④ `capture_window.ps1`（PrintWindow）在本机对打开对话框的窗口偶发返回黑屏，本轮截图改用屏幕区域 CopyFromScreen。**踩坑**：`keybd_event` 不带扫描码时修饰键不会进入 Flutter 的 `HardwareKeyboard` 修饰状态（录到的是 `P` 而非 `Ctrl+Alt+P`），自动化输入需使用带扫描码的按键事件。单测总数 208；`flutter build windows --release` 通过；Android debug（214MB）与 split release（arm64 35.4MB / armv7 32.7MB / x86_64 39.9MB，均无 INTERNET）同步重建通过。
- **图片查看器/编辑器改为嵌入主窗口内容区 + 查看/编辑快捷键接通（Windows release 实机验证）**：此前查看器/编辑器通过 `Navigator.push` 全屏路由覆盖整个窗口，连自绘标题栏也被盖住，导致右上角没有最小化/最大化/关闭、看起来像另开了一个窗口。现 `DesktopShell` 在标题栏下方内容区直接渲染 `ImageViewerPage`（保留标题栏、拖动区与窗口按钮；查看时隐藏侧栏/播放条），点“编辑”/按 E 在内容区切换为 `ImageEditorPage`，返回后回到查看器（覆盖原图会重建查看器重新读盘）；`ImageViewerPage` 新增 `onClose`/`onIndexChanged`/`onOpenEditor`（缺省仍为路由模式，移动端不变）、Esc 关闭查看器；`ImageEditorPage` 新增 `onClose(bool)`（覆盖保存/放弃/无修改退出均走它），Esc 等同返回（有修改先弹确认）。**关于“始终在前”**：应用代码中没有任何置顶逻辑（`DesktopWindowService.setAlwaysOnTop` 从未被调用，窗口 `exStyle` 实测 `topmost=False`）；用户看到的置顶窗口是上一轮验证脚本用 `SetWindowPos(HWND_TOPMOST)` 固定的测试实例且未及时关闭，已结束进程；本轮起验证不再保留置顶测试窗口。**快捷键接通全部四个作用域**：`chordActionsFromBindings`（`hotkey_keymap.dart`）按作用域生成“和弦→动作”表；查看器（上一张/下一张、放大/缩小、适应屏幕、实际大小、旋转、信息栏开关、编辑、窗口全屏 F、Esc 关闭）、编辑器（撤销/重做/保存、按住 `\` 对比原图，松开恢复）、应用/播放仍由外壳处理，`HotkeySettingsDialog` 现已列出 应用/播放/图片查看/图片编辑/全局 五组。**release 实测**：打开 `sample_photo.png` 查看器嵌入显示（标题栏与窗口按钮可见、`topmost=False`）；`I` 隐藏/显示信息栏、`=`×2 放大到 156%、`1` 实际大小、`0` 适应屏幕、`R` 旋转、`F` 窗口全屏 1920×1080/再按还原 1280×800；`E` 进入编辑器（标题栏仍在），`Ctrl+S` 打开保存弹窗、Esc 关闭弹窗，鼠标旋转 90° 后 `Ctrl+Z` 撤销、`Ctrl+Shift+Z` 重做、按住 `\` 对比（顶栏“对比”高亮且画布显示未旋转原图）、编辑后返回弹“放弃修改？”并可放弃回查看器；`settings.json` 临时写入 `{"imageInfo":"J","zoomFit":"G"}` 后验证按旧键 `I` 无效、按新键 `J` 隐藏信息栏，说明自定义绑定真实生效（测试后已清空覆盖恢复默认）。新增 `test/core/hotkey_keymap_test.dart`（3 个单测），单测总数 211；Android debug（214.4MB）与 split release（arm64 35.4MB / armv7 32.7MB / x86_64 40.0MB，均无 INTERNET）重建通过。
- 桌面外壳暂未做：安装包实际编译验证（缺 ISCC）、设置里的全部键位项（如自动横屏/字幕样式/存储页等）；空状态“打开文件夹”已支持递归扫描（`lib/core/services/media_scanner.dart`）。
- **VideoController 必须在 `player.open()` 之前创建并挂接**：先 open 再创建 VideoController 会导致 mpv 报 `[vo/libmpv] No render context set` / `Error opening/initializing the selected video_out (--vo) device`，视频不出画且 `screenshot` 返回空。已在 `M0PlaygroundPage._openPath` 调整顺序并验证出画、截图成功（1280×720 PNG，约 284KB）。
- `libmpv_render/dxva2-egl: Failed to create EGL surface` 会出现一次，但视频仍正常出画（疑似回退路径）；硬件解码是否真正启用以及关闭硬件加速后的对比待补测（`SUONA_M0_HW=0` 开关已预留）。
- mpv 日志有 `_setProperty(osc, 1): property not found` 与 `Failed to create file cache` 两条非致命错误，待后续排查是否需要在配置中规避/静默。
- Windows libmpv/ANGLE 预编译包：`build/windows/x64/mpv-dev-*.7z`（MD5 `a832ef24…`，8.4MB）与 `ANGLE.7z`（MD5 `e866f13e…`）由 `media_kit_libs_windows_video` 的 CMake 从 GitHub 下载；网络不稳时可手动放入 `build/windows/x64/` 再配置。
- Windows 首次配置若失败会留下 `CMAKE_INSTALL_PREFIX=C:/Program Files/suona` 的 CMakeCache；重新配置前需删除 `build/windows` 或显式传 `-DCMAKE_INSTALL_PREFIX=<build>/runner/Release`。本机通过后者修复。
- Android 首次构建踩坑与处理：Gradle 分发改用腾讯镜像（`android/gradle/wrapper/gradle-wrapper.properties`），阿里云 Maven 镜像优先；Gradle 自动安装了 NDK 28.2.13676358；`media_kit_libs_android_video` 与 `sqlite3` 的预编译产物默认从 GitHub 下载会超时，已验证可经 `gh-proxy.com` 手动放入对应目录（`build/media_kit_libs_android_video/v1.1.7/*.jar`、`.dart_tool/hooks_runner/shared/sqlite3/build/download-<sha8>/libsqlite3.so`，按 MD5/SHA256 校验）；Windows 文件锁导致 Kotlin 增量缓存偶发关闭失败，已在 `android/gradle.properties` 关闭 `kotlin.incremental`；`permission_handler` 最新版要求 compileSdk 37（当前仅 36/preview 37），暂时移除，后续用自写 Kotlin 权限通道实现。首次 Android 构建约 7–10 分钟，之后应显著缩短。
- 本机未开启 Windows 开发者模式，`windows/flutter/ephemeral/.plugin_symlinks` 用 `scripts/fix_windows_plugin_junctions.ps1` 创建的目录联接（junction）替代；修改依赖后重新运行该脚本。
- 本机 VS 安装 Windows SDK 时把 VS 从 18.10 升到 18.13，导致 native assets hooks（`sqlite3`、`hotkey_manager` 依赖的 `cnativeapi`）缓存键变化并一次性重编 ~2 分钟；之后 `flutter test` 稳定 ~6–16 秒。
