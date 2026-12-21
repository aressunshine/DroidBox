# DroidBox

[简体中文](README.md) | **English**

A lightweight native macOS SwiftUI manager for Android emulators and physical ADB devices—complete environment setup, system image management, emulator lifecycle control, and daily ADB debugging without installing Android Studio.

## Screenshots

<table>
  <tr>
    <td width="72%"><img src="docs/screenshots/emulators.png" alt="DroidBox Main Window" /></td>
    <td width="28%"><img src="docs/screenshots/emulator_device.png" alt="Running Android Emulator" /></td>
  </tr>
  <tr>
    <td align="center">DroidBox Main Window (Emulators & Remote Bar)</td>
    <td align="center">Running Android Emulator (API 36)</td>
  </tr>
</table>

## Quick Install (Recommended)

- **Requirements**: macOS 26+ (Universal binary for Apple Silicon & Intel).

### Homebrew Cask (No Gatekeeper Quarantine Prompt)
```zsh
brew tap aressunshine/droidbox https://github.com/aressunshine/DroidBox
brew install --cask droidbox
```

Upgrade to the latest version:
```zsh
brew upgrade --cask droidbox
```

### Direct DMG Download
Download `DroidBox.dmg` from [GitHub Releases](https://github.com/aressunshine/DroidBox/releases), drag it to **Applications**, and if macOS Gatekeeper blocks first launch, run once:
```zsh
xattr -cr /Applications/DroidBox.app
```

## Features

### 1. Isolated Environment, Download Acceleration & Disk Cleanup
- **Zero-Pollution Isolation**: Stores `cmdline-tools`, system images, AVDs, and optional Temurin JDK under `~/Library/Application Support/DroidBox/` by default; supports switching to `~/Library/Android/sdk` or a custom directory.
- **Download Acceleration & Resume**: Built-in mirror presets (such as TUNA), GitHub proxy prefix, HTTP/SOCKS proxy support, and resumable `.part` downloads with real-time progress bars.
- **One-Click Disk Cleanup**: Visualizes SDK / AVD / JDK disk usage and scans for unused system images, stale snapshots, and temporary caches to reclaim space.

### 2. System Image Management
- Auto-matches native accelerated images for your Mac architecture (`arm64-v8a` / `x86_64`).
- Filters by form factor (Phone/Foldable, Tablet, Desktop, TV, Wear OS, Auto/XR) and category (All / **Downloaded** / Google Play / Google APIs / AOSP / Other).
- Real-time download progress bar, cancellation, and one-click uninstall.

### 3. Emulator Lifecycle & Configuration
- **Multiple Launch Modes**: Normal, **Start with `scrcpy`** (boots headless and displays via `scrcpy`, automatically stopping the emulator when the window closes), Cold Boot (`-no-snapshot-load`), Headless (`-no-window`), and Wipe Data (`-wipe-data`).
- **Hardware & Launch Config**: Edit RAM, VM Heap, internal storage, SD card, GPU mode, cameras, hardware keyboard, and per-device HTTP proxy, DNS, mute, and extra arguments.
- **Clone, Snapshots & Finder Access**: Clone AVDs, manage snapshots, wipe user data/cache, reveal `.avd` folders in Finder, and diagnose launch failures.

### 4. Physical Devices & Managed `scrcpy` Mirroring
- Auto-detects USB and wireless ADB devices, with `IP:port` connect and Android 11+ wireless pairing code support.
- Managed `scrcpy` integration with one-click low-latency mirroring, **Always-on-Top (`pin`)** toggle, and real-time download progress bars in Onboarding and Settings.

### 5. Multi-Device Matrix (Concurrent Testing)
- Select multiple online emulators and physical devices to concurrently run **APK Install → Automation Workflow → Screenshot → Performance Sampling**.
- Generates a side-by-side **Execution Status & Metrics Comparison** (duration, memory, CPU, Jank%) and **Screenshot Wall**, with one-click export to **HTML (with embedded screenshots)** or **Markdown**.

### 6. ADB Debug Suite & Cross-Platform Presets
- **Drag & Drop**: Drop `.apk` files onto any online device card to install (with downgrade/signature-conflict prompts), or drop other files to push to `/sdcard/Download/`.
- **Framed Watermark Screenshots & Language Shortcut**: Capture screenshots framed in a dark device shell with metadata watermarks (model, Android version, resolution, foreground activity), plus a one-click **Language Settings** shortcut.
- **Form-Factor Controls**: Dedicated controls for Foldable postures (Opened / Half-Opened / Closed / Reset via `cmd device_state`), Wear OS rotary crown scroll & side button, and TV/Auto D-pad keys.
- **Cross-Platform Presets (React Native / Flutter)**: Built-in React Native Metro `tcp:8081` reverse-port toggle & Dev Menu trigger, plus Flutter/KMP environment check and silent `sdkmanager --licenses` repair.
- **Full Debug Suite**: App manager (version, clear data, force-stop, export APK, uninstall), file browser, live Logcat (regex/package filter, JSON pretty-print, Crash folding), performance charts, UI Hierarchy Inspector, Automation Workflows (with **AI natural-language generation**), traffic capture tunnel & CA cert guide, and GPS mock location.

### 7. AI Crash Diagnostics & Workflow Authoring (BYOK)
- Supports OpenAI-compatible APIs (OpenAI / DeepSeek / Gemini / Qwen / Claude / local Ollama) with a model picker that auto-fills provider endpoints, plus custom model IDs and relay URLs.
- API Keys are stored securely in macOS Keychain. Analyzes emulator launch failures or Logcat crashes, and generates `AutomationWorkflow` steps from natural language.

### 8. Productivity & Collaboration
- **Menu Bar App & Command Palette**: Quick start/stop and screenshot controls from the menu bar, `⌘K` Command Palette, and keep-alive emulators when closing the main window.
- **`.droidbox` Team Bundles**: Export and import device configs and workflows with optional sensitive-data sanitization.
- **Appearance & Language**: Light / Dark / System appearance and Chinese / English / System language switching.

## Usage Guide

1. **Initial Setup**: Launch DroidBox and follow the Onboarding sheet to initialize an isolated SDK (or attach an existing SDK). Configure mirrors or proxies in **Settings → Network Acceleration & Proxy** if needed.
2. **Download Images & Create Emulators**: Filter and download a system image in **System Images**, then click `+` in the toolbar to create an AVD.
3. **Connect Devices & Debug**: Plug in a USB device or use **Wireless Connect**. Drop `.apk` files onto device cards to install, click **Debug** for Logcat/Performance/Inspector/Workflows/Cross-platform presets, or click **Mirror** / **Start with `scrcpy`** for low-latency control.
4. **Concurrent Matrix Testing**: Open **Device Matrix**, select multiple online devices, optionally pick an APK, workflow, and app package name, then click **Run Matrix** and export an HTML or Markdown report.
5. **AI Diagnostics & Workflow Generation**: Configure your model and API Key in **Settings → AI Crash Diagnostics (BYOK)** to analyze crashes or generate automation workflow steps from plain text.

## Development & Build

- Requirements: macOS 26+, Swift 5.10+

```bash
# Debug build & run
swift build
swift run

# Run unit tests
swift test

# Package Universal (arm64 + x86_64) DroidBox.app / DroidBox.dmg
./scripts/build_app.sh
./scripts/build_app.sh --dmg

# Native architecture only (faster)
./scripts/build_app.sh --native
```

## URL Scheme

Control devices from terminal scripts, Raycast, or CI hooks via `droidbox://`:

```zsh
open "droidbox://start?avd=medium_phone_API_36&option=scrcpy"
open "droidbox://stop?avd=medium_phone_API_36"
open "droidbox://install?path=/path/to/app.apk"
open "droidbox://connect?host=192.168.1.20:5555"
```

## Local MCP Server (AI Agent Integration)

DroidBox bundles a stdio MCP server (`/Applications/DroidBox.app/Contents/MacOS/droidbox-mcp`) for Antigravity, Cursor, or Claude Code (`list_devices`, `start_avd`, `stop_avd`, `install_apk`, `take_screenshot`, `capture_ui_tree`, `tap`, `input_text`, `read_logcat`):

```json
{
  "mcpServers": {
    "droidbox": {
      "command": "/Applications/DroidBox.app/Contents/MacOS/droidbox-mcp"
    }
  }
}
```

## Project Structure

```text
Sources/
├── DroidBox/
│   ├── DroidBoxApp.swift            # App entry & menu bar scene
│   ├── Models/Models.swift          # Core models & enums
│   ├── Services/                    # CLIRunner, EnvironmentManager, DroidBoxStore extensions, AIDiagnosticsService, ScreenshotComposer
│   └── Views/                       # SwiftUI views, Device Matrix, Debug Sheet & Settings
└── DroidBoxMCP/                     # Local stdio MCP Server (droidbox-mcp)
Tests/DroidBoxTests/                 # Unit tests
scripts/build_app.sh                 # .app / .dmg packaging script
```
