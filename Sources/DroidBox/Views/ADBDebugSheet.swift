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
            case .simulation: return "slider.horizontal.3"
            case .workflows: return "flowchart"
            case .files: return "folder"
            case .apps: return "square.grid.2x2"
            case .performance: return "waveform.path.ecg"
            case .logcat: return "terminal"
            }
        }
    }

    @State private var selectedTab: DebugTab = .tools

    // Tools state
    @State private var deepLinkURI: String = "https://"
    @State private var inputText: String = ""
    @State private var foregroundActivity: String = ""

    // Simulation & Dev options state
    @State private var fontScale: Double = 1.0
    @State private var mockLat: String = "39.9042"
    @State private var mockLon: String = "116.4074"
    @State private var networkSpeed: String = "full"
    @State private var wifiEnabled: Bool = true
    @State private var mobileDataEnabled: Bool = true
    @State private var batteryLevel: Double = 85
    @State private var isCharging: Bool = true
    @State private var dynamicProxy: String = "127.0.0.1:8888"
    @State private var darkModeEnabled: Bool = false
    @State private var presets: [DebugScenePreset] = []
    @State private var newPresetName: String = ""
    @State private var workflows: [AutomationWorkflow] = []
    @State private var newWorkflowName: String = ""
    @State private var wfClearPackage: String = ""
    @State private var wfAPKPath: String = ""
    @State private var wfDeepLink: String = ""
    @State private var wfTakeScreenshot: Bool = true

    // File browser state
    @State private var currentRemotePath: String = "/sdcard"
    @State private var remoteFiles: [RemoteFileItem] = []
    @State private var isLoadingFiles: Bool = false

    // Apps state
    @State private var apps: [InstalledApp] = []
    @State private var appSearch: String = ""
    @State private var isLoadingApps = false
    @State private var permissionsApp: InstalledApp? = nil
    @State private var appPermissions: [AppPermission] = []
    @State private var isLoadingPermissions = false

    // Performance monitor state
    @State private var perfPackageName: String = ""
    @State private var perfSamples: [AppPerformanceSnapshot] = []
    @State private var isSamplingPerf = false
    @State private var perfTask: Task<Void, Never>? = nil

    // Logcat state
    @State private var logcatLevel: LogcatLevel = .info
    @State private var logcatFilter: String = ""
    @State private var logcatLines: [String] = []
    @State private var logcatProcess: Process?
    @State private var isStreamingLogcat = false

    private var filteredApps: [InstalledApp] {
        let q = appSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? apps : apps.filter { $0.packageName.lowercased().contains(q) }
        return base.sorted { lhs, rhs in
            let lFav = store.isFavoriteApp(lhs.packageName)
            let rFav = store.isFavoriteApp(rhs.packageName)
            if lFav != rFav { return lFav && !rFav }
            return lhs.packageName < rhs.packageName
        }
    }

    private var filteredLogcatLines: [String] {
        let q = logcatFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return logcatLines }
        return logcatLines.filter { $0.lowercased().contains(q) }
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

    private var toolsTab: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 16) {
            GroupBox(L10n.pick("Deep Link / URI 拉起", "Deep Link / URI", language: lang)) {
                HStack(spacing: 8) {
                    TextField("myapp://profile/123 or https://example.com", text: $deepLinkURI)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.pick("发送拉起", "Launch", language: lang)) {
                        Task {
                            let trimmed = deepLinkURI.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            let res = await store.runADB(
                                serial: target.serial,
                                arguments: ["shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", trimmed]
                            )
                            store.showToast(res?.exitCode == 0 ? L10n.pick("已发送 Deep Link", "Deep Link sent", language: lang) : L10n.pick("拉起 Deep Link 失败", "Failed to launch Deep Link", language: lang))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(deepLinkURI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(8)
            }

            GroupBox(L10n.pick("文件与设备操作", "Files & Device Actions", language: lang)) {
                HStack(spacing: 10) {
                    Button {
                        pickFileAndPush(to: "/sdcard/Download")
                    } label: {
                        Label(L10n.pick("推送文件", "Push File", language: lang), systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.takeScreenshot(of: target) }
                    } label: {
                        Label(L10n.pick("截屏", "Screenshot", language: lang), systemImage: "camera")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await store.toggleScreenRecord(for: target) }
                    } label: {
                        let recording = store.recordingSerials.contains(target.serial)
                        Label(recording ? L10n.pick("停止录屏", "Stop Rec", language: lang) : L10n.pick("录屏", "Record", language: lang), systemImage: recording ? "stop.circle.fill" : "record.circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(store.recordingSerials.contains(target.serial) ? .red : nil)

                    Button {
                        Task { await store.exportBugreport(for: target) }
                    } label: {
                        Label(L10n.pick("导出 Bugreport", "Bugreport", language: lang), systemImage: "ladybug")
                    }
                    .buttonStyle(.bordered)

                    Menu {
                        Button(L10n.pick("常规重启", "Reboot", language: lang)) {
                            Task { await store.rebootDevice(target) }
                        }
                        Button(L10n.pick("重启到 Recovery", "Reboot to Recovery", language: lang)) {
                            Task { await store.rebootDevice(target, mode: "recovery") }
                        }
                        Button(L10n.pick("重启到 Bootloader", "Reboot to Bootloader", language: lang)) {
                            Task { await store.rebootDevice(target, mode: "bootloader") }
                        }
                    } label: {
                        Label(L10n.pick("重启设备", "Reboot", language: lang), systemImage: "arrow.trianglehead.2.counterclockwise")
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }
                .padding(8)
            }

            GroupBox(L10n.pick("文本快捷输入（Mac → 设备）", "Quick Text Input (Mac → Device)", language: lang)) {
                HStack(spacing: 8) {
                    TextField(L10n.pick("输入要发送到当前焦点输入框的文本...", "Text to send to focused input...", language: lang), text: $inputText)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.pick("发送", "Send", language: lang)) {
                        let text = inputText
                        Task { await store.sendText(text, to: target) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(inputText.isEmpty)

                    Button(L10n.pick("发送 Mac 剪贴板", "Send Clipboard", language: lang)) {
                        if let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
                            Task { await store.sendText(clip, to: target) }
                        } else {
                            store.showToast(L10n.pick("Mac 剪贴板为空", "Mac clipboard is empty", language: lang))
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(8)
            }

            GroupBox(L10n.pick("当前前台 Activity", "Foreground Activity", language: lang)) {
                HStack(spacing: 8) {
                    Button(L10n.pick("获取前台 Activity", "Fetch Activity", language: lang)) {
                        Task {
                            if let activity = await store.getForegroundActivity(for: target) {
                                foregroundActivity = activity
                            } else {
                                foregroundActivity = L10n.pick("未检测到前台 Activity", "No foreground activity found", language: lang)
                            }
                        }
                    }
                    .buttonStyle(.bordered)

                    Text(foregroundActivity.isEmpty ? L10n.pick("点击左侧按钮读取", "Click Fetch to inspect", language: lang) : foregroundActivity)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(foregroundActivity.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()
                }
                .padding(8)
            }

            GroupBox(L10n.pick("常用系统按键", "Hardware Keys", language: lang)) {
                HStack(spacing: 10) {
                    keyButton(L10n.pick("返回 (Back)", "Back", language: lang), keyCode: "4")
                    keyButton(L10n.pick("主页 (Home)", "Home", language: lang), keyCode: "3")
                    keyButton(L10n.pick("多任务 (Recents)", "Recents", language: lang), keyCode: "187")
                    keyButton(L10n.pick("电源键 (Power)", "Power", language: lang), keyCode: "26")
                    keyButton(L10n.pick("音量+", "Vol+", language: lang), keyCode: "24")
                    keyButton(L10n.pick("音量-", "Vol-", language: lang), keyCode: "25")
                }
                .padding(8)
            }

            Spacer()
        }
    }

    private var workflowsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox(L10n.pick("调试场景预设", "Debug Scene Presets", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("输入预设名称（如 弱网低电量夜间）", text: $newPresetName)
                                .textFieldStyle(.roundedBorder)
                            Button("保存当前状态为预设") {
                                let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                let preset = DebugScenePreset(
                                    name: name,
                                    darkMode: darkModeEnabled,
                                    fontScale: fontScale,
                                    networkSpeed: networkSpeed,
                                    batteryLevel: Int(batteryLevel),
                                    isCharging: isCharging,
                                    httpProxy: dynamicProxy,
                                    mockLatitude: mockLat,
                                    mockLongitude: mockLon
                                )
                                presets.append(preset)
                                store.saveScenePresets(presets)
                                newPresetName = ""
                                store.showToast("已保存预设「\(name)」")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !presets.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(presets) { preset in
                                        HStack(spacing: 4) {
                                            Button(preset.name) {
                                                darkModeEnabled = preset.darkMode
                                                fontScale = preset.fontScale
                                                networkSpeed = preset.networkSpeed
                                                batteryLevel = Double(preset.batteryLevel)
                                                isCharging = preset.isCharging
                                                dynamicProxy = preset.httpProxy
                                                if !preset.mockLatitude.isEmpty { mockLat = preset.mockLatitude }
                                                if !preset.mockLongitude.isEmpty { mockLon = preset.mockLongitude }
                                                Task { await store.applyScenePreset(preset, on: target) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)

                                            Button {
                                                presets.removeAll { $0.id == preset.id }
                                                store.saveScenePresets(presets)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                }

                GroupBox(L10n.pick("自动化回归流水线 (Action Workflows)", "Automation Workflows", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField(L10n.pick("流水线名称（如 回归准备）", "Workflow name", language: store.appLanguage), text: $newWorkflowName)
                                .textFieldStyle(.roundedBorder)
                            TextField(L10n.pick("清数据包名（可选）", "Clear pkg (optional)", language: store.appLanguage), text: $wfClearPackage)
                                .textFieldStyle(.roundedBorder)
                            TextField(L10n.pick("Deep Link（可选）", "Deep Link (optional)", language: store.appLanguage), text: $wfDeepLink)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(spacing: 8) {
                            TextField(L10n.pick("APK 路径（可选）", "APK path (optional)", language: store.appLanguage), text: $wfAPKPath)
                                .textFieldStyle(.roundedBorder)
                            Toggle(L10n.pick("末尾截屏", "Screenshot", language: store.appLanguage), isOn: $wfTakeScreenshot)
                            Button(L10n.pick("保存流水线", "Save Workflow", language: store.appLanguage)) {
                                let name = newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                var steps: [AutomationWorkflowStep] = []
                                if !wfClearPackage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .clearData, value: wfClearPackage))
                                }
                                if !wfAPKPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .installAPK, value: wfAPKPath))
                                }
                                steps.append(AutomationWorkflowStep(kind: .setDarkMode, value: darkModeEnabled ? "true" : "false"))
                                if !dynamicProxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .setProxy, value: dynamicProxy))
                                }
                                if !wfDeepLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .openDeepLink, value: wfDeepLink))
                                }
                                if wfTakeScreenshot {
                                    steps.append(AutomationWorkflowStep(kind: .takeScreenshot))
                                }
                                let wf = AutomationWorkflow(name: name, steps: steps)
                                workflows.append(wf)
                                store.saveAutomationWorkflows(workflows)
                                newWorkflowName = ""
                                store.showToast(L10n.pick("已保存流水线「\(name)」", "Saved workflow \"\(name)\"", language: store.appLanguage))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !workflows.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(workflows) { wf in
                                        HStack(spacing: 4) {
                                            Button("▶ \(wf.name) (\(wf.steps.count))") {
                                                Task { await store.runAutomationWorkflow(wf, on: target) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)

                                            Button {
                                                workflows.removeAll { $0.id == wf.id }
                                                store.saveAutomationWorkflows(workflows)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
    }

    private var simulationTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox(L10n.pick("开发者选项与动态全局代理", "Developer Options & Dynamic Proxy", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text("布局边界:")
                                .font(.caption.weight(.medium))
                            Button("开启") { Task { await store.setLayoutBounds(true, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button("关闭") { Task { await store.setLayoutBounds(false, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)

                            Divider().frame(height: 16)

                            Text("指针位置:")
                                .font(.caption.weight(.medium))
                            Button("开启") { Task { await store.setPointerLocation(true, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button("关闭") { Task { await store.setPointerLocation(false, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)

                            Divider().frame(height: 16)

                            Text("过度绘制:")
                                .font(.caption.weight(.medium))
                            Button("开启") { Task { await store.setGPUOverdraw(true, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button("关闭") { Task { await store.setGPUOverdraw(false, on: target) } }
                                .buttonStyle(.bordered).controlSize(.small)
                        }

                        HStack(spacing: 8) {
                            Text("动态 HTTP 代理:")
                                .font(.caption.weight(.medium))
                            TextField("127.0.0.1:8888", text: $dynamicProxy)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                            Button("设置全局代理") {
                                Task { await store.setDynamicHTTPProxy(dynamicProxy, on: target) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            Button("清除代理") {
                                Task { await store.clearDynamicHTTPProxy(on: target) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button(L10n.pick("推送抓包证书...", "Push CA Cert...", language: store.appLanguage)) {
                                pickCertAndPush()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                }

                GroupBox("显示与无障碍") {
                    HStack(spacing: 10) {
                        Text("深色模式:")
                            .font(.caption.weight(.medium))
                        Button("开启深色") {
                            darkModeEnabled = true
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", "yes"])
                                store.showToast(res?.exitCode == 0 ? "已开启深色模式" : "切换深色模式失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("切换浅色") {
                            darkModeEnabled = false
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", "no"])
                                store.showToast(res?.exitCode == 0 ? "已关闭深色模式" : "切换深色模式失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        Text("字体缩放:")
                            .font(.caption.weight(.medium))
                        Picker("", selection: $fontScale) {
                            Text("0.85x").tag(0.85)
                            Text("1.00x").tag(1.0)
                            Text("1.15x").tag(1.15)
                            Text("1.30x").tag(1.3)
                        }
                        .frame(width: 100)
                        .onChange(of: fontScale) { _, val in
                            Task {
                                let value = String(format: "%.2f", val)
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "settings", "put", "system", "font_scale", value])
                                store.showToast(res?.exitCode == 0 ? "已设置字体缩放为 \(value)x" : "设置字体缩放失败")
                            }
                        }
                    }
                    .padding(8)
                }

                if target.isEmulator {
                    GroupBox("GPS 虚拟定位（模拟器）") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField("纬度 (Lat)", text: $mockLat)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 120)
                                TextField("经度 (Lon)", text: $mockLon)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 120)
                                Button("设置定位") {
                                    if let lat = Double(mockLat), let lon = Double(mockLon) {
                                        Task {
                                            let lonStr = String(format: "%.6f", lon)
                                            let latStr = String(format: "%.6f", lat)
                                            let res = await store.runADB(serial: target.serial, arguments: ["emu", "geo", "fix", lonStr, latStr])
                                            store.showToast(res?.exitCode == 0 ? "已模拟定位 (\(latStr), \(lonStr))" : "设置模拟定位失败")
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            HStack(spacing: 8) {
                                Text("快捷城市:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                cityPresetButton("北京", lat: "39.9042", lon: "116.4074")
                                cityPresetButton("上海", lat: "31.2304", lon: "121.4737")
                                cityPresetButton("旧金山", lat: "37.7749", lon: "-122.4194")
                                cityPresetButton("东京", lat: "35.6762", lon: "139.6503")
                            }
                        }
                        .padding(8)
                    }
                }

                GroupBox("网络与电池模拟") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Toggle("Wi-Fi", isOn: $wifiEnabled)
                            Toggle("移动数据", isOn: $mobileDataEnabled)
                            Button("应用开关") {
                                Task {
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "svc", "wifi", wifiEnabled ? "enable" : "disable"])
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "svc", "data", mobileDataEnabled ? "enable" : "disable"])
                                    store.showToast("已更新 Wi-Fi / 移动数据状态")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            if target.isEmulator {
                                Picker("网速", selection: $networkSpeed) {
                                    Text("全速 (full)").tag("full")
                                    Text("4G (lte)").tag("lte")
                                    Text("3G (umts)").tag("umts")
                                    Text("2G (edge)").tag("edge")
                                }
                                .frame(width: 140)
                                .onChange(of: networkSpeed) { _, spd in
                                    Task {
                                        let res = await store.runADB(serial: target.serial, arguments: ["emu", "network", "speed", spd])
                                        store.showToast(res?.exitCode == 0 ? "已切换网络速率: \(spd)" : "切换网络速率失败")
                                    }
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            Text("电量: \(Int(batteryLevel))%")
                                .font(.caption.monospacedDigit())
                                .frame(width: 72, alignment: .leading)
                            Slider(value: $batteryLevel, in: 0...100, step: 1)
                            Toggle("充电中", isOn: $isCharging)
                            Button("应用电量") {
                                Task {
                                    let clamped = min(max(Int(batteryLevel), 0), 100)
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "dumpsys", "battery", "set", "level", "\(clamped)"])
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "dumpsys", "battery", "set", "ac", isCharging ? "1" : "0"])
                                    store.showToast("已模拟电量 \(clamped)%")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("恢复真实") {
                                Task {
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "dumpsys", "battery", "reset"])
                                    store.showToast("已恢复真实电量状态")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                }
            }
        }
        .onAppear {
            presets = store.loadScenePresets()
            workflows = store.loadAutomationWorkflows()
        }
    }

    private var filesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    let parent = (currentRemotePath as NSString).deletingLastPathComponent
                    currentRemotePath = parent.isEmpty ? "/" : parent
                    Task { await reloadFiles() }
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.bordered)
                .disabled(currentRemotePath == "/")

                Text(currentRemotePath)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer()

                Button {
                    pickFileAndPush(to: currentRemotePath)
                } label: {
                    Label("上传到此目录", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await reloadFiles() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingFiles)
            }

            if isLoadingFiles {
                ProgressView("正在读取设备目录...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if remoteFiles.isEmpty {
                Text("当前目录为空或无访问权限")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(remoteFiles) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                            .foregroundStyle(item.isDirectory ? Color.accentColor : .secondary)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.system(.callout, design: .monospaced))
                                .lineLimit(1)
                            Text("\(item.sizeText) · \(item.modifiedText)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if item.isDirectory {
                            Button("打开") {
                                currentRemotePath = item.fullPath
                                Task { await reloadFiles() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button(L10n.pick("下载到导出目录", "Download", language: store.appLanguage)) {
                                Task { await store.pullRemoteFile(item, on: target) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button(role: .destructive) {
                            Task {
                                if await store.deleteRemoteFile(item, on: target) {
                                    await reloadFiles()
                                }
                            }
                        } label: {
                            Image(systemName: "trash")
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
            if remoteFiles.isEmpty {
                await reloadFiles()
            }
        }
    }

    private func cityPresetButton(_ title: String, lat: String, lon: String) -> some View {
        Button(title) {
            mockLat = lat
            mockLon = lon
            if let latD = Double(lat), let lonD = Double(lon) {
                Task {
                    let lonStr = String(format: "%.6f", lonD)
                    let latStr = String(format: "%.6f", latD)
                    let res = await store.runADB(serial: target.serial, arguments: ["emu", "geo", "fix", lonStr, latStr])
                    store.showToast(res?.exitCode == 0 ? "已模拟定位 (\(latStr), \(lonStr))" : "设置模拟定位失败")
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func keyButton(_ title: String, keyCode: String) -> some View {
        Button(title) {
            Task {
                _ = await store.runADB(serial: target.serial, arguments: ["shell", "input", "keyevent", keyCode], logCommand: false)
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
                        Button {
                            store.toggleFavoriteApp(app.packageName)
                        } label: {
                            Image(systemName: store.isFavoriteApp(app.packageName) ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(store.isFavoriteApp(app.packageName) ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)

                        Text(app.packageName)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Button(L10n.pick("清数据重启", "Reset & Run", language: store.appLanguage)) {
                            Task { await store.clearAndRestartApp(packageName: app.packageName, on: target) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(L10n.pick("权限", "Perms", language: store.appLanguage)) {
                            permissionsApp = app
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(L10n.pick("版本", "Ver", language: store.appLanguage)) {
                            Task {
                                if let info = await store.getAppVersionInfo(packageName: app.packageName, on: target) {
                                    store.showToast("\(app.packageName): \(info)")
                                } else {
                                    store.showToast("未获取到版本信息")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("导出 APK") {
                            Task { await store.exportAPK(packageName: app.packageName, on: target) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("强行停止") {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "am", "force-stop", app.packageName])
                                store.showToast(res?.exitCode == 0 ? "已强行停止 \(app.packageName)" : "停止应用失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("清除数据") {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "pm", "clear", app.packageName])
                                store.showToast(res?.exitCode == 0 ? "已清除 \(app.packageName) 数据" : "清除数据失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("卸载", role: .destructive) {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["uninstall", app.packageName])
                                if res?.exitCode == 0 {
                                    store.showToast("已卸载 \(app.packageName)")
                                    await reloadApps()
                                } else {
                                    store.showToast("卸载失败: \(app.packageName)")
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
                    Task {
                        _ = await store.runADB(serial: target.serial, arguments: ["logcat", "-c"], logCommand: false)
                    }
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

    private var performanceTab: some View {
        let lang = store.appLanguage
        let latest = perfSamples.last

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField(L10n.pick("输入要监控的应用包名（如 com.example.app）", "Target package name (e.g. com.example.app)", language: lang), text: $perfPackageName)
                    .textFieldStyle(.roundedBorder)

                if !apps.isEmpty {
                    Menu(L10n.pick("选择应用", "Pick App", language: lang)) {
                        ForEach(apps) { app in
                            Button(app.packageName) {
                                perfPackageName = app.packageName
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }

                Button(isSamplingPerf ? L10n.pick("停止采样", "Stop", language: lang) : L10n.pick("开始采样", "Start", language: lang)) {
                    if isSamplingPerf {
                        stopPerfSampling()
                    } else {
                        startPerfSampling()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(isSamplingPerf ? .orange : nil)
                .disabled(perfPackageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 12) {
                perfMetricCard(
                    title: L10n.pick("内存 (PSS)", "Memory (PSS)", language: lang),
                    value: latest.map { String(format: "%.1f MB", $0.memoryMB) } ?? "-",
                    color: .blue
                )
                perfMetricCard(
                    title: "CPU",
                    value: latest.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "-",
                    color: .green
                )
                perfMetricCard(
                    title: L10n.pick("掉帧 (Janky)", "Janky Frames", language: lang),
                    value: latest.map { "\($0.jankyFrames) / \($0.totalFrames)" } ?? "-",
                    color: .orange
                )
            }

            GroupBox(L10n.pick("内存采样趋势（最近 20 次）", "Memory Trend (Last 20 Samples)", language: lang)) {
                if perfSamples.isEmpty {
                    Text(L10n.pick("点击「开始采样」每 2 秒采集一次性能指标", "Click Start to sample metrics every 2 seconds", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    let maxMem = max(perfSamples.map(\.memoryMB).max() ?? 100, 50)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(Array(perfSamples.enumerated()), id: \.offset) { _, sample in
                            let ratio = CGFloat(sample.memoryMB / maxMem)
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.blue.opacity(0.75))
                                    .frame(width: 18, height: max(8, ratio * 130))
                            }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .bottomLeading)
                    .padding(10)
                }
            }

            Spacer()
        }
        .task {
            if apps.isEmpty {
                await reloadApps()
            }
            if perfPackageName.isEmpty, let first = apps.first {
                perfPackageName = first.packageName
            }
        }
    }

    private func perfMetricCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private func permissionsSheet(for app: InstalledApp) -> some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("运行时权限管理", "Runtime Permissions", language: lang))
                        .font(.headline)
                    Text(app.packageName)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.pick("关闭", "Close", language: lang)) {
                    permissionsApp = nil
                }
                .buttonStyle(.borderless)
            }

            if isLoadingPermissions {
                ProgressView(L10n.pick("正在读取权限...", "Loading permissions...", language: lang))
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else if appPermissions.isEmpty {
                Text(L10n.pick("未检测到运行时权限", "No runtime permissions found", language: lang))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                List($appPermissions) { $perm in
                    Toggle(isOn: Binding(
                        get: { perm.isGranted },
                        set: { newVal in
                            let permName = perm.name
                            perm.isGranted = newVal
                            Task {
                                let ok = await store.setAppPermission(permName, granted: newVal, packageName: app.packageName, on: target)
                                if !ok, let idx = appPermissions.firstIndex(where: { $0.name == permName }) {
                                    appPermissions[idx].isGranted = !newVal
                                }
                            }
                        }
                    )) {
                        Text(perm.name)
                            .font(.system(.caption, design: .monospaced))
                    }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(20)
        .frame(width: 480)
        .task {
            isLoadingPermissions = true
            appPermissions = await store.listAppPermissions(packageName: app.packageName, on: target)
            isLoadingPermissions = false
        }
    }

    private func startPerfSampling() {
        stopPerfSampling()
        let pkg = perfPackageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else { return }
        isSamplingPerf = true
        perfTask = Task {
            while !Task.isCancelled {
                let sample = await store.fetchPerformanceSnapshot(for: pkg, on: target)
                perfSamples.append(sample)
                if perfSamples.count > 20 {
                    perfSamples.removeFirst(perfSamples.count - 20)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func stopPerfSampling() {
        perfTask?.cancel()
        perfTask = nil
        isSamplingPerf = false
    }

    private func reloadFiles() async {
        isLoadingFiles = true
        remoteFiles = await store.listRemoteFiles(at: currentRemotePath, on: target)
        isLoadingFiles = false
    }

    private func reloadApps() async {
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

    private func startLogcat() {
        stopLogcat()
        isStreamingLogcat = true
        logcatProcess = store.startLogcat(for: target.serial, level: logcatLevel) { line in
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

    private func pickFileAndPush(to directory: String) {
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

    private func pickCertAndPush() {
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
