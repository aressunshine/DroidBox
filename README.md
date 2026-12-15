# DroidBox

轻量级 macOS 原生 Android 模拟器与真机管理工具（基于 SwiftUI 构建），无需安装庞大的 Android Studio 即可完成环境初始化、系统镜像管理、模拟器启停与日常 ADB 调试。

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

## 核心特性

### 1. 零污染环境隔离
- **独立专属目录**（默认）：将 `cmdline-tools`、系统镜像、AVD 与可选内置 Temurin JDK 隔离在 `~/Library/Application Support/DroidBox/`，不污染系统其他开发环境。
- **灵活切换**：支持复用本机标准目录（`~/Library/Android/sdk`）或自定义本地 SDK 目录。
- **空间可视化**：设置页实时统计 SDK、AVD 与 JDK 各自占用的磁盘空间，并支持一键检查更新 SDK 工具。

### 2. 系统镜像管理
- 自动匹配当前 Mac 架构（`arm64-v8a` / `x86_64`）的原生加速镜像。
- 支持按设备形态（手机/折叠、平板、桌面、TV、手表、车机/XR）与类型（Google Play / Google APIs / AOSP）筛选。
- 支持在线下载进度显示、任务取消与已安装镜像一键卸载。

### 3. 模拟器生命周期与配置
- **多种启动模式**：常规启动、冷启动（`-no-snapshot-load`）、无窗口后台启动（`-no-window`）、清除数据启动（`-wipe-data`）。
- **硬件与启动参数编辑**：支持修改 RAM、VM Heap、内部存储、SD 卡、GPU 模式、摄像头、实体键盘，以及按设备保存 HTTP 代理、DNS、静音与附加启动参数。
- **克隆、快照与诊断**：支持一键克隆 AVD、保存/恢复/删除状态快照、清理用户数据与缓存，以及启动失败自动诊断提示。

### 4. 运行中设备 ADB 调试与菜单栏快捷控制
- **拖拽即用**：将 `.apk` 拖入设备卡片自动安装，拖入其他文件自动推送至 `/sdcard/Download/`。
- **ADB 调试面板**：内置 Deep Link 拉起、录屏/截屏保存至桌面、常用系统按键、第三方应用管理（强行停止/清除数据/卸载）及实时 Logcat 查看器。
- **菜单栏常驻**：顶部菜单栏快捷启停设备、截屏与安装 APK，支持退出主窗口后保持模拟器运行。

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
Sources/DroidBox/
├── DroidBoxApp.swift            # 应用入口与菜单栏 Scene
├── Models/Models.swift          # 核心数据模型与枚举
├── Services/
│   ├── CLIRunner.swift          # 异步/可取消子进程执行器
│   ├── EnvironmentManager.swift # SDK / JDK 路径、下载与空间统计
│   └── DroidBoxStore.swift      # 全局状态管理与 ADB / AVD 调度
└── Views/                       # SwiftUI 视图与弹窗面板
Tests/DroidBoxTests/             # 单元测试
scripts/build_app.sh             # .app / .dmg 打包脚本
```
