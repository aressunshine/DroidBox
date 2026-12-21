import Foundation
import AppKit

extension DroidBoxStore {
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
        guard let data = UserDefaults.standard.data(forKey: "droidbox.automationWorkflows") else {
            let defaults = Self.defaultAutomationWorkflows(language: appLanguage)
            saveAutomationWorkflows(defaults)
            return defaults
        }
        guard let list = try? JSONDecoder().decode([AutomationWorkflow].self, from: data) else {
            return []
        }
        return list
    }

    private static func defaultAutomationWorkflows(language: AppLanguage) -> [AutomationWorkflow] {
        [
            AutomationWorkflow(
                name: L10n.pick("深色模式对比截屏", "Dark Mode Screenshot", language: language),
                steps: [
                    AutomationWorkflowStep(kind: .setDarkMode, value: "true"),
                    AutomationWorkflowStep(kind: .waitSeconds, value: "1"),
                    AutomationWorkflowStep(kind: .takeScreenshot)
                ]
            ),
            AutomationWorkflow(
                name: L10n.pick("浅色模式对比截屏", "Light Mode Screenshot", language: language),
                steps: [
                    AutomationWorkflowStep(kind: .setDarkMode, value: "false"),
                    AutomationWorkflowStep(kind: .waitSeconds, value: "1"),
                    AutomationWorkflowStep(kind: .takeScreenshot)
                ]
            ),
            AutomationWorkflow(
                name: L10n.pick("打开系统设置并截屏", "Open Settings & Screenshot", language: language),
                steps: [
                    AutomationWorkflowStep(kind: .shellCommand, value: "am start -a android.settings.SETTINGS"),
                    AutomationWorkflowStep(kind: .waitSeconds, value: "2"),
                    AutomationWorkflowStep(kind: .takeScreenshot)
                ]
            )
        ]
    }

    func saveAutomationWorkflows(_ workflows: [AutomationWorkflow]) {
        if let data = try? JSONEncoder().encode(workflows) {
            UserDefaults.standard.set(data, forKey: "droidbox.automationWorkflows")
        }
    }

    func runAutomationWorkflow(
        _ workflow: AutomationWorkflow,
        on target: ADBTarget,
        showCompletionToast: Bool = true,
        onStep: ((Int, Int, AutomationWorkflowStep) -> Void)? = nil
    ) async {
        appendLog("$ 运行自动化流水线「\(workflow.name)」(\(workflow.steps.count) 步) -> \(target.displayName)")
        for (index, step) in workflow.steps.enumerated() {
            onStep?(index + 1, workflow.steps.count, step)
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
            case .waitSeconds:
                let sec = max(0.1, min(60.0, Double(step.value.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1.0))
                try? await Task.sleep(for: .seconds(sec))
            case .shellCommand:
                let cmd = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cmd.isEmpty {
                    _ = await runADB(serial: target.serial, arguments: ["shell", cmd])
                }
            case .grantPermission:
                let parts = step.value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if parts.count >= 2 {
                    _ = await runADB(serial: target.serial, arguments: ["shell", "pm", "grant", parts[0], parts[1]])
                }
            case .tapCoordinates:
                let nums = step.value.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
                if nums.count >= 2 {
                    _ = await runADB(serial: target.serial, arguments: ["shell", "input", "tap", "\(Int(nums[0]))", "\(Int(nums[1]))"])
                }
            case .inputText:
                if !step.value.isEmpty {
                    await sendText(step.value, to: target)
                }
            }
        }
        if showCompletionToast {
            showToast(L10n.pick("已完成流水线「\(workflow.name)」", "Completed workflow \"\(workflow.name)\"", language: appLanguage))
        }
    }

    func generateWorkflowWithAI(instruction: String) async throws -> (name: String?, steps: [AutomationWorkflowStep]) {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "DroidBoxAI", code: -1, userInfo: [
                NSLocalizedDescriptionKey: L10n.pick("请输入流水线描述", "Please enter a workflow description", language: appLanguage)
            ])
        }
        return try await AIDiagnosticsService.generateWorkflow(
            config: aiConfig,
            instruction: trimmed,
            session: envManager.makeConfiguredURLSession()
        )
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
            case "scrcpy": .scrcpy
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


    nonisolated static func sanitizeDeepLink(_ rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let items = components.queryItems, !items.isEmpty else {
            return rawURL
        }
        let sensitiveKeys: Set<String> = [
            "token", "access_token", "auth", "authorization",
            "key", "api_key", "apikey", "secret", "password",
            "pwd", "session", "sessionid", "ticket", "code"
        ]
        components.queryItems = items.map { item in
            let lower = item.name.lowercased()
            if sensitiveKeys.contains(lower) || lower.contains("token") || lower.contains("secret") {
                return URLQueryItem(name: item.name, value: "<REDACTED>")
            }
            return item
        }
        return components.string ?? rawURL
    }

    func buildDroidBoxBundle(name: String = "DroidBox Team Bundle", sanitized: Bool = false) -> DroidBoxBundle {
        let templates: [AVDTemplate] = avds.map { avd in
            let rawSysDir = readINIValue("image.sysdir.1", for: avd.name) ?? ""
            let trimmedSysDir = rawSysDir.hasSuffix("/") ? String(rawSysDir.dropLast()) : rawSysDir
            let profileId = readINIValue("hw.device.name", for: avd.name) ?? "medium_phone"
            var launchCfg = loadLaunchConfig(for: avd.name)
            if sanitized {
                launchCfg.httpProxy = ""
                launchCfg.dnsServer = ""
            }
            return AVDTemplate(
                name: avd.name,
                profileId: profileId,
                systemImagePath: trimmedSysDir,
                hardwareConfig: loadAVDConfig(for: avd.name),
                launchConfig: launchCfg
            )
        }
        let presets = loadScenePresets().map { preset in
            guard sanitized else { return preset }
            var copy = preset
            copy.httpProxy = ""
            return copy
        }
        let workflows = loadAutomationWorkflows().map { wf in
            guard sanitized else { return wf }
            var copy = wf
            copy.steps = copy.steps.map { step in
                var s = step
                switch s.kind {
                case .setProxy:
                    s.value = ""
                case .openDeepLink:
                    s.value = Self.sanitizeDeepLink(s.value)
                default:
                    break
                }
                return s
            }
            return copy
        }
        return DroidBoxBundle(
            schemaVersion: 2,
            bundleName: name,
            exportedAt: Date(),
            avds: templates,
            scenePresets: presets,
            workflows: workflows
        )
    }

    func exportDroidBoxBundle(to url: URL, sanitized: Bool = true) {
        let bundleName = url.deletingPathExtension().lastPathComponent
        let bundle = buildDroidBoxBundle(name: bundleName.isEmpty ? "DroidBox Bundle" : bundleName, sanitized: sanitized)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        do {
            let data = try encoder.encode(bundle)
            try data.write(to: url, options: .atomic)
            appendLog("$ 导出配置包: \(url.path) (\(bundle.avds.count) AVDs, \(bundle.scenePresets.count) presets, sanitized=\(sanitized))")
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

        // 1.5 Merge automation workflows if present
        if let incomingWorkflows = bundle.workflows, !incomingWorkflows.isEmpty {
            var mergedWorkflows = loadAutomationWorkflows()
            for wf in incomingWorkflows {
                if let idx = mergedWorkflows.firstIndex(where: { $0.name == wf.name }) {
                    mergedWorkflows[idx] = wf
                } else {
                    mergedWorkflows.append(wf)
                }
            }
            saveAutomationWorkflows(mergedWorkflows)
        }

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

}
