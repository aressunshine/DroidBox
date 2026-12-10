import SwiftUI
import UniformTypeIdentifiers

struct ADBDebugSheet: View {
    @Bindable var store: DroidBoxStore
    let avd: AVDDevice
    @Environment(\.dismiss) private var dismiss

    enum DebugTab: String, CaseIterable, Identifiable {
        case tools = "快捷工具"
        case apps = "应用管理"
        case logcat = "Logcat"
        var id: String { rawValue }
    }

    @State private var selectedTab: DebugTab = .tools

    // Tools state
    @State private var deepLinkURI: String = "https://"

    // Apps state
    @State private var apps: [InstalledApp] = []
    @State private var appSearch: String = ""
    @State private var isLoadingApps = false

    // Logcat state
    @State private var logcatLevel: LogcatLevel = .info
    @State private var logcatFilter: String = ""
    @State private var logcatLines: [String] = []
    @State private var logcatProcess: Process?
    @State private var isStreamingLogcat = false

    private var filteredApps: [InstalledApp] {
        let q = appSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return apps }
        return apps.filter { $0.packageName.lowercased().contains(q) }
    }

    private var filteredLogcatLines: [String] {
        let q = logcatFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return logcatLines }
        return logcatLines.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ADB 调试工具 · \(avd.name)")
                        .font(.headline)
                    if let serial = avd.state.serial {
                        Text(serial)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Picker("", selection: $selectedTab) {
                    ForEach(DebugTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Button("关闭") { dismiss() }
                    .buttonStyle(.borderless)
            }

            Divider()

            switch selectedTab {
            case .tools:
                toolsTab
            case .apps:
                appsTab
            case .logcat:
                logcatTab
            }
        }
        .padding(20)
        .frame(width: 640, height: 470)
        .onDisappear {
            stopLogcat()
        }
    }

    private var toolsTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Deep Link / URI 拉起") {
                HStack(spacing: 8) {
                    TextField("例如 myapp://profile/123 或 https://example.com", text: $deepLinkURI)
                        .textFieldStyle(.roundedBorder)
                    Button("发送拉起") {
                        Task { await store.openDeepLink(deepLinkURI, on: avd) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(deepLinkURI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(8)
            }

            GroupBox("文件与设备操作") {
                HStack(spacing: 10) {
                    Button {
                        pickFileAndPush()
                    } label: {
                        Label("推送文件到 /sdcard/Download", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.takeScreenshot(of: avd) }
                    } label: {
                        Label("截屏到桌面", systemImage: "camera")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.toggleScreenRecord(for: avd) }
                    } label: {
                        let recording = store.recordingAVDNames.contains(avd.name)
                        Label(recording ? "停止录屏" : "开始录屏", systemImage: recording ? "stop.circle.fill" : "record.circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(store.recordingAVDNames.contains(avd.name) ? .red : nil)
                }
                .padding(8)
            }

            GroupBox("常用系统按键") {
                HStack(spacing: 10) {
                    keyButton("返回 (Back)", keyCode: "4")
                    keyButton("主页 (Home)", keyCode: "3")
                    keyButton("多任务 (Recents)", keyCode: "187")
                    keyButton("电源键 (Power)", keyCode: "26")
                    keyButton("音量+", keyCode: "24")
                    keyButton("音量-", keyCode: "25")
                }
                .padding(8)
            }

            Spacer()
        }
    }

    private func keyButton(_ title: String, keyCode: String) -> some View {
        Button(title) {
            guard let serial = avd.state.serial else { return }
            Task {
                _ = await store.runADB(serial: serial, arguments: ["shell", "input", "keyevent", keyCode], logCommand: false)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private var appsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("搜索包名...", text: $appSearch)
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task { await reloadApps() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingApps)
            }

            if isLoadingApps {
                ProgressView("正在读取已安装应用...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                Text(apps.isEmpty ? "未检测到第三方应用" : "没有匹配的应用")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredApps) { app in
                    HStack {
                        Text(app.packageName)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Button("强行停止") {
                            Task { await store.forceStopApp(packageName: app.packageName, on: avd) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("清除数据") {
                            Task { await store.clearAppData(packageName: app.packageName, on: avd) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("卸载", role: .destructive) {
                            Task {
                                if await store.uninstallApp(packageName: app.packageName, on: avd) {
                                    await reloadApps()
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .task {
            if apps.isEmpty {
                await reloadApps()
            }
        }
    }

    private var logcatTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("级别", selection: $logcatLevel) {
                    ForEach(LogcatLevel.allCases) { lvl in
                        Text(lvl.label).tag(lvl)
                    }
                }
                .frame(width: 120)
                .onChange(of: logcatLevel) { _, _ in
                    if isStreamingLogcat {
                        stopLogcat()
                        startLogcat()
                    }
                }

                TextField("过滤关键词或 Tag...", text: $logcatFilter)
                    .textFieldStyle(.roundedBorder)

                Button(isStreamingLogcat ? "暂停" : "开始") {
                    if isStreamingLogcat {
                        stopLogcat()
                    } else {
                        startLogcat()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(isStreamingLogcat ? .orange : nil)

                Button("清空") {
                    logcatLines.removeAll()
                    Task { await store.clearLogcat(for: avd) }
                }
                .buttonStyle(.bordered)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(filteredLogcatLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
                .onChange(of: filteredLogcatLines.count) { _, count in
                    if count > 0 {
                        proxy.scrollTo(count - 1, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func reloadApps() async {
        isLoadingApps = true
        apps = await store.listThirdPartyApps(for: avd)
        isLoadingApps = false
    }

    private func startLogcat() {
        stopLogcat()
        isStreamingLogcat = true
        logcatProcess = store.startLogcat(for: avd, level: logcatLevel) { line in
            logcatLines.append(line)
            if logcatLines.count > 1000 {
                logcatLines.removeFirst(logcatLines.count - 1000)
            }
        }
    }

    private func stopLogcat() {
        if let proc = logcatProcess, proc.isRunning {
            proc.terminate()
        }
        logcatProcess = nil
        isStreamingLogcat = false
    }

    private func pickFileAndPush() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.pushFile(url: url, to: avd) }
        }
    }
}
