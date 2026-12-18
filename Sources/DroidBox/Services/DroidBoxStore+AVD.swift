import Foundation
import AppKit

extension DroidBoxStore {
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

        let matchedImage = systemImages.first(where: { $0.packagePath == targetPkg })
        let apiNumber: Int = {
            if let lvl = matchedImage?.apiLevel, lvl > 0 { return lvl }
            if let range = targetPkg.range(of: #"android-(\d+)"#, options: .regularExpression) {
                let digits = targetPkg[range].dropFirst("android-".count)
                if let parsed = Int(digits) { return parsed }
            }
            return 35
        }()
        let baseName = "medium_phone_API_\(apiNumber)"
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

        let launchConfig = loadLaunchConfig(for: avd.name)
        let args = Self.emulatorLaunchArguments(for: avd.name, option: option, launchConfig: launchConfig)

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
                schedulePostBootLocaleIfNeeded(for: avd.name, launchConfig: launchConfig)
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

    nonisolated static func emulatorLaunchArguments(
        for avdName: String,
        option: LaunchOption,
        launchConfig: AVDLaunchConfig
    ) -> [String] {
        var args = ["-avd", avdName]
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

        if launchConfig.autoApplyLocaleOnBoot {
            let bootProps: [(String, String)] = [
                ("persist.sys.locale", launchConfig.sysLocale),
                ("persist.sys.language", launchConfig.sysLanguage),
                ("persist.sys.country", launchConfig.sysCountry),
                ("persist.sys.timezone", launchConfig.sysTimezone)
            ]
            for (key, rawValue) in bootProps {
                let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    args.append(contentsOf: ["-prop", "\(key)=\(trimmed)"])
                }
            }
        }

        let extra = launchConfig.extraArgs
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        if !extra.isEmpty {
            args.append(contentsOf: extra)
        }
        return args
    }

    nonisolated static func postBootLocaleShellCommand(launchConfig: AVDLaunchConfig) -> String? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_/.+")
        func clean(_ s: String) -> String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return String(trimmed.unicodeScalars.filter { allowed.contains($0) })
        }

        let locale = clean(launchConfig.sysLocale)
        let language = clean(launchConfig.sysLanguage)
        let country = clean(launchConfig.sysCountry)
        let timezone = clean(launchConfig.sysTimezone)

        var cmds: [String] = []
        if !locale.isEmpty {
            cmds.append("setprop persist.sys.locale \(locale)")
            cmds.append("settings put system system_locales \(locale)")
        }
        if !language.isEmpty {
            cmds.append("setprop persist.sys.language \(language)")
        }
        if !country.isEmpty {
            cmds.append("setprop persist.sys.country \(country)")
        }
        if !timezone.isEmpty {
            cmds.append("setprop persist.sys.timezone \(timezone)")
        }
        guard !cmds.isEmpty else { return nil }
        cmds.append("stop; start")
        return cmds.joined(separator: "; ")
    }

    private func schedulePostBootLocaleIfNeeded(for avdName: String, launchConfig: AVDLaunchConfig) {
        localeApplyTasks.removeValue(forKey: avdName)?.cancel()
        guard launchConfig.autoApplyLocaleOnBoot else { return }
        let targetLocale = launchConfig.sysLocale.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetLocale.isEmpty, Self.postBootLocaleShellCommand(launchConfig: launchConfig) != nil else {
            return
        }

        localeApplyTasks[avdName] = Task { [weak self] in
            guard let self else { return }
            defer { Task { @MainActor in self.localeApplyTasks.removeValue(forKey: avdName) } }

            // Poll up to 120s for the AVD to finish booting (sys.boot_completed == 1)
            for _ in 0..<60 {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }

                guard let serial = self.avds.first(where: { $0.name == avdName })?.state.serial else {
                    continue
                }
                guard let bootRes = await self.runADB(serial: serial, arguments: ["shell", "getprop", "sys.boot_completed"], logCommand: false),
                      bootRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1" else {
                    continue
                }

                await self.applyPostBootLocaleIfNeeded(avdName: avdName, serial: serial, launchConfig: launchConfig)
                return
            }
        }
    }

    private func applyPostBootLocaleIfNeeded(avdName: String, serial: String, launchConfig: AVDLaunchConfig) async {
        let targetLocale = launchConfig.sysLocale.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetLocale.isEmpty,
              let shellCmd = Self.postBootLocaleShellCommand(launchConfig: launchConfig),
              let adbPath = envManager.adbPath(for: storageMode) else { return }

        if let currentRes = await runADB(serial: serial, arguments: ["shell", "getprop", "persist.sys.locale"], logCommand: false) {
            let currentLocale = currentRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if currentLocale.caseInsensitiveCompare(targetLocale) == .orderedSame {
                return
            }
        }

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(serial) root (auto locale -> \(targetLocale))")
        guard let rootRes = try? await runner.run(executablePath: adbPath, arguments: ["-s", serial, "root"], environment: env) else {
            return
        }
        let rootOut = rootRes.combinedOutput.lowercased()
        if rootRes.exitCode != 0 || rootOut.contains("cannot run as root") {
            appendLog("跳过自动切换语言：\(avdName) 为非 root 镜像 (如 Google Play)，请使用调试面板「语言设置」快捷切换。")
            return
        }

        _ = try? await runner.run(executablePath: adbPath, arguments: ["-s", serial, "wait-for-device"], environment: env)
        try? await Task.sleep(for: .milliseconds(500))

        appendLog("$ adb -s \(serial) shell \"\(shellCmd)\"")
        _ = await runADB(serial: serial, arguments: ["shell", shellCmd], logCommand: false)
        showToast(L10n.pick(
            "已自动切换 \(avdName) 为 \(targetLocale)，正在刷新界面...",
            "Applied \(targetLocale) to \(avdName), reloading UI...",
            language: appLanguage
        ))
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
        localeApplyTasks.removeValue(forKey: avd.name)?.cancel()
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

    func revealAVDInFinder(_ avd: AVDDevice) {
        let avdBase = envManager.avdURL(for: storageMode)
        let folder = avdBase.appendingPathComponent("\(avd.name).avd", isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else if FileManager.default.fileExists(atPath: avdBase.path) {
            NSWorkspace.shared.open(avdBase)
        } else {
            showToast(L10n.pick("未找到模拟器目录", "AVD folder not found", language: appLanguage))
        }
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


    func readINIValue(_ key: String, for avdName: String) -> String? {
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

}
