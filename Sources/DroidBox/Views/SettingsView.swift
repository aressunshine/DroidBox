import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var store: DroidBoxStore
    @State private var hvfSupported: Bool? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                storageSection
                diagnosticsSection
                behaviorSection
                aboutAndUpdateSection
            }
            .padding(22)
        }
        .navigationTitle("设置")
        .task {
            hvfSupported = await store.checkHVFSupport()
        }
    }

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("环境自检与修复")
                        .font(.headline)
                    Text("排查虚拟化加速状态，或快速重启卡死的 ADB 服务")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("重启 ADB 服务") {
                    Task { await store.restartADBServer() }
                }
                .buttonStyle(.bordered)
                .disabled(!store.envStatus.hasPlatformTools)
            }

            Divider()

            HStack(spacing: 16) {
                Label(
                    hvfSupported == true ? "macOS 虚拟化 (HVF) 可用" : (hvfSupported == false ? "HVF 不可用" : "检测中..."),
                    systemImage: hvfSupported == true ? "checkmark.seal.fill" : "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(hvfSupported == true ? .green : .orange)

                Label(
                    store.envStatus.hasEmulator ? "Emulator 就绪" : "Emulator 未就绪",
                    systemImage: store.envStatus.hasEmulator ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption)
                .foregroundStyle(store.envStatus.hasEmulator ? .green : .secondary)

                Label(
                    store.envStatus.hasPlatformTools ? "ADB 就绪" : "ADB 未就绪",
                    systemImage: store.envStatus.hasPlatformTools ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption)
                .foregroundStyle(store.envStatus.hasPlatformTools ? .green : .secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SDK 与存储位置")
                        .font(.headline)
                    Text("默认完全隔离在专属目录，零污染本机其他开发环境")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        Task { await store.updateSDKTools() }
                    } label: {
                        if store.isUpdatingSDKTools {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("更新中...")
                            }
                        } else {
                            Text("检查更新 SDK")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!store.envStatus.isReady || store.isUpdatingSDKTools)

                    Button("在 Finder 中打开") {
                        store.revealSDKInFinder()
                    }
                    .buttonStyle(.bordered)
                }
            }

            VStack(spacing: 10) {
                modeRow(
                    title: "独立专属目录",
                    badge: "推荐",
                    path: "~/Library/Application Support/DroidBox/sdk",
                    isSelected: store.storageMode == .isolated
                ) {
                    store.setStorageMode(.isolated)
                }

                modeRow(
                    title: "复用本机已有标准目录",
                    badge: store.envStatus.detectedStandardSDK ? "已检测到" : nil,
                    path: store.standardSDKPath,
                    isSelected: store.storageMode == .standardExisting
                ) {
                    store.setStorageMode(.standardExisting)
                }

                modeRow(
                    title: "自定义目录",
                    badge: isCustomMode ? "已选择" : nil,
                    path: customModePath ?? "点击选择一个本地 Android SDK 目录...",
                    isSelected: isCustomMode
                ) {
                    pickCustomSDKFolder()
                }
            }

            Divider()

            storageBar
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private func modeRow(
        title: String,
        badge: String?,
        path: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(12)
            .background(
                isSelected ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var storageBar: some View {
        let total = max(store.storageBreakdown.totalBytes, 1)
        let sdkRatio = Double(store.storageBreakdown.sdkBytes) / Double(total)
        let avdRatio = Double(store.storageBreakdown.avdBytes) / Double(total)
        let jdkRatio = Double(store.storageBreakdown.jdkBytes) / Double(total)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("已用空间总计")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(StorageBreakdown.format(store.storageBreakdown.totalBytes))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }

            GeometryReader { geo in
                HStack(spacing: 1) {
                    Rectangle().fill(Color.blue).frame(width: max(0, geo.size.width * sdkRatio))
                    Rectangle().fill(Color.green).frame(width: max(0, geo.size.width * avdRatio))
                    Rectangle().fill(Color.orange).frame(width: max(0, geo.size.width * jdkRatio))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(Capsule())
            }
            .frame(height: 10)

            HStack(spacing: 16) {
                legendItem(color: .blue, label: "SDK & 镜像 \(StorageBreakdown.format(store.storageBreakdown.sdkBytes))")
                legendItem(color: .green, label: "AVD 设备 \(StorageBreakdown.format(store.storageBreakdown.avdBytes))")
                legendItem(color: .orange, label: "内置 JDK \(StorageBreakdown.format(store.storageBreakdown.jdkBytes))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: $store.keepEmulatorsAliveOnQuit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("退出 App 时保持运行中的模拟器不关闭")
                        .font(.subheadline.weight(.medium))
                    Text("关闭管理窗口后，已启动的独立模拟器继续运行")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: store.keepEmulatorsAliveOnQuit) { _, _ in
                store.saveBehaviorPreferences()
            }
            .padding(16)

            Divider()

            Toggle(isOn: $store.showMenuBarIcon) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("在顶部菜单栏显示快捷启动图标")
                        .font(.subheadline.weight(.medium))
                    Text("无需打开主窗口即可一键启停常用设备")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: store.showMenuBarIcon) { _, _ in
                store.saveBehaviorPreferences()
            }
            .padding(16)

            Divider()

            Toggle(isOn: Binding(
                get: { store.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("开机自动启动 DroidBox")
                        .font(.subheadline.weight(.medium))
                    Text("登录 macOS 时自动启动应用（可在系统设置「登录项」中管理）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var aboutAndUpdateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("关于与更新")
                        .font(.headline)
                    Text("DroidBox v\(store.currentAppVersion) · \(store.hostArch)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.checkForAppUpdates() }
                } label: {
                    if store.isCheckingAppUpdate {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("检查中...")
                        }
                    } else {
                        Text("检查应用更新")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(store.isCheckingAppUpdate)
            }

            if let update = store.availableAppUpdate {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("发现新版本 v\(update.latestVersion)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        if !update.releaseNotes.isEmpty {
                            Text(update.releaseNotes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    Spacer()
                    Button("前往下载") {
                        store.openAppUpdateDownload()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let statusMsg = store.appUpdateStatusMessage {
                Text(statusMsg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var isCustomMode: Bool {
        if case .custom = store.storageMode { return true }
        return false
    }

    private var customModePath: String? {
        if case .custom(let path) = store.storageMode { return path }
        return nil
    }

    private func pickCustomSDKFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.setStorageMode(.custom(url.path))
        }
    }
}
