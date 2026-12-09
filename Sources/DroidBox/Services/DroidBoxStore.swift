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

    var envStatus: EnvironmentStatus = EnvironmentStatus()
    var storageBreakdown: StorageBreakdown = StorageBreakdown()
    var avds: [AVDDevice] = []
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

    var isInitializingEnvironment: Bool = false
    var initializationStepText: String = ""
    var initializationProgress: Double = 0
    var creationStatusText: String = ""
    var toastMessage: String?

    private let envManager = EnvironmentManager()
    private let runner = CLIRunner()
    private var launchedProcesses: [String: Process] = [:]
    private var pollTask: Task<Void, Never>?

    var hostArch: String { envManager.hostArch }
    var currentSDKPath: String { envManager.sdkURL(for: storageMode).path }
    var currentAVDPath: String { envManager.avdURL(for: storageMode).path }
    var standardSDKPath: String { envManager.standardSDKURL.path }

    init() {
        loadSavedPreferences()
        seedSystemImagesCatalog()
        refreshAll()
        if !envStatus.isReady {
            showOnboardingSheet = true
        }
        startStatusPolling()
    }

    isolated deinit {
        pollTask?.cancel()
    }

    private func loadSavedPreferences() {
        let defaults = UserDefaults.standard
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
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    func refreshAll(userInitiated: Bool = false) {
        try? envManager.ensureBaseDirectories(for: storageMode)
        envStatus = envManager.inspectStatus(for: storageMode)
        refreshLaunchAtLoginStatus()
        refreshInstalledImages()
        Task {
            await refreshJDKLTSVersions()
            await refreshAVDs()
            await refreshSystemImagesFromCLI()
            await refreshProfilesFromCLI()
            storageBreakdown = envManager.computeStorageBreakdown(for: storageMode)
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

    nonisolated private static func parseAndroidSDKListOutput(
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
        let runningMap = await fetchRunningEmulatorMap()

        var updated: [AVDDevice] = []
        for name in avdNames {
            let meta = readAVDMetadata(name: name)
            var state: AVDRunState = .stopped
            if let serial = runningMap[name] {
                state = .running(serial: serial)
            } else if let existing = avds.first(where: { $0.name == name }), case .starting = existing.state {
                state = .starting
            }
            updated.append(AVDDevice(
                name: name,
                profileName: meta.profileName,
                apiDisplay: meta.apiDisplay,
                arch: meta.arch,
                isTablet: meta.isTablet,
                state: state
            ))
        }
        avds = updated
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

    private func fetchRunningEmulatorMap() async -> [String: String] {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return [:] }
        let env = envManager.buildEnvironment(for: storageMode)
        guard let res = try? await runner.run(executablePath: adbPath, arguments: ["devices"], environment: env),
              res.exitCode == 0 else {
            return [:]
        }

        var serials: [String] = []
        for line in res.stdout.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("emulator-") && trimmed.contains("\tdevice") {
                if let serial = trimmed.split(separator: "\t").first {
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
        return map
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

    nonisolated private static func parsePercentage(from line: String) -> Double? {
        guard let range = line.range(of: #"(\d{1,3})%"#, options: .regularExpression) else { return nil }
        let digits = line[range].replacingOccurrences(of: "%", with: "")
        guard let val = Double(digits) else { return nil }
        return min(max(val / 100.0, 0), 1)
    }

    // MARK: - System Images

    func installSystemImage(_ pkg: SystemImagePackage) async {
        guard let index = systemImages.firstIndex(where: { $0.id == pkg.id }) else { return }
        systemImages[index].isInstalling = true
        systemImages[index].progress = 0.05

        do {
            try await installSDKPackages([pkg.packagePath]) { [weak self] pct in
                guard let self, let idx = self.systemImages.firstIndex(where: { $0.id == pkg.id }) else { return }
                self.systemImages[idx].progress = max(self.systemImages[idx].progress, pct)
            }
            if let idx = systemImages.firstIndex(where: { $0.id == pkg.id }) {
                systemImages[idx].isInstalled = true
                systemImages[idx].progress = 1.0
                systemImages[idx].isInstalling = false
            }
            refreshAll()
            showToast("已安装 \(pkg.title)")
        } catch {
            if let idx = systemImages.firstIndex(where: { $0.id == pkg.id }) {
                systemImages[idx].isInstalling = false
                systemImages[idx].progress = 0
            }
            showToast("安装镜像失败: \(error.localizedDescription)")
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

    func startAVD(_ avd: AVDDevice, option: LaunchOption = .normal) {
        guard let emulatorPath = envManager.emulatorPath(for: storageMode) else {
            showToast("未找到 emulator 可执行文件")
            return
        }

        if let missingSysDir = missingSystemImagePath(for: avd.name) {
            appendLog("错误: 找不到系统镜像目录 \(missingSysDir)")
            showToast("该模拟器依赖的系统镜像不存在，请先在「系统镜像」中安装或重新创建")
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

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ emulator \(args.joined(separator: " "))")

        do {
            let proc = try runner.launchDetached(
                executablePath: emulatorPath,
                arguments: args,
                environment: env
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            launchedProcesses[avd.name] = proc
            Task {
                try? await Task.sleep(for: .seconds(2))
                await refreshAVDs()
            }
        } catch {
            if let idx = avds.firstIndex(where: { $0.name == avd.name }) {
                avds[idx].state = .stopped
            }
            showToast("启动失败: \(error.localizedDescription)")
        }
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
        guard let serial = avd.state.serial, let adbPath = envManager.adbPath(for: storageMode) else {
            showToast("请先启动模拟器再安装 APK")
            return
        }

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(serial) install -r \(url.path)")
        do {
            let res = try await runner.run(
                executablePath: adbPath,
                arguments: ["-s", serial, "install", "-r", url.path],
                environment: env
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            if res.exitCode == 0 {
                showToast("APK 安装成功: \(url.lastPathComponent)")
            } else {
                showToast("APK 安装失败: \(res.combinedOutput)")
            }
        } catch {
            showToast("APK 安装出错: \(error.localizedDescription)")
        }
    }

    func takeScreenshot(of avd: AVDDevice) async {
        guard let serial = avd.state.serial, let adbPath = envManager.adbPath(for: storageMode) else { return }
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let outFile = desktop.appendingPathComponent("DroidBox_\(avd.name)_\(formatter.string(from: Date())).png")

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(serial) exec-out screencap -p > \(outFile.path)")
        let shellCmd = "\"\(adbPath)\" -s \(serial) exec-out screencap -p > \"\(outFile.path)\""
        if let res = try? await runner.run(executablePath: "/bin/zsh", arguments: ["-c", shellCmd], environment: env),
           res.exitCode == 0 {
            showToast("截图已保存到桌面: \(outFile.lastPathComponent)")
        } else {
            showToast("截屏失败")
        }
    }

    func revealSDKInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([envManager.sdkURL(for: storageMode)])
    }

    func terminateManagedProcessesIfNeeded() {
        guard !keepEmulatorsAliveOnQuit else { return }
        for (_, proc) in launchedProcesses where proc.isRunning {
            proc.terminate()
        }
    }
}
