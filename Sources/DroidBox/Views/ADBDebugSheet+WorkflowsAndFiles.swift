import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension ADBDebugSheet {
    var workflowsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox(L10n.pick("跨平台开发快捷预设 (React Native / Flutter)", "Cross-Platform Presets (React Native / Flutter)", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(rnMetroReverseActive ? Color.green : Color.secondary.opacity(0.4))
                                .frame(width: 8, height: 8)
                            Text("React Native Metro (8081):")
                                .font(.caption.weight(.medium))

                            Button(rnMetroReverseActive
                                   ? L10n.pick("关闭 8081 转发", "Disable 8081", language: store.appLanguage)
                                   : L10n.pick("开启 8081 转发", "Enable 8081", language: store.appLanguage)) {
                                Task {
                                    let ok = await store.setReversePort(8081, enabled: !rnMetroReverseActive, on: target)
                                    if ok {
                                        rnMetroReverseActive = await store.isReversePortActive(8081, on: target)
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button(L10n.pick("打开 RN Dev Menu", "RN Dev Menu", language: store.appLanguage)) {
                                Task {
                                    _ = await store.runADB(serial: target.serial, arguments: ["shell", "input", "keyevent", "82"])
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("KEYCODE_MENU (82)")

                            Spacer()
                        }

                        HStack(spacing: 10) {
                            Text("Flutter / KMP:")
                                .font(.caption.weight(.medium))

                            Button(L10n.pick("一键修复 SDK Licenses", "Accept SDK Licenses", language: store.appLanguage)) {
                                isRunningCrossPlatformAction = true
                                Task {
                                    defer { isRunningCrossPlatformAction = false }
                                    _ = await store.acceptAllSDKLicenses()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isRunningCrossPlatformAction)

                            Button(L10n.pick("跨平台环境自检", "Check Environment", language: store.appLanguage)) {
                                isRunningCrossPlatformAction = true
                                Task {
                                    defer { isRunningCrossPlatformAction = false }
                                    crossPlatformStatusText = await store.checkCrossPlatformEnvironment()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isRunningCrossPlatformAction)

                            if isRunningCrossPlatformAction {
                                ProgressView().controlSize(.small)
                            }
                        }

                        if !crossPlatformStatusText.isEmpty {
                            Text(crossPlatformStatusText)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(8)
                    .task {
                        rnMetroReverseActive = await store.isReversePortActive(8081, on: target)
                    }
                }

                GroupBox(L10n.pick("调试场景预设", "Debug Scene Presets", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("输入预设名称（如 弱网低电量夜间）", text: $newPresetName)
                                .textFieldStyle(.roundedBorder)
                            Button("保存当前状态为预设") {
                                let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                let preset = DebugScenePreset(
                                    name: name,
                                    darkMode: darkModeEnabled,
                                    fontScale: fontScale,
                                    networkSpeed: networkSpeed,
                                    batteryLevel: Int(batteryLevel),
                                    isCharging: isCharging,
                                    httpProxy: dynamicProxy,
                                    mockLatitude: mockLat,
                                    mockLongitude: mockLon
                                )
                                presets.append(preset)
                                store.saveScenePresets(presets)
                                newPresetName = ""
                                store.showToast("已保存预设「\(name)」")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !presets.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(presets) { preset in
                                        HStack(spacing: 4) {
                                            Button(preset.name) {
                                                darkModeEnabled = preset.darkMode
                                                fontScale = preset.fontScale
                                                networkSpeed = preset.networkSpeed
                                                batteryLevel = Double(preset.batteryLevel)
                                                isCharging = preset.isCharging
                                                dynamicProxy = preset.httpProxy
                                                if !preset.mockLatitude.isEmpty { mockLat = preset.mockLatitude }
                                                if !preset.mockLongitude.isEmpty { mockLon = preset.mockLongitude }
                                                Task { await store.applyScenePreset(preset, on: target) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)

                                            Button {
                                                presets.removeAll { $0.id == preset.id }
                                                store.saveScenePresets(presets)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                }

                GroupBox(L10n.pick("自动化回归流水线 (Action Workflows)", "Automation Workflows", language: store.appLanguage)) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField(L10n.pick("流水线名称（如 回归准备）", "Workflow name", language: store.appLanguage), text: $newWorkflowName)
                                .textFieldStyle(.roundedBorder)

                            Button(L10n.pick("填入常用模板", "Load Template", language: store.appLanguage)) {
                                if newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    newWorkflowName = L10n.pick("回归准备", "Regression Setup", language: store.appLanguage)
                                }
                                wfDraftSteps = [
                                    AutomationWorkflowStep(kind: .clearData, value: wfClearPackage.isEmpty ? "com.example.app" : wfClearPackage),
                                    AutomationWorkflowStep(kind: .setDarkMode, value: darkModeEnabled ? "true" : "false"),
                                    AutomationWorkflowStep(kind: .waitSeconds, value: "2"),
                                    AutomationWorkflowStep(kind: .takeScreenshot)
                                ]
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button(L10n.pick("保存流水线", "Save Workflow", language: store.appLanguage)) {
                                let name = newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty, !wfDraftSteps.isEmpty else { return }
                                let wf = AutomationWorkflow(name: name, steps: wfDraftSteps)
                                workflows.append(wf)
                                store.saveAutomationWorkflows(workflows)
                                newWorkflowName = ""
                                wfDraftSteps.removeAll()
                                store.showToast(L10n.pick("已保存流水线「\(name)」", "Saved workflow \"\(name)\"", language: store.appLanguage))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || wfDraftSteps.isEmpty)
                        }

                        HStack(spacing: 8) {
                            TextField(
                                L10n.pick("AI 描述生成步骤（如：开启深色模式，等2秒后截屏）", "AI prompt (e.g. enable dark mode, wait 2s, screenshot)", language: store.appLanguage),
                                text: $wfAIPrompt
                            )
                            .textFieldStyle(.roundedBorder)

                            Button {
                                isGeneratingAIWorkflow = true
                                let promptText = wfAIPrompt
                                Task {
                                    defer { isGeneratingAIWorkflow = false }
                                    do {
                                        let generated = try await store.generateWorkflowWithAI(instruction: promptText)
                                        wfDraftSteps = generated.steps
                                        if newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                           let suggested = generated.name, !suggested.isEmpty {
                                            newWorkflowName = suggested
                                        }
                                        store.showToast(L10n.pick("AI 已生成 \(generated.steps.count) 个步骤", "AI generated \(generated.steps.count) steps", language: store.appLanguage))
                                    } catch {
                                        store.showToast(error.localizedDescription)
                                    }
                                }
                            } label: {
                                if isGeneratingAIWorkflow {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label(L10n.pick("AI 生成", "AI Generate", language: store.appLanguage), systemImage: "sparkles")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isGeneratingAIWorkflow || wfAIPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        HStack(spacing: 8) {
                            Picker("", selection: $wfSelectedStepKind) {
                                ForEach(AutomationStepKind.allCases) { kind in
                                    Text(kind.displayName).tag(kind)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)

                            TextField(wfSelectedStepKind.valuePlaceholder, text: $wfStepValue)
                                .textFieldStyle(.roundedBorder)
                                .disabled(!wfSelectedStepKind.requiresValue)

                            Button(L10n.pick("+ 添加步骤", "+ Add Step", language: store.appLanguage)) {
                                let val = wfSelectedStepKind.requiresValue ? wfStepValue.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                                if wfSelectedStepKind.requiresValue && val.isEmpty { return }
                                wfDraftSteps.append(AutomationWorkflowStep(kind: wfSelectedStepKind, value: val))
                                wfStepValue = ""
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(wfSelectedStepKind.requiresValue && wfStepValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !wfDraftSteps.isEmpty {
                            VStack(spacing: 4) {
                                ForEach(Array(wfDraftSteps.enumerated()), id: \.element.id) { idx, step in
                                    HStack(spacing: 6) {
                                        Text("\(idx + 1).")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Text(step.kind.displayName)
                                            .font(.caption.weight(.medium))
                                        if !step.value.isEmpty {
                                            Text(step.value)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Button {
                                            guard idx > 0 else { return }
                                            wfDraftSteps.swapAt(idx, idx - 1)
                                        } label: {
                                            Image(systemName: "arrow.up").font(.caption2)
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(idx == 0)

                                        Button {
                                            guard idx + 1 < wfDraftSteps.count else { return }
                                            wfDraftSteps.swapAt(idx, idx + 1)
                                        } label: {
                                            Image(systemName: "arrow.down").font(.caption2)
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(idx + 1 == wfDraftSteps.count)

                                        Button {
                                            wfDraftSteps.remove(at: idx)
                                        } label: {
                                            Image(systemName: "trash").font(.caption2).foregroundStyle(.red)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }

                        if !workflows.isEmpty {
                            Divider()
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(workflows) { wf in
                                        HStack(spacing: 4) {
                                            Button("▶ \(wf.name) (\(wf.steps.count))") {
                                                Task { await store.runAutomationWorkflow(wf, on: target) }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)

                                            Button {
                                                workflows.removeAll { $0.id == wf.id }
                                                store.saveAutomationWorkflows(workflows)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
    }


    var filesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    let parent = (currentRemotePath as NSString).deletingLastPathComponent
                    currentRemotePath = parent.isEmpty ? "/" : parent
                    Task { await reloadFiles() }
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.bordered)
                .disabled(currentRemotePath == "/")

                Text(currentRemotePath)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer()

                Button {
                    pickFileAndPush(to: currentRemotePath)
                } label: {
                    Label("上传到此目录", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await reloadFiles() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingFiles)
            }

            if isLoadingFiles {
                ProgressView("正在读取设备目录...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if remoteFiles.isEmpty {
                Text("当前目录为空或无访问权限")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(remoteFiles) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                            .foregroundStyle(item.isDirectory ? Color.accentColor : .secondary)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.system(.callout, design: .monospaced))
                                .lineLimit(1)
                            Text("\(item.sizeText) · \(item.modifiedText)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if item.isDirectory {
                            Button("打开") {
                                currentRemotePath = item.fullPath
                                Task { await reloadFiles() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button(L10n.pick("下载到导出目录", "Download", language: store.appLanguage)) {
                                Task { await store.pullRemoteFile(item, on: target) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button(role: .destructive) {
                            Task {
                                if await store.deleteRemoteFile(item, on: target) {
                                    await reloadFiles()
                                }
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .task {
            if remoteFiles.isEmpty {
                await reloadFiles()
            }
        }
    }

    func cityPresetButton(_ title: String, lat: String, lon: String) -> some View {
        Button(title) {
            mockLat = lat
            mockLon = lon
            if let latD = Double(lat), let lonD = Double(lon) {
                Task {
                    let lonStr = String(format: "%.6f", lonD)
                    let latStr = String(format: "%.6f", latD)
                    let res = await store.runADB(serial: target.serial, arguments: ["emu", "geo", "fix", lonStr, latStr])
                    store.showToast(res?.exitCode == 0 ? "已模拟定位 (\(latStr), \(lonStr))" : "设置模拟定位失败")
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    func keyButton(_ title: String, keyCode: String) -> some View {
        Button(title) {
            Task {
                _ = await store.runADB(serial: target.serial, arguments: ["shell", "input", "keyevent", keyCode], logCommand: false)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

}
