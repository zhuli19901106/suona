<p align="center">
  <img src="assets/branding/suona_icon_1024.png" width="220" alt="Suona" />
</p>

<h1 align="center">Suona</h1>

<p align="center">
  <strong>视频、音乐、图片，一个应用从容处理。</strong><br />
  为 Windows 与 Android 打造的本地多媒体播放器
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-2BD483?style=flat-square" alt="Windows" />
  <img src="https://img.shields.io/badge/Android-arm64--v8a-2BD483?style=flat-square" alt="Android" />
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/version-0.1.1-151A18?style=flat-square" alt="Version" />
</p>

---

Suona 是一款本地多媒体播放器：既能播放视频和音乐，也能浏览照片、完成裁剪与调色。Windows 与 Android 共用同一套体验，媒体直接从本机打开，播放记录与设置保存在本地。

名称取自意大利语 *suonare*（演奏），也对应中文“唢呐”的拼音。

## 为什么选择 Suona

- 🎬 **一个应用，覆盖三种媒体**  
  视频、音频、图片都能直接打开和浏览，不必在多个工具之间来回切换。

- ⚡ **为日常使用打磨的播放体验**  
  播放队列、五种播放模式、倍速、字幕与音轨切换、画面调节、截图、历史续播，常用功能触手可及。

- 🖼️ **图片查看与轻量编辑**  
  流畅的缩放与平移、旋转、适应屏幕和实际大小；需要时还能裁剪、翻转、调整亮度 / 对比度 / 饱和度 / 色温，或套用预设滤镜。

- 🎞️ **幻灯片放映**  
  支持 1–10 秒停留时间和淡入淡出切换。桌面端按 `F5` 开始、`Esc` 停止；手机端单击画面即可停止并停留在当前图片。

- 🗂️ **播放列表与媒体库**  
  桌面端提供队列、历史、播放列表和 M3U8 导入导出；手机端按目录整理本地媒体，支持搜索与增量分页。

- 🪟 **桌面级细节**  
  沉浸式全屏、系统托盘、关闭到托盘、全局快捷键、拖放打开、单实例运行与文件关联。

- 🎧 **移动端后台播放**  
  通知栏与锁屏控制，切到后台继续播放；音频、视频、图片统一管理。

- 🎨 **统一的品牌与主题**  
  深色 / 浅色双主题、翡翠绿强调色，以及贯穿两端的一致交互。

## 安装

当前版本：**0.1.1**

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| Windows 10/11 x64 | `Suona-Setup-0.1.1-x64.exe` | 运行安装向导，可选创建桌面快捷方式 |
| Android / HarmonyOS | `Suona-0.1.1-arm64-v8a.apk` | 适用于大多数现代手机，推荐安装 |

安装包生成位置：

- Windows：`dist\windows\Suona-Setup-0.1.1-x64.exe`
- Android：`dist\android\Suona-0.1.1-arm64-v8a.apk`

> 其他 Android 架构可用 `flutter build apk --release --split-per-abi` 生成 `app-armeabi-v7a-release.apk`（32 位设备）或 `app-x86_64-release.apk`（模拟器 / x86_64 设备），再按同样方式重命名为 `Suona-0.1.1-<架构>.apk`。

## 平台支持

| 平台 | 版本 | 亮点 |
| --- | --- | --- |
| Windows | 10 / 11 x64 | 原生窗口、系统托盘、全局快捷键、拖放、文件关联、安装包 |
| Android | arm64-v8a 为主 | MediaStore 媒体库、SAF 打开方式、后台音频、通知栏控制、缩略图懒加载 |

## 文档

- [文档索引](docs/README.md)
- [产品定位](docs/00-product.md)
- [架构设计](docs/02-architecture.md)
- [设计系统](docs/03-design-system.md)

## 技术栈

Flutter · Dart · media_kit（libmpv / FFmpeg）· audio_service · drift（SQLite）· Inno Setup

<details>
<summary><b>从源码构建</b></summary>

### 环境要求

- Flutter 3.50+ / Dart 3.14+
- Windows：Visual Studio（使用 C++ 的桌面开发工作负载）
- Android：Android SDK、JDK 17
- 安装包：Inno Setup 6

```powershell
flutter pub get
flutter test
```

### Windows

```powershell
flutter build windows --release
```

可执行文件输出到 `build\windows\x64\runner\Release\suona.exe`。

生成安装包：

```powershell
ISCC.exe packaging\windows\suona.iss
```

### Android

```powershell
flutter build apk --release --target-platform android-arm64
New-Item -ItemType Directory -Force dist\android | Out-Null
Copy-Item build\app\outputs\flutter-apk\app-release.apk dist\android\Suona-0.1.1-arm64-v8a.apk
```

| APK | 适用设备 |
| --- | --- |
| `dist\android\Suona-0.1.1-arm64-v8a.apk` | 现代 Android / HarmonyOS 手机（推荐） |

如需其他架构，可用 `flutter build apk --release --split-per-abi` 生成 `app-armeabi-v7a-release.apk`、`app-x86_64-release.apk`，再重命名为带版本号的 `Suona-0.1.1-<架构>.apk`。

### 项目结构

```text
lib/
  app/        应用入口、主题与路由
  core/       数据模型、媒体分类与通用工具
  data/       SQLite 数据库与设置存储
  playback/   播放服务、队列控制与播放后端
  platform/   Windows / Android 平台桥接
  features/   桌面外壳、移动界面、播放器、图片、播放列表、历史、设置
windows/      Windows runner 与原生窗口集成
android/      Android 工程与 MediaStore / SAF 桥接
packaging/    Windows 安装脚本
docs/         产品、架构、设计与模块文档
test/         单元与界面测试
```

</details>
