import Foundation
import AppKit
import Observation
import ServiceManagement

@MainActor
@Observable
final class DroidBoxStore {
    var selectedTab: SidebarTab = .emulators
    var storageMode: SDKStorageMode = .isolated
    var keepEmulatorsAliveOnQuit: Bool = true
    var showMenuBarIcon: Bool = true
    var launchAtLogin: Bool = false
    var showRemoteControlBar: Bool = true
    var favoriteAVDNames: Set<String> = []
    var favoriteAppPackages: Set<String> = []
    var menuBarFavoritesOnly: Bool = false
    var appAppearance: AppAppearance = .system
    var appLanguage: AppLanguage = .system
    var outputDirectoryPath: String = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Desktop/DroidBox", isDirectory: true).path

    var envStatus: EnvironmentStatus = EnvironmentStatus()
    var storageBreakdown: StorageBreakdown = StorageBreakdown()
    var avds: [AVDDevice] = []
    var physicalDevices: [PhysicalDevice] = []
    var systemImages: [SystemImagePackage] = []
    var availableProfiles: [DeviceProfile] = [
        DeviceProfile(id: "medium_phone", name: "Medium Phone", subtitle: "标准手机", isTablet: false),
        DeviceProfile(id: "small_phone", name: "Small Phone", subtitle: "小屏手机", isTablet: false),
        DeviceProfile(id: "foldable_1_1", name: "Foldable 1:1", subtitle: "折叠屏 (1:1)", isTablet: false),
        DeviceProfile(id: "foldable_4_3", name: "Foldable 4:3", subtitle: "折叠屏 (4:3)", isTablet: false),
        DeviceProfile(id: "medium_tablet", name: "Medium Tablet", subtitle: "平板", isTablet: true),
        DeviceProfile(id: "small_desktop", name: "Small Desktop", subtitle: "桌面 (小)", isTablet: true),
        DeviceProfile(id: "medium_desktop", name: "Medium Desktop", subtitle: "桌面 (中)", isTablet: true),
        DeviceProfile(id: "large_desktop", name: "Large Desktop", subtitle: "桌面 (大)", isTablet: true)
    ]
    var isLoadingImages: Bool = false
    var availableJDKLTSVersions: [Int] = [25, 21, 17]
    var latestJDKLTSVersion: Int = 25
    var selectedJDKVersion: Int = 25

    var consoleLines: [String] = []
    var showConsoleDrawer: Bool = false
    var showOnboardingSheet: Bool = false
    var showNewAVDSheet: Bool = false
    var showCommandPalette: Bool = false

    var isInitializingEnvironment: Bool = false
    var initializationStepText: String = ""
    var initializationProgress: Double = 0
    var creationStatusText: String = ""
    var toastMessage: String?
    var isUpdatingSDKTools: Bool = false
    var isCheckingAppUpdate: Bool = false
    var availableAppUpdate: AppUpdateInfo? = nil
    var appUpdateStatusMessage: String? = nil
    var pendingAPKReinstall: PendingAPKReinstall? = nil
    var pendingImportBundle: DroidBoxBundle? = nil
    var isImportingBundle: Bool = false
    var recordingAVDNames: Set<String> = []
    var recordingSerials: Set<String> = []
    var activeScrcpySerials: Set<String> = []
    var scrcpyAlwaysOnTop: Bool = false
    var isInstallingScrcpy: Bool = false
    var scrcpyInstallProgress: Double = 0
    var scrcpyInstallStatus: String = ""
    var cleanupCandidates: [DiskCleanupCandidate] = []
    var isScanningCleanup: Bool = false
    var isCleaningDisk: Bool = false
    var downloadMirrorPreset: DownloadMirrorPreset = .direct
    var downloadProxyURL: String = ""
    var githubMirrorPrefix: String = ""
    var aiConfig: AIConfig = AIDiagnosticsService.loadAIConfig()
    var aiDiagnosisTitle: String = ""
    var aiDiagnosisResult: String = ""
    var isAnalyzingWithAI: Bool = false
    var showAIDiagnosisSheet: Bool = false
    var avdLaunchErrors: [String: String] = [:]
    var matrixResults: [MatrixDeviceResult] = []
    var isRunningMatrix: Bool = false
    var matrixProgressSummary: String = ""

    var onlineADBTargets: [ADBTarget] {
        avds.compactMap(\.adbTarget) + physicalDevices.map(\.adbTarget)
    }

    let envManager = EnvironmentManager()
    let runner: any CLIRunning
    var launchedProcesses: [String: Process] = [:]
    var imageInstallTasks: [String: Task<Void, Never>] = [:]
    var scrcpyLaunchTasks: [String: Task<Void, Never>] = [:]
    var screenRecordProcesses: [String: (process: Process, remotePath: String, serial: String, localURL: URL)] = [:]
    var scrcpyProcesses: [String: Process] = [:]
    var scrcpyLaunchedAVDBySerial: [String: String] = [:]
    var pollTask: Task<Void, Never>?

    var hostArch: String { envManager.hostArch }
    var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
    var currentSDKPath: String { envManager.sdkURL(for: storageMode).path }
    var currentAVDPath: String { envManager.avdURL(for: storageMode).path }
    var standardSDKPath: String { envManager.standardSDKURL.path }

    init(runner: any CLIRunning = CLIRunner(), startPolling: Bool = true) {
        self.runner = runner
        loadSavedPreferences()
        seedSystemImagesCatalog()
        refreshAll(initial: true)
        if startPolling {
            startStatusPolling()
        }
    }

    private func loadSavedPreferences() {
        let defaults = UserDefaults.standard
        if let favs = defaults.stringArray(forKey: "droidbox.favoriteAVDNames") {
            favoriteAVDNames = Set(favs)
        }
        if let favApps = defaults.stringArray(forKey: "droidbox.favoriteAppPackages") {
            favoriteAppPackages = Set(favApps)
        }
        if let savedOutDir = defaults.string(forKey: "droidbox.outputDirectoryPath"), !savedOutDir.isEmpty {
            outputDirectoryPath = savedOutDir
        }
        if defaults.object(forKey: "droidbox.menuBarFavoritesOnly") != nil {
            menuBarFavoritesOnly = defaults.bool(forKey: "droidbox.menuBarFavoritesOnly")
        }
        if defaults.object(forKey: "droidbox.showRemoteControlBar") != nil {
            showRemoteControlBar = defaults.bool(forKey: "droidbox.showRemoteControlBar")
        }
        if defaults.object(forKey: "droidbox.scrcpyAlwaysOnTop") != nil {
            scrcpyAlwaysOnTop = defaults.bool(forKey: "droidbox.scrcpyAlwaysOnTop")
        }
        if let rawAppearance = defaults.string(forKey: "droidbox.appAppearance"),
           let parsed = AppAppearance(rawValue: rawAppearance) {
            appAppearance = parsed
        }
        if let rawLang = defaults.string(forKey: "droidbox.appLanguage"),
           let parsedLang = AppLanguage(rawValue: rawLang) {
            appLanguage = parsedLang
            L10n.currentLanguage = parsedLang
        }
        if let savedMode = defaults.string(forKey: "DroidBox.sdkMode") {
            switch savedMode {
            case "standard":
                storageMode = .standardExisting
            case "custom":
                if let path = defaults.string(forKey: "DroidBox.customSDKPath"), !path.isEmpty {
                    storageMode = .custom(path)
                }
            default:
                storageMode = .isolated
            }
        }
        if defaults.object(forKey: "DroidBox.keepAlive") != nil {
            keepEmulatorsAliveOnQuit = defaults.bool(forKey: "DroidBox.keepAlive")
        }
        if defaults.object(forKey: "DroidBox.showMenuBar") != nil {
            showMenuBarIcon = defaults.bool(forKey: "DroidBox.showMenuBar")
        }
        if let rawPreset = defaults.string(forKey: "droidbox.downloadMirrorPreset"),
           let preset = DownloadMirrorPreset(rawValue: rawPreset) {
            downloadMirrorPreset = preset
        }
        if let savedProxy = defaults.string(forKey: "droidbox.downloadProxyURL") {
            downloadProxyURL = savedProxy
        }
        if let savedGH = defaults.string(forKey: "droidbox.githubMirrorPrefix") {
            githubMirrorPrefix = savedGH
        }
        syncDownloadConfigToEnvManager()
    }

    func syncDownloadConfigToEnvManager() {
        envManager.downloadConfig = DownloadNetworkConfig(
            mirrorPreset: downloadMirrorPreset,
            proxyURL: downloadProxyURL,
            githubMirrorPrefix: githubMirrorPrefix
        )
    }

    func saveDownloadNetworkConfig() {
        let defaults = UserDefaults.standard
        defaults.set(downloadMirrorPreset.rawValue, forKey: "droidbox.downloadMirrorPreset")
        defaults.set(downloadProxyURL, forKey: "droidbox.downloadProxyURL")
        defaults.set(githubMirrorPrefix, forKey: "droidbox.githubMirrorPrefix")
        syncDownloadConfigToEnvManager()
    }

    func saveAIConfig() {
        AIDiagnosticsService.saveAIConfig(aiConfig)
    }

    func setStorageMode(_ mode: SDKStorageMode) {
        storageMode = mode
        let defaults = UserDefaults.standard
        switch mode {
        case .isolated:
            defaults.set("isolated", forKey: "DroidBox.sdkMode")
        case .standardExisting:
            defaults.set("standard", forKey: "DroidBox.sdkMode")
        case .custom(let path):
            defaults.set("custom", forKey: "DroidBox.sdkMode")
            defaults.set(path, forKey: "DroidBox.customSDKPath")
        }
        refreshAll()
    }

    func saveBehaviorPreferences() {
        let defaults = UserDefaults.standard
        defaults.set(keepEmulatorsAliveOnQuit, forKey: "DroidBox.keepAlive")
        defaults.set(showMenuBarIcon, forKey: "DroidBox.showMenuBar")
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            refreshLaunchAtLoginStatus()
            showToast(enabled ? "已开启开机自启动" : "已关闭开机自启动")
        } catch {
            refreshLaunchAtLoginStatus()
            showToast("设置开机自启动失败（请从 DroidBox.app 运行）: \(error.localizedDescription)")
        }
    }


    func appendLog(_ line: String) {
        consoleLines.append(line)
        if consoleLines.count > 400 {
            consoleLines.removeFirst(consoleLines.count - 400)
        }
    }

    func showToast(_ message: String) {
        let localized = appLanguage.resolvesToEnglish ? Self.translateToastToEnglish(message) : message
        toastMessage = localized
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if toastMessage == localized {
                toastMessage = nil
            }
        }
    }

    nonisolated static func translateToastToEnglish(_ msg: String) -> String {
        let exactMap: [String: String] = [
            "请先启动模拟器再安装 APK": "Start an emulator before installing an APK",
            "请先启动模拟器": "Please start an emulator first",
            "请先停止模拟器再克隆": "Stop the emulator before cloning",
            "请先停止模拟器再清理用户数据": "Stop the emulator before wiping user data",
            "当前没有已连接的设备": "No connected devices found",
            "当前没有正在运行的模拟器": "No running emulators",
            "ADB 服务已重启": "ADB server restarted",
            "ADB 重启失败，请查看终端日志": "Failed to restart ADB server",
            "未找到 adb 可执行文件": "adb executable not found",
            "未找到 emulator 可执行文件，请检查 SDK 环境": "emulator executable not found",
            "未找到 sdkmanager 命令": "sdkmanager not found",
            "SDK 组件已更新到最新版本": "SDK tools are up to date",
            "SDK 更新完成（部分组件可能无更新）": "SDK update finished",
            "已清除全局代理": "Dynamic HTTP proxy cleared",
            "清除全局代理失败": "Failed to clear HTTP proxy",
            "设置全局代理失败": "Failed to set HTTP proxy",
            "已发送文本到设备": "Text sent to device",
            "发送文本失败": "Failed to send text",
            "开始录屏，再次点击停止并保存": "Recording started; click again to stop and save",
            "导出录屏失败": "Failed to export screen recording",
            "截屏失败": "Screenshot failed",
            "保存快照失败": "Failed to save snapshot",
            "恢复快照失败": "Failed to load snapshot",
            "删除快照失败": "Failed to delete snapshot",
            "已恢复真实电量状态": "Restored real battery state",
            "已开启深色模式": "Dark mode enabled",
            "已关闭深色模式": "Dark mode disabled",
            "切换深色模式失败": "Failed to toggle dark mode",
            "无线配对成功": "Wireless pairing succeeded",
            "无线配对失败，请确认 IP:端口 与配对码": "Wireless pairing failed; check IP:port and code",
            "导出 APK 失败": "Failed to export APK",
            "导出 Bugreport 失败": "Failed to export Bugreport",
            "正在生成 Bugreport（可能需要数十秒）...": "Generating Bugreport (may take a moment)...",
            "重启设备失败": "Failed to reboot device",
            "模拟器启动失败，请查看诊断提示": "Emulator failed to start; see diagnostics"
        ]
        if let mapped = exactMap[msg] { return mapped }

        let prefixMap: [(String, String)] = [
            ("已安装 ", "Installed "),
            ("已取消下载 ", "Canceled download: "),
            ("已卸载 ", "Uninstalled "),
            ("已删除 ", "Deleted "),
            ("已克隆为 ", "Cloned as "),
            ("已创建模拟器 ", "Created emulator "),
            ("截图已保存: ", "Saved screenshot: "),
            ("录屏已保存: ", "Saved recording: "),
            ("Bugreport 已保存: ", "Saved Bugreport: "),
            ("已导出 APK: ", "Exported APK: "),
            ("已下载: ", "Downloaded: "),
            ("APK 安装成功: ", "Installed APK: "),
            ("文件传输失败: ", "Failed to push file: "),
            ("已传至 ", "Pushed to "),
            ("已连接无线设备 ", "Connected wireless device "),
            ("无线连接失败: ", "Failed to connect: "),
            ("已断开 ", "Disconnected "),
            ("已设置全局代理: ", "Set HTTP proxy: "),
            ("已应用调试预设", "Applied preset ")
        ]
        for (zhPrefix, enPrefix) in prefixMap where msg.hasPrefix(zhPrefix) {
            return enPrefix + String(msg.dropFirst(zhPrefix.count))
        }
        return msg
    }

    func refreshAll(userInitiated: Bool = false, initial: Bool = false) {
        try? envManager.ensureBaseDirectories(for: storageMode)
        refreshLaunchAtLoginStatus()
        refreshInstalledImages()
        let mode = storageMode
        Task {
            let inspectedStatus = await envManager.inspectStatus(for: mode)
            guard storageMode == mode else { return }
            envStatus = inspectedStatus
            if initial && !envStatus.isReady {
                showOnboardingSheet = true
            }
            await refreshJDKLTSVersions()
            await refreshAVDs()
            await refreshSystemImagesFromCLI()
            await refreshProfilesFromCLI()
            storageBreakdown = await envManager.computeStorageBreakdownAsync(for: mode)
            if userInitiated {
                if !envStatus.hasAndroidCLI {
                    showOnboardingSheet = true
                    showToast("未找到 cmdline-tools，请先初始化环境")
                } else {
                    showToast("已刷新设备与系统镜像列表")
                }
            }
        }
    }


    func commitRefreshSnapshot(
        avds updatedAVDs: [AVDDevice],
        physicalDevices updatedPhysicalDevices: [PhysicalDevice],
        avdLaunchErrors updatedLaunchErrors: [String: String]
    ) {
        if avds != updatedAVDs {
            avds = updatedAVDs
        }
        if physicalDevices != updatedPhysicalDevices {
            physicalDevices = updatedPhysicalDevices
        }
        if avdLaunchErrors != updatedLaunchErrors {
            avdLaunchErrors = updatedLaunchErrors
        }
    }


    func startStatusPolling() {
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                await refreshAVDs()
            }
        }
    }


    func terminateManagedProcessesIfNeeded() {
        pollTask?.cancel()
        pollTask = nil
        for (_, task) in scrcpyLaunchTasks {
            task.cancel()
        }
        scrcpyLaunchTasks.removeAll()
        for (_, proc) in scrcpyProcesses where proc.isRunning {
            proc.terminate()
        }
        scrcpyProcesses.removeAll()
        scrcpyLaunchedAVDBySerial.removeAll()
        activeScrcpySerials.removeAll()
        guard !keepEmulatorsAliveOnQuit else { return }
        for (_, proc) in launchedProcesses where proc.isRunning {
            proc.terminate()
        }
    }
}
