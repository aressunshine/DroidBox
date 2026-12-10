import SwiftUI
import UniformTypeIdentifiers

struct EmulatorsView: View {
    @Bindable var store: DroidBoxStore
    @State private var filterRunningOnly = false
    @State private var searchText = ""
    @State private var targetedAVDName: String?
    @State private var editingAVD: AVDDevice?
    @State private var snapshotsAVD: AVDDevice?
    @State private var debuggingAVD: AVDDevice?
    @State private var cloningAVD: AVDDevice?
    @State private var cloneNameInput: String = ""

    private var filteredAVDs: [AVDDevice] {
        let base = filterRunningOnly ? store.avds.filter { $0.state.isRunning } : store.avds
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.name.lowercased().contains(q) ||
            $0.profileName.lowercased().contains(q) ||
            $0.apiDisplay.lowercased().contains(q) ||
            $0.arch.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Picker("筛选", selection: $filterRunningOnly) {
                        Text("全部 (\(store.avds.count))").tag(false)
                        Text("运行中").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)

                    TextField("搜索设备名称、API 或架构...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)

                    Spacer()

                    Text("提示：可将 .apk 拖入设备卡片安装，或拖入其他文件传至 /sdcard/Download")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if filteredAVDs.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredAVDs) { avd in
                            avdCard(avd)
                        }
                    }
                }
            }
            .padding(22)
        }
        .navigationTitle("模拟器")
        .sheet(item: $editingAVD) { avd in
            AVDEditSheet(store: store, avd: avd)
        }
        .sheet(item: $snapshotsAVD) { avd in
            AVDSnapshotsSheet(store: store, avd: avd)
        }
        .sheet(item: $debuggingAVD) { avd in
            ADBDebugSheet(store: store, avd: avd)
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
            Text(filterRunningOnly ? "当前没有正在运行的模拟器" : "还没有创建任何模拟器")
                .font(.headline)
            Text(store.envStatus.isReady
                 ? "点击右上角「+ 新建模拟器」即可快速创建一台虚拟设备。"
                 : "请先完成环境初始化后再创建模拟器。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !filterRunningOnly {
                if store.envStatus.isReady {
                    Button("新建模拟器") {
                        store.showNewAVDSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
                } else {
                    Button("立即初始化环境") {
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
                    Button("安装 APK") {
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
                    .help(store.recordingAVDNames.contains(avd.name) ? "停止录屏并保存到桌面" : "开始录屏")

                    Button {
                        Task { await store.takeScreenshot(of: avd) }
                    } label: {
                        Image(systemName: "camera")
                    }
                    .buttonStyle(.bordered)
                    .help("截屏并保存到桌面")

                    Button {
                        debuggingAVD = avd
                    } label: {
                        Image(systemName: "wrench.and.screwdriver")
                    }
                    .buttonStyle(.bordered)
                    .help("ADB 调试工具 (Deep Link / 应用管理 / Logcat)")

                    Button("停止") {
                        Task { await store.stopAVD(avd) }
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                } else {
                    Button("冷启动") {
                        store.startAVD(avd, option: .coldBoot)
                    }
                    .buttonStyle(.bordered)
                    .disabled(avd.state == .starting)

                    Button(avd.state == .starting ? "启动中..." : "启动") {
                        store.startAVD(avd, option: .normal)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(avd.state == .starting)
                }

                Menu {
                    if avd.state.isRunning {
                        Button("快照管理...") {
                            snapshotsAVD = avd
                        }
                        Button("ADB 调试工具...") {
                            debuggingAVD = avd
                        }
                        Divider()
                    }

                    Button("硬件配置...") {
                        editingAVD = avd
                    }

                    Button("克隆模拟器...") {
                        cloneNameInput = "\(avd.name)_copy"
                        cloningAVD = avd
                    }
                    .disabled(avd.state.isRunning)

                    Divider()

                    Button("无窗口启动 (--headless)") {
                        store.startAVD(avd, option: .headless)
                    }
                    .disabled(avd.state.isRunning)

                    Button("清除数据启动 (-wipe-data)") {
                        store.startAVD(avd, option: .wipeData)
                    }
                    .disabled(avd.state.isRunning)

                    Button("清理用户数据与缓存") {
                        Task { await store.wipeAVDUserData(avd) }
                    }
                    .disabled(avd.state.isRunning)

                    Divider()

                    Button("删除模拟器", role: .destructive) {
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
