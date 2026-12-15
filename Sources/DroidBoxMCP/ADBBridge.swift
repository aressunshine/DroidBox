import Foundation

struct ADBBridge {
    let sdkURL: URL
    let avdURL: URL

    init() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("DroidBox", isDirectory: true)

        let defaults = UserDefaults(suiteName: "com.droidbox.emulator") ?? UserDefaults.standard
        let mode = defaults.string(forKey: "DroidBox.sdkMode") ?? "isolated"
        switch mode {
        case "standard":
            self.sdkURL = home.appendingPathComponent("Library/Android/sdk", isDirectory: true)
            self.avdURL = home.appendingPathComponent(".android/avd", isDirectory: true)
        case "custom":
            if let custom = defaults.string(forKey: "DroidBox.customSDKPath"), !custom.isEmpty {
                self.sdkURL = URL(fileURLWithPath: custom, isDirectory: true)
                self.avdURL = home.appendingPathComponent(".android/avd", isDirectory: true)
            } else {
                self.sdkURL = appSupport.appendingPathComponent("sdk", isDirectory: true)
                self.avdURL = appSupport.appendingPathComponent(".android/avd", isDirectory: true)
            }
        default:
            self.sdkURL = appSupport.appendingPathComponent("sdk", isDirectory: true)
            self.avdURL = appSupport.appendingPathComponent(".android/avd", isDirectory: true)
        }
    }

    var adbPath: String? {
        let fm = FileManager.default
        let isolated = sdkURL.appendingPathComponent("platform-tools/adb").path
        if fm.isExecutableFile(atPath: isolated) { return isolated }
        for fallback in ["/opt/homebrew/bin/adb", "/usr/local/bin/adb", "/usr/bin/adb"] {
            if fm.isExecutableFile(atPath: fallback) { return fallback }
        }
        return nil
    }

    var emulatorPath: String? {
        let path = sdkURL.appendingPathComponent("emulator/emulator").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["ANDROID_HOME"] = sdkURL.path
        env["ANDROID_SDK_ROOT"] = sdkURL.path
        env["ANDROID_AVD_HOME"] = avdURL.path
        return env
    }

    func runProcess(executable: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        proc.waitUntilExit()
        let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (proc.terminationStatus, outStr, errStr)
    }

    func runADB(_ arguments: [String], serial: String? = nil) -> (exitCode: Int32, output: String) {
        guard let adb = adbPath else {
            return (-1, "adb executable not found under \(sdkURL.path)")
        }
        var args: [String] = []
        if let serial, !serial.isEmpty {
            args.append(contentsOf: ["-s", serial])
        }
        args.append(contentsOf: arguments)
        let res = runProcess(executable: adb, arguments: args)
        let combined = [res.stdout, res.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        return (res.exitCode, combined)
    }

    func listDevices() -> String {
        let adbRes = runADB(["devices", "-l"])
        var avdsText = ""
        if let emu = emulatorPath {
            let emuRes = runProcess(executable: emu, arguments: ["-list-avds"])
            avdsText = emuRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return """
        SDK: \(sdkURL.path)
        ADB: \(adbPath ?? "not found")
        Emulator: \(emulatorPath ?? "not found")

        [ADB Devices]
        \(adbRes.output.trimmingCharacters(in: .whitespacesAndNewlines))

        [Available AVDs]
        \(avdsText.isEmpty ? "(none)" : avdsText)
        """
    }

    func startAVD(name: String, coldBoot: Bool, headless: Bool) -> (ok: Bool, message: String) {
        guard let emu = emulatorPath else {
            return (false, "emulator executable not found")
        }
        var args = ["-avd", name]
        if coldBoot { args.append("-no-snapshot-load") }
        if headless { args.append("-no-window") }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: emu)
        proc.arguments = args
        proc.environment = environment
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            return (true, "Started emulator '\(name)' (PID \(proc.processIdentifier))")
        } catch {
            return (false, "Failed to start emulator '\(name)': \(error.localizedDescription)")
        }
    }

    func captureUITree(serial: String?) -> (ok: Bool, json: String) {
        let remoteXML = "/sdcard/.droidbox_mcp_dump.xml"
        let dumpRes = runADB(["shell", "uiautomator", "dump", remoteXML], serial: serial)
        guard dumpRes.exitCode == 0 else {
            return (false, "uiautomator dump failed: \(dumpRes.output)")
        }
        let catRes = runADB(["shell", "cat", remoteXML], serial: serial)
        _ = runADB(["shell", "rm", "-f", remoteXML], serial: serial)
        guard catRes.exitCode == 0, catRes.output.contains("<hierarchy") else {
            return (false, "Failed to read UI hierarchy XML")
        }
        let parser = MCPUIXMLParser()
        let nodes = parser.parse(xml: catRes.output)
        guard let data = try? JSONSerialization.data(withJSONObject: nodes, options: [.prettyPrinted]),
              let jsonStr = String(data: data, encoding: .utf8) else {
            return (false, "Failed to serialize UI nodes")
        }
        return (true, jsonStr)
    }
}

private final class MCPUIXMLParser: NSObject, XMLParserDelegate {
    private var nodes: [[String: Any]] = []

    func parse(xml: String) -> [[String: Any]] {
        nodes.removeAll()
        guard let data = xml.data(using: .utf8) else { return [] }
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return nodes
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName == "node" else { return }
        let text = attributeDict["text"] ?? ""
        let resId = attributeDict["resource-id"] ?? ""
        let desc = attributeDict["content-desc"] ?? ""
        let clickable = attributeDict["clickable"] == "true"
        // Keep nodes with useful info or clickable targets to keep MCP context compact
        guard clickable || !text.isEmpty || !resId.isEmpty || !desc.isEmpty else { return }

        let bounds = attributeDict["bounds"] ?? ""
        let nums = bounds.split(whereSeparator: { !$0.isNumber && $0 != "-" }).compactMap { Int($0) }
        var entry: [String: Any] = [
            "class": (attributeDict["class"] ?? "").split(separator: ".").last.map(String.init) ?? "",
            "clickable": clickable,
            "bounds": bounds
        ]
        if !text.isEmpty { entry["text"] = text }
        if !resId.isEmpty { entry["resource_id"] = resId }
        if !desc.isEmpty { entry["content_desc"] = desc }
        if nums.count == 4 {
            entry["center_x"] = (nums[0] + nums[2]) / 2
            entry["center_y"] = (nums[1] + nums[3]) / 2
        }
        nodes.append(entry)
    }
}
