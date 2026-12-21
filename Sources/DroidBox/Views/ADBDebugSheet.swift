import SwiftUI
import UniformTypeIdentifiers

struct ADBDebugSheet: View {
    @Bindable var store: DroidBoxStore
    let target: ADBTarget
    var isStandaloneWindow: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    enum DebugTab: String, CaseIterable, Identifiable {
        case tools = "快捷工具"
        case inspector = "布局检查"
        case simulation = "状态模拟"
        case workflows = "预设与流水线"
        case files = "文件浏览"
        case apps = "应用管理"
        case performance = "性能监控"
        case logcat = "Logcat"
        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .tools: return L10n.pick("快捷工具", "Tools")
            case .inspector: return L10n.pick("布局检查", "Inspector")
            case .simulation: return L10n.pick("状态模拟", "Simulate")
            case .workflows: return L10n.pick("预设与流水线", "Workflows")
            case .files: return L10n.pick("文件浏览", "Files")
            case .apps: return L10n.pick("应用管理", "Apps")
            case .performance: return L10n.pick("性能监控", "Perf")
            case .logcat: return "Logcat"
            }
        }

        var systemImage: String {
            switch self {
            case .tools: return "wrench.and.screwdriver"
            case .inspector: return "viewfinder"
            case .simulation: return "slider.horizontal.3"
            case .workflows: return "flowchart"
            case .files: return "folder"
            case .apps: return "square.grid.2x2"
            case .performance: return "waveform.path.ecg"
            case .logcat: return "terminal"
            }
        }
    }

    @State var selectedTab: DebugTab = .tools

    // Tools state
    @State var deepLinkURI: String = "https://"
    @State var inputText: String = ""
    @State var foregroundActivity: String = ""

    // Simulation & Dev options state
    @State var fontScale: Double = 1.0
    @State var mockLat: String = "39.9042"
    @State var mockLon: String = "116.4074"
    @State var networkSpeed: String = "full"
    @State var wifiEnabled: Bool = true
    @State var mobileDataEnabled: Bool = true
    @State var batteryLevel: Double = 85
    @State var isCharging: Bool = true
    @State var dynamicProxy: String = "127.0.0.1:8888"
    @State var detectedProxies: [DetectedProxyTool] = []
    @State var darkModeEnabled: Bool = false
    @State var presets: [DebugScenePreset] = []
    @State var newPresetName: String = ""
    @State var workflows: [AutomationWorkflow] = []
    @State var newWorkflowName: String = ""
    @State var wfClearPackage: String = ""
    @State var wfAPKPath: String = ""
    @State var wfDeepLink: String = ""
    @State var wfTakeScreenshot: Bool = true
    @State var wfSelectedStepKind: AutomationStepKind = .clearData
    @State var wfStepValue: String = ""
    @State var wfDraftSteps: [AutomationWorkflowStep] = []
    @State var wfAIPrompt: String = ""
    @State var isGeneratingAIWorkflow: Bool = false
    @State var rnMetroReverseActive: Bool = false
    @State var crossPlatformStatusText: String = ""
    @State var isRunningCrossPlatformAction: Bool = false

    // File browser state
    @State var currentRemotePath: String = "/sdcard"
    @State var remoteFiles: [RemoteFileItem] = []
    @State var isLoadingFiles: Bool = false

    // Apps state
    @State var apps: [InstalledApp] = []
    @State var appSearch: String = ""
    @State var isLoadingApps = false
    @State var permissionsApp: InstalledApp? = nil
    @State var appPermissions: [AppPermission] = []
    @State var isLoadingPermissions = false

    // Performance monitor state
    @State var perfPackageName: String = ""
    @State var perfSamples: [AppPerformanceSnapshot] = []
    @State var isSamplingPerf = false
    @State var perfTask: Task<Void, Never>? = nil

    // Logcat state
    @State var logcatLevel: LogcatLevel = .info
    @State var logcatFilter: String = ""
    @State var logcatEntries: [LogcatEntry] = []
    @State var logcatProcess: Process?
    @State var isStreamingLogcat = false

    var filteredApps: [InstalledApp] {
        let q = appSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? apps : apps.filter { $0.packageName.lowercased().contains(q) }
        return base.sorted { lhs, rhs in
            let lFav = store.isFavoriteApp(lhs.packageName)
            let rFav = store.isFavoriteApp(rhs.packageName)
            if lFav != rFav { return lFav && !rFav }
            return lhs.packageName < rhs.packageName
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("ADB 调试工具 · \(target.displayName)", "ADB Debug Tools · \(target.displayName)", language: store.appLanguage))
                        .font(.headline)
                    Text("\(target.serial) · \(target.isEmulator ? L10n.pick("模拟器", "Emulator", language: store.appLanguage) : L10n.pick("真机", "Device", language: store.appLanguage))")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if !isStandaloneWindow {
                    Button {
                        openWindow(id: "adb-debug", value: target.serial)
                        dismiss()
                    } label: {
                        Image(systemName: "macwindow.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("在独立窗口中打开", "Open in Standalone Window", language: store.appLanguage))

                    Button(L10n.pick("关闭", "Close", language: store.appLanguage)) { dismiss() }
                        .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            HStack(spacing: 0) {
                List(DebugTab.allCases, selection: $selectedTab) { tab in
                    Label(tab.localizedTitle, systemImage: tab.systemImage)
                        .tag(tab)
                }
                .listStyle(.sidebar)
                .frame(width: 158)

                Divider()

                Group {
                    switch selectedTab {
                    case .tools:
                        toolsTab
                    case .inspector:
                        InspectorDebugView(store: store, target: target)
                    case .simulation:
                        simulationTab
                    case .workflows:
                        workflowsTab
                    case .files:
                        filesTab
                    case .apps:
                        appsTab
                    case .performance:
                        performanceTab
                    case .logcat:
                        logcatTab
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(minWidth: 780, minHeight: 520)
        .onDisappear {
            stopLogcat()
            stopPerfSampling()
        }
        .sheet(item: $permissionsApp) { app in
            permissionsSheet(for: app)
        }
    }


    private var logcatTab: some View {
        LogcatDebugView(
            store: store,
            target: target,
            apps: apps,
            logcatLevel: $logcatLevel,
            logcatFilter: $logcatFilter,
            logcatEntries: $logcatEntries,
            isStreaming: $isStreamingLogcat,
            onStart: { pid in startLogcat(pid: pid) },
            onStop: { stopLogcat() },
            onClear: {
                logcatEntries.removeAll()
                Task {
                    _ = await store.runADB(serial: target.serial, arguments: ["logcat", "-c"], logCommand: false)
                }
            }
        )
        .task {
            if apps.isEmpty {
                await reloadApps()
            }
        }
    }

    private var performanceTab: some View {
        PerformanceDebugView(
            store: store,
            target: target,
            apps: apps,
            perfPackageName: $perfPackageName,
            perfSamples: $perfSamples,
            isSamplingPerf: $isSamplingPerf,
            onStart: { startPerfSampling() },
            onStop: { stopPerfSampling() }
        )
        .task {
            if apps.isEmpty {
                await reloadApps()
            }
            if perfPackageName.isEmpty, let first = apps.first {
                perfPackageName = first.packageName
            }
        }
    }


    func startPerfSampling() {
        stopPerfSampling()
        let pkg = perfPackageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else { return }
        isSamplingPerf = true
        perfTask = Task {
            while !Task.isCancelled {
                let sample = await store.fetchPerformanceSnapshot(for: pkg, on: target)
                perfSamples.append(sample)
                if perfSamples.count > 60 {
                    perfSamples.removeFirst(perfSamples.count - 60)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stopPerfSampling() {
        perfTask?.cancel()
        perfTask = nil
        isSamplingPerf = false
    }

    func reloadFiles() async {
        isLoadingFiles = true
        remoteFiles = await store.listRemoteFiles(at: currentRemotePath, on: target)
        isLoadingFiles = false
    }

    func reloadApps() async {
        isLoadingApps = true
        if let res = await store.runADB(serial: target.serial, arguments: ["shell", "pm", "list", "packages", "-3"], logCommand: false),
           res.exitCode == 0 {
            apps = res.stdout
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.hasPrefix("package:") }
                .map { InstalledApp(packageName: String($0.dropFirst("package:".count))) }
                .sorted { $0.packageName < $1.packageName }
        } else {
            apps = []
        }
        isLoadingApps = false
    }

    func startLogcat(pid: String? = nil) {
        stopLogcat()
        isStreamingLogcat = true
        logcatProcess = store.startLogcat(for: target.serial, level: logcatLevel, pid: pid) { line in
            logcatEntries.append(LogcatEntry.parse(line))
            if logcatEntries.count > 2000 {
                logcatEntries.removeFirst(logcatEntries.count - 2000)
            }
        }
    }

    func stopLogcat() {
        if let proc = logcatProcess, proc.isRunning {
            proc.terminate()
        }
        logcatProcess = nil
        isStreamingLogcat = false
    }

    func pickFileAndPush(to directory: String) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                if await store.pushFile(url: url, to: target, directory: directory), selectedTab == .files {
                    await reloadFiles()
                }
            }
        }
    }

    func pickCertAndPush() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "pem"),
            UTType(filenameExtension: "cer"),
            UTType(filenameExtension: "crt"),
            UTType(filenameExtension: "der")
        ].compactMap { $0 }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.installProxyCertificate(url: url, on: target) }
        }
    }
}
