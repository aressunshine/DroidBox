import SwiftUI
import UniformTypeIdentifiers

struct EmulatorsView: View {
    @Bindable var store: DroidBoxStore
    @State private var filterRunningOnly = false
    @State private var searchText = ""
    @State private var targetedAVDName: String?
    @State private var editingAVD: AVDDevice?
    @State private var snapshotsAVD: AVDDevice?
    @State private var debuggingTarget: ADBTarget?
    @State private var cloningAVD: AVDDevice?
    @State private var cloneNameInput: String = ""
    @State private var showWirelessSheet = false
    @State private var wirelessConnectEndpoint = ""
    @State private var wirelessPairEndpoint = ""
    @State private var wirelessPairCode = ""

    private var filteredAVDs: [AVDDevice] {
        let base = filterRunningOnly ? store.avds.filter { $0.state.isRunning } : store.avds
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let searched = q.isEmpty ? base : base.filter {
            $0.name.lowercased().contains(q) ||
            $0.profileName.lowercased().contains(q) ||
            $0.apiDisplay.lowercased().contains(q) ||
            $0.arch.lowercased().contains(q)
        }
        return searched.sorted { lhs, rhs in
            let lFav = store.isFavoriteAVD(lhs.name)
            let rFav = store.isFavoriteAVD(rhs.name)
            if lFav != rFav { return lFav && !rFav }
            return false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Picker("Filter", selection: $filterRunningOnly) {
                        Text(L10n.pick("全部 (\(store.avds.count))", "All (\(store.avds.count))", language: store.appLanguage)).tag(false)
                        Text(L10n.pick("运行中", "Running", language: store.appLanguage)).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)

                    TextField(L10n.pick("搜索设备名称、API 或架构...", "Search name, API, or arch...", language: store.appLanguage), text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)

                    Spacer()

                    Button {
                        Task { await store.quickCreateRecommendedAVD() }
                    } label: {
                        Label(L10n.pick("一键推荐", "Quick Create", language: store.appLanguage), systemImage: "sparkles")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!store.envStatus.isReady)
                    .help(L10n.pick("一键创建并启动推荐模拟器 (Medium Phone)", "Quick create & start recommended emulator", language: store.appLanguage))

                    Button {
                        store.setShowRemoteControlBar(!store.showRemoteControlBar)
                    } label: {
                        Label(
                            L10n.pick("遥控条", "Remote", language: store.appLanguage),
                            systemImage: store.showRemoteControlBar ? "gamecontroller.fill" : "gamecontroller"
                        )
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("显示/隐藏设备卡片快捷遥控条", "Show/Hide mini remote bar on device cards", language: store.appLanguage))

                    Button {
                        showWirelessSheet = true
                    } label: {
                        Label(L10n.pick("无线连接", "Wireless ADB", language: store.appLanguage), systemImage: "wifi")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!store.envStatus.hasPlatformTools)
                    .help("通过 Wi-Fi 配对并连接 Android 真机")

                    let runningCount = store.avds.filter { $0.state.isRunning }.count
                    let connectedCount = runningCount + store.physicalDevices.count
                    if connectedCount > 0 {
                        Menu(L10n.pick("批量操作 (\(connectedCount))", "Batch (\(connectedCount))", language: store.appLanguage)) {
                            Button(L10n.pick("向全部在线设备安装 APK...", "Install APK to All Connected...", language: store.appLanguage)) {
                                pickAPKForBatchInstall()
                            }
                            Button(L10n.pick("全部设备截屏到导出目录", "Screenshot All Devices", language: store.appLanguage)) {
                                Task { await store.batchTakeScreenshots() }
                            }
                            Divider()
                            Button(L10n.pick("全部切换深色模式", "Dark Mode on All Devices", language: store.appLanguage)) {
                                Task { await store.batchSetDarkMode(true) }
                            }
                            Button(L10n.pick("全部切换浅色模式", "Light Mode on All Devices", language: store.appLanguage)) {
                                Task { await store.batchSetDarkMode(false) }
                            }
                            if runningCount > 0 {
                                Divider()
                                Button(L10n.pick("停止全部运行中模拟器", "Stop All Running Emulators", language: store.appLanguage), role: .destructive) {
                                    Task { await store.stopAllRunningAVDs() }
                                }
                            }
                        }
                        .menuStyle(.borderedButton)
                        .fixedSize()
                    }
                }

                if !store.physicalDevices.isEmpty {
                    let sortedPhysical = store.physicalDevices.sorted { lhs, rhs in
                        let lFav = store.isFavoriteAVD(lhs.serial)
                        let rFav = store.isFavoriteAVD(rhs.serial)
                        if lFav != rFav { return lFav && !rFav }
                        return false
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("已连接真机 (\(store.physicalDevices.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        LazyVStack(spacing: 10) {
                            ForEach(sortedPhysical) { device in
                                physicalDeviceCard(device)
                            }
                        }
                    }
                }

                if filteredAVDs.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        if !store.physicalDevices.isEmpty {
                            Text("虚拟模拟器 (\(filteredAVDs.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        LazyVStack(spacing: 12) {
                            ForEach(filteredAVDs) { avd in
                                avdCard(avd)
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
        .navigationTitle(L10n.pick("模拟器", "Emulators", language: store.appLanguage))
        .sheet(item: $editingAVD) { avd in
            AVDEditSheet(store: store, avd: avd)
        }
        .sheet(item: $snapshotsAVD) { avd in
            AVDSnapshotsSheet(store: store, avd: avd)
        }
        .sheet(item: $debuggingTarget) { target in
            ADBDebugSheet(store: store, target: target)
        }
        .sheet(isPresented: $showWirelessSheet) {
            wirelessConnectSheet
        }
        .alert("克隆模拟器", isPresented: Binding(
            get: { cloningAVD != nil },
            set: { if !$0 { cloningAVD = nil } }
        )) {
            TextField("新设备名称", text: $cloneNameInput)
            Button("取消", role: .cancel) { cloningAVD = nil }
            Button("克隆") {
                if let source = cloningAVD {
                    let targetName = cloneNameInput
                    cloningAVD = nil
                    Task { await store.cloneAVD(source, newName: targetName) }
                }
            }
        } message: {
            if let source = cloningAVD {
                Text("将复制「\(source.name)」的配置与数据为新设备。")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "iphone.slash")
                .font(.system(size: 34))
                .foregroundStyle(.tertiary)
            Text(filterRunningOnly
                 ? L10n.pick("当前没有正在运行的模拟器", "No running emulators", language: store.appLanguage)
                 : L10n.pick("还没有创建任何模拟器", "No emulators created yet", language: store.appLanguage))
                .font(.headline)
            Text(store.envStatus.isReady
                 ? L10n.pick("点击右上角「+ 新建模拟器」即可快速创建一台虚拟设备。", "Click \"+ New Emulator\" in the toolbar to create a virtual device.", language: store.appLanguage)
                 : L10n.pick("请先完成环境初始化后再创建模拟器。", "Initialize the environment before creating emulators.", language: store.appLanguage))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !filterRunningOnly {
                if store.envStatus.isReady {
                    HStack(spacing: 12) {
                        Button(L10n.pick("一键创建并启动推荐模拟器", "Quick Start Recommended", language: store.appLanguage)) {
                            Task { await store.quickCreateRecommendedAVD() }
                        }
                        .buttonStyle(.borderedProminent)

                        Button(L10n.pick("新建模拟器", "Custom New Emulator", language: store.appLanguage)) {
                            store.showNewAVDSheet = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)
                } else {
                    Button(L10n.pick("立即初始化环境", "Initialize Now", language: store.appLanguage)) {
                        store.showOnboardingSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
    }

    private func avdCard(_ avd: AVDDevice) -> some View {
        let isDropTarget = targetedAVDName == avd.name

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                deviceThumbnail(avd)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Button {
                            store.toggleFavoriteAVD(avd.name)
                        } label: {
                            Image(systemName: store.isFavoriteAVD(avd.name) ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(store.isFavoriteAVD(avd.name) ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(store.isFavoriteAVD(avd.name) ? "取消收藏" : "收藏置顶")

                        Text(avd.name)
                            .font(.headline)
                            .lineLimit(1)

                        statusBadge(avd.state)
                    }

                    HStack(spacing: 6) {
                        Text(avd.profileName)
                        Text("·")
                        Text(avd.apiDisplay)
                        Text("·")
                        Text(avd.arch)
                            .font(.system(.caption, design: .monospaced))
                        if avd.diskSizeBytes > 0 {
                            Text("·")
                            Text(StorageBreakdown.format(avd.diskSizeBytes))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

            HStack(spacing: 8) {
                if avd.state.isRunning {
                    Button(L10n.pick("安装 APK", "Install APK", language: store.appLanguage)) {
                        pickAPKAndInstall(on: avd)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.toggleScreenRecord(for: avd) }
                    } label: {
                        let isRecording = store.recordingAVDNames.contains(avd.name)
                        Image(systemName: isRecording ? "stop.circle.fill" : "record.circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(store.recordingAVDNames.contains(avd.name) ? .red : nil)
                    .help(store.recordingAVDNames.contains(avd.name)
                          ? L10n.pick("停止录屏并保存", "Stop Recording & Save", language: store.appLanguage)
                          : L10n.pick("开始录屏", "Start Recording", language: store.appLanguage))

                    Button {
                        Task { await store.takeScreenshot(of: avd) }
                    } label: {
                        Image(systemName: "camera")
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("截屏并保存到导出目录", "Screenshot to Output Folder", language: store.appLanguage))

                    Button {
                        debuggingTarget = avd.adbTarget
                    } label: {
                        Image(systemName: "wrench.and.screwdriver")
                    }
                    .buttonStyle(.bordered)
                    .help("ADB 调试工具 (Deep Link / 文件 / 应用 / Logcat)")

                    if let target = avd.adbTarget, store.isMirroring(target) {
                        Button {
                            store.toggleScrcpyAlwaysOnTop(for: target)
                        } label: {
                            Image(systemName: store.scrcpyAlwaysOnTop ? "pin.fill" : "pin")
                        }
                        .buttonStyle(.bordered)
                        .tint(store.scrcpyAlwaysOnTop ? .accentColor : nil)
                        .help(store.scrcpyAlwaysOnTop
                              ? L10n.pick("取消 scrcpy 窗口置顶", "Unpin scrcpy window", language: store.appLanguage)
                              : L10n.pick("置顶 scrcpy 窗口", "Pin scrcpy window on top", language: store.appLanguage))
                    }

                    Button(L10n.pick("停止", "Stop", language: store.appLanguage)) {
                        Task { await store.stopAVD(avd) }
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                } else {
                    Button(L10n.pick("scrcpy 启动", "Start with scrcpy", language: store.appLanguage)) {
                        store.startAVD(avd, option: .scrcpy)
                    }
                    .buttonStyle(.bordered)
                    .disabled(avd.state == .starting)
                    .help(store.hasScrcpy
                          ? L10n.pick("无窗口后台启动并通过 scrcpy 显示画面（无侧边栏）", "Boot headless and display via scrcpy (no sidebar)", language: store.appLanguage)
                          : L10n.pick("无窗口后台启动并自动下载 scrcpy 投屏", "Boot headless and auto-download scrcpy to mirror", language: store.appLanguage))

                    Button(L10n.pick("冷启动", "Cold Boot", language: store.appLanguage)) {
                        store.startAVD(avd, option: .coldBoot)
                    }
                    .buttonStyle(.bordered)
                    .disabled(avd.state == .starting)

                    Button(avd.state == .starting ? L10n.pick("启动中...", "Starting...", language: store.appLanguage) : L10n.pick("启动", "Start", language: store.appLanguage)) {
                        store.startAVD(avd, option: .normal)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(avd.state == .starting)
                }

                Menu {
                    if avd.state.isRunning {
                        Button(L10n.pick("快照管理...", "Snapshots...", language: store.appLanguage)) {
                            snapshotsAVD = avd
                        }
                        Button(L10n.pick("ADB 调试工具...", "ADB Debug Tools...", language: store.appLanguage)) {
                            debuggingTarget = avd.adbTarget
                        }
                        Divider()
                    }

                    Button(L10n.pick("硬件配置...", "Hardware & Launch Config...", language: store.appLanguage)) {
                        editingAVD = avd
                    }

                    Button(L10n.pick("克隆模拟器...", "Clone Emulator...", language: store.appLanguage)) {
                        cloneNameInput = "\(avd.name)_copy"
                        cloningAVD = avd
                    }
                    .disabled(avd.state.isRunning)

                    Button(L10n.pick("在访达中打开", "Reveal in Finder", language: store.appLanguage)) {
                        store.revealAVDInFinder(avd)
                    }

                    Divider()

                    Button(L10n.pick("无窗口启动 (--headless)", "Start Headless (--headless)", language: store.appLanguage)) {
                        store.startAVD(avd, option: .headless)
                    }
                    .disabled(avd.state.isRunning)

                    Button(L10n.pick("清除数据启动 (-wipe-data)", "Wipe Data & Start (-wipe-data)", language: store.appLanguage)) {
                        store.startAVD(avd, option: .wipeData)
                    }
                    .disabled(avd.state.isRunning)

                    Button(L10n.pick("清理用户数据与缓存", "Wipe User Data & Cache", language: store.appLanguage)) {
                        Task { await store.wipeAVDUserData(avd) }
                    }
                    .disabled(avd.state.isRunning)

                    Divider()

                    Button(L10n.pick("删除模拟器", "Delete Emulator", language: store.appLanguage), role: .destructive) {
                        Task { await store.deleteAVD(avd) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            }

            if let errorMsg = store.avdLaunchErrors[avd.name] {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(errorMsg)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    Button("查看日志") {
                        store.showConsoleDrawer = true
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Button {
                        let recentLogs = store.consoleLines.suffix(60).joined(separator: "\n")
                        Task {
                            await store.analyzeWithAI(
                                title: L10n.pick("模拟器启动失败诊断: \(avd.name)", "Emulator Launch Failure: \(avd.name)", language: store.appLanguage),
                                logs: "\(errorMsg)\n\n\(recentLogs)",
                                context: "AVD: \(avd.name) (\(avd.apiDisplay), \(avd.arch))"
                            )
                        }
                    } label: {
                        Label(L10n.pick("AI 诊断", "AI Diagnose", language: store.appLanguage), systemImage: "sparkles")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.purple)
                    Button {
                        store.avdLaunchErrors.removeValue(forKey: avd.name)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if store.showRemoteControlBar, let target = avd.adbTarget {
                if store.showRemoteControlBar {
                miniRemoteBar(for: target)
            }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isDropTarget ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isDropTarget ? 2 : 1)
        )
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { targetedAVDName == avd.name },
            set: { targetedAVDName = $0 ? avd.name : nil }
        )) { providers in
            handleDrop(providers: providers, on: avd)
        }
    }

    private func deviceThumbnail(_ avd: AVDDevice) -> some View {
        let size = avd.isTablet ? CGSize(width: 48, height: 34) : CGSize(width: 30, height: 48)
        return ZStack {
            RoundedRectangle(cornerRadius: 7)
                .fill(
                    avd.state.isRunning
                    ? AnyShapeStyle(LinearGradient(colors: [.green.opacity(0.35), .teal.opacity(0.25), .blue.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                )
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(avd.state.isRunning ? Color.green.opacity(0.7) : Color.secondary.opacity(0.35), lineWidth: 2)

            if avd.state.isRunning {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
            } else {
                Capsule()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 8, height: 2)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func statusBadge(_ state: AVDRunState) -> some View {
        let color: Color = switch state {
        case .running: .green
        case .starting, .stopping: .orange
        case .stopped: .secondary
        }
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(state.label)
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
    }

    private func pickAPKAndInstall(on avd: AVDDevice) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.installAPK(url: url, on: avd) }
        }
    }

    private func pickAPKForBatchInstall() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.batchInstallAPKToRunningDevices(url: url) }
        }
    }

    private func physicalDeviceCard(_ device: PhysicalDevice) -> some View {
        let target = device.adbTarget
        let isDropTarget = targetedAVDName == device.serial

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(LinearGradient(colors: [.blue.opacity(0.25), .cyan.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.blue.opacity(0.6), lineWidth: 2)
                    Image(systemName: device.isWireless ? "wifi" : "cable.connector")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                .frame(width: 30, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Button {
                            store.toggleFavoriteAVD(device.serial)
                        } label: {
                            Image(systemName: store.isFavoriteAVD(device.serial) ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(store.isFavoriteAVD(device.serial) ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(store.isFavoriteAVD(device.serial) ? "取消收藏" : "收藏置顶")

                        Text(device.displayName)
                            .font(.headline)
                            .lineLimit(1)

                        Text(device.isWireless ? "无线真机" : "USB 真机")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.14), in: Capsule())
                            .foregroundStyle(.blue)
                    }

                    Text(device.serial)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    let isMirroring = store.isMirroring(target)
                    if isMirroring {
                        Button {
                            store.toggleScrcpyAlwaysOnTop(for: target)
                        } label: {
                            Image(systemName: store.scrcpyAlwaysOnTop ? "pin.fill" : "pin")
                        }
                        .buttonStyle(.bordered)
                        .tint(store.scrcpyAlwaysOnTop ? .accentColor : nil)
                        .help(store.scrcpyAlwaysOnTop
                              ? L10n.pick("取消 scrcpy 窗口置顶", "Unpin scrcpy window", language: store.appLanguage)
                              : L10n.pick("置顶 scrcpy 窗口", "Pin scrcpy window on top", language: store.appLanguage))
                    }
                    Button(
                        store.isInstallingScrcpy
                            ? {
                                let pct = Int(store.scrcpyInstallProgress * 100)
                                return pct > 0
                                    ? L10n.pick("下载中 \(pct)%", "Downloading \(pct)%", language: store.appLanguage)
                                    : L10n.pick("准备投屏...", "Installing...", language: store.appLanguage)
                            }()
                            : (isMirroring
                               ? L10n.pick("停止投屏", "Stop Mirror", language: store.appLanguage)
                               : L10n.pick("投屏", "Mirror", language: store.appLanguage))
                    ) {
                        store.mirrorDeviceWithScrcpy(target)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isMirroring ? .orange : nil)
                    .disabled(store.isInstallingScrcpy)
                    .help(store.hasScrcpy
                          ? L10n.pick("使用 scrcpy 投屏到 Mac", "Mirror screen via scrcpy", language: store.appLanguage)
                          : L10n.pick("首次点击将自动下载托管版 scrcpy 并投屏", "Automatically downloads managed scrcpy on first click", language: store.appLanguage))

                    Button(L10n.pick("安装 APK", "Install APK", language: store.appLanguage)) {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
                        panel.allowsMultipleSelection = false
                        panel.canChooseDirectories = false
                        if panel.runModal() == .OK, let url = panel.url {
                            Task { await store.installAPK(url: url, on: target) }
                        }
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.toggleScreenRecord(for: target) }
                    } label: {
                        let isRecording = store.recordingSerials.contains(target.serial)
                        Image(systemName: isRecording ? "stop.circle.fill" : "record.circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(store.recordingSerials.contains(target.serial) ? .red : nil)
                    .help(L10n.pick("录屏并保存到导出目录", "Record Screen to Output Folder", language: store.appLanguage))

                    Button {
                        Task { await store.takeScreenshot(of: target) }
                    } label: {
                        Image(systemName: "camera")
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("截屏并保存到导出目录", "Screenshot to Output Folder", language: store.appLanguage))

                    Button {
                        debuggingTarget = target
                    } label: {
                        Image(systemName: "wrench.and.screwdriver")
                    }
                    .buttonStyle(.bordered)
                    .help("ADB 调试工具")

                    if device.isWireless {
                        Button("断开") {
                            Task { await store.disconnectWirelessDevice(serial: device.serial) }
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                }
            }

            if store.showRemoteControlBar {
                miniRemoteBar(for: target)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isDropTarget ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isDropTarget ? 2 : 1)
        )
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { targetedAVDName == device.serial },
            set: { targetedAVDName = $0 ? device.serial : nil }
        )) { providers in
            guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
                return false
            }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in
                    if url.pathExtension.lowercased() == "apk" {
                        await store.installAPK(url: url, on: target)
                    } else {
                        _ = await store.pushFile(url: url, to: target)
                    }
                }
            }
            return true
        }
    }

    private func miniRemoteBar(for target: ADBTarget) -> some View {
        let lang = store.appLanguage
        return HStack(spacing: 8) {
            Text(L10n.pick("遥控", "Remote", language: lang))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)

            Button {
                Task { await store.sendKeyEvent("4", on: target) }
            } label: {
                Label(L10n.pick("返回", "Back", language: lang), systemImage: "chevron.backward")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                Task { await store.sendKeyEvent("3", on: target) }
            } label: {
                Label(L10n.pick("主页", "Home", language: lang), systemImage: "circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                Task { await store.sendKeyEvent("187", on: target) }
            } label: {
                Label(L10n.pick("多任务", "Recents", language: lang), systemImage: "square")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                Task { await store.rotateScreen(on: target) }
            } label: {
                Label(L10n.pick("旋转", "Rotate", language: lang), systemImage: "rotate.right")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                Task { await store.sendKeyEvent("26", on: target) }
            } label: {
                Label(L10n.pick("电源", "Power", language: lang), systemImage: "power")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Spacer()
        }
        .padding(.top, 2)
    }

    private var wirelessConnectSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("无线调试连接 (Android 11+)")
                    .font(.headline)
                Spacer()
                Button("关闭") { showWirelessSheet = false }
                    .buttonStyle(.borderless)
            }

            GroupBox("第一步：首次配对（可选，已配对可跳过）") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("配对 IP:端口（如 192.168.1.20:37123）", text: $wirelessPairEndpoint)
                            .textFieldStyle(.roundedBorder)
                        TextField("6位配对码", text: $wirelessPairCode)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                        Button("配对") {
                            Task {
                                _ = await store.pairWirelessDevice(hostPort: wirelessPairEndpoint, pairingCode: wirelessPairCode)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(wirelessPairEndpoint.isEmpty || wirelessPairCode.isEmpty)
                    }
                }
                .padding(8)
            }

            GroupBox("第二步：连接设备") {
                HStack(spacing: 8) {
                    TextField("连接 IP:端口（如 192.168.1.20:5555）", text: $wirelessConnectEndpoint)
                        .textFieldStyle(.roundedBorder)
                    Button("连接") {
                        Task {
                            if await store.connectWirelessDevice(hostPort: wirelessConnectEndpoint) {
                                showWirelessSheet = false
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(wirelessConnectEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(8)
            }
        }
        .padding(22)
        .frame(width: 500)
    }

    private func handleDrop(providers: [NSItemProvider], on avd: AVDDevice) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                if url.pathExtension.lowercased() == "apk" {
                    await store.installAPK(url: url, on: avd)
                } else {
                    await store.pushFile(url: url, to: avd)
                }
            }
        }
        return true
    }
}
