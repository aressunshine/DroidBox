import SwiftUI

struct CommandPaletteSheet: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var selectedSerial: String = ""
    @FocusState private var isSearchFocused: Bool

    private struct PaletteCommand: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let keywords: String
        let requiresDevice: Bool
        let action: (ADBTarget?) -> Void
    }

    private var activeTarget: ADBTarget? {
        if let match = store.allConnectedTargets.first(where: { $0.serial == selectedSerial }) {
            return match
        }
        return store.allConnectedTargets.first
    }

    private var commands: [PaletteCommand] {
        let lang = store.appLanguage
        return [
            PaletteCommand(
                id: "screenshot",
                title: L10n.pick("截屏到桌面", "Take Screenshot to Desktop", language: lang),
                subtitle: L10n.pick("对当前选中设备截屏", "Capture screenshot of selected device", language: lang),
                icon: "camera",
                keywords: "screenshot screencap 截屏 截图",
                requiresDevice: true
            ) { target in
                guard let target else { return }
                Task { await store.takeScreenshot(of: target) }
            },
            PaletteCommand(
                id: "record",
                title: L10n.pick("开始 / 停止录屏", "Toggle Screen Recording", language: lang),
                subtitle: L10n.pick("录制屏幕视频并导出 MP4 到桌面", "Record screen and save MP4 to Desktop", language: lang),
                icon: "record.circle",
                keywords: "record video 录屏 视频",
                requiresDevice: true
            ) { target in
                guard let target else { return }
                Task { await store.toggleScreenRecord(for: target) }
            },
            PaletteCommand(
                id: "dark_on",
                title: L10n.pick("开启设备深色模式", "Enable Device Dark Mode", language: lang),
                subtitle: "adb shell cmd uimode night yes",
                icon: "moon.fill",
                keywords: "dark night mode 深色 夜间",
                requiresDevice: true
            ) { target in
                guard let target else { return }
                Task { _ = await store.runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", "yes"]) }
            },
            PaletteCommand(
                id: "dark_off",
                title: L10n.pick("关闭设备深色模式", "Disable Device Dark Mode", language: lang),
                subtitle: "adb shell cmd uimode night no",
                icon: "sun.max.fill",
                keywords: "light day mode 浅色 白天",
                requiresDevice: true
            ) { target in
                guard let target else { return }
                Task { _ = await store.runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", "no"]) }
            },
            PaletteCommand(
                id: "clear_proxy",
                title: L10n.pick("清除设备全局 HTTP 代理", "Clear Device Global HTTP Proxy", language: lang),
                subtitle: "settings put global http_proxy :0",
                icon: "network.slash",
                keywords: "proxy clear 代理 抓包 清除",
                requiresDevice: true
            ) { target in
                guard let target else { return }
                Task { await store.clearDynamicHTTPProxy(on: target) }
            },
            PaletteCommand(
                id: "batch_dark",
                title: L10n.pick("全部在线设备切换深色模式", "Dark Mode on All Connected Devices", language: lang),
                subtitle: L10n.pick("多设备 UI 回归对比", "Multi-device UI regression", language: lang),
                icon: "moon.stars",
                keywords: "batch dark 批量 深色",
                requiresDevice: true
            ) { _ in
                Task { await store.batchSetDarkMode(true) }
            },
            PaletteCommand(
                id: "batch_screenshot",
                title: L10n.pick("全部在线设备批量截屏", "Batch Screenshot All Devices", language: lang),
                subtitle: L10n.pick("保存所有在线设备画面到桌面", "Save screenshots from all devices", language: lang),
                icon: "photo.stack",
                keywords: "batch screenshot 批量 截屏",
                requiresDevice: true
            ) { _ in
                Task { await store.batchTakeScreenshots() }
            },
            PaletteCommand(
                id: "restart_adb",
                title: L10n.pick("重启 ADB 服务", "Restart ADB Server", language: lang),
                subtitle: "adb kill-server && adb start-server",
                icon: "arrow.trianglehead.2.counterclockwise",
                keywords: "adb restart kill 重启 修复",
                requiresDevice: false
            ) { _ in
                Task { await store.restartADBServer() }
            },
            PaletteCommand(
                id: "new_avd",
                title: L10n.pick("新建模拟器", "New Emulator", language: lang),
                subtitle: L10n.pick("打开创建模拟器向导", "Open New Emulator wizard", language: lang),
                icon: "plus.circle",
                keywords: "new create avd emulator 新建 创建 模拟器",
                requiresDevice: false
            ) { _ in
                store.showNewAVDSheet = true
            },
            PaletteCommand(
                id: "toggle_logs",
                title: L10n.pick("展开 / 收起 CLI 日志抽屉", "Toggle CLI Console Drawer", language: lang),
                subtitle: L10n.pick("查看底层命令执行日志", "Inspect underlying CLI logs", language: lang),
                icon: "terminal",
                keywords: "log console terminal 日志 终端",
                requiresDevice: false
            ) { _ in
                withAnimation(.snappy) {
                    store.showConsoleDrawer.toggle()
                }
            },
            PaletteCommand(
                id: "refresh",
                title: L10n.pick("刷新设备与环境状态", "Refresh Devices & Environment", language: lang),
                subtitle: L10n.pick("重新扫描 AVD、真机与镜像", "Rescan AVDs, physical devices, and images", language: lang),
                icon: "arrow.clockwise",
                keywords: "refresh reload 刷新",
                requiresDevice: false
            ) { _ in
                store.refreshAll(userInitiated: true)
            }
        ]
    }

    private var filteredCommands: [PaletteCommand] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let available = commands.filter { !$0.requiresDevice || activeTarget != nil }
        guard !q.isEmpty else { return available }
        return available.filter {
            $0.title.lowercased().contains(q) ||
            $0.subtitle.lowercased().contains(q) ||
            $0.keywords.lowercased().contains(q)
        }
    }

    var body: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.pick("输入命令或关键词（如：截屏、深色、代理、重启）...", "Type a command (e.g. screenshot, dark, proxy, restart)...", language: lang), text: $query)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let first = filteredCommands.first {
                            execute(first)
                        }
                    }

                if !store.allConnectedTargets.isEmpty {
                    Picker("", selection: $selectedSerial) {
                        ForEach(store.allConnectedTargets) { target in
                            Text(target.displayName).tag(target.serial)
                        }
                    }
                    .frame(width: 150)
                }

                Button(L10n.pick("关闭", "Esc", language: lang)) {
                    dismiss()
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            List(filteredCommands) { cmd in
                Button {
                    execute(cmd)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: cmd.icon)
                            .frame(width: 22)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cmd.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(cmd.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(18)
        .frame(width: 560)
        .onAppear {
            selectedSerial = store.allConnectedTargets.first?.serial ?? ""
            isSearchFocused = true
        }
    }

    private func execute(_ cmd: PaletteCommand) {
        let target = activeTarget
        dismiss()
        cmd.action(target)
    }
}
