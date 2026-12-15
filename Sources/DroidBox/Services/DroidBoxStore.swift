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
    var avdLaunchErrors: [String: String] = [:]

    private let envManager = EnvironmentManager()
    private let runner: any CLIRunning
    private var launchedProcesses: [String: Process] = [:]
    private var imageInstallTasks: [String: Task<Void, Never>] = [:]
    private var screenRecordProcesses: [String: (process: Process, remotePath: String, serial: String, localURL: URL)] = [:]
    private var pollTask: Task<Void, Never>?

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

    private func seedSystemImagesCatalog() {
        let arch = envManager.hostArch
        systemImages = [
            SystemImagePackage(
                title: "Android 16 (API 36)",
                apiLevel: 36,
                formFactor: .phone,
                tag: .googlePlay,
                packagePath: "system-images/android-36/google_apis_playstore/\(arch)",
                sizeDescription: "Google Play ARM 64 v8a System Image",
                isInstalled: false
            ),
            SystemImagePackage(
                title: "Android 15 (API 35)",
                apiLevel: 35,
                formFactor: .phone,
                tag: .googlePlay,
                packagePath: "system-images/android-35/google_apis_playstore/\(arch)",
                sizeDescription: "Google Play ARM 64 v8a System Image",
                isInstalled: false
            ),
            SystemImagePackage(
                title: "Android 15 (API 35)",
                apiLevel: 35,
                formFactor: .phone,
                tag: .googleAPIs,
                packagePath: "system-images/android-35/google_apis/\(arch)",
                sizeDescription: "Google APIs ARM 64 v8a System Image",
                isInstalled: false
            ),
            SystemImagePackage(
                title: "Android 14 (API 34)",
                apiLevel: 34,
                formFactor: .phone,
                tag: .googleAPIs,
                packagePath: "system-images/android-34/google_apis/\(arch)",
                sizeDescription: "Google APIs ARM 64 v8a System Image",
                isInstalled: false
            )
        ]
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

    func refreshJDKLTSVersions() async {
        let info = await envManager.fetchAvailableJDKLTSReleases()
        availableJDKLTSVersions = info.versions
        latestJDKLTSVersion = info.latestLTS
        if !availableJDKLTSVersions.contains(selectedJDKVersion) {
            selectedJDKVersion = info.latestLTS
        }
    }

    private func refreshInstalledImages() {
        let sdk = envManager.sdkURL(for: storageMode)
        let fm = FileManager.default
        let separators = CharacterSet(charactersIn: "/;")
        for idx in systemImages.indices {
            let parts = systemImages[idx].packagePath.components(separatedBy: separators).filter { !$0.isEmpty }
            var dir = sdk
            for part in parts {
                dir = dir.appendingPathComponent(part, isDirectory: true)
            }
            systemImages[idx].isInstalled = fm.fileExists(atPath: dir.path)
        }
    }

    func refreshSystemImagesFromCLI() async {
        guard let androidCLI = envManager.androidCLIPath(for: storageMode) else {
            appendLog("提示: 未找到 android CLI，跳过在线镜像列表刷新")
            return
        }
        isLoadingImages = true
        defer { isLoadingImages = false }

        let env = envManager.buildEnvironment(for: storageMode)
        let pattern = "system-images/*/\(hostArch)"
        appendLog("$ \(androidCLI) sdk list --sdk=\(currentSDKPath) --all \(pattern)")
        guard let res = try? await runner.run(
            executablePath: androidCLI,
            arguments: ["sdk", "list", "--sdk=\(currentSDKPath)", "--all", pattern],
            environment: env
        ) else {
            appendLog("错误: 执行 android sdk list 失败")
            return
        }

        if res.exitCode != 0 {
            appendLog("android sdk list 退出码 \(res.exitCode): \(res.combinedOutput)")
            return
        }

        let parsed = Self.parseAndroidSDKListOutput(res.stdout, existingInstalling: systemImages.filter(\.isInstalling))
        if !parsed.isEmpty {
            systemImages = parsed
        }
    }

    nonisolated static func parseAndroidSDKListOutput(
        _ output: String,
        existingInstalling: [SystemImagePackage]
    ) -> [SystemImagePackage] {
        enum Section { case none, installed, available }
        var section: Section = .none
        var byPath: [String: SystemImagePackage] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("Installed packages:") {
                section = .installed
                continue
            }
            if trimmed.hasPrefix("Available packages:") {
                section = .available
                continue
            }
            guard section != .none, trimmed.hasPrefix("system-images/") else { continue }

            // Format: "<path>   <version>   <description>"
            let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true) { $0 == " " || $0 == "\t" }
            guard let pkgPath = parts.first.map(String.init) else { continue }
            let version = parts.count > 1 ? String(parts[1]) : ""
            let desc = parts.count > 2 ? String(parts[2]).trimmingCharacters(in: .whitespaces) : ""

            let pathComps = pkgPath.split(separator: "/").map(String.init)
            guard pathComps.count >= 4 else { continue }
            let apiStr = pathComps[1].replacingOccurrences(of: "android-", with: "")
            let apiLevel = Int(apiStr) ?? 0
            let variant = pathComps[2]

            let formFactor: ImageFormFactor
            if variant.contains("tablet") {
                formFactor = .tablet
            } else if variant.contains("desktop") {
                formFactor = .desktop
            } else if variant.contains("tv") {
                formFactor = .tv
            } else if variant.contains("wear") {
                formFactor = .wear
            } else if variant.contains("automotive") || variant.contains("xr") || variant.contains("glasses") {
                formFactor = .autoXR
            } else {
                formFactor = .phone
            }

            let tag: ImageTag
            if variant.contains("playstore") {
                tag = .googlePlay
            } else if variant.contains("google_apis") || variant == "google_atd" || variant.hasPrefix("google-") {
                tag = .googleAPIs
            } else if variant == "default" || variant == "aosp_atd" {
                tag = .aosp
            } else {
                tag = .other
            }

            let title = apiLevel > 0 ? "API \(apiLevel) (\(pathComps[1]))" : pathComps[1]
            let isInstalled = (section == .installed) || (byPath[pkgPath]?.isInstalled == true)
            let installingMatch = existingInstalling.first(where: { $0.packagePath == pkgPath })

            byPath[pkgPath] = SystemImagePackage(
                title: title,
                apiLevel: apiLevel,
                formFactor: formFactor,
                tag: tag,
                packagePath: pkgPath,
                sizeDescription: desc.isEmpty ? "v\(version)" : "v\(version) · \(desc)",
                isInstalled: isInstalled,
                isInstalling: installingMatch?.isInstalling ?? false,
                progress: installingMatch?.progress ?? 0
            )
        }

        return byPath.values.sorted {
            if $0.apiLevel != $1.apiLevel { return $0.apiLevel > $1.apiLevel }
            if $0.isInstalled != $1.isInstalled { return $0.isInstalled && !$1.isInstalled }
            return $0.packagePath < $1.packagePath
        }
    }

    func refreshProfilesFromCLI() async {
        guard let androidCLI = envManager.androidCLIPath(for: storageMode) else { return }
        let env = envManager.buildEnvironment(for: storageMode)
        guard let res = try? await runner.run(
            executablePath: androidCLI,
            arguments: ["emulator", "create", "--sdk=\(currentSDKPath)", "--list-profiles"],
            environment: env
        ), res.exitCode == 0 else {
            return
        }

        let lines = res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Available") && !$0.hasPrefix("INFO") && !$0.hasPrefix("WARNING") }

        guard !lines.isEmpty else { return }
        availableProfiles = lines.map { id in
            let pretty = id.split(separator: "_").map { $0.capitalized }.joined(separator: " ")
            let isTablet = id.contains("tablet") || id.contains("desktop") || id.contains("foldable")
            return DeviceProfile(id: id, name: pretty, subtitle: id, isTablet: isTablet)
        }
    }

    func refreshAVDs() async {
        let avdNames = await fetchAVDNames()
        let runningSnapshot = await fetchRunningEmulatorMap()

        let diskSizes = await envManager.avdDirectorySizes(for: avdNames, mode: storageMode)
        var updated: [AVDDevice] = []
        var updatedLaunchErrors = avdLaunchErrors
        for name in avdNames {
            let meta = readAVDMetadata(name: name)
            var state: AVDRunState = .stopped
            if let serial = runningSnapshot.runningSerials[name] {
                state = .running(serial: serial)
                updatedLaunchErrors.removeValue(forKey: name)
            } else if let existing = avds.first(where: { $0.name == name }),
                      case .starting = existing.state,
                      launchedProcesses[name]?.isRunning == true {
                state = .starting
            } else {
                launchedProcesses.removeValue(forKey: name)
            }
            let diskBytes = diskSizes[name] ?? 0
            updated.append(AVDDevice(
                name: name,
                profileName: meta.profileName,
                apiDisplay: meta.apiDisplay,
                arch: meta.arch,
                isTablet: meta.isTablet,
                state: state,
                diskSizeBytes: diskBytes
            ))
        }

        commitRefreshSnapshot(
            avds: updated,
            physicalDevices: runningSnapshot.physicalDevices,
            avdLaunchErrors: updatedLaunchErrors
        )
    }

    private func commitRefreshSnapshot(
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

    private func fetchAVDNames() async -> [String] {
        try? envManager.ensureBaseDirectories(for: storageMode)
        let env = envManager.buildEnvironment(for: storageMode)
        if let androidCLI = envManager.androidCLIPath(for: storageMode) {
            if let res = try? await runner.run(
                executablePath: androidCLI,
                arguments: ["emulator", "list", "--sdk=\(currentSDKPath)"],
                environment: env
            ), res.exitCode == 0 {
                let names = res.stdout
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter {
                        !$0.isEmpty &&
                        !$0.hasPrefix("INFO") &&
                        !$0.hasPrefix("WARNING") &&
                        !$0.hasPrefix("Downloading") &&
                        !$0.hasPrefix("Unpacking") &&
                        !$0.hasPrefix("Terms") &&
                        !$0.hasPrefix("http") &&
                        !$0.hasPrefix("Google") &&
                        !$0.hasPrefix("Disable") &&
                        !$0.hasPrefix("Tip:")
                    }
                if !names.isEmpty {
                    return names
                }
            }
        }

        if let emulatorPath = envManager.emulatorPath(for: storageMode) {
            if let res = try? await runner.run(
                executablePath: emulatorPath,
                arguments: ["-list-avds"],
                environment: env
            ), res.exitCode == 0 {
                let names = res.stdout
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !$0.hasPrefix("INFO") && !$0.hasPrefix("WARNING") }
                if !names.isEmpty {
                    return names
                }
            }
        }

        // Fallback: scan AVD directory for *.ini files
        let avdDir = envManager.avdURL(for: storageMode)
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: avdDir, includingPropertiesForKeys: nil) else {
            return []
        }
        return items
            .filter { $0.pathExtension == "ini" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    private func readAVDMetadata(name: String) -> (profileName: String, apiDisplay: String, arch: String, isTablet: Bool) {
        let configURL = envManager.avdURL(for: storageMode)
            .appendingPathComponent("\(name).avd", isDirectory: true)
            .appendingPathComponent("config.ini")

        guard let content = try? String(contentsOf: configURL, encoding: .utf8) else {
            return ("Android Device", "Android", envManager.hostArch, false)
        }

        var dict: [String: String] = [:]
        for line in content.components(separatedBy: .newlines) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                dict[String(parts[0]).trimmingCharacters(in: .whitespaces)] =
                    String(parts[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        let hwDevice = dict["hw.device.name"] ?? "Android Device"
        let arch = dict["abi.type"] ?? envManager.hostArch
        let sysdir = dict["image.sysdir.1"] ?? ""
        var apiDisplay = "Android"
        if let range = sysdir.range(of: #"android-\d+"#, options: .regularExpression) {
            let apiStr = String(sysdir[range]).replacingOccurrences(of: "android-", with: "API ")
            apiDisplay = apiStr
        }
        let isTablet = hwDevice.lowercased().contains("tablet")
        return (hwDevice, apiDisplay, arch, isTablet)
    }

    private func fetchRunningEmulatorMap() async -> (runningSerials: [String: String], physicalDevices: [PhysicalDevice]) {
        guard let adbPath = envManager.adbPath(for: storageMode) else {
            return ([:], [])
        }
        let env = envManager.buildEnvironment(for: storageMode)
        guard let res = try? await runner.run(executablePath: adbPath, arguments: ["devices", "-l"], environment: env),
              res.exitCode == 0 else {
            return ([:], [])
        }

        let physicalDevices = Self.parsePhysicalDevices(from: res.stdout)

        var serials: [String] = []
        for line in res.stdout.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("emulator-") && (trimmed.contains("\tdevice") || trimmed.contains(" device ")) {
                if let serial = trimmed.split(whereSeparator: { $0.isWhitespace }).first {
                    serials.append(String(serial))
                }
            }
        }

        var map: [String: String] = [:]
        for serial in serials {
            if let nameRes = try? await runner.run(
                executablePath: adbPath,
                arguments: ["-s", serial, "emu", "avd", "name"],
                environment: env
            ), nameRes.exitCode == 0 {
                let firstLine = nameRes.stdout
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty && $0 != "OK" }
                if let avdName = firstLine {
                    map[avdName] = serial
                }
            }
        }
        return (map, physicalDevices)
    }

    private func startStatusPolling() {
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                await refreshAVDs()
            }
        }
    }

    // MARK: - Environment Initialization

    func initializeIsolatedEnvironment(installOptionalJDK: Bool = false) async {
        guard !isInitializingEnvironment else { return }
        isInitializingEnvironment = true
        initializationProgress = 0.05
        initializationStepText = "正在创建专属目录..."
        appendLog("$ 初始化环境: \(currentSDKPath)")

        do {
            try envManager.ensureBaseDirectories(for: storageMode)
            let sdkURL = envManager.sdkURL(for: storageMode)

            if installOptionalJDK && storageMode == .isolated {
                initializationProgress = 0.15
                initializationStepText = "正在下载并安装独立 JDK \(selectedJDKVersion)..."
                try await envManager.downloadAndInstallTemurinJDK(majorVersion: selectedJDKVersion, runner: runner) { [weak self] msg in
                    Task { @MainActor in
                        self?.initializationStepText = msg
                        self?.appendLog(msg)
                    }
                }
            }

            initializationProgress = 0.35
            initializationStepText = "正在下载并配置 Command-line Tools..."
            try await envManager.downloadAndInstallCmdlineTools(to: sdkURL, runner: runner) { [weak self] msg in
                Task { @MainActor in
                    self?.initializationStepText = msg
                    self?.appendLog(msg)
                }
            }

            initializationProgress = 0.65
            initializationStepText = "正在安装 platform-tools 与 emulator（已自动确认协议）..."
            try await installSDKPackages(["platform-tools", "emulator"])

            initializationProgress = 1.0
            initializationStepText = "环境初始化完成"
            refreshAll()
            showOnboardingSheet = false
            showToast("Android 运行环境已就绪")
        } catch {
            appendLog("错误: \(error.localizedDescription)")
            showToast("初始化失败: \(error.localizedDescription)")
        }

        isInitializingEnvironment = false
    }

    func installOptionalIsolatedJDK() async {
        guard !isInitializingEnvironment else { return }
        isInitializingEnvironment = true
        let targetVersion = selectedJDKVersion
        initializationProgress = 0.2
        initializationStepText = "正在下载独立 JDK \(targetVersion)..."
        do {
            try envManager.ensureBaseDirectories(for: .isolated)
            try await envManager.downloadAndInstallTemurinJDK(majorVersion: targetVersion, runner: runner) { [weak self] msg in
                Task { @MainActor in
                    self?.initializationStepText = msg
                    self?.appendLog(msg)
                }
            }
            initializationProgress = 1.0
            initializationStepText = "独立 JDK \(targetVersion) 安装完成"
            refreshAll()
            showToast("已安装独立 JDK \(targetVersion)")
        } catch {
            appendLog("错误: \(error.localizedDescription)")
            showToast("安装 JDK \(targetVersion) 失败: \(error.localizedDescription)")
        }
        isInitializingEnvironment = false
    }

    private func installSDKPackages(_ packages: [String], onProgress: (@MainActor (Double) -> Void)? = nil) async throws {
        let env = envManager.buildEnvironment(for: storageMode)

        if let androidCLI = envManager.androidCLIPath(for: storageMode) {
            appendLog("$ android sdk install --sdk=\(currentSDKPath) \(packages.joined(separator: " "))")
            let res = try await runner.run(
                executablePath: androidCLI,
                arguments: ["sdk", "install", "--sdk=\(currentSDKPath)"] + packages,
                environment: env,
                autoAcceptLicenses: true
            ) { [weak self] line in
                Task { @MainActor in
                    self?.appendLog(line)
                    if let pct = Self.parsePercentage(from: line) {
                        onProgress?(pct)
                    }
                }
            }
            if res.exitCode == 0 { return }
        }

        guard let sdkManager = envManager.sdkManagerPath(for: storageMode) else {
            throw NSError(domain: "DroidBox", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "未找到 android 或 sdkmanager 命令，请先安装 Command-line Tools"
            ])
        }

        appendLog("$ sdkmanager --install \(packages.joined(separator: " "))")
        let res = try await runner.run(
            executablePath: sdkManager,
            arguments: ["--sdk_root=\(currentSDKPath)"] + packages,
            environment: env,
            autoAcceptLicenses: true
        ) { [weak self] line in
            Task { @MainActor in
                self?.appendLog(line)
                if let pct = Self.parsePercentage(from: line) {
                    onProgress?(pct)
                }
            }
        }

        if res.exitCode != 0 {
            throw NSError(domain: "DroidBox", code: Int(res.exitCode), userInfo: [
                NSLocalizedDescriptionKey: res.combinedOutput.isEmpty ? "SDK 组件安装失败" : res.combinedOutput
            ])
        }
    }

    nonisolated static func parsePercentage(from line: String) -> Double? {
        guard let range = line.range(of: #"(\d{1,3})%"#, options: .regularExpression) else { return nil }
        let digits = line[range].replacingOccurrences(of: "%", with: "")
        guard let val = Double(digits) else { return nil }
        return min(max(val / 100.0, 0), 1)
    }

    // MARK: - System Images

    func installSystemImage(_ pkg: SystemImagePackage) async {
        guard let index = systemImages.firstIndex(where: { $0.id == pkg.id }) else { return }
        imageInstallTasks[pkg.id]?.cancel()
        systemImages[index].isInstalling = true
        systemImages[index].progress = 0.05

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.installSDKPackages([pkg.packagePath]) { [weak self] pct in
                    guard let self, let idx = self.systemImages.firstIndex(where: { $0.id == pkg.id }) else { return }
                    self.systemImages[idx].progress = max(self.systemImages[idx].progress, pct)
                }
                if Task.isCancelled { return }
                if let idx = self.systemImages.firstIndex(where: { $0.id == pkg.id }) {
                    self.systemImages[idx].isInstalled = true
                    self.systemImages[idx].progress = 1.0
                    self.systemImages[idx].isInstalling = false
                }
                self.refreshAll()
                self.showToast("已安装 \(pkg.title)")
            } catch is CancellationError {
                if let idx = self.systemImages.firstIndex(where: { $0.id == pkg.id }) {
                    self.systemImages[idx].isInstalling = false
                    self.systemImages[idx].progress = 0
                }
                self.showToast("已取消下载 \(pkg.title)")
            } catch {
                if Task.isCancelled { return }
                if let idx = self.systemImages.firstIndex(where: { $0.id == pkg.id }) {
                    self.systemImages[idx].isInstalling = false
                    self.systemImages[idx].progress = 0
                }
                self.showToast("安装镜像失败: \(error.localizedDescription)")
            }
            self.imageInstallTasks.removeValue(forKey: pkg.id)
        }
        imageInstallTasks[pkg.id] = task
        await task.value
    }

    func cancelSystemImageInstall(_ pkg: SystemImagePackage) {
        imageInstallTasks[pkg.id]?.cancel()
        imageInstallTasks.removeValue(forKey: pkg.id)
        if let idx = systemImages.firstIndex(where: { $0.id == pkg.id }) {
            systemImages[idx].isInstalling = false
            systemImages[idx].progress = 0
        }
        appendLog("$ 已取消下载镜像 \(pkg.packagePath)")
    }

    func uninstallSystemImage(_ pkg: SystemImagePackage) async {
        let env = envManager.buildEnvironment(for: storageMode)
        var succeeded = false

        if let androidCLI = envManager.androidCLIPath(for: storageMode) {
            appendLog("$ android sdk uninstall --sdk=\(currentSDKPath) \(pkg.packagePath)")
            if let res = try? await runner.run(
                executablePath: androidCLI,
                arguments: ["sdk", "uninstall", "--sdk=\(currentSDKPath)", pkg.packagePath],
                environment: env
            ) {
                for line in res.combinedOutput.components(separatedBy: .newlines) where !line.isEmpty {
                    appendLog(line)
                }
                if res.exitCode == 0 {
                    succeeded = true
                }
            }
        }

        if !succeeded, let sdkManager = envManager.sdkManagerPath(for: storageMode) {
            appendLog("$ sdkmanager --uninstall \(pkg.packagePath)")
            if let res = try? await runner.run(
                executablePath: sdkManager,
                arguments: ["--uninstall", "--sdk_root=\(currentSDKPath)", pkg.packagePath],
                environment: env
            ) {
                for line in res.combinedOutput.components(separatedBy: .newlines) where !line.isEmpty {
                    appendLog(line)
                }
                if res.exitCode == 0 {
                    succeeded = true
                }
            }
        }

        if succeeded {
            if let idx = systemImages.firstIndex(where: { $0.id == pkg.id }) {
                systemImages[idx].isInstalled = false
                systemImages[idx].progress = 0
            }
            refreshAll()
            showToast("已卸载 \(pkg.title)")
        } else {
            showToast("卸载镜像失败，请检查日志")
        }
    }

    func updateSDKTools() async {
        guard !isUpdatingSDKTools else { return }
        guard let sdkManager = envManager.sdkManagerPath(for: storageMode) else {
            showToast("未找到 sdkmanager 命令")
            return
        }
        isUpdatingSDKTools = true
        defer { isUpdatingSDKTools = false }

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ sdkmanager --update --sdk_root=\(currentSDKPath)")
        do {
            let res = try await runner.run(
                executablePath: sdkManager,
                arguments: ["--update", "--sdk_root=\(currentSDKPath)"],
                environment: env,
                autoAcceptLicenses: true
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            refreshAll()
            if res.exitCode == 0 {
                showToast("SDK 组件已更新到最新版本")
            } else {
                showToast("SDK 更新完成（部分组件可能无更新）")
            }
        } catch {
            showToast("更新 SDK 失败: \(error.localizedDescription)")
        }
    }

    // MARK: - AVD Lifecycle

    func createAVD(name: String, profileId: String, packagePath: String) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        guard !cleanName.isEmpty else { return }

        if avds.contains(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
            showToast("已存在同名模拟器「\(cleanName)」，请更换设备名称")
            return
        }

        let existingAVDNames = Set(avds.map(\.name))
        creationStatusText = "正在准备创建模拟器..."
        let env = envManager.buildEnvironment(for: storageMode)
        do {
            try envManager.ensureBaseDirectories(for: storageMode)

            if envStatus.hasJava, let avdManager = envManager.avdManagerPath(for: storageMode) {
                let semicolonPkg = packagePath.replacingOccurrences(of: "/", with: ";")
                appendLog("$ avdmanager create avd -n \(cleanName) -k \(semicolonPkg) -d \(profileId)")
                creationStatusText = "正在使用已选镜像创建设备..."
                let res = try await runner.run(
                    executablePath: avdManager,
                    arguments: ["create", "avd", "-n", cleanName, "-k", semicolonPkg, "-d", profileId],
                    environment: env,
                    autoAcceptLicenses: true
                ) { [weak self] line in
                    Task { @MainActor in
                        self?.appendLog(line)
                        self?.creationStatusText = line
                    }
                }
                if res.exitCode == 0 {
                    ensureHardwareKeyboardEnabled(for: cleanName)
                    await refreshAVDs()
                    creationStatusText = ""
                    showToast("已创建模拟器 \(cleanName)")
                    return
                }
            }

            if let androidCLI = envManager.androidCLIPath(for: storageMode) {
                appendLog("$ android emulator create --sdk=\(currentSDKPath) \(profileId)")
                creationStatusText = "正在调用 android CLI 创建（若未装默认镜像可能会先下载）..."
                let res = try await runner.run(
                    executablePath: androidCLI,
                    arguments: ["emulator", "create", "--sdk=\(currentSDKPath)", profileId],
                    environment: env,
                    autoAcceptLicenses: true
                ) { [weak self] line in
                    Task { @MainActor in
                        self?.appendLog(line)
                        self?.creationStatusText = line
                    }
                }
                if res.exitCode == 0 {
                    await refreshAVDs()
                    for avd in avds where !existingAVDNames.contains(avd.name) {
                        ensureHardwareKeyboardEnabled(for: avd.name)
                    }
                    creationStatusText = ""
                    showToast("已基于 \(profileId) 创建模拟器")
                    return
                }
                throw NSError(domain: "DroidBox", code: Int(res.exitCode), userInfo: [
                    NSLocalizedDescriptionKey: res.combinedOutput
                ])
            } else {
                showToast("未找到 android 或 avdmanager 工具")
            }
        } catch {
            showToast("创建失败: \(error.localizedDescription)")
        }
        creationStatusText = ""
    }

    func quickCreateRecommendedAVD() async {
        guard envStatus.isReady else {
            showOnboardingSheet = true
            return
        }
        let targetPkg = systemImages.first(where: { $0.isInstalled && $0.formFactor == .phone })?.packagePath
            ?? systemImages.first(where: { $0.formFactor == .phone })?.packagePath
            ?? "system-images/android-35/google_apis/\(hostArch)"

        if !systemImages.contains(where: { $0.packagePath == targetPkg && $0.isInstalled }) {
            creationStatusText = L10n.pick("正在下载推荐系统镜像...", "Downloading recommended system image...", language: appLanguage)
            showToast(L10n.pick("正在下载推荐系统镜像并创建模拟器...", "Downloading image & creating emulator...", language: appLanguage))
            do {
                try await installSDKPackages([targetPkg])
            } catch {
                creationStatusText = ""
                showToast(L10n.pick("下载推荐镜像失败: \(error.localizedDescription)", "Failed to download image: \(error.localizedDescription)", language: appLanguage))
                return
            }
        }

        let baseName = "medium_phone_API_35"
        var finalName = baseName
        var counter = 2
        while avds.contains(where: { $0.name.caseInsensitiveCompare(finalName) == .orderedSame }) {
            finalName = "\(baseName)_\(counter)"
            counter += 1
        }

        await createAVD(name: finalName, profileId: "medium_phone", packagePath: targetPkg)
        if let created = avds.first(where: { $0.name == finalName }) {
            startAVD(created, option: .normal)
        }
    }

    func startAVD(_ avd: AVDDevice, option: LaunchOption = .normal) {
        avdLaunchErrors.removeValue(forKey: avd.name)

        guard let emulatorPath = envManager.emulatorPath(for: storageMode) else {
            let msg = "未找到 emulator 可执行文件，请检查 SDK 环境"
            avdLaunchErrors[avd.name] = msg
            showToast(msg)
            return
        }

        if let missingSysDir = missingSystemImagePath(for: avd.name) {
            appendLog("错误: 找不到系统镜像目录 \(missingSysDir)")
            let msg = "找不到依赖的系统镜像，请先在「系统镜像」中安装或重新创建。"
            avdLaunchErrors[avd.name] = msg
            showToast(msg)
            return
        }

        if let idx = avds.firstIndex(where: { $0.name == avd.name }) {
            avds[idx].state = .starting
        }

        var args = ["-avd", avd.name]
        switch option {
        case .normal:
            break
        case .coldBoot:
            args.append("-no-snapshot-load")
        case .headless:
            args.append("-no-window")
        case .wipeData:
            args.append("-wipe-data")
        }

        let launchConfig = loadLaunchConfig(for: avd.name)
        let proxy = launchConfig.httpProxy.trimmingCharacters(in: .whitespacesAndNewlines)
        if !proxy.isEmpty {
            args.append(contentsOf: ["-http-proxy", proxy])
        }
        let dns = launchConfig.dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dns.isEmpty {
            args.append(contentsOf: ["-dns-server", dns])
        }
        let gpu = launchConfig.gpuOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !gpu.isEmpty {
            args.append(contentsOf: ["-gpu", gpu])
        }
        if launchConfig.noAudio {
            args.append("-no-audio")
        }
        if launchConfig.noSnapshotLoad && !args.contains("-no-snapshot-load") {
            args.append("-no-snapshot-load")
        }
        let extra = launchConfig.extraArgs
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        if !extra.isEmpty {
            args.append(contentsOf: extra)
        }

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ emulator \(args.joined(separator: " "))")

        final class RecentLines: @unchecked Sendable {
            private let lock = NSLock()
            private var lines: [String] = []
            func append(_ line: String) {
                lock.lock()
                lines.append(line)
                if lines.count > 30 { lines.removeFirst(lines.count - 30) }
                lock.unlock()
            }
            func all() -> [String] {
                lock.lock()
                let copy = lines
                lock.unlock()
                return copy
            }
        }

        let recentLines = RecentLines()

        do {
            let proc = try runner.launchDetached(
                executablePath: emulatorPath,
                arguments: args,
                environment: env
            ) { [weak self] line in
                recentLines.append(line)
                Task { @MainActor in self?.appendLog(line) }
            }
            launchedProcesses[avd.name] = proc
            proc.terminationHandler = { [weak self] terminatedProc in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.launchedProcesses.removeValue(forKey: avd.name)
                    if let idx = self.avds.firstIndex(where: { $0.name == avd.name }) {
                        if case .starting = self.avds[idx].state, terminatedProc.terminationStatus != 0 {
                            self.avdLaunchErrors[avd.name] = Self.diagnoseEmulatorFailure(
                                lines: recentLines.all(),
                                exitCode: terminatedProc.terminationStatus
                            )
                        }
                        self.avds[idx].state = .stopped
                    }
                    await self.refreshAVDs()
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(2))
                if !proc.isRunning && proc.terminationStatus != 0 {
                    let diag = Self.diagnoseEmulatorFailure(lines: recentLines.all(), exitCode: proc.terminationStatus)
                    self.avdLaunchErrors[avd.name] = diag
                    if let idx = self.avds.firstIndex(where: { $0.name == avd.name }) {
                        self.avds[idx].state = .stopped
                    }
                    self.launchedProcesses.removeValue(forKey: avd.name)
                    self.showToast("模拟器启动失败，请查看诊断提示")
                    return
                }
                await refreshAVDs()
            }
        } catch {
            if let idx = avds.firstIndex(where: { $0.name == avd.name }) {
                avds[idx].state = .stopped
            }
            let msg = "启动失败: \(error.localizedDescription)"
            avdLaunchErrors[avd.name] = msg
            showToast(msg)
        }
    }

    nonisolated static func diagnoseEmulatorFailure(lines: [String], exitCode: Int32) -> String {
        let joined = lines.joined(separator: "\n").lowercased()
        if joined.contains("multiple emulator instances") || joined.contains("lock") {
            return "设备文件被锁定，可能已有实例正在运行或上次未正常退出。"
        }
        if joined.contains("hvf") || joined.contains("hypervisor") || joined.contains("haxm") || joined.contains("kvm") {
            return "虚拟化加速 (HVF) 初始化失败，请检查系统虚拟化权限或镜像架构是否匹配。"
        }
        if joined.contains("no space") || joined.contains("enospc") || joined.contains("not enough disk") {
            return "磁盘空间不足，请清理系统镜像或释放可用存储空间后重试。"
        }
        if joined.contains("vulkan") || joined.contains("opengl") || joined.contains("gpu") {
            return "GPU 渲染初始化失败，建议在「硬件配置」中将 GPU 模式切换为 swiftshader_indirect。"
        }
        if let lastError = lines.last(where: {
            let l = $0.lowercased()
            return l.contains("error") || l.contains("fatal") || l.contains("panic") || l.contains("failed")
        }) {
            return lastError
        }
        return "模拟器异常退出 (退出码 \(exitCode))，请展开底部终端日志查看详情。"
    }

    func loadLaunchConfig(for avdName: String) -> AVDLaunchConfig {
        let key = "droidbox.launchConfig.\(avdName)"
        guard let data = UserDefaults.standard.data(forKey: key),
              let config = try? JSONDecoder().decode(AVDLaunchConfig.self, from: data) else {
            return AVDLaunchConfig()
        }
        return config
    }

    func saveLaunchConfig(_ config: AVDLaunchConfig, for avdName: String) {
        let key = "droidbox.launchConfig.\(avdName)"
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func wipeAVDUserData(_ avd: AVDDevice) async {
        if avd.state.isRunning {
            showToast("请先停止模拟器再清理用户数据")
            return
        }
        let fm = FileManager.default
        let avdFolder = envManager.avdURL(for: storageMode).appendingPathComponent("\(avd.name).avd", isDirectory: true)
        let targets = [
            "userdata-qemu.img",
            "userdata-qemu.img.qcow2",
            "cache.img",
            "cache.img.qcow2",
            "snapshots"
        ]
        for item in targets {
            let url = avdFolder.appendingPathComponent(item)
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
        }
        appendLog("$ 已清理 \(avd.name) 用户数据与缓存")
        await refreshAVDs()
        storageBreakdown = await envManager.computeStorageBreakdownAsync(for: storageMode)
        showToast("已清理 \(avd.name) 用户数据（设备保留）")
    }

    private func missingSystemImagePath(for avdName: String) -> String? {
        let configURL = envManager.avdURL(for: storageMode)
            .appendingPathComponent("\(avdName).avd", isDirectory: true)
            .appendingPathComponent("config.ini")
        guard let content = try? String(contentsOf: configURL, encoding: .utf8) else { return nil }
        for line in content.components(separatedBy: .newlines) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2,
               parts[0].trimmingCharacters(in: .whitespaces) == "image.sysdir.1" {
                let rel = parts[1].trimmingCharacters(in: .whitespaces)
                let fullURL = envManager.sdkURL(for: storageMode).appendingPathComponent(rel, isDirectory: true)
                if !FileManager.default.fileExists(atPath: fullURL.path) {
                    return fullURL.path
                }
            }
        }
        return nil
    }

    func stopAVD(_ avd: AVDDevice) async {
        guard let serial = avd.state.serial, let adbPath = envManager.adbPath(for: storageMode) else {
            launchedProcesses[avd.name]?.terminate()
            launchedProcesses.removeValue(forKey: avd.name)
            await refreshAVDs()
            return
        }

        if let idx = avds.firstIndex(where: { $0.name == avd.name }) {
            avds[idx].state = .stopping
        }

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(serial) emu kill")
        _ = try? await runner.run(executablePath: adbPath, arguments: ["-s", serial, "emu", "kill"], environment: env)
        launchedProcesses.removeValue(forKey: avd.name)
        try? await Task.sleep(for: .seconds(1))
        await refreshAVDs()
    }

    func deleteAVD(_ avd: AVDDevice) async {
        if avd.state.isRunning {
            await stopAVD(avd)
        }
        let fm = FileManager.default
        let avdDir = envManager.avdURL(for: storageMode)
        let iniFile = avdDir.appendingPathComponent("\(avd.name).ini")
        let folder = avdDir.appendingPathComponent("\(avd.name).avd", isDirectory: true)
        try? fm.removeItem(at: iniFile)
        try? fm.removeItem(at: folder)
        appendLog("$ 删除 AVD: \(avd.name)")
        await refreshAVDs()
        showToast("已删除 \(avd.name)")
    }

    func installAPK(url: URL, on avd: AVDDevice) async {
        guard let target = avd.adbTarget else {
            showToast("请先启动模拟器再安装 APK")
            return
        }
        await installAPK(url: url, on: target)
    }

    func takeScreenshot(of avd: AVDDevice) async {
        guard let target = avd.adbTarget else { return }
        await takeScreenshot(of: target)
    }

    // MARK: - AVD Hardware Config & Clone

    private func avdConfigINIURL(for avdName: String) -> URL {
        envManager.avdURL(for: storageMode)
            .appendingPathComponent("\(avdName).avd", isDirectory: true)
            .appendingPathComponent("config.ini")
    }

    func loadAVDConfig(for avdName: String) -> AVDHardwareConfig {
        let url = avdConfigINIURL(for: avdName)
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            return AVDHardwareConfig()
        }
        var config = AVDHardwareConfig()
        for rawLine in content.components(separatedBy: .newlines) {
            let parts = rawLine.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let val = parts[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case "hw.ramSize":
                if let ram = Int(val) { config.ramMB = ram }
            case "vm.heapSize":
                if let heap = Int(val) { config.vmHeapMB = heap }
            case "disk.dataPartition.size":
                if !val.isEmpty { config.dataPartitionSize = val }
            case "hw.gpu.mode":
                if !val.isEmpty { config.gpuMode = val }
            case "hw.keyboard":
                config.keyboardEnabled = ["yes", "true", "1"].contains(val.lowercased())
            case "hw.camera.back":
                if !val.isEmpty { config.cameraBack = val }
            case "hw.camera.front":
                if !val.isEmpty { config.cameraFront = val }
            case "sdcard.size":
                config.sdCardSize = val
            default:
                break
            }
        }
        return config
    }

    private func ensureHardwareKeyboardEnabled(for avdName: String) {
        let url = avdConfigINIURL(for: avdName)
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let updated = Self.updatingINIContent(content, with: ["hw.keyboard": "yes"])
        try? updated.write(to: url, atomically: true, encoding: .utf8)
    }

    @discardableResult
    func saveAVDConfig(_ config: AVDHardwareConfig, for avdName: String) -> Bool {
        let url = avdConfigINIURL(for: avdName)
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            showToast("无法读取 \(avdName) 的配置文件")
            return false
        }

        let updates: [String: String] = [
            "hw.ramSize": "\(config.ramMB)",
            "vm.heapSize": "\(config.vmHeapMB)",
            "disk.dataPartition.size": config.dataPartitionSize,
            "hw.gpu.mode": config.gpuMode,
            "hw.keyboard": config.keyboardEnabled ? "yes" : "no",
            "hw.camera.back": config.cameraBack,
            "hw.camera.front": config.cameraFront,
            "sdcard.size": config.sdCardSize
        ]

        let updatedContent = Self.updatingINIContent(content, with: updates)
        do {
            try updatedContent.write(to: url, atomically: true, encoding: .utf8)
            appendLog("$ 已保存 \(avdName) 硬件配置 (RAM: \(config.ramMB)MB, GPU: \(config.gpuMode))")
            showToast("已保存 \(avdName) 配置（重启模拟器后生效）")
            return true
        } catch {
            showToast("保存配置失败: \(error.localizedDescription)")
            return false
        }
    }

    func cloneAVD(_ source: AVDDevice, newName: String) async {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        guard !cleanName.isEmpty else { return }

        if avds.contains(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
            showToast("已存在同名模拟器「\(cleanName)」")
            return
        }

        if source.state.isRunning {
            showToast("请先停止模拟器再克隆")
            return
        }

        let fm = FileManager.default
        let avdDir = envManager.avdURL(for: storageMode)
        let srcFolder = avdDir.appendingPathComponent("\(source.name).avd", isDirectory: true)
        let dstFolder = avdDir.appendingPathComponent("\(cleanName).avd", isDirectory: true)
        let srcINI = avdDir.appendingPathComponent("\(source.name).ini")
        let dstINI = avdDir.appendingPathComponent("\(cleanName).ini")

        do {
            try fm.copyItem(at: srcFolder, to: dstFolder)
            if fm.fileExists(atPath: srcINI.path),
               let iniText = try? String(contentsOf: srcINI, encoding: .utf8) {
                let updatedINI = Self.updatingINIContent(iniText, with: [
                    "path": dstFolder.path,
                    "path.rel": "avd/\(cleanName).avd"
                ])
                try updatedINI.write(to: dstINI, atomically: true, encoding: .utf8)
            } else {
                let fallbackINI = "avd.ini.encoding=UTF-8\npath=\(dstFolder.path)\npath.rel=avd/\(cleanName).avd\ntarget=\(source.apiDisplay)\n"
                try fallbackINI.write(to: dstINI, atomically: true, encoding: .utf8)
            }

            let dstConfig = dstFolder.appendingPathComponent("config.ini")
            if let cfgText = try? String(contentsOf: dstConfig, encoding: .utf8) {
                let updatedCfg = Self.updatingINIContent(cfgText, with: [
                    "AvdId": cleanName,
                    "avd.ini.displayname": cleanName
                ])
                try updatedCfg.write(to: dstConfig, atomically: true, encoding: .utf8)
            }

            appendLog("$ 克隆模拟器 \(source.name) -> \(cleanName)")
            await refreshAVDs()
            showToast("已克隆为 \(cleanName)")
        } catch {
            try? fm.removeItem(at: dstFolder)
            try? fm.removeItem(at: dstINI)
            showToast("克隆失败: \(error.localizedDescription)")
        }
    }

    nonisolated static func updatingINIContent(_ content: String, with updates: [String: String]) -> String {
        var remaining = updates
        var lines = content.components(separatedBy: .newlines)
        for i in lines.indices {
            let parts = lines[i].split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            if let newVal = remaining.removeValue(forKey: key) {
                lines[i] = "\(key)=\(newVal)"
            }
        }
        for (key, value) in remaining.sorted(by: { $0.key < $1.key }) {
            if !value.isEmpty {
                lines.append("\(key)=\(value)")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - ADB Helpers & Snapshots

    func runADB(serial: String, arguments: [String], logCommand: Bool = true) async -> CLIResult? {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return nil }
        let env = envManager.buildEnvironment(for: storageMode)
        if logCommand {
            appendLog("$ adb -s \(serial) \(arguments.joined(separator: " "))")
        }
        return try? await runner.run(
            executablePath: adbPath,
            arguments: ["-s", serial] + arguments,
            environment: env
        )
    }

    func listSnapshots(for avd: AVDDevice) async -> [AVDSnapshot] {
        guard let serial = avd.state.serial,
              let res = await runADB(serial: serial, arguments: ["emu", "avd", "snapshot", "list"], logCommand: false),
              res.exitCode == 0 else {
            return []
        }
        return Self.parseSnapshots(from: res.stdout)
    }

    nonisolated static func parseSnapshots(from output: String) -> [AVDSnapshot] {
        var snapshots: [AVDSnapshot] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of") || line.hasPrefix("ID") || line.hasPrefix("OK") || line.hasPrefix("---") {
                continue
            }
            let cols = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard cols.count >= 2 else { continue }
            let tag = cols[1]
            let sizeText = cols.count >= 3 ? cols[2] : "-"
            let dateText = cols.count >= 5 ? "\(cols[3]) \(cols[4])" : (cols.count >= 4 ? cols[3] : "-")
            snapshots.append(AVDSnapshot(tag: tag, sizeText: sizeText, dateText: dateText))
        }
        return snapshots
    }

    func saveSnapshot(tag: String, on avd: AVDDevice) async -> Bool {
        let cleanTag = tag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
        guard !cleanTag.isEmpty, let serial = avd.state.serial else { return false }
        guard let res = await runADB(serial: serial, arguments: ["emu", "avd", "snapshot", "save", cleanTag]),
              res.exitCode == 0 else {
            showToast("保存快照失败")
            return false
        }
        showToast("已保存快照「\(cleanTag)」")
        return true
    }

    func loadSnapshot(tag: String, on avd: AVDDevice) async -> Bool {
        guard let serial = avd.state.serial else { return false }
        guard let res = await runADB(serial: serial, arguments: ["emu", "avd", "snapshot", "load", tag]),
              res.exitCode == 0 else {
            showToast("恢复快照失败")
            return false
        }
        showToast("已恢复快照「\(tag)」")
        return true
    }

    func deleteSnapshot(tag: String, on avd: AVDDevice) async -> Bool {
        guard let serial = avd.state.serial else { return false }
        guard let res = await runADB(serial: serial, arguments: ["emu", "avd", "snapshot", "delete", tag]),
              res.exitCode == 0 else {
            showToast("删除快照失败")
            return false
        }
        showToast("已删除快照「\(tag)」")
        return true
    }

    // MARK: - ADB Debug Tools (Record, Push, Deep Link, Apps, Logcat)

    func toggleScreenRecord(for avd: AVDDevice) async {
        guard let target = avd.adbTarget else {
            showToast("请先启动模拟器")
            return
        }
        await toggleScreenRecord(for: target)
    }

    func pushFile(url: URL, to avd: AVDDevice) async {
        guard let serial = avd.state.serial else {
            showToast("请先启动模拟器再传输文件")
            return
        }
        let remotePath = "/sdcard/Download/\(url.lastPathComponent)"
        guard let res = await runADB(serial: serial, arguments: ["push", url.path, remotePath]),
              res.exitCode == 0 else {
            showToast("文件传输失败: \(url.lastPathComponent)")
            return
        }
        showToast("已传至 \(remotePath)")
    }

    func openDeepLink(_ uriString: String, on avd: AVDDevice) async {
        let trimmed = uriString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let serial = avd.state.serial else { return }
        guard let res = await runADB(
            serial: serial,
            arguments: ["shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", trimmed]
        ), res.exitCode == 0 else {
            showToast("拉起 Deep Link 失败")
            return
        }
        showToast("已发送 Deep Link")
    }

    func listThirdPartyApps(for avd: AVDDevice) async -> [InstalledApp] {
        guard let serial = avd.state.serial,
              let res = await runADB(serial: serial, arguments: ["shell", "pm", "list", "packages", "-3"], logCommand: false),
              res.exitCode == 0 else {
            return []
        }
        return res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("package:") }
            .map { InstalledApp(packageName: String($0.dropFirst("package:".count))) }
            .sorted { $0.packageName < $1.packageName }
    }

    func clearAppData(packageName: String, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        guard let res = await runADB(serial: serial, arguments: ["shell", "pm", "clear", packageName]),
              res.exitCode == 0 else {
            showToast("清除数据失败: \(packageName)")
            return
        }
        showToast("已清除 \(packageName) 数据")
    }

    func forceStopApp(packageName: String, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        guard let res = await runADB(serial: serial, arguments: ["shell", "am", "force-stop", packageName]),
              res.exitCode == 0 else {
            showToast("停止应用失败: \(packageName)")
            return
        }
        showToast("已强行停止 \(packageName)")
    }

    func uninstallApp(packageName: String, on avd: AVDDevice) async -> Bool {
        guard let serial = avd.state.serial else { return false }
        guard let res = await runADB(serial: serial, arguments: ["uninstall", packageName]),
              res.exitCode == 0 else {
            showToast("卸载失败: \(packageName)")
            return false
        }
        showToast("已卸载 \(packageName)")
        return true
    }

    func startLogcat(
        for avd: AVDDevice,
        level: LogcatLevel,
        onLine: @escaping @MainActor (String) -> Void
    ) -> Process? {
        guard let serial = avd.state.serial, let adbPath = envManager.adbPath(for: storageMode) else {
            return nil
        }
        let env = envManager.buildEnvironment(for: storageMode)
        return try? runner.launchDetached(
            executablePath: adbPath,
            arguments: ["-s", serial, "logcat", "-v", "time", "*:\(level.rawValue)"],
            environment: env
        ) { line in
            Task { @MainActor in
                onLine(line)
            }
        }
    }

    func clearLogcat(for avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        _ = await runADB(serial: serial, arguments: ["logcat", "-c"], logCommand: false)
    }

    // MARK: - Phase 2: Environment Repair, Batch Ops & Device Simulation

    func restartADBServer() async {
        guard let adbPath = envManager.adbPath(for: storageMode) else {
            showToast("未找到 adb 可执行文件")
            return
        }
        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb kill-server && adb start-server")
        _ = try? await runner.run(executablePath: adbPath, arguments: ["kill-server"], environment: env)
        let res = try? await runner.run(executablePath: adbPath, arguments: ["start-server"], environment: env)
        await refreshAVDs()
        if res?.exitCode == 0 {
            showToast("ADB 服务已重启")
        } else {
            showToast("ADB 重启失败，请查看终端日志")
        }
    }

    func checkHVFSupport() async -> Bool {
        let res = try? await runner.run(
            executablePath: "/usr/sbin/sysctl",
            arguments: ["-n", "kern.hv_support"],
            environment: [:]
        )
        return res?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    func generateDiagnosticReport(hvfSupported: Bool?) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let sanitize: (String) -> String = { $0.replacingOccurrences(of: home, with: "~") }
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let hvfText = hvfSupported.map { $0 ? "Available" : "Unavailable" } ?? "Unknown"
        let recentLogs = consoleLines.suffix(50).map(sanitize).joined(separator: "\n")

        return """
        ### DroidBox Diagnostic Report
        - **App Version**: v\(currentAppVersion)
        - **macOS**: \(osVer)
        - **Host Arch**: \(hostArch)
        - **Storage Mode**: \(storageMode.displayName) (`\(sanitize(currentSDKPath))`)
        - **SDK Ready**: \(envStatus.isReady) (CLI: \(envStatus.hasAndroidCLI), ADB: \(envStatus.hasPlatformTools), Emulator: \(envStatus.hasEmulator))
        - **HVF Virtualization**: \(hvfText)
        - **AVDs**: \(avds.count) (Running: \(avds.filter { $0.state.isRunning }.count))
        - **Physical Devices**: \(physicalDevices.count)

        #### Recent CLI Logs (Last 50 lines)
        ```
        \(recentLogs.isEmpty ? "(empty)" : recentLogs)
        ```
        """
    }

    func copyDiagnosticReportToClipboard(hvfSupported: Bool?) {
        let report = generateDiagnosticReport(hvfSupported: hvfSupported)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        showToast(L10n.pick("已复制诊断报告到剪贴板", "Diagnostic report copied to clipboard", language: appLanguage))
    }

    func sendKeyEvent(_ keyCode: String, on target: ADBTarget) async {
        let res = await runADB(serial: target.serial, arguments: ["shell", "input", "keyevent", keyCode], logCommand: false)
        if res?.exitCode != 0 {
            showToast(L10n.pick("按键发送失败，请检查 ADB 连接", "Key event failed; check ADB connection", language: appLanguage))
        }
    }

    func rotateScreen(on target: ADBTarget) async {
        let currentRes = await runADB(serial: target.serial, arguments: ["shell", "settings", "get", "system", "user_rotation"], logCommand: false)
        let currentVal = Int(currentRes?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0") ?? 0
        let nextVal = (currentVal + 1) % 4
        _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "system", "accelerometer_rotation", "0"], logCommand: false)
        let res = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "system", "user_rotation", "\(nextVal)"], logCommand: false)
        if res?.exitCode == 0 {
            showToast(L10n.pick("已旋转屏幕 (\(nextVal * 90)°)", "Rotated screen (\(nextVal * 90)°)", language: appLanguage))
        } else {
            showToast(L10n.pick("旋转屏幕失败", "Failed to rotate screen", language: appLanguage))
        }
    }

    func batchInstallAPKToRunningDevices(url: URL) async {
        await batchInstallAPKToConnectedDevices(url: url)
    }

    func batchInstallAPKToConnectedDevices(url: URL) async {
        var targets: [ADBTarget] = avds.compactMap(\.adbTarget)
        targets.append(contentsOf: physicalDevices.map(\.adbTarget))
        guard !targets.isEmpty else {
            showToast("当前没有已连接的设备")
            return
        }
        showToast("正在向 \(targets.count) 台设备安装 \(url.lastPathComponent)...")
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { @MainActor in
                    await self.installAPK(url: url, on: target)
                }
            }
        }
        showToast(L10n.pick("已完成向 \(targets.count) 台设备批量安装 APK", "Batch installed APK to \(targets.count) devices", language: appLanguage))
    }

    var allConnectedTargets: [ADBTarget] {
        avds.compactMap(\.adbTarget) + physicalDevices.map(\.adbTarget)
    }

    func batchSetDarkMode(_ enabled: Bool) async {
        let targets = allConnectedTargets
        guard !targets.isEmpty else {
            showToast("当前没有已连接的设备")
            return
        }
        let mode = enabled ? "yes" : "no"
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { @MainActor in
                    _ = await self.runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", mode])
                }
            }
        }
        showToast(L10n.pick(
            enabled ? "已将 \(targets.count) 台设备切换为深色模式" : "已将 \(targets.count) 台设备切换为浅色模式",
            enabled ? "Enabled dark mode on \(targets.count) device(s)" : "Disabled dark mode on \(targets.count) device(s)",
            language: appLanguage
        ))
    }

    func batchTakeScreenshots() async {
        let targets = allConnectedTargets
        guard !targets.isEmpty else {
            showToast("当前没有已连接的设备")
            return
        }
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { @MainActor in
                    await self.takeScreenshot(of: target)
                }
            }
        }
        showToast(L10n.pick("已完成 \(targets.count) 台设备批量截屏（已保存至导出目录）", "Saved \(targets.count) screenshots to output folder", language: appLanguage))
    }

    func stopAllRunningAVDs() async {
        let running = avds.filter { $0.state.isRunning }
        guard !running.isEmpty else { return }
        for avd in running {
            await stopAVD(avd)
        }
        showToast("已停止全部 \(running.count) 台运行中设备")
    }

    func setDarkMode(_ enabled: Bool, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        let mode = enabled ? "yes" : "no"
        if let res = await runADB(serial: serial, arguments: ["shell", "cmd", "uimode", "night", mode]),
           res.exitCode == 0 {
            showToast(enabled ? "已开启深色模式" : "已关闭深色模式")
        } else {
            showToast("切换深色模式失败")
        }
    }

    func setFontScale(_ scale: Double, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        let value = String(format: "%.2f", scale)
        if let res = await runADB(serial: serial, arguments: ["shell", "settings", "put", "system", "font_scale", value]),
           res.exitCode == 0 {
            showToast("已设置字体缩放为 \(value)x")
        } else {
            showToast("设置字体缩放失败")
        }
    }

    func setMockLocation(latitude: Double, longitude: Double, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        // `adb emu geo fix` expects <longitude> <latitude>
        let lonStr = String(format: "%.6f", longitude)
        let latStr = String(format: "%.6f", latitude)
        if let res = await runADB(serial: serial, arguments: ["emu", "geo", "fix", lonStr, latStr]),
           res.exitCode == 0 {
            showToast("已模拟定位 (\(latStr), \(lonStr))")
        } else {
            showToast("设置模拟定位失败")
        }
    }

    func setNetworkSpeed(_ profile: String, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        if let res = await runADB(serial: serial, arguments: ["emu", "network", "speed", profile]),
           res.exitCode == 0 {
            showToast("已切换网络速率: \(profile)")
        } else {
            showToast("切换网络速率失败")
        }
    }

    func setNetworkRadios(wifiEnabled: Bool, mobileDataEnabled: Bool, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        _ = await runADB(serial: serial, arguments: ["shell", "svc", "wifi", wifiEnabled ? "enable" : "disable"])
        _ = await runADB(serial: serial, arguments: ["shell", "svc", "data", mobileDataEnabled ? "enable" : "disable"])
        showToast("已更新 Wi-Fi / 移动数据状态")
    }

    func setBatteryState(level: Int, isCharging: Bool, on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        let clamped = min(max(level, 0), 100)
        _ = await runADB(serial: serial, arguments: ["shell", "dumpsys", "battery", "set", "level", "\(clamped)"])
        _ = await runADB(serial: serial, arguments: ["shell", "dumpsys", "battery", "set", "ac", isCharging ? "1" : "0"])
        showToast("已模拟电量 \(clamped)%（\(isCharging ? "充电中" : "未充电")）")
    }

    func resetBatteryState(on avd: AVDDevice) async {
        guard let serial = avd.state.serial else { return }
        _ = await runADB(serial: serial, arguments: ["shell", "dumpsys", "battery", "reset"])
        showToast("已恢复真实电量状态")
    }

    // MARK: - Physical Devices, Wireless ADB, File Browser & Dev Options

    nonisolated static func parsePhysicalDevices(from adbDevicesLongOutput: String) -> [PhysicalDevice] {
        var result: [PhysicalDevice] = []
        for rawLine in adbDevicesLongOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") {
                continue
            }
            let tokens = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard tokens.count >= 2 else { continue }
            let serial = tokens[0]
            let status = tokens[1]
            guard status == "device", !serial.hasPrefix("emulator-") else { continue }

            var model = ""
            var product = ""
            for token in tokens.dropFirst(2) {
                if token.hasPrefix("model:") {
                    model = String(token.dropFirst("model:".count))
                } else if token.hasPrefix("product:") {
                    product = String(token.dropFirst("product:".count))
                }
            }
            let isWireless = serial.contains(":") || serial.contains("_adb-tls-connect._tcp")
            result.append(PhysicalDevice(serial: serial, model: model, product: product, isWireless: isWireless))
        }
        return result
    }

    func adbTarget(for identifier: String) -> ADBTarget? {
        if let avd = avds.first(where: { $0.name == identifier || $0.state.serial == identifier }),
           let target = avd.adbTarget {
            return target
        }
        if let physical = physicalDevices.first(where: { $0.serial == identifier }) {
            return physical.adbTarget
        }
        return nil
    }

    func pairWirelessDevice(hostPort: String, pairingCode: String) async -> Bool {
        let endpoint = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpoint.isEmpty, !code.isEmpty, let adbPath = envManager.adbPath(for: storageMode) else { return false }
        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb pair \(endpoint) \(code)")
        guard let res = try? await runner.run(executablePath: adbPath, arguments: ["pair", endpoint, code], environment: env),
              res.exitCode == 0 else {
            showToast("无线配对失败，请确认 IP:端口 与配对码")
            return false
        }
        showToast("无线配对成功")
        return true
    }

    func connectWirelessDevice(hostPort: String) async -> Bool {
        let endpoint = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpoint.isEmpty, let adbPath = envManager.adbPath(for: storageMode) else { return false }
        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb connect \(endpoint)")
        guard let res = try? await runner.run(executablePath: adbPath, arguments: ["connect", endpoint], environment: env),
              res.exitCode == 0,
              !res.combinedOutput.lowercased().contains("failed") else {
            showToast("无线连接失败: \(endpoint)")
            return false
        }
        await refreshAVDs()
        showToast("已连接无线设备 \(endpoint)")
        return true
    }

    func disconnectWirelessDevice(serial: String) async {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return }
        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb disconnect \(serial)")
        _ = try? await runner.run(executablePath: adbPath, arguments: ["disconnect", serial], environment: env)
        await refreshAVDs()
        showToast("已断开 \(serial)")
    }

    func installAPK(url: URL, on target: ADBTarget, allowDowngrade: Bool = false) async {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return }
        let env = envManager.buildEnvironment(for: storageMode)
        let installFlags = allowDowngrade ? ["install", "-r", "-d"] : ["install", "-r"]
        appendLog("$ adb -s \(target.serial) \(installFlags.joined(separator: " ")) \(url.path)")
        do {
            let res = try await runner.run(
                executablePath: adbPath,
                arguments: ["-s", target.serial] + installFlags + [url.path],
                environment: env
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            if res.exitCode == 0 {
                showToast(L10n.pick("APK 安装成功: \(url.lastPathComponent)", "Installed APK: \(url.lastPathComponent)", language: appLanguage))
            } else {
                let failure = Self.classifyAPKInstallFailure(res.combinedOutput)
                let pkgName = Self.extractPackageNameFromInstallError(res.combinedOutput)
                switch failure {
                case .downgrade:
                    pendingAPKReinstall = PendingAPKReinstall(
                        url: url,
                        target: target,
                        packageName: pkgName,
                        isDowngrade: true,
                        message: L10n.pick(
                            "检测到版本号低于设备已安装版本（INSTALL_FAILED_VERSION_DOWNGRADE），可尝试降级覆盖或卸载重装。",
                            "Installed version is newer than this APK (INSTALL_FAILED_VERSION_DOWNGRADE). Allow downgrade or uninstall first?",
                            language: appLanguage
                        )
                    )
                case .signatureMismatch:
                    pendingAPKReinstall = PendingAPKReinstall(
                        url: url,
                        target: target,
                        packageName: pkgName,
                        isDowngrade: false,
                        message: L10n.pick(
                            "检测到签名冲突（INSTALL_FAILED_UPDATE_INCOMPATIBLE），需要卸载设备上的旧版应用后再安装。",
                            "Signature mismatch (INSTALL_FAILED_UPDATE_INCOMPATIBLE). Uninstall the existing app and reinstall?",
                            language: appLanguage
                        )
                    )
                case .other:
                    showToast(L10n.pick("APK 安装失败: \(res.combinedOutput)", "APK install failed: \(res.combinedOutput)", language: appLanguage))
                }
            }
        } catch {
            showToast(L10n.pick("APK 安装出错: \(error.localizedDescription)", "APK install error: \(error.localizedDescription)", language: appLanguage))
        }
    }

    enum APKInstallFailureKind: Equatable {
        case downgrade
        case signatureMismatch
        case other
    }

    nonisolated static func classifyAPKInstallFailure(_ output: String) -> APKInstallFailureKind {
        if output.contains("INSTALL_FAILED_VERSION_DOWNGRADE") {
            return .downgrade
        }
        if output.contains("INSTALL_FAILED_UPDATE_INCOMPATIBLE") ||
            output.contains("INSTALL_PARSE_FAILED_INCONSISTENT_CERTIFICATES") ||
            output.contains("signatures do not match") {
            return .signatureMismatch
        }
        return .other
    }

    nonisolated static func extractPackageNameFromInstallError(_ output: String) -> String? {
        let patterns = [
            #"Package\s+([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)"#,
            #"package\s+([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
               let range = Range(match.range(at: 1), in: output) {
                return String(output[range])
            }
        }
        return nil
    }

    func uninstallAndReinstallAPK(_ pending: PendingAPKReinstall) async {
        guard let pkg = pending.packageName, !pkg.isEmpty else {
            showToast(L10n.pick("未能识别包名，请在「应用管理」中手动卸载后重试", "Package name not detected; uninstall manually in Apps tab", language: appLanguage))
            return
        }
        _ = await runADB(serial: pending.target.serial, arguments: ["uninstall", pkg])
        await installAPK(url: pending.url, on: pending.target)
    }

    // MARK: - App Permissions & Lightweight Performance Monitor

    func listAppPermissions(packageName: String, on target: ADBTarget) async -> [AppPermission] {
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "dumpsys", "package", packageName], logCommand: false),
              res.exitCode == 0 else {
            return []
        }
        return Self.parseRuntimePermissions(from: res.stdout)
    }

    nonisolated static func parseRuntimePermissions(from dumpsysPackageOutput: String) -> [AppPermission] {
        var inRuntimeSection = false
        var permissions: [AppPermission] = []
        var seen: Set<String> = []

        for rawLine in dumpsysPackageOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("runtime permissions:") {
                inRuntimeSection = true
                continue
            }
            if inRuntimeSection {
                if trimmed.isEmpty || (!trimmed.contains("granted=") && !trimmed.hasPrefix("android.permission.")) {
                    if !permissions.isEmpty { break }
                    continue
                }
                if let colonIdx = trimmed.firstIndex(of: ":") {
                    let name = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                    let granted = trimmed.contains("granted=true")
                    if !name.isEmpty, seen.insert(name).inserted {
                        permissions.append(AppPermission(name: name, isGranted: granted))
                    }
                }
            }
        }
        return permissions.sorted { $0.name < $1.name }
    }

    func setAppPermission(_ permission: String, granted: Bool, packageName: String, on target: ADBTarget) async -> Bool {
        let action = granted ? "grant" : "revoke"
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "pm", action, packageName, permission]),
              res.exitCode == 0 else {
            showToast(L10n.pick("修改权限失败: \(permission)", "Failed to update permission: \(permission)", language: appLanguage))
            return false
        }
        return true
    }

    func fetchPerformanceSnapshot(for packageName: String, on target: ADBTarget) async -> AppPerformanceSnapshot {
        async let memRes = runADB(serial: target.serial, arguments: ["shell", "dumpsys", "meminfo", packageName], logCommand: false)
        async let gfxRes = runADB(serial: target.serial, arguments: ["shell", "dumpsys", "gfxinfo", packageName], logCommand: false)
        async let topRes = runADB(serial: target.serial, arguments: ["shell", "top", "-n", "1", "-b"], logCommand: false)

        let memMB = Self.parseMemoryMB(from: (await memRes)?.stdout ?? "")
        let frames = Self.parseJankyFrames(from: (await gfxRes)?.stdout ?? "")
        let cpu = Self.parseCPUPercent(from: (await topRes)?.stdout ?? "", packageName: packageName)
        return AppPerformanceSnapshot(memoryMB: memMB, cpuPercent: cpu, totalFrames: frames.total, jankyFrames: frames.janky)
    }

    nonisolated static func parseMemoryMB(from meminfoOutput: String) -> Double {
        for rawLine in meminfoOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("TOTAL PSS:") || line.hasPrefix("TOTAL:") {
                let nums = line.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
                if let kb = nums.first {
                    return kb / 1024.0
                }
            }
        }
        return 0
    }

    nonisolated static func parseJankyFrames(from gfxOutput: String) -> (total: Int, janky: Int) {
        var total = 0
        var janky = 0
        for rawLine in gfxOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Total frames rendered:") {
                total = Int(line.split(whereSeparator: { !$0.isNumber }).first ?? "") ?? 0
            } else if line.hasPrefix("Janky frames:") {
                janky = Int(line.split(whereSeparator: { !$0.isNumber }).first ?? "") ?? 0
            }
        }
        return (total, janky)
    }

    nonisolated static func parseCPUPercent(from topOutput: String, packageName: String) -> Double {
        for rawLine in topOutput.components(separatedBy: .newlines) where rawLine.contains(packageName) {
            let tokens = rawLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            // Standard toybox `top` columns include `%CPU` (index 8 or first float with % or decimal before MEM)
            for token in tokens {
                let clean = token.replacingOccurrences(of: "%", with: "")
                if clean.contains("."), let val = Double(clean), val >= 0, val <= 800 {
                    return val
                }
            }
        }
        return 0
    }

    func takeScreenshot(of target: ADBTarget) async {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return }
        let outDir = outputDirectoryURL()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let safeName = target.displayName.replacingOccurrences(of: " ", with: "_")
        let outFile = outDir.appendingPathComponent("DroidBox_\(safeName)_\(formatter.string(from: Date())).png")

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(target.serial) exec-out screencap -p > \(outFile.path)")
        let shellCmd = "\"\(adbPath)\" -s \(target.serial) exec-out screencap -p > \"\(outFile.path)\""
        if let res = try? await runner.run(executablePath: "/bin/zsh", arguments: ["-c", shellCmd], environment: env),
           res.exitCode == 0 {
            showToast(L10n.pick("截图已保存: \(outFile.lastPathComponent)", "Saved screenshot: \(outFile.lastPathComponent)", language: appLanguage))
        } else {
            showToast("截屏失败")
        }
    }

    func toggleScreenRecord(for target: ADBTarget) async {
        if let entry = screenRecordProcesses.removeValue(forKey: target.serial) {
            recordingSerials.remove(target.serial)
            recordingAVDNames.remove(target.displayName)
            if entry.process.isRunning {
                kill(entry.process.processIdentifier, SIGINT)
                try? await Task.sleep(for: .milliseconds(900))
            }
            let pullRes = await runADB(serial: entry.serial, arguments: ["pull", entry.remotePath, entry.localURL.path])
            _ = await runADB(serial: entry.serial, arguments: ["shell", "rm", "-f", entry.remotePath], logCommand: false)
            if pullRes?.exitCode == 0 {
                showToast(L10n.pick("录屏已保存: \(entry.localURL.lastPathComponent)", "Saved recording: \(entry.localURL.lastPathComponent)", language: appLanguage))
            } else {
                showToast("导出录屏失败")
            }
            return
        }

        guard let adbPath = envManager.adbPath(for: storageMode) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let remotePath = "/sdcard/Download/droidbox_rec_\(stamp).mp4"
        let outDir = outputDirectoryURL()
        let safeName = target.displayName.replacingOccurrences(of: " ", with: "_")
        let localURL = outDir.appendingPathComponent("DroidBox_\(safeName)_\(stamp).mp4")

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(target.serial) shell screenrecord \(remotePath)")
        do {
            let proc = try runner.launchDetached(
                executablePath: adbPath,
                arguments: ["-s", target.serial, "shell", "screenrecord", remotePath],
                environment: env
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            screenRecordProcesses[target.serial] = (proc, remotePath, target.serial, localURL)
            recordingSerials.insert(target.serial)
            recordingAVDNames.insert(target.displayName)
            showToast("开始录屏，再次点击停止并保存")
        } catch {
            showToast("启动录屏失败: \(error.localizedDescription)")
        }
    }

    func pushFile(url: URL, to target: ADBTarget, directory: String = "/sdcard/Download") async -> Bool {
        let cleanDir = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        let remotePath = "\(cleanDir)/\(url.lastPathComponent)"
        guard let res = await runADB(serial: target.serial, arguments: ["push", url.path, remotePath]),
              res.exitCode == 0 else {
            showToast("文件传输失败: \(url.lastPathComponent)")
            return false
        }
        showToast("已传至 \(remotePath)")
        return true
    }

    func listRemoteFiles(at path: String, on target: ADBTarget) async -> [RemoteFileItem] {
        let normalized = path.isEmpty ? "/sdcard" : path
        let dirPath = normalized.hasSuffix("/") ? normalized : "\(normalized)/"
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "ls", "-la", dirPath], logCommand: false),
              res.exitCode == 0 else {
            return []
        }
        return Self.parseRemoteFiles(from: res.stdout, basePath: normalized)
    }

    nonisolated static func parseRemoteFiles(from lsOutput: String, basePath: String) -> [RemoteFileItem] {
        let base = basePath.hasSuffix("/") ? String(basePath.dropLast()) : basePath
        var items: [RemoteFileItem] = []

        for rawLine in lsOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("total ") { continue }
            let cols = line.split(maxSplits: 7, omittingEmptySubsequences: true) { $0.isWhitespace }.map(String.init)
            guard cols.count >= 7 else { continue }
            let perms = cols[0]
            guard perms.hasPrefix("d") || perms.hasPrefix("-") || perms.hasPrefix("l") else { continue }

            let isDir = perms.hasPrefix("d")
            let sizeText = isDir ? "文件夹" : cols[4]
            let modifiedText = "\(cols[5]) \(cols[6])"
            var name = cols.count >= 8 ? cols[7] : cols[6]
            if perms.hasPrefix("l"), let arrowRange = name.range(of: " -> ") {
                name = String(name[..<arrowRange.lowerBound])
            }
            if name == "." || name == ".." { continue }

            let fullPath = base.isEmpty ? "/\(name)" : "\(base)/\(name)"
            items.append(RemoteFileItem(
                name: name,
                fullPath: fullPath,
                isDirectory: isDir,
                sizeText: sizeText,
                modifiedText: modifiedText
            ))
        }

        return items.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory && !$1.isDirectory }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func pullRemoteFile(_ item: RemoteFileItem, on target: ADBTarget) async {
        let outDir = outputDirectoryURL()
        let localURL = outDir.appendingPathComponent(item.name)
        guard let res = await runADB(serial: target.serial, arguments: ["pull", item.fullPath, localURL.path]),
              res.exitCode == 0 else {
            showToast("下载失败: \(item.name)")
            return
        }
        showToast(L10n.pick("已下载: \(item.name)", "Downloaded: \(item.name)", language: appLanguage))
    }

    func deleteRemoteFile(_ item: RemoteFileItem, on target: ADBTarget) async -> Bool {
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "rm", "-rf", item.fullPath]),
              res.exitCode == 0 else {
            showToast("删除失败: \(item.name)")
            return false
        }
        showToast("已删除 \(item.name)")
        return true
    }

    func setLayoutBounds(_ enabled: Bool, on target: ADBTarget) async {
        _ = await runADB(serial: target.serial, arguments: ["shell", "setprop", "debug.layout", enabled ? "true" : "false"])
        _ = await runADB(serial: target.serial, arguments: ["shell", "service", "call", "activity", "1599295570"], logCommand: false)
        showToast(enabled ? "已开启布局边界" : "已关闭布局边界")
    }

    func setPointerLocation(_ enabled: Bool, on target: ADBTarget) async {
        _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "system", "pointer_location", enabled ? "1" : "0"])
        showToast(enabled ? "已开启指针位置" : "已关闭指针位置")
    }

    func setGPUOverdraw(_ enabled: Bool, on target: ADBTarget) async {
        _ = await runADB(serial: target.serial, arguments: ["shell", "setprop", "debug.hwui.overdraw", enabled ? "show" : "false"])
        _ = await runADB(serial: target.serial, arguments: ["shell", "service", "call", "activity", "1599295570"], logCommand: false)
        showToast(enabled ? "已开启 GPU 过度绘制" : "已关闭 GPU 过度绘制")
    }

    func setDynamicHTTPProxy(_ hostPort: String, on target: ADBTarget) async {
        let proxy = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !proxy.isEmpty else { return }
        if let res = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", proxy]),
           res.exitCode == 0 {
            showToast("已设置全局代理: \(proxy)")
        } else {
            showToast("设置全局代理失败")
        }
    }

    func clearDynamicHTTPProxy(on target: ADBTarget) async {
        if let res = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", ":0"]),
           res.exitCode == 0 {
            showToast("已清除全局代理")
        } else {
            showToast("清除全局代理失败")
        }
    }

    func clearAndRestartApp(packageName: String, on target: ADBTarget) async {
        _ = await runADB(serial: target.serial, arguments: ["shell", "am", "force-stop", packageName])
        _ = await runADB(serial: target.serial, arguments: ["shell", "pm", "clear", packageName])
        _ = await runADB(serial: target.serial, arguments: ["shell", "monkey", "-p", packageName, "-c", "android.intent.category.LAUNCHER", "1"])
        showToast(L10n.pick("已清数据并重启 \(packageName)", "Cleared data & relaunched \(packageName)", language: appLanguage))
    }

    func installProxyCertificate(url: URL, on target: ADBTarget) async {
        let pushed = await pushFile(url: url, to: target, directory: "/sdcard/Download")
        guard pushed else { return }
        // Launch Android system security/credential installer
        let res = await runADB(
            serial: target.serial,
            arguments: ["shell", "am", "start", "-a", "android.settings.SECURITY_SETTINGS"]
        )
        if res?.exitCode == 0 {
            showToast(L10n.pick(
                "证书已传至 /sdcard/Download/\(url.lastPathComponent)，请在系统安全设置中安装",
                "Pushed cert to /sdcard/Download/\(url.lastPathComponent); install in Security settings",
                language: appLanguage
            ))
        }
    }

    func exportBugreport(for target: ADBTarget) async {
        let outDir = outputDirectoryURL()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let safeName = target.displayName.replacingOccurrences(of: " ", with: "_")
        let outURL = outDir.appendingPathComponent("DroidBox_\(safeName)_bugreport_\(formatter.string(from: Date())).zip")
        showToast("正在生成 Bugreport（可能需要数十秒）...")
        if let res = await runADB(serial: target.serial, arguments: ["bugreport", outURL.path]),
           res.exitCode == 0 {
            showToast(L10n.pick("Bugreport 已保存: \(outURL.lastPathComponent)", "Saved Bugreport: \(outURL.lastPathComponent)", language: appLanguage))
        } else {
            showToast("导出 Bugreport 失败")
        }
    }

    func rebootDevice(_ target: ADBTarget, mode: String? = nil) async {
        let args = mode.map { ["reboot", $0] } ?? ["reboot"]
        if let res = await runADB(serial: target.serial, arguments: args),
           res.exitCode == 0 {
            showToast(L10n.pick("已发送重启指令: \(target.displayName)", "Rebooting \(target.displayName)"))
            await refreshAVDs()
        } else {
            showToast(L10n.pick("重启设备失败", "Failed to reboot device"))
        }
    }

    var hasScrcpy: Bool {
        scrcpyPath() != nil
    }

    nonisolated func scrcpyPath() -> String? {
        let fm = FileManager.default
        let candidates = [
            "/opt/homebrew/bin/scrcpy",
            "/usr/local/bin/scrcpy",
            "/usr/bin/scrcpy"
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = "\(dir)/scrcpy"
                if fm.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    func mirrorDeviceWithScrcpy(_ target: ADBTarget) {
        guard let scrcpy = scrcpyPath() else {
            showToast(L10n.pick("未检测到 scrcpy，请先执行 brew install scrcpy", "scrcpy not found. Install via: brew install scrcpy"))
            return
        }
        let env = envManager.buildEnvironment(for: storageMode)
        let args = ["-s", target.serial, "--window-title", target.displayName]
        appendLog("$ scrcpy \(args.joined(separator: " "))")
        do {
            _ = try runner.launchDetached(executablePath: scrcpy, arguments: args, environment: env) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            showToast(L10n.pick("已启动 scrcpy 投屏: \(target.displayName)", "Launched scrcpy: \(target.displayName)"))
        } catch {
            showToast(L10n.pick("启动 scrcpy 失败: \(error.localizedDescription)", "Failed to launch scrcpy: \(error.localizedDescription)"))
        }
    }

    // MARK: - Quick Text Input, App Inspector & Scene Presets

    func sendText(_ text: String, to target: ADBTarget) async {
        guard !text.isEmpty else { return }
        // Escape spaces as %s and shell-sensitive chars for `adb shell input text`
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: " ", with: "%s")
            .replacingOccurrences(of: "&", with: "\\&")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
        if let res = await runADB(serial: target.serial, arguments: ["shell", "input", "text", escaped]),
           res.exitCode == 0 {
            showToast("已发送文本到设备")
        } else {
            showToast("发送文本失败")
        }
    }

    func getForegroundActivity(for target: ADBTarget) async -> String? {
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "dumpsys", "window", "displays"], logCommand: false),
              res.exitCode == 0 else {
            return nil
        }
        return Self.parseForegroundActivity(from: res.stdout)
    }

    nonisolated static func parseForegroundActivity(from dumpsysOutput: String) -> String? {
        for rawLine in dumpsysOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains("mCurrentFocus=") || line.contains("mFocusedApp=") {
                if let slashRange = line.range(of: #"[A-Za-z0-9_$.]+/[A-Za-z0-9_$.]+"#, options: .regularExpression) {
                    return String(line[slashRange])
                }
            }
        }
        return nil
    }

    nonisolated static func parseAPKPath(from pmPathOutput: String) -> String? {
        for rawLine in pmPathOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("package:") {
                let path = String(line.dropFirst("package:".count))
                if !path.isEmpty { return path }
            }
        }
        return nil
    }

    func exportAPK(packageName: String, on target: ADBTarget) async {
        guard let pathRes = await runADB(serial: target.serial, arguments: ["shell", "pm", "path", packageName], logCommand: false),
              pathRes.exitCode == 0,
              let remoteAPK = Self.parseAPKPath(from: pathRes.stdout) else {
            showToast("无法获取 \(packageName) 的 APK 路径")
            return
        }

        let outDir = outputDirectoryURL()
        let localURL = outDir.appendingPathComponent("\(packageName).apk")
        if let pullRes = await runADB(serial: target.serial, arguments: ["pull", remoteAPK, localURL.path]),
           pullRes.exitCode == 0 {
            showToast(L10n.pick("已导出 APK: \(packageName).apk", "Exported APK: \(packageName).apk", language: appLanguage))
        } else {
            showToast("导出 APK 失败")
        }
    }

    func getAppVersionInfo(packageName: String, on target: ADBTarget) async -> String? {
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "dumpsys", "package", packageName], logCommand: false),
              res.exitCode == 0 else {
            return nil
        }
        var versionName = ""
        var versionCode = ""
        for rawLine in res.stdout.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if versionCode.isEmpty, line.hasPrefix("versionCode=") {
                versionCode = line.split(separator: " ").first.map(String.init) ?? line
            } else if versionName.isEmpty, line.hasPrefix("versionName=") {
                versionName = String(line.dropFirst("versionName=".count))
            }
            if !versionName.isEmpty && !versionCode.isEmpty { break }
        }
        if versionName.isEmpty && versionCode.isEmpty { return nil }
        return versionName.isEmpty ? versionCode : "v\(versionName) (\(versionCode))"
    }

    func loadScenePresets() -> [DebugScenePreset] {
        guard let data = UserDefaults.standard.data(forKey: "droidbox.scenePresets"),
              let presets = try? JSONDecoder().decode([DebugScenePreset].self, from: data) else {
            return []
        }
        return presets
    }

    func saveScenePresets(_ presets: [DebugScenePreset]) {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: "droidbox.scenePresets")
        }
    }

    func applyScenePreset(_ preset: DebugScenePreset, on target: ADBTarget) async {
        _ = await runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", preset.darkMode ? "yes" : "no"])
        let scaleStr = String(format: "%.2f", preset.fontScale)
        _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "system", "font_scale", scaleStr])
        let clampedBattery = min(max(preset.batteryLevel, 0), 100)
        _ = await runADB(serial: target.serial, arguments: ["shell", "dumpsys", "battery", "set", "level", "\(clampedBattery)"])
        _ = await runADB(serial: target.serial, arguments: ["shell", "dumpsys", "battery", "set", "ac", preset.isCharging ? "1" : "0"])

        let proxy = preset.httpProxy.trimmingCharacters(in: .whitespacesAndNewlines)
        if proxy.isEmpty {
            _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", ":0"])
        } else {
            _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", proxy])
        }

        if target.isEmulator {
            if !preset.networkSpeed.isEmpty {
                _ = await runADB(serial: target.serial, arguments: ["emu", "network", "speed", preset.networkSpeed])
            }
            if let lat = Double(preset.mockLatitude), let lon = Double(preset.mockLongitude) {
                let lonStr = String(format: "%.6f", lon)
                let latStr = String(format: "%.6f", lat)
                _ = await runADB(serial: target.serial, arguments: ["emu", "geo", "fix", lonStr, latStr])
            }
        }
        showToast("已应用调试预设「\(preset.name)」")
    }

    // MARK: - Favorites & URL Scheme

    func isFavoriteAVD(_ name: String) -> Bool {
        favoriteAVDNames.contains(name)
    }

    func toggleFavoriteAVD(_ name: String) {
        if favoriteAVDNames.contains(name) {
            favoriteAVDNames.remove(name)
        } else {
            favoriteAVDNames.insert(name)
        }
        UserDefaults.standard.set(Array(favoriteAVDNames).sorted(), forKey: "droidbox.favoriteAVDNames")
    }

    func isFavoriteApp(_ packageName: String) -> Bool {
        favoriteAppPackages.contains(packageName)
    }

    func toggleFavoriteApp(_ packageName: String) {
        if favoriteAppPackages.contains(packageName) {
            favoriteAppPackages.remove(packageName)
        } else {
            favoriteAppPackages.insert(packageName)
        }
        UserDefaults.standard.set(Array(favoriteAppPackages).sorted(), forKey: "droidbox.favoriteAppPackages")
    }

    func outputDirectoryURL() -> URL {
        let url = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func setOutputDirectoryPath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        outputDirectoryPath = trimmed
        UserDefaults.standard.set(trimmed, forKey: "droidbox.outputDirectoryPath")
        _ = outputDirectoryURL()
        showToast(L10n.pick("已更新导出目录", "Updated output directory", language: appLanguage))
    }

    func revealOutputDirectoryInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([outputDirectoryURL()])
    }

    func loadAutomationWorkflows() -> [AutomationWorkflow] {
        guard let data = UserDefaults.standard.data(forKey: "droidbox.automationWorkflows"),
              let list = try? JSONDecoder().decode([AutomationWorkflow].self, from: data) else {
            return []
        }
        return list
    }

    func saveAutomationWorkflows(_ workflows: [AutomationWorkflow]) {
        if let data = try? JSONEncoder().encode(workflows) {
            UserDefaults.standard.set(data, forKey: "droidbox.automationWorkflows")
        }
    }

    func runAutomationWorkflow(_ workflow: AutomationWorkflow, on target: ADBTarget) async {
        appendLog("$ 运行自动化流水线「\(workflow.name)」(\(workflow.steps.count) 步) -> \(target.displayName)")
        for step in workflow.steps {
            switch step.kind {
            case .clearData:
                let pkg = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !pkg.isEmpty {
                    _ = await runADB(serial: target.serial, arguments: ["shell", "pm", "clear", pkg])
                }
            case .installAPK:
                let path = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty {
                    await installAPK(url: URL(fileURLWithPath: path), on: target)
                }
            case .setDarkMode:
                let enabled = ["true", "yes", "1"].contains(step.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                _ = await runADB(serial: target.serial, arguments: ["shell", "cmd", "uimode", "night", enabled ? "yes" : "no"])
            case .setProxy:
                let proxy = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if proxy.isEmpty {
                    await clearDynamicHTTPProxy(on: target)
                } else {
                    await setDynamicHTTPProxy(proxy, on: target)
                }
            case .openDeepLink:
                let uri = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !uri.isEmpty {
                    _ = await runADB(serial: target.serial, arguments: ["shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", uri])
                }
            case .takeScreenshot:
                await takeScreenshot(of: target)
            }
        }
        showToast(L10n.pick("已完成流水线「\(workflow.name)」", "Completed workflow \"\(workflow.name)\"", language: appLanguage))
    }

    func setMenuBarFavoritesOnly(_ value: Bool) {
        menuBarFavoritesOnly = value
        UserDefaults.standard.set(value, forKey: "droidbox.menuBarFavoritesOnly")
    }

    func setShowRemoteControlBar(_ value: Bool) {
        showRemoteControlBar = value
        UserDefaults.standard.set(value, forKey: "droidbox.showRemoteControlBar")
    }

    func setAppAppearance(_ appearance: AppAppearance) {
        appAppearance = appearance
        UserDefaults.standard.set(appearance.rawValue, forKey: "droidbox.appAppearance")
        applyNSAppearance()
    }

    func setAppLanguage(_ language: AppLanguage) {
        appLanguage = language
        L10n.currentLanguage = language
        UserDefaults.standard.set(language.rawValue, forKey: "droidbox.appLanguage")
    }

    func applyNSAppearance() {
        let target: NSAppearance? = switch appAppearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if NSApp?.appearance != target {
            NSApp?.appearance = target
        }
        for window in NSApp?.windows ?? [] where window.appearance != target {
            window.appearance = target
        }
    }

    enum DroidBoxURLAction: Equatable {
        case start(avdName: String, option: LaunchOption)
        case stop(avdName: String)
        case install(path: String, avdName: String?)
        case connect(hostPort: String)
        case workflow(name: String, avdName: String?)
        case refresh
    }

    nonisolated static func parseIncomingURL(_ url: URL) -> DroidBoxURLAction? {
        guard url.scheme?.lowercased() == "droidbox",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let host = (components.host ?? "").lowercased()
        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item in
                item.value.map { (item.name.lowercased(), $0) }
            },
            uniquingKeysWith: { _, latest in latest }
        )

        switch host {
        case "start":
            guard let avd = query["avd"], !avd.isEmpty else { return nil }
            let option: LaunchOption = switch query["option"]?.lowercased() {
            case "cold", "coldboot": .coldBoot
            case "headless": .headless
            case "wipe", "wipedata": .wipeData
            default: .normal
            }
            return .start(avdName: avd, option: option)
        case "stop":
            guard let avd = query["avd"], !avd.isEmpty else { return nil }
            return .stop(avdName: avd)
        case "install":
            guard let path = query["path"], !path.isEmpty else { return nil }
            return .install(path: path, avdName: query["avd"])
        case "connect":
            guard let hostPort = query["host"], !hostPort.isEmpty else { return nil }
            return .connect(hostPort: hostPort)
        case "workflow":
            guard let name = query["name"], !name.isEmpty else { return nil }
            return .workflow(name: name, avdName: query["avd"])
        case "refresh":
            return .refresh
        default:
            return nil
        }
    }

    func handleIncomingURL(_ url: URL) async {
        guard let action = Self.parseIncomingURL(url) else {
            showToast("无法识别的链接指令: \(url.absoluteString)")
            return
        }

        appendLog("$ 处理 URL 指令: \(url.absoluteString)")
        switch action {
        case .start(let avdName, let option):
            if let avd = avds.first(where: { $0.name == avdName }) {
                startAVD(avd, option: option)
            } else {
                showToast("未找到模拟器: \(avdName)")
            }
        case .stop(let avdName):
            if let avd = avds.first(where: { $0.name == avdName }) {
                await stopAVD(avd)
            } else {
                showToast("未找到模拟器: \(avdName)")
            }
        case .install(let path, let avdName):
            let fileURL = URL(fileURLWithPath: path)
            if let avdName, let avd = avds.first(where: { $0.name == avdName }) {
                await installAPK(url: fileURL, on: avd)
            } else {
                await batchInstallAPKToRunningDevices(url: fileURL)
            }
        case .connect(let hostPort):
            _ = await connectWirelessDevice(hostPort: hostPort)
        case .workflow(let name, let avdName):
            if let wf = loadAutomationWorkflows().first(where: { $0.name == name }) {
                let target = avdName.flatMap { adbTarget(for: $0) } ?? allConnectedTargets.first
                if let target {
                    await runAutomationWorkflow(wf, on: target)
                } else {
                    showToast("当前没有已连接的设备")
                }
            } else {
                showToast(L10n.pick("未找到流水线: \(name)", "Workflow not found: \(name)", language: appLanguage))
            }
        case .refresh:
            refreshAll(userInitiated: true)
        }
    }

    func resolvePID(for packageName: String, on target: ADBTarget) async -> String? {
        let pkg = packageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else { return nil }
        guard let res = await runADB(serial: target.serial, arguments: ["shell", "pidof", "-s", pkg], logCommand: false),
              res.exitCode == 0 else {
            return nil
        }
        let pid = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return pid.allSatisfy(\.isNumber) && !pid.isEmpty ? pid : nil
    }

    func startLogcat(
        for serial: String,
        level: LogcatLevel,
        pid: String? = nil,
        onLine: @escaping @MainActor (String) -> Void
    ) -> Process? {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return nil }
        let env = envManager.buildEnvironment(for: storageMode)
        var args = ["-s", serial, "logcat", "-v", "time"]
        if let pid = pid?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            args.append("--pid=\(pid)")
        }
        args.append("*:\(level.rawValue)")
        return try? runner.launchDetached(
            executablePath: adbPath,
            arguments: args,
            environment: env
        ) { line in
            Task { @MainActor in
                onLine(line)
            }
        }
    }

    func revealSDKInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([envManager.sdkURL(for: storageMode)])
    }

    // MARK: - App Update Check

    func checkForAppUpdates() async {
        guard !isCheckingAppUpdate else { return }
        isCheckingAppUpdate = true
        appUpdateStatusMessage = nil
        defer { isCheckingAppUpdate = false }

        do {
            if let apiInfo = try await fetchLatestReleaseFromAPI() {
                handleFetchedRelease(apiInfo)
                return
            }
            if let webInfo = try await fetchLatestReleaseFromWebRedirect() {
                handleFetchedRelease(webInfo)
                return
            }
            availableAppUpdate = nil
            appUpdateStatusMessage = L10n.pick("暂无已发布的 GitHub Release 版本", "No published GitHub Releases yet", language: appLanguage)
            showToast(L10n.pick("暂无已发布的 Release 版本", "No published Releases yet", language: appLanguage))
        } catch {
            appUpdateStatusMessage = L10n.pick("检查更新失败: \(error.localizedDescription)", "Update check failed: \(error.localizedDescription)", language: appLanguage)
            showToast(L10n.pick("检查更新失败", "Update check failed", language: appLanguage))
        }
    }

    private func handleFetchedRelease(_ info: AppUpdateInfo) {
        if Self.isNewerVersion(info.latestVersion, than: currentAppVersion) {
            availableAppUpdate = info
            appUpdateStatusMessage = L10n.pick("发现新版本 v\(info.latestVersion)", "New version v\(info.latestVersion) available", language: appLanguage)
            showToast(L10n.pick("发现新版本 v\(info.latestVersion)", "New version v\(info.latestVersion) available", language: appLanguage))
        } else {
            availableAppUpdate = nil
            appUpdateStatusMessage = L10n.pick("当前已是最新版本 (v\(currentAppVersion))", "You're up to date (v\(currentAppVersion))", language: appLanguage)
            showToast(L10n.pick("当前已是最新版本", "You're up to date", language: appLanguage))
        }
    }

    private func fetchLatestReleaseFromAPI() async throws -> AppUpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/aressunshine/DroidBox/releases/latest") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            // Fall back to web redirect on 403 rate-limit, 404, etc.
            return nil
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              let htmlStr = json["html_url"] as? String,
              let htmlURL = URL(string: htmlStr) else {
            return nil
        }

        let latest = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let notes = (json["body"] as? String) ?? ""
        var dmgURL: URL? = nil
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let dlStr = asset["browser_download_url"] as? String,
                   let url = URL(string: dlStr) {
                    dmgURL = url
                    break
                }
            }
        }
        return AppUpdateInfo(latestVersion: latest, releaseNotes: notes, htmlURL: htmlURL, dmgDownloadURL: dmgURL)
    }

    private func fetchLatestReleaseFromWebRedirect() async throws -> AppUpdateInfo? {
        guard let url = URL(string: "https://github.com/aressunshine/DroidBox/releases/latest") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let finalURL = response.url,
              let tag = Self.parseReleaseTag(fromRedirectURL: finalURL) else {
            return nil
        }
        let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let dmgURL = URL(string: "https://github.com/aressunshine/DroidBox/releases/download/\(tag)/DroidBox.dmg")
        return AppUpdateInfo(
            latestVersion: latest,
            releaseNotes: "",
            htmlURL: finalURL,
            dmgDownloadURL: dmgURL
        )
    }

    nonisolated static func parseReleaseTag(fromRedirectURL url: URL) -> String? {
        guard url.path.contains("/releases/tag/") else { return nil }
        let tag = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? nil : tag
    }

    // MARK: - Team Bundle (.droidbox) Export & Import

    private func readINIValue(_ key: String, for avdName: String) -> String? {
        let url = avdConfigINIURL(for: avdName)
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in content.components(separatedBy: .newlines) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == key {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    func buildDroidBoxBundle(name: String = "DroidBox Team Bundle") -> DroidBoxBundle {
        let templates: [AVDTemplate] = avds.map { avd in
            let rawSysDir = readINIValue("image.sysdir.1", for: avd.name) ?? ""
            let trimmedSysDir = rawSysDir.hasSuffix("/") ? String(rawSysDir.dropLast()) : rawSysDir
            let profileId = readINIValue("hw.device.name", for: avd.name) ?? "medium_phone"
            return AVDTemplate(
                name: avd.name,
                profileId: profileId,
                systemImagePath: trimmedSysDir,
                hardwareConfig: loadAVDConfig(for: avd.name),
                launchConfig: loadLaunchConfig(for: avd.name)
            )
        }
        return DroidBoxBundle(
            bundleName: name,
            exportedAt: Date(),
            avds: templates,
            scenePresets: loadScenePresets()
        )
    }

    func exportDroidBoxBundle(to url: URL) {
        let bundleName = url.deletingPathExtension().lastPathComponent
        let bundle = buildDroidBoxBundle(name: bundleName.isEmpty ? "DroidBox Bundle" : bundleName)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        do {
            let data = try encoder.encode(bundle)
            try data.write(to: url, options: .atomic)
            appendLog("$ 导出配置包: \(url.path) (\(bundle.avds.count) AVDs, \(bundle.scenePresets.count) presets)")
            showToast(L10n.pick("已导出配置包: \(url.lastPathComponent)", "Exported bundle: \(url.lastPathComponent)", language: appLanguage))
        } catch {
            showToast(L10n.pick("导出配置包失败: \(error.localizedDescription)", "Failed to export bundle: \(error.localizedDescription)", language: appLanguage))
        }
    }

    nonisolated static func decodeDroidBoxBundle(from data: Data) throws -> DroidBoxBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DroidBoxBundle.self, from: data)
    }

    func prepareImportBundle(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let bundle = try Self.decodeDroidBoxBundle(from: data)
            pendingImportBundle = bundle
        } catch {
            showToast(L10n.pick("读取 .droidbox 配置包失败", "Failed to read .droidbox bundle", language: appLanguage))
        }
    }

    func importDroidBoxBundle(_ bundle: DroidBoxBundle) async {
        guard !isImportingBundle else { return }
        isImportingBundle = true
        defer { isImportingBundle = false }

        // 1. Merge scene presets (deduplicating by name, incoming updates existing)
        var mergedPresets = loadScenePresets()
        for preset in bundle.scenePresets {
            if let idx = mergedPresets.firstIndex(where: { $0.name == preset.name }) {
                mergedPresets[idx] = preset
            } else {
                mergedPresets.append(preset)
            }
        }
        saveScenePresets(mergedPresets)

        // 2. Import AVD templates
        var createdCount = 0
        var updatedCount = 0
        for tpl in bundle.avds {
            saveLaunchConfig(tpl.launchConfig, for: tpl.name)
            let exists = avds.contains { $0.name.caseInsensitiveCompare(tpl.name) == .orderedSame }
            if exists {
                _ = saveAVDConfig(tpl.hardwareConfig, for: tpl.name)
                updatedCount += 1
            } else if envStatus.isReady {
                let pkgPath = tpl.systemImagePath.isEmpty
                    ? "system-images/android-35/google_apis/\(hostArch)"
                    : tpl.systemImagePath
                if !systemImages.contains(where: { $0.packagePath == pkgPath && $0.isInstalled }) {
                    appendLog("$ 安装配置包依赖镜像: \(pkgPath)")
                    try? await installSDKPackages([pkgPath])
                }
                await createAVD(name: tpl.name, profileId: tpl.profileId, packagePath: pkgPath)
                _ = saveAVDConfig(tpl.hardwareConfig, for: tpl.name)
                createdCount += 1
            }
        }

        await refreshAVDs()
        showToast(L10n.pick(
            "导入完成：新建 \(createdCount) 台设备，更新 \(updatedCount) 台配置，同步 \(bundle.scenePresets.count) 个预设",
            "Imported: \(createdCount) created, \(updatedCount) updated, \(bundle.scenePresets.count) presets",
            language: appLanguage
        ))
    }

    func openAppUpdateDownload() {
        guard let update = availableAppUpdate else { return }
        NSWorkspace.shared.open(update.dmgDownloadURL ?? update.htmlURL)
    }

    nonisolated static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let parse: (String) -> [Int] = { ver in
            ver.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                .split(separator: ".")
                .map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }
        let a = parse(candidate)
        let b = parse(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    func terminateManagedProcessesIfNeeded() {
        pollTask?.cancel()
        pollTask = nil
        guard !keepEmulatorsAliveOnQuit else { return }
        for (_, proc) in launchedProcesses where proc.isRunning {
            proc.terminate()
        }
    }
}
