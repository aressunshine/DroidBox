import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension ADBDebugSheet {
    var workflowsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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
                            TextField(L10n.pick("清数据包名（可选）", "Clear pkg (optional)", language: store.appLanguage), text: $wfClearPackage)
                                .textFieldStyle(.roundedBorder)
                            TextField(L10n.pick("Deep Link（可选）", "Deep Link (optional)", language: store.appLanguage), text: $wfDeepLink)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(spacing: 8) {
                            TextField(L10n.pick("APK 路径（可选）", "APK path (optional)", language: store.appLanguage), text: $wfAPKPath)
                                .textFieldStyle(.roundedBorder)
                            Toggle(L10n.pick("末尾截屏", "Screenshot", language: store.appLanguage), isOn: $wfTakeScreenshot)
                            Button(L10n.pick("保存流水线", "Save Workflow", language: store.appLanguage)) {
                                let name = newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                var steps: [AutomationWorkflowStep] = []
                                if !wfClearPackage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .clearData, value: wfClearPackage))
                                }
                                if !wfAPKPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .installAPK, value: wfAPKPath))
                                }
                                steps.append(AutomationWorkflowStep(kind: .setDarkMode, value: darkModeEnabled ? "true" : "false"))
                                if !dynamicProxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .setProxy, value: dynamicProxy))
                                }
                                if !wfDeepLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    steps.append(AutomationWorkflowStep(kind: .openDeepLink, value: wfDeepLink))
                                }
                                if wfTakeScreenshot {
                                    steps.append(AutomationWorkflowStep(kind: .takeScreenshot))
                                }
                                let wf = AutomationWorkflow(name: name, steps: steps)
                                workflows.append(wf)
                                store.saveAutomationWorkflows(workflows)
                                newWorkflowName = ""
                                store.showToast(L10n.pick("已保存流水线「\(name)」", "Saved workflow \"\(name)\"", language: store.appLanguage))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !workflows.isEmpty {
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
