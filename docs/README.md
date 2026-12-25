# Suona 文档

Suona 是一个个人自用的本地媒体播放器：看视频、听音频、看图并做基础修图，Windows 与 Android 共用一套 Flutter 代码。

## 阅读顺序

1. [00-product.md](00-product.md) — 产品是什么、为谁做、做到什么程度
2. [01-requirements.md](01-requirements.md) — 需要哪些能力、优先级与跨端差异
3. [02-architecture.md](02-architecture.md) — 怎么搭、用什么技术、为什么
4. [03-design-system.md](03-design-system.md) — 长什么样、桌面和移动如何共享设计
5. [04-roadmap-quality.md](04-roadmap-quality.md) — 分几步做、怎么测、怎么打包
6. `modules/*.md` — 各模块的技术需求与技术设计（下文索引）

## 模块索引

| 模块 | 文档 | 负责内容 |
| --- | --- | --- |
| 应用外壳 | [modules/01-app-shell.md](modules/01-app-shell.md) | 窗口、标题栏、菜单、侧栏、底栏、抽屉、迷你播放条、路由 |
| 媒体库 | [modules/02-media-library.md](modules/02-media-library.md) | 文件打开、目录浏览、扫描索引、搜索、元数据、缩略图 |
| 播放核心 | [modules/03-playback-core.md](modules/03-playback-core.md) | libmpv 封装、队列、播放模式、续播、错误恢复、后台服务 |
| 音频播放 | [modules/04-audio-player.md](modules/04-audio-player.md) | 音频页、歌词、通知卡片、锁屏、音频焦点 |
| 视频播放 | [modules/05-video-player.md](modules/05-video-player.md) | 视频页、手势、画面调整、音轨字幕、截图 |
| 图片查看 | [modules/06-image-viewer.md](modules/06-image-viewer.md) | 缩放、平移、旋转、动图、信息面板 |
| 图片编辑 | [modules/07-image-editor.md](modules/07-image-editor.md) | 裁剪、翻转、调色、滤镜、撤销重做、导出 |
| 播放列表与历史 | [modules/08-playlists-history.md](modules/08-playlists-history.md) | 命名列表、队列保存、导入导出、历史记录、失效清理 |
| 设置与快捷键 | [modules/09-settings-shortcuts.md](modules/09-settings-shortcuts.md) | 设置项全集、默认值、快捷键表、设置存储 |
| 平台集成 | [modules/10-platform-integration.md](modules/10-platform-integration.md) | Windows/Android 原生能力、权限、生命周期、日志 |

## 文档约定

- 优先级：**P0** = v0.1 必须；**P1** = v0.2 应做；**P2** = 远期/候选；**不做** = 明确排除。
- 平台代号：**Win** = Windows 10/11 x64；**And** = Android（minSdk 24）；**双端** = 两者都有；若仅一端会特别标注。
- 模块文档统一分两大部分：**一、技术需求**（用户故事、功能编号 FR-xxx、验收标准）与 **二、技术设计**（职责、接口、流程、数据、边界与测试点）。
- 所有包版本以 M0 集成时实际验证并锁定的版本为准，本文档只写主版本与选型理由。
