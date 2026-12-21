import Foundation
import AppKit

extension DroidBoxStore {
    func seedSystemImagesCatalog() {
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


    func refreshJDKLTSVersions() async {
        let info = await envManager.fetchAvailableJDKLTSReleases()
        availableJDKLTSVersions = info.versions
        latestJDKLTSVersion = info.latestLTS
        if !availableJDKLTSVersions.contains(selectedJDKVersion) {
            selectedJDKVersion = info.latestLTS
        }
    }

    func refreshInstalledImages() {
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


    // MARK: - Environment Initialization

    func initializeIsolatedEnvironment(
        installOptionalJDK: Bool = false,
        installOptionalScrcpy: Bool = false
    ) async {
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
                try await envManager.downloadAndInstallTemurinJDK(
                    majorVersion: selectedJDKVersion,
                    runner: runner,
                    onStatus: { [weak self] msg in
                        Task { @MainActor in
                            self?.initializationStepText = msg
                            self?.appendLog(msg)
                        }
                    },
                    onProgress: { [weak self] p in
                        Task { @MainActor in
                            self?.initializationProgress = 0.15 + p * 0.20
                        }
                    }
                )
            }

            initializationProgress = 0.35
            initializationStepText = "正在下载并配置 Command-line Tools..."
            try await envManager.downloadAndInstallCmdlineTools(
                to: sdkURL,
                runner: runner,
                onStatus: { [weak self] msg in
                    Task { @MainActor in
                        self?.initializationStepText = msg
                        self?.appendLog(msg)
                    }
                },
                onProgress: { [weak self] p in
                    Task { @MainActor in
                        self?.initializationProgress = 0.35 + p * 0.30
                    }
                }
            )

            initializationProgress = 0.65
            initializationStepText = "正在安装 platform-tools 与 emulator（已自动确认协议）..."
            try await installSDKPackages(["platform-tools", "emulator"])

            if installOptionalScrcpy && !hasScrcpy {
                initializationProgress = 0.85
                initializationStepText = "正在下载并安装 scrcpy..."
                _ = await installManagedScrcpy()
            }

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

    func installSDKPackages(_ packages: [String], onProgress: (@MainActor (Double) -> Void)? = nil) async throws {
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

        let proxyArgs = envManager.sdkManagerProxyArguments()
        appendLog("$ sdkmanager --install \(packages.joined(separator: " "))")
        let res = try await runner.run(
            executablePath: sdkManager,
            arguments: ["--sdk_root=\(currentSDKPath)"] + proxyArgs + packages,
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

    func acceptAllSDKLicenses() async -> Bool {
        guard envStatus.hasJava, let sdkManager = envManager.sdkManagerPath(for: storageMode) else {
            showToast(L10n.pick("未找到 sdkmanager 或 Java 环境", "sdkmanager or Java not found", language: appLanguage))
            return false
        }
        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ yes | sdkmanager --licenses")
        do {
            let res = try await runner.run(
                executablePath: sdkManager,
                arguments: ["--licenses"],
                environment: env,
                autoAcceptLicenses: true
            ) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            if res.exitCode == 0 {
                showToast(L10n.pick("已静默确认全部 Android SDK 协议", "Accepted all Android SDK licenses", language: appLanguage))
                return true
            }
            showToast(L10n.pick("SDK 协议确认失败", "Failed to accept SDK licenses", language: appLanguage))
            return false
        } catch {
            showToast(L10n.pick("SDK 协议确认失败: \(error.localizedDescription)", "Failed: \(error.localizedDescription)", language: appLanguage))
            return false
        }
    }

    func checkCrossPlatformEnvironment() async -> String {
        var lines: [String] = []
        lines.append("SDK: \(envStatus.hasAndroidCLI ? "✓" : "✗") (\(currentSDKPath))")
        lines.append("ADB: \(envStatus.hasPlatformTools ? "✓" : "✗") · Java: \(envStatus.hasJava ? "✓" : "✗")")
        if let res = try? await runner.run(executablePath: "/bin/zsh", arguments: ["-lc", "which flutter || true"], environment: envManager.buildEnvironment(for: storageMode)) {
            let flutterPath = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("Flutter: \(flutterPath.isEmpty ? L10n.pick("未检测到 (PATH)", "Not in PATH", language: appLanguage) : "✓ \(flutterPath)")")
        }
        return lines.joined(separator: "  |  ")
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

    // MARK: - Disk Hygiene & Cleanup

    func scanDiskCleanup() async {
        guard !isScanningCleanup else { return }
        isScanningCleanup = true
        defer { isScanningCleanup = false }

        let runningNames = Set(avds.filter { $0.state.isRunning }.map(\.name))
        let scanned = await envManager.scanDiskCleanupCandidates(for: storageMode, runningAVDNames: runningNames)
        cleanupCandidates = scanned
    }

    func performSelectedDiskCleanup() async {
        guard !isCleaningDisk else { return }
        let selected = cleanupCandidates.filter(\.isSelected)
        guard !selected.isEmpty else { return }

        isCleaningDisk = true
        defer { isCleaningDisk = false }

        let freedBytes = await Task.detached(priority: .utility) {
            let fm = FileManager.default
            var freed: Int64 = 0
            for item in selected {
                if fm.fileExists(atPath: item.path) {
                    do {
                        try fm.removeItem(atPath: item.path)
                        freed += item.sizeBytes
                    } catch {
                        continue
                    }
                }
            }
            return freed
        }.value

        refreshInstalledImages()
        await refreshAVDs()
        storageBreakdown = await envManager.computeStorageBreakdownAsync(for: storageMode)
        await scanDiskCleanup()

        appendLog("$ 磁盘瘦身释放 \(StorageBreakdown.format(freedBytes))")
        showToast(L10n.pick(
            "已清理 \(selected.count) 项，释放 \(StorageBreakdown.format(freedBytes))",
            "Cleaned \(selected.count) item(s), freed \(StorageBreakdown.format(freedBytes))",
            language: appLanguage
        ))
    }

    func clearPartialDownloadCaches() {
        let freed = envManager.clearPartialDownloads()
        showToast(L10n.pick(
            freed > 0 ? "已清理断点下载缓存 \(StorageBreakdown.format(freed))" : "暂无未完成的断点下载缓存",
            freed > 0 ? "Cleared partial download cache (\(StorageBreakdown.format(freed)))" : "No partial download cache found",
            language: appLanguage
        ))
    }

    func analyzeWithAI(title: String, logs: String, context: String = "") async {
        aiDiagnosisTitle = title
        aiDiagnosisResult = ""
        showAIDiagnosisSheet = true

        guard aiConfig.isConfigured else {
            aiDiagnosisResult = L10n.pick(
                "尚未配置 AI 模型参数，请点击右下角「去设置」填写 Endpoint、Model 与 API Key。",
                "AI config is incomplete. Open Settings to configure Endpoint, Model, and API Key.",
                language: appLanguage
            )
            return
        }

        isAnalyzingWithAI = true
        defer { isAnalyzingWithAI = false }

        do {
            let session = envManager.makeConfiguredURLSession()
            aiDiagnosisResult = try await AIDiagnosticsService.analyzeCrash(
                config: aiConfig,
                title: title,
                logs: logs,
                context: context,
                session: session
            )
        } catch {
            aiDiagnosisResult = error.localizedDescription
        }
    }
}
