import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension ADBDebugSheet {
    var toolsTab: some View {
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
                        Task { _ = await store.takeFramedScreenshot(of: target) }
                    } label: {
                        Label(L10n.pick("带壳水印截屏", "Framed Shot", language: lang), systemImage: "iphone.badge.play")
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("生成带手机外壳与设备参数水印的截图", "Capture screenshot with device shell & metadata watermark", language: lang))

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

                    Button {
                        Task {
                            let res = await store.runADB(serial: target.serial, arguments: ["shell", "am", "start", "-a", "android.settings.LOCALE_SETTINGS"])
                            store.showToast(
                                res?.exitCode == 0
                                    ? L10n.pick("已打开系统语言设置，添加中文并拖到第一位即可", "Opened Language Settings on device", language: lang)
                                    : L10n.pick("打开语言设置失败", "Failed to open Language Settings", language: lang)
                            )
                        }
                    } label: {
                        Label(L10n.pick("语言设置", "Language", language: lang), systemImage: "globe")
                    }
                    .buttonStyle(.bordered)
                    .help(L10n.pick("在设备上直接打开「系统语言」设置页", "Open Android Language Settings on device", language: lang))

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

            GroupBox(L10n.pick("多形态设备专属控制 (折叠屏 / Wear OS / TV)", "Form-Factor Controls (Foldable / Wear OS / TV)", language: lang)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(L10n.pick("折叠屏:", "Foldable:", language: lang))
                            .font(.caption.weight(.medium))
                            .frame(width: 68, alignment: .leading)
                        Button(L10n.pick("展开", "Opened", language: lang)) {
                            Task { await store.setFoldablePosture(stateCode: 2, label: "展开", on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        Button(L10n.pick("半折", "Half-Opened", language: lang)) {
                            Task { await store.setFoldablePosture(stateCode: 1, label: "半折", on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        Button(L10n.pick("闭合", "Closed", language: lang)) {
                            Task { await store.setFoldablePosture(stateCode: 0, label: "闭合", on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        Button(L10n.pick("恢复默认", "Reset", language: lang)) {
                            Task { await store.setFoldablePosture(stateCode: nil, label: "默认", on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        Text("Wear OS:")
                            .font(.caption.weight(.medium))
                            .frame(width: 68, alignment: .leading)
                        Button(L10n.pick("表冠顺时针", "Crown +", language: lang)) {
                            Task { await store.sendWearRotaryScroll(delta: 1, on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        Button(L10n.pick("表冠逆时针", "Crown -", language: lang)) {
                            Task { await store.sendWearRotaryScroll(delta: -1, on: target) }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        keyButton(L10n.pick("表冠按压", "Stem Home", language: lang), keyCode: "3")
                        keyButton(L10n.pick("侧边功能键", "Side Button", language: lang), keyCode: "265")
                    }

                    HStack(spacing: 8) {
                        Text(L10n.pick("TV/车机:", "TV / Auto:", language: lang))
                            .font(.caption.weight(.medium))
                            .frame(width: 68, alignment: .leading)
                        keyButton("↑", keyCode: "19")
                        keyButton("↓", keyCode: "20")
                        keyButton("←", keyCode: "21")
                        keyButton("→", keyCode: "22")
                        keyButton(L10n.pick("确认 (OK)", "OK", language: lang), keyCode: "23")
                        keyButton(L10n.pick("菜单", "Menu", language: lang), keyCode: "82")
                    }
                }
                .padding(8)
            }

            Spacer()
        }
    }


    var simulationTab: some View {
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

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(L10n.pick("抓包伴侣:", "Traffic Proxy:", language: store.appLanguage))
                                    .font(.caption.weight(.medium))
                                TextField("127.0.0.1:8888", text: $dynamicProxy)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 150)

                                Button(L10n.pick("一键隧道抓包", "Tunnel & Proxy", language: store.appLanguage)) {
                                    Task { await store.enableTrafficCaptureTunnel(hostPort: dynamicProxy, on: target) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .help(L10n.pick("自动建立 adb reverse 隧道并设置设备全局 HTTP 代理", "Setup adb reverse tunnel and set device HTTP proxy", language: store.appLanguage))

                                Button(L10n.pick("清除代理与隧道", "Clear", language: store.appLanguage)) {
                                    Task { await store.disableTrafficCaptureTunnel(hostPort: dynamicProxy, on: target) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(L10n.pick("推送证书...", "Push CA...", language: store.appLanguage)) {
                                    pickCertAndPush()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(L10n.pick("证书设置", "Security Settings", language: store.appLanguage)) {
                                    Task {
                                        _ = await store.runADB(serial: target.serial, arguments: ["shell", "am", "start", "-a", "android.settings.SECURITY_SETTINGS"])
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            HStack(spacing: 6) {
                                Text(L10n.pick("本机抓包探测:", "Detected:", language: store.appLanguage))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                ForEach(detectedProxies) { tool in
                                    Button {
                                        dynamicProxy = "127.0.0.1:\(tool.port)"
                                    } label: {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(tool.isListening ? Color.green : Color.secondary.opacity(0.4))
                                                .frame(width: 6, height: 6)
                                            Text("\(tool.name) :\(tool.port)")
                                                .font(.caption2)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                Button {
                                    Task { detectedProxies = await store.detectLocalProxyTools() }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption2)
                                }
                                .buttonStyle(.borderless)
                                .help(L10n.pick("重新探测本机抓包端口", "Re-scan local proxy ports", language: store.appLanguage))
                            }
                            .task {
                                if detectedProxies.isEmpty {
                                    detectedProxies = await store.detectLocalProxyTools()
                                }
                            }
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

}
