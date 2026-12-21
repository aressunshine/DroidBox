import Foundation
import AppKit

extension DroidBoxStore {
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
        if let outFile = await takeScreenshotFile(of: target) {
            showToast(L10n.pick("截图已保存: \(outFile.lastPathComponent)", "Saved screenshot: \(outFile.lastPathComponent)", language: appLanguage))
        } else {
            showToast(L10n.pick("截屏失败", "Screenshot failed", language: appLanguage))
        }
    }

    /// Captures a screenshot wrapped in a device bezel frame with OS/resolution/activity watermark.
    @discardableResult
    func takeFramedScreenshot(of target: ADBTarget) async -> URL? {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return nil }
        let env = envManager.buildEnvironment(for: storageMode)
        let rawTempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("droidbox-raw-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: rawTempURL) }

        let shellCmd = "\"\(adbPath)\" -s \(target.serial) exec-out screencap -p > \"\(rawTempURL.path)\""
        guard let capRes = try? await runner.run(executablePath: "/bin/zsh", arguments: ["-c", shellCmd], environment: env),
              capRes.exitCode == 0 else {
            showToast(L10n.pick("带壳截屏失败", "Framed screenshot failed", language: appLanguage))
            return nil
        }

        async let sizeRes = runADB(serial: target.serial, arguments: ["shell", "wm", "size"], logCommand: false)
        async let verRes = runADB(serial: target.serial, arguments: ["shell", "getprop", "ro.build.version.release"], logCommand: false)
        async let activityRes = runADB(serial: target.serial, arguments: ["shell", "dumpsys", "activity", "activities"], logCommand: false)

        let rawSize = await sizeRes?.stdout ?? ""
        let resolution = rawSize
            .components(separatedBy: .newlines)
            .last(where: { $0.contains("size:") })?
            .components(separatedBy: "size:")
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let androidVersion = (await verRes?.stdout ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fgActivity = Self.parseForegroundActivity(from: await activityRes?.stdout ?? "") ?? ""

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let safeName = target.displayName.replacingOccurrences(of: " ", with: "_")
        let outURL = outputDirectoryURL().appendingPathComponent("Framed_\(safeName)_\(formatter.string(from: Date())).png")

        let metadata = ScreenshotComposer.Metadata(
            deviceName: target.displayName,
            serial: target.serial,
            resolution: resolution,
            androidVersion: androidVersion,
            foregroundActivity: fgActivity
        )
        if ScreenshotComposer.composeFramedScreenshot(rawImageURL: rawTempURL, outputURL: outURL, metadata: metadata) {
            appendLog("$ 保存带壳水印截图 -> \(outURL.path)")
            showToast(L10n.pick("带壳截图已保存: \(outURL.lastPathComponent)", "Saved framed screenshot: \(outURL.lastPathComponent)", language: appLanguage))
            return outURL
        } else {
            showToast(L10n.pick("生成带壳截图失败", "Failed to compose framed screenshot", language: appLanguage))
            return nil
        }
    }

    /// Captures a PNG screenshot on `target` and returns its saved file URL on success.
    func takeScreenshotFile(of target: ADBTarget, filePrefix: String = "DroidBox") async -> URL? {
        guard let adbPath = envManager.adbPath(for: storageMode) else { return nil }
        let outDir = outputDirectoryURL()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let safeName = target.displayName.replacingOccurrences(of: " ", with: "_")
        let outFile = outDir.appendingPathComponent("\(filePrefix)_\(safeName)_\(formatter.string(from: Date())).png")

        let env = envManager.buildEnvironment(for: storageMode)
        appendLog("$ adb -s \(target.serial) exec-out screencap -p > \(outFile.path)")
        let shellCmd = "\"\(adbPath)\" -s \(target.serial) exec-out screencap -p > \"\(outFile.path)\""
        if let res = try? await runner.run(executablePath: "/bin/zsh", arguments: ["-c", shellCmd], environment: env),
           res.exitCode == 0 {
            return outFile
        }
        return nil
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

    func detectLocalProxyTools() async -> [DetectedProxyTool] {
        let candidates: [(String, Int)] = [
            ("Charles", 8888),
            ("Proxyman", 9090),
            ("mitmproxy", 8080),
            ("Whistle", 8899)
        ]
        return await Task.detached(priority: .utility) {
            candidates.map { name, port in
                DetectedProxyTool(name: name, port: port, isListening: Self.isLocalPortListening(port))
            }
        }.value
    }

    nonisolated static func isLocalPortListening(_ port: Int) -> Bool {
        guard port > 0 && port <= 65535 else { return false }
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        var tv = timeval(tv_sec: 0, tv_usec: 150_000)
        setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    nonisolated static func parseProxyPort(from hostPort: String) -> Int? {
        let trimmed = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.lastIndex(of: ":") else {
            return Int(trimmed)
        }
        return Int(trimmed[trimmed.index(after: colon)...])
    }

    func enableTrafficCaptureTunnel(hostPort: String, on target: ADBTarget) async {
        let trimmed = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Self.parseProxyPort(from: trimmed), port > 0 && port <= 65535 else {
            showToast(L10n.pick("代理端口格式无效，请填写如 127.0.0.1:8888", "Invalid proxy format (e.g. 127.0.0.1:8888)", language: appLanguage))
            return
        }
        let revRes = await runADB(serial: target.serial, arguments: ["reverse", "tcp:\(port)", "tcp:\(port)"])
        let proxyRes = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", "127.0.0.1:\(port)"])
        if revRes?.exitCode == 0 && proxyRes?.exitCode == 0 {
            showToast(L10n.pick("已建立抓包隧道 127.0.0.1:\(port)", "Traffic tunnel active on 127.0.0.1:\(port)", language: appLanguage))
        } else {
            showToast(L10n.pick("建立抓包隧道失败", "Failed to start traffic tunnel", language: appLanguage))
        }
    }

    func disableTrafficCaptureTunnel(hostPort: String, on target: ADBTarget) async {
        if let port = Self.parseProxyPort(from: hostPort), port > 0 && port <= 65535 {
            _ = await runADB(serial: target.serial, arguments: ["reverse", "--remove", "tcp:\(port)"])
        } else {
            _ = await runADB(serial: target.serial, arguments: ["reverse", "--remove-all"])
        }
        _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "put", "global", "http_proxy", ":0"])
        _ = await runADB(serial: target.serial, arguments: ["shell", "settings", "delete", "global", "http_proxy"])
        showToast(L10n.pick("已清除代理与抓包隧道", "Cleared proxy & traffic tunnel", language: appLanguage))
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

    func isMirroring(_ target: ADBTarget) -> Bool {
        activeScrcpySerials.contains(target.serial)
    }

    nonisolated func scrcpyPath() -> String? {
        if let managed = envManager.isolatedScrcpyExecutablePath() {
            return managed
        }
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

    func installManagedScrcpy() async -> Bool {
        guard !isInstallingScrcpy else { return false }
        isInstallingScrcpy = true
        scrcpyInstallProgress = 0
        scrcpyInstallStatus = L10n.pick("正在准备下载 scrcpy...", "Preparing scrcpy download...", language: appLanguage)
        defer {
            isInstallingScrcpy = false
            scrcpyInstallProgress = 0
            scrcpyInstallStatus = ""
        }

        do {
            try await envManager.downloadAndInstallScrcpy(
                runner: runner,
                onStatus: { [weak self] msg in
                    Task { @MainActor in
                        self?.scrcpyInstallStatus = msg
                        self?.appendLog(msg)
                    }
                },
                onProgress: { [weak self] progress in
                    Task { @MainActor in
                        self?.scrcpyInstallProgress = progress
                    }
                }
            )
            appendLog("$ scrcpy 已安装到 \(envManager.isolatedScrcpyURL.path)")
            showToast(L10n.pick("scrcpy 准备就绪", "scrcpy is ready"))
            return true
        } catch {
            appendLog("错误: \(error.localizedDescription)")
            showToast(L10n.pick("下载 scrcpy 失败: \(error.localizedDescription)", "Failed to install scrcpy: \(error.localizedDescription)"))
            return false
        }
    }

    nonisolated static func parseReversePorts(from output: String) -> Set<Int> {
        var ports: Set<Int> = []
        for line in output.components(separatedBy: .newlines) {
            for token in line.split(whereSeparator: { $0.isWhitespace }) {
                let s = String(token)
                if s.hasPrefix("tcp:"), let port = Int(s.dropFirst(4)) {
                    ports.insert(port)
                }
            }
        }
        return ports
    }

    func isReversePortActive(_ port: Int, on target: ADBTarget) async -> Bool {
        guard let res = await runADB(serial: target.serial, arguments: ["reverse", "--list"], logCommand: false),
              res.exitCode == 0 else {
            return false
        }
        return Self.parseReversePorts(from: res.stdout).contains(port)
    }

    func setReversePort(_ port: Int, enabled: Bool, on target: ADBTarget) async -> Bool {
        let args = enabled
            ? ["reverse", "tcp:\(port)", "tcp:\(port)"]
            : ["reverse", "--remove", "tcp:\(port)"]
        let res = await runADB(serial: target.serial, arguments: args)
        let ok = res?.exitCode == 0
        if ok {
            showToast(enabled
                      ? L10n.pick("已开启 tcp:\(port) 端口转发", "Enabled tcp:\(port) reverse", language: appLanguage)
                      : L10n.pick("已关闭 tcp:\(port) 端口转发", "Removed tcp:\(port) reverse", language: appLanguage))
        } else {
            showToast(L10n.pick("端口转发操作失败", "Reverse port command failed", language: appLanguage))
        }
        return ok
    }

    nonisolated static func foldableStateADBArguments(stateCode: Int?) -> [String] {
        if let stateCode {
            return ["shell", "cmd", "device_state", "state", "\(stateCode)"]
        }
        return ["shell", "cmd", "device_state", "reset"]
    }

    func setFoldablePosture(stateCode: Int?, label: String, on target: ADBTarget) async {
        let res = await runADB(serial: target.serial, arguments: Self.foldableStateADBArguments(stateCode: stateCode))
        showToast(res?.exitCode == 0
                  ? L10n.pick("已切换折叠屏姿态: \(label)", "Switched foldable posture: \(label)", language: appLanguage)
                  : L10n.pick("切换姿态失败（设备可能不支持 device_state）", "Failed to switch posture", language: appLanguage))
    }

    func sendWearRotaryScroll(delta: Int, on target: ADBTarget) async {
        let res = await runADB(serial: target.serial, arguments: ["shell", "input", "rotary_scroll", "\(delta)"])
        if res?.exitCode != 0 {
            showToast(L10n.pick("表冠滚动指令执行失败", "Rotary scroll failed", language: appLanguage))
        }
    }

    func stopMirroring(_ target: ADBTarget) {
        scrcpyLaunchedAVDBySerial.removeValue(forKey: target.serial)
        if let proc = scrcpyProcesses[target.serial], proc.isRunning {
            proc.terminate()
        }
        scrcpyProcesses.removeValue(forKey: target.serial)
        activeScrcpySerials.remove(target.serial)
        showToast(L10n.pick("已停止投屏: \(target.displayName)", "Stopped mirroring: \(target.displayName)"))
    }

    func mirrorDeviceWithScrcpy(_ target: ADBTarget) {
        if isMirroring(target) {
            stopMirroring(target)
            return
        }
        if let scrcpy = scrcpyPath() {
            launchScrcpy(executablePath: scrcpy, for: target)
        } else {
            Task {
                if await installManagedScrcpy(), let scrcpy = scrcpyPath() {
                    launchScrcpy(executablePath: scrcpy, for: target)
                }
            }
        }
    }

    func toggleScrcpyAlwaysOnTop(for target: ADBTarget) {
        scrcpyAlwaysOnTop.toggle()
        UserDefaults.standard.set(scrcpyAlwaysOnTop, forKey: "droidbox.scrcpyAlwaysOnTop")
        guard isMirroring(target), let scrcpy = scrcpyPath() else { return }
        if let oldProc = scrcpyProcesses.removeValue(forKey: target.serial), oldProc.isRunning {
            oldProc.terminate()
        }
        launchScrcpy(executablePath: scrcpy, for: target)
        showToast(scrcpyAlwaysOnTop
                  ? L10n.pick("scrcpy 窗口已置顶", "scrcpy window pinned on top")
                  : L10n.pick("已取消 scrcpy 窗口置顶", "scrcpy window unpinned"))
    }

    private func launchScrcpy(executablePath scrcpy: String, for target: ADBTarget) {
        var env = envManager.buildEnvironment(for: storageMode)
        if let serverPath = envManager.scrcpyServerPath(nextTo: scrcpy) {
            env["SCRCPY_SERVER_PATH"] = serverPath
        }
        var args = [
            "-s", target.serial,
            "--window-title", target.displayName,
            "--stay-awake",
            "--max-fps=60",
            "--render-driver=metal"
        ]
        if target.isEmulator {
            args.append(contentsOf: [
                "--max-size=1280",
                "--video-bit-rate=4M",
                "--no-audio"
            ])
        }
        if scrcpyAlwaysOnTop {
            args.append("--always-on-top")
        }
        appendLog("$ scrcpy \(args.joined(separator: " "))")
        do {
            let proc = try runner.launchDetached(executablePath: scrcpy, arguments: args, environment: env) { [weak self] line in
                Task { @MainActor in self?.appendLog(line) }
            }
            scrcpyProcesses[target.serial] = proc
            activeScrcpySerials.insert(target.serial)
            proc.terminationHandler = { [weak self] terminatedProc in
                Task { @MainActor in
                    guard let self, self.scrcpyProcesses[target.serial] === terminatedProc else { return }
                    self.scrcpyProcesses.removeValue(forKey: target.serial)
                    self.activeScrcpySerials.remove(target.serial)
                    if let avdName = self.scrcpyLaunchedAVDBySerial.removeValue(forKey: target.serial),
                       let avd = self.avds.first(where: { $0.name == avdName }),
                       avd.state.isRunning {
                        self.appendLog("scrcpy 窗口已关闭，正在关闭模拟器 \(avdName)...")
                        await self.stopAVD(avd)
                    }
                }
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

    // MARK: - UI Hierarchy Inspector

    func captureUIInspectorSnapshot(for target: ADBTarget) async -> (image: NSImage?, nodes: [UIHierarchyNode], error: String?) {
        let remoteShot = "/sdcard/.droidbox_inspect.png"
        let remoteXML = "/sdcard/.droidbox_window_dump.xml"
        let localShot = FileManager.default.temporaryDirectory
            .appendingPathComponent("droidbox-inspect-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: localShot) }

        _ = await runADB(serial: target.serial, arguments: ["shell", "screencap", "-p", remoteShot], logCommand: false)
        _ = await runADB(serial: target.serial, arguments: ["pull", remoteShot, localShot.path], logCommand: false)
        let image = NSImage(contentsOf: localShot)

        let dumpRes = await runADB(
            serial: target.serial,
            arguments: ["shell", "uiautomator", "dump", remoteXML],
            logCommand: false
        )
        guard dumpRes?.exitCode == 0 else {
            return (image, [], dumpRes?.combinedOutput ?? "uiautomator dump 失败")
        }

        let catRes = await runADB(
            serial: target.serial,
            arguments: ["shell", "cat", remoteXML],
            logCommand: false
        )
        _ = await runADB(serial: target.serial, arguments: ["shell", "rm", "-f", remoteShot, remoteXML], logCommand: false)

        guard let xml = catRes?.stdout, xml.contains("<hierarchy") else {
            return (image, [], "未获取到有效的 UI 布局 XML")
        }
        let nodes = UIHierarchyNode.parseUIHierarchy(from: xml)
        return (image, nodes, nil)
    }

    func tapScreen(at point: CGPoint, on target: ADBTarget) async {
        let x = Int(point.x.rounded())
        let y = Int(point.y.rounded())
        _ = await runADB(serial: target.serial, arguments: ["shell", "input", "tap", "\(x)", "\(y)"])
    }
}
