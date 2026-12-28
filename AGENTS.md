# AGENTS.md — 协作习惯与工程规范

本文件记录本项目协作中踩过的坑和必须遵守的工作习惯。任何代理接手任务前先读。

## 沟通与工作方式（最高优先级）

- **先对齐需求再动手**：开工前先确认目标、交付物、文件名/输出路径、版本号和验收标准。遇到歧义先问清楚，不凭猜测直接干活。
- **先诊断，再给方案，再执行**：构建慢、编译失败、环境异常时，先查构建链路、缓存命中、配置和错误日志，先给出原因判断与方案，再动手；禁止埋头反复重跑全量构建。
- **阶段汇报，不准失联**：
  - 开工前说明计划和大致耗时；
  - 阶段性节点（完成一步、失败、卡住）主动汇报；
  - 失败立刻贴关键错误和下一步，不反复试错拖时间；
  - 不允许沉默很久等用户来催。
- **诚实归因**：没有证据不要乱猜原因（例如无依据归咎 Defender / 系统 / 网络）。任何结论必须有日志、配置或实测数据支撑；错了直接承认并纠正，不找借口。
- **结果导向**：不要只说“应该可以”，要用实测数据证明。做完给明确结论：产物在哪里、大小/版本/测试结果是什么。

## 构建与性能优化

- 改动前先判断是否增量：只改 Dart 时不应触发原生 C++ / 插件全量重编。
- **保护原生依赖缓存**：Dart native-assets hook（如 `cnativeapi`）会把环境变量计入依赖哈希，也可能因 `pubspec.yaml` 变更重新校验。
  - 不要在不同次构建之间随意增删代理环境变量或切换工具链；
  - 一旦失效会全量串行编译上百个 C++ 文件（Windows/Android 可达数分钟）；
  - 发现异常全量重编时，先检查 `.dart_tool/hooks_runner/` 的缓存和 `output.json`，不要反复重启构建。
- 保持 `android/gradle.properties` 的并行/缓存配置有效：`org.gradle.workers.max=12`、`org.gradle.caching=true`。
- 构建优化要实测验证：给出优化前后的实际耗时对比（如 Android/Windows 增量耗时）及是否复用原生缓存的证据。
- 不要自动下载/安装 SDK 组件。本机已安装的 Android SDK 版本要复用（NDK `30.0.16248370`、platforms `android-36` / `android-37.0`），保持 `android/local.properties` 的 `cmake.dir` 指向本机已有 CMake（VS Build Tools 自带即可），不通过 Gradle 自动下载。

## 发布与版本升级 Check List

用户要求升版本（例如 `0.1.0+1` → `0.1.1+2`）时，一次性完成以下所有点，不要漏：

1. `pubspec.yaml`：`version: X.Y.Z+N`（`N` 递增，作为 Android `versionCode`）。
2. 界面写死的版本号与对应测试：
   - `lib/features/mobile/mobile_settings_page.dart`
   - `lib/features/settings/desktop_settings_dialog.dart`
   - `test/features/desktop_settings_dialog_test.dart`
3. `packaging/windows/suona.iss`：更新 `MyAppVersion`（决定 `Suona-Setup-X.Y.Z-x64.exe` 文件名和安装包版本信息）。
4. `README.md`、相关 `docs/` 中的版本号、安装包名和输出路径同步更新。
5. 产物命名必须带版本号，并放到约定位置：
   - Android：`dist\android\Suona-X.Y.Z-arm64-v8a.apk`
   - Windows：`dist\windows\Suona-Setup-X.Y.Z-x64.exe`
6. 验证：
   - `flutter test --no-pub` 全量通过；
   - Android 用 `aapt2 dump badging` 校验 `versionName` / `versionCode`，并 `adb install -r` 到手机确认覆盖升级成功；
   - Windows 用 `ISCC.exe packaging\windows\suona.iss` 生成安装包，校验产物存在、文件名和版本信息（FileVersion/ProductVersion）；
   - 给出最终产物路径、大小、版本和验证结果。

## 本机环境提示（如适用）

- Flutter 不在默认 PATH：`D:\work\flutter\bin\flutter.bat`。
- 本机 Android SDK 已有 NDK `30.0.16248370`、platforms `android-36` / `android-37.0`；不要触发 Gradle/SDK 自动下载（用户级 `~/.gradle/gradle.properties` 已设 `android.builder.sdkDownload=false`）。
- 构建本地代码不需要代理；不要给构建命令附加 `HTTP_PROXY` 等环境变量（前面已因此导致 native-assets hook 缓存失效）。
- Inno Setup 6 位于 `C:\Program Files (x86)\Inno Setup 6\ISCC.exe`。
