# DroidBox

**简体中文** | [English](README.en.md)

轻量级 macOS 原生 Android 模拟器与真机管理工具（基于 SwiftUI 构建），无需安装庞大的 Android Studio 即可完成环境初始化、系统镜像管理、模拟器启停与日常 ADB 调试。

## 界面预览

<table>
  <tr>
    <td width="72%"><img src="docs/screenshots/emulators.png" alt="DroidBox 主界面" /></td>
    <td width="28%"><img src="docs/screenshots/emulator_device.png" alt="Android 模拟器运行中" /></td>
  </tr>
  <tr>
    <td align="center">DroidBox 主界面（模拟器列表与快捷遥控条）</td>
    <td align="center">已启动的 Android 模拟器（API 36）</td>
  </tr>
</table>

## 快速安装（推荐）

- **系统要求**：macOS 26+（提供 Apple Silicon 与 Intel 通用安装包）。

### Homebrew Cask（免 Gatekeeper 拦截弹窗）
```zsh
brew tap aressunshine/droidbox https://github.com/aressunshine/DroidBox
brew install --cask droidbox
```

升级到最新版本：
```zsh
brew upgrade --cask droidbox
```

### 直接下载 DMG
前往 [GitHub Releases](https://github.com/aressunshine/DroidBox/releases) 下载 `DroidBox.dmg`，拖入「应用程序」后如遇系统安全拦截，执行一次：
```zsh
xattr -cr /Applications/DroidBox.app
```

## 功能清单

### 1. 环境隔离、网络加速与磁盘瘦身
- **零污染环境隔离**：默认将 `cmdline-tools`、系统镜像、AVD 与可选内置 Temurin JDK 隔离在 `~/Library/Application Support/DroidBox/`；也可切换复用本机标准目录（`~/Library/Android/sdk`）或自定义目录。
- **国内网络下载加速**：设置页内置清华 TUNA 等国内镜像源、GitHub 代理前缀与 HTTP/SOCKS 代理配置，支持下载断点续传。
- **磁盘一键瘦身**：可视化统计 SDK / AVD / JDK 占用空间，自动扫描无引用的闲置系统镜像、过期快照与残留缓存，支持一键回收空间。

### 2. 系统镜像管理
- 自动匹配当前 Mac 架构（`arm64-v8a` / `x86_64`）的原生加速镜像。
- 支持按设备形态（手机/折叠、平板、桌面、TV、手表、车机/XR）与分类（全部 / **已下载** / Google Play / Google APIs / AOSP / 其他）筛选。
- 支持实时下载进度展示、任务取消与已安装镜像一键卸载。

### 3. 模拟器生命周期与配置
- **多种启动模式**：常规启动、**`scrcpy` 启动**（无窗口后台启动并通过 `scrcpy` 投屏，关闭窗口自动停机）、冷启动（`-no-snapshot-load`）、无窗口后台启动（`-no-window`）、清除数据启动（`-wipe-data`）。
- **硬件与启动参数**：编辑 RAM、VM Heap、内部存储、SD 卡、GPU 模式、摄像头、实体键盘，以及按设备保存 HTTP 代理、DNS、静音与附加启动参数。
- **克隆、快照与访达直达**：支持一键克隆 AVD、保存/恢复/删除状态快照、清理用户数据与缓存、在访达中打开 `.avd` 目录及启动失败诊断。

### 4. 物理真机与 `scrcpy` 一键投屏
- 自动识别 USB / 无线 ADB 真机，支持输入 `IP:端口` 连接或通过配对码完成 Android 11+ 无线配对。
- 内置按需托管的 `scrcpy` 支持：真机/模拟器一键开启低延迟投屏、键鼠反控与**窗口置顶开关**，支持初始化/设置页一键安装与下载进度条展示。

### 5. 多设备并发矩阵（Device Matrix）
- 支持同时勾选多台在线模拟器与物理真机，并发执行 **APK 安装 → 自动化流水线 → 截屏 → 性能采样**。
- 自动生成**执行状态与性能横向对比表**（耗时 / 内存 / CPU / Jank 掉帧率）与**横向对比截图墙**，并支持一键导出 **HTML（含 Base64 截图）** 与 **Markdown** 测试报告。

### 6. ADB 深度调试套件与跨平台预设
- **拖拽即用**：将 `.apk` 拖入设备卡片自动安装（遇降级或签名冲突自动弹窗引导），拖入其他文件自动推送至 `/sdcard/Download/`。
- **带壳水印截屏 & 语言直达**：支持生成带深色手机外壳与设备参数水印（型号/系统版本/分辨率/前台 Activity）的截图，并提供「语言设置」一键跳转按钮。
- **多形态设备专属控制**：支持折叠屏姿态切换（展开 / 半折 / 闭合 / 恢复默认）、Wear OS 表冠滚动与侧键、TV/车机方向键与遥控器按键。
- **跨平台快捷预设（React Native / Flutter）**：内置 React Native Metro `8081` 端口转发开关与 Dev Menu 快捷键，以及 Flutter / KMP 环境自检与一键静默 `sdkmanager --licenses` 协议修复。
- **调试面板全套工具**：涵盖应用管理、文件浏览器、实时 Logcat（正则/包名过滤、JSON 格式化、Crash 折叠）、性能监控（CPU / 内存 / 帧率时序图）、UI 布局 Inspector、自动化流水线（支持**自然语言 AI 生成步骤**）、抓包隧道与 CA 证书向导及 GPS 虚拟定位。

### 7. AI 崩溃诊断与流水线编排（BYOK）
- 支持 OpenAI 兼容接口（OpenAI / DeepSeek / Gemini / 通义千问 / Claude / 本地 Ollama），下拉选择模型自动联动 Endpoint，也支持自定义模型 ID 与中转地址。
- API Key 加密保存在 macOS 钥匙串（Keychain），可在模拟器启动失败或 Logcat 捕获 Crash 时一键生成根因分析，也支持用**自然语言直接生成 `AutomationWorkflow` 自动化步骤**。

### 8. 效率与协作
- **菜单栏常驻 & 命令面板**：顶部菜单栏快捷启停与截屏，支持 `⌘K` 全局命令面板，退出主窗口后可保持模拟器后台运行。
- **`.droidbox` 团队环境包**：一键导入/导出设备配置与自动化流水线，支持导出前自动脱敏内网代理与敏感信息。
- **外观与语言**：支持浅色 / 深色 / 跟随系统，以及中文 / 英文 / 跟随系统切换。

## 使用说明

1. **首次初始化环境**
   - 打开 DroidBox 后，如未检测到 Android SDK，点击顶部引导条或左下角状态卡片进入初始化引导，选择「独立专属目录」或已有 SDK 目录，点击开始即可自动下载并配置运行环境。
   - 如处于国内网络环境，可先在「设置 → 网络加速与代理」中选择国内镜像源或填写本地代理地址。
2. **下载镜像与创建模拟器**
   - 在左侧「系统镜像」中按形态或类型筛选并下载所需镜像；下载完成后点击右上角 `+` 号选择设备模板、API 与硬件参数创建模拟器。
3. **连接真机与日常调试**
   - 通过 USB 连接真机并开启「USB 调试」，或在模拟器列表页点击「无线连接」输入地址/配对码即可接入。
   - 直接把 `.apk` 拖到任意在线设备卡片上即可安装；点击设备卡片的「调试」按钮可打开 Logcat、性能监控、UI Inspector、文件浏览与自动化流水线面板；真机卡片支持点击「投屏」一键启动 `scrcpy`。
4. **多设备并发测试**
   - 切换到左侧「设备矩阵」，勾选多台在线设备，按需选择 APK、已保存的自动化流水线与性能采样包名，点击「开始并发测试」即可生成横向性能对比与截图墙。
5. **配置 AI 崩溃诊断**
   - 在「设置 → AI 崩溃诊断 (BYOK)」中选择模型（自动填充对应服务商 Endpoint，也可手动修改为自定义模型或代理地址）并填入 API Key；之后在模拟器启动报错或 Logcat 出现崩溃日志时点击「AI 诊断」即可查看分析结果。

## 开发与构建

- 系统要求：macOS 26+、Swift 5.10+

```bash
# 调试构建与运行
swift build
swift run

# 运行单元测试
swift test

# 打包为 Universal (arm64 + x86_64) DroidBox.app / DroidBox.dmg
./scripts/build_app.sh
./scripts/build_app.sh --dmg

# 仅构建本机单架构（更快）
./scripts/build_app.sh --native
```

## 分发与安装

- **GitHub Releases 自动构建**：推送 `v*` 标签（如 `git tag v1.0.0 && git push origin v1.0.0`）后，[release.yml](.github/workflows/release.yml) 会自动运行测试并生成通用架构的 `DroidBox.dmg` 与 `.sha256` 校验文件。
- **Homebrew Cask**：[Casks/droidbox.rb](Casks/droidbox.rb) 提供了 Cask 模板，发布首个 Release 后填入对应的 `version` 与 `sha256` 即可通过 Homebrew Tap 分发。
- **未公证安装包说明**：若使用默认的 ad-hoc 签名分发，首次打开被 Gatekeeper 拦截时可执行 `xattr -cr /Applications/DroidBox.app` 或在「系统设置 → 隐私与安全性」中点击“仍要打开”。

## URL Scheme 外部联动

支持通过 `droidbox://` 从终端、Raycast 或构建脚本直接控制设备：

```zsh
open "droidbox://start?avd=medium_phone_API_35&option=cold"
open "droidbox://stop?avd=medium_phone_API_35"
open "droidbox://install?path=/path/to/app.apk"
open "droidbox://connect?host=192.168.1.20:5555"
```

## 本地 MCP Server（AI Agent 联动）

安装包内置了 stdio MCP Server（`/Applications/DroidBox.app/Contents/MacOS/droidbox-mcp`），可直接接入 Antigravity / Cursor / Claude Code，提供 `list_devices`、`start_avd`、`stop_avd`、`install_apk`、`take_screenshot`、`capture_ui_tree`、`tap`、`input_text`、`read_logcat` 工具：

```json
{
  "mcpServers": {
    "droidbox": {
      "command": "/Applications/DroidBox.app/Contents/MacOS/droidbox-mcp"
    }
  }
}
```

## English Summary

**DroidBox** is a lightweight native macOS SwiftUI manager for Android emulators and physical ADB devices—no Android Studio required.

- **Isolated SDK & JDK**: Keeps `cmdline-tools`, system images, AVDs, and optional Temurin JDK isolated under `~/Library/Application Support/DroidBox/` (or reuse an existing/custom SDK).
- **Emulator & Physical Device Management**: Create, clone, edit hardware/launch configs, manage snapshots, pair/connect wireless ADB devices, and batch-install APKs.
- **Built-in ADB Debug Suite**: File browser, app manager (version, clear data, force-stop, export APK, uninstall), live Logcat, screen recording, screenshots, bugreport export, scene presets, and dynamic HTTP proxy.
- **Themes & Languages**: Supports Light / Dark / System appearance and Chinese / English / System language switching.
- **Requirements**: macOS 26+ (Universal binary for Apple Silicon & Intel).

## 项目结构

```text
Sources/
├── DroidBox/
│   ├── DroidBoxApp.swift            # 应用入口与菜单栏 Scene
│   ├── Models/Models.swift          # 核心数据模型与枚举
│   ├── Services/                    # CLIRunner、EnvironmentManager、DroidBoxStore 模块、AIDiagnosticsService 等
│   └── Views/                       # SwiftUI 主视图、设备矩阵、调试面板与设置页
└── DroidBoxMCP/                     # 本地 stdio MCP Server (droidbox-mcp)
Tests/DroidBoxTests/                 # 单元测试
scripts/build_app.sh                 # .app / .dmg 打包脚本
```
