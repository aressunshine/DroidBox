import Foundation

final class MCPServer {
    private let bridge = ADBBridge()

    func runStdioLoop() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            handleRequest(req)
        }
    }

    private func handleRequest(_ req: [String: Any]) {
        let method = req["method"] as? String ?? ""
        let id = req["id"]

        // Notifications have no id and require no response
        guard let id else { return }

        switch method {
        case "initialize":
            let result: [String: Any] = [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "droidbox-mcp", "version": "1.0.0"]
            ]
            sendResponse(id: id, result: result)

        case "ping":
            sendResponse(id: id, result: [:])

        case "tools/list":
            sendResponse(id: id, result: ["tools": toolDefinitions()])

        case "tools/call":
            let params = req["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            let (text, isError) = callTool(name: name, args: args)
            let result: [String: Any] = [
                "content": [["type": "text", "text": text]],
                "isError": isError
            ]
            sendResponse(id: id, result: result)

        default:
            sendError(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func sendResponse(id: Any, result: [String: Any]) {
        let payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        writeJSONLine(payload)
    }

    private func sendError(id: Any, code: Int, message: String) {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message]
        ]
        writeJSONLine(payload)
    }

    private func writeJSONLine(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              var str = String(data: data, encoding: .utf8) else { return }
        str.append("\n")
        if let outData = str.data(using: .utf8) {
            FileHandle.standardOutput.write(outData)
            fflush(stdout)
        }
    }

    private func callTool(name: String, args: [String: Any]) -> (String, Bool) {
        let serial = args["serial"] as? String

        switch name {
        case "list_devices":
            return (bridge.listDevices(), false)

        case "start_avd":
            guard let avdName = args["avd_name"] as? String, !avdName.isEmpty else {
                return ("Missing required argument: avd_name", true)
            }
            let cold = args["cold_boot"] as? Bool ?? false
            let headless = args["headless"] as? Bool ?? false
            let res = bridge.startAVD(name: avdName, coldBoot: cold, headless: headless)
            return (res.message, !res.ok)

        case "stop_avd":
            let res = bridge.runADB(["emu", "kill"], serial: serial)
            return (res.exitCode == 0 ? "Stopped emulator" : res.output, res.exitCode != 0)

        case "install_apk":
            guard let apkPath = args["apk_path"] as? String, !apkPath.isEmpty else {
                return ("Missing required argument: apk_path", true)
            }
            let downgrade = args["allow_downgrade"] as? Bool ?? false
            var adbArgs = ["install", "-r"]
            if downgrade { adbArgs.append("-d") }
            adbArgs.append(apkPath)
            let res = bridge.runADB(adbArgs, serial: serial)
            return (res.output, res.exitCode != 0)

        case "take_screenshot":
            let outPath: String
            if let provided = args["output_path"] as? String, !provided.isEmpty {
                outPath = provided
            } else {
                let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/DroidBox", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                outPath = dir.appendingPathComponent("mcp-shot-\(Int(Date().timeIntervalSince1970)).png").path
            }
            let remote = "/sdcard/.droidbox_mcp_shot.png"
            let cap = bridge.runADB(["shell", "screencap", "-p", remote], serial: serial)
            guard cap.exitCode == 0 else { return (cap.output, true) }
            let pull = bridge.runADB(["pull", remote, outPath], serial: serial)
            _ = bridge.runADB(["shell", "rm", "-f", remote], serial: serial)
            return (pull.exitCode == 0 ? "Saved screenshot to \(outPath)" : pull.output, pull.exitCode != 0)

        case "capture_ui_tree":
            let res = bridge.captureUITree(serial: serial)
            return (res.json, !res.ok)

        case "tap":
            guard let x = args["x"] as? Int, let y = args["y"] as? Int else {
                return ("Missing required integer arguments: x, y", true)
            }
            let res = bridge.runADB(["shell", "input", "tap", "\(x)", "\(y)"], serial: serial)
            return (res.exitCode == 0 ? "Tapped (\(x), \(y))" : res.output, res.exitCode != 0)

        case "input_text":
            guard let text = args["text"] as? String else {
                return ("Missing required argument: text", true)
            }
            let escaped = text.replacingOccurrences(of: " ", with: "%s")
            let res = bridge.runADB(["shell", "input", "text", escaped], serial: serial)
            return (res.exitCode == 0 ? "Typed text" : res.output, res.exitCode != 0)

        case "read_logcat":
            let level = (args["level"] as? String ?? "W").uppercased()
            let tailLines = args["tail_lines"] as? Int ?? 100
            var adbArgs = ["logcat", "-d", "-v", "time"]
            if let pkg = args["package_name"] as? String, !pkg.isEmpty {
                let pidRes = bridge.runADB(["shell", "pidof", "-s", pkg], serial: serial)
                let pid = pidRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if !pid.isEmpty && pid.allSatisfy(\.isNumber) {
                    adbArgs.append("--pid=\(pid)")
                }
            }
            adbArgs.append("*:\(level)")
            let res = bridge.runADB(adbArgs, serial: serial)
            if res.exitCode != 0 { return (res.output, true) }
            let lines = res.output.components(separatedBy: .newlines).suffix(max(1, min(500, tailLines)))
            return (lines.joined(separator: "\n"), false)

        default:
            return ("Unknown tool: \(name)", true)
        }
    }

    private func toolDefinitions() -> [[String: Any]] {
        let serialProp: [String: Any] = ["type": "string", "description": "Optional ADB device serial (omit if only one device connected)"]
        return [
            [
                "name": "list_devices",
                "description": "List connected ADB devices (emulators & physical) and available AVDs",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "start_avd",
                "description": "Start an Android Virtual Device (AVD) by name",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "avd_name": ["type": "string", "description": "AVD name from list_devices"],
                        "cold_boot": ["type": "boolean", "description": "Cold boot without loading snapshot"],
                        "headless": ["type": "boolean", "description": "Run without emulator window"]
                    ],
                    "required": ["avd_name"]
                ]
            ],
            [
                "name": "stop_avd",
                "description": "Stop a running Android emulator",
                "inputSchema": ["type": "object", "properties": ["serial": serialProp]]
            ],
            [
                "name": "install_apk",
                "description": "Install an APK onto a connected device or emulator",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "apk_path": ["type": "string", "description": "Local path to .apk file"],
                        "serial": serialProp,
                        "allow_downgrade": ["type": "boolean", "description": "Pass -d to allow version downgrade"]
                    ],
                    "required": ["apk_path"]
                ]
            ],
            [
                "name": "take_screenshot",
                "description": "Capture a screenshot from the device screen and return the local PNG path",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "serial": serialProp,
                        "output_path": ["type": "string", "description": "Optional output PNG path"]
                    ]
                ]
            ],
            [
                "name": "capture_ui_tree",
                "description": "Dump current Android UI hierarchy (clickable/labeled elements with bounds and center coordinates)",
                "inputSchema": ["type": "object", "properties": ["serial": serialProp]]
            ],
            [
                "name": "tap",
                "description": "Tap screen coordinates (x, y) on the device",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "x": ["type": "integer", "description": "X coordinate in pixels"],
                        "y": ["type": "integer", "description": "Y coordinate in pixels"],
                        "serial": serialProp
                    ],
                    "required": ["x", "y"]
                ]
            ],
            [
                "name": "input_text",
                "description": "Type ASCII text into the focused input field on the device",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string", "description": "Text to type"],
                        "serial": serialProp
                    ],
                    "required": ["text"]
                ]
            ],
            [
                "name": "read_logcat",
                "description": "Read recent logcat lines from the device, optionally filtered by package name and log level",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "serial": serialProp,
                        "package_name": ["type": "string", "description": "Optional Android package name to filter by PID"],
                        "level": ["type": "string", "description": "Minimum log level: V, D, I, W, E (default W)"],
                        "tail_lines": ["type": "integer", "description": "Number of trailing lines (default 100, max 500)"]
                    ]
                ]
            ]
        ]
    }
}
