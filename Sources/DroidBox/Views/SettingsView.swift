import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var store: DroidBoxStore
    @State private var hvfSupported: Bool? = nil
    @State private var useCustomAIModel: Bool = false

    private static let customAIModelSentinel = "__custom__"
    private static let presetAIModels: [(id: String, label: String, endpoint: String)] = [
        ("gpt-4o-mini", "OpenAI · gpt-4o-mini", "https://api.openai.com/v1/chat/completions"),
        ("gpt-4o", "OpenAI · gpt-4o", "https://api.openai.com/v1/chat/completions"),
        ("gpt-4.1-mini", "OpenAI · gpt-4.1-mini", "https://api.openai.com/v1/chat/completions"),
        ("o4-mini", "OpenAI · o4-mini", "https://api.openai.com/v1/chat/completions"),
        ("deepseek-chat", "DeepSeek · deepseek-chat", "https://api.deepseek.com/v1/chat/completions"),
        ("deepseek-reasoner", "DeepSeek · deepseek-reasoner", "https://api.deepseek.com/v1/chat/completions"),
        ("gemini-2.5-flash", "Gemini · gemini-2.5-flash", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"),
        ("gemini-2.5-pro", "Gemini · gemini-2.5-pro", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"),
        ("qwen-plus", "通义千问 · qwen-plus", "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"),
        ("qwen-turbo", "通义千问 · qwen-turbo", "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"),
        ("qwen2.5-coder:7b", "Ollama · qwen2.5-coder:7b", "http://127.0.0.1:11434/v1/chat/completions"),
        ("claude-3-7-sonnet-latest", "Claude · claude-3-7-sonnet-latest", "https://api.anthropic.com/v1/chat/completions"),
        ("claude-3-5-haiku-latest", "Claude · claude-3-5-haiku-latest", "https://api.anthropic.com/v1/chat/completions"),
        ("llama3.2", "Ollama · llama3.2", "http://127.0.0.1:11434/v1/chat/completions"),
        ("deepseek-r1:8b", "Ollama · deepseek-r1:8b", "http://127.0.0.1:11434/v1/chat/completions")
    ]
    private static let presetEndpoints: Set<String> = Set(presetAIModels.map(\.endpoint))

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                storageSection
                networkAccelerationSection
                aiDiagnosticsSection
                diagnosticsSection
                teamBundleSection
                behaviorSection
                aboutAndUpdateSection
            }
            .padding(22)
        }
        .navigationTitle(L10n.pick("设置", "Settings", language: store.appLanguage))
        .task {
            hvfSupported = await store.checkHVFSupport()
        }
    }

    private var networkAccelerationSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("网络下载加速与断点续传", "Download Acceleration & Resume", language: lang))
                        .font(.headline)
                    Text(L10n.pick(
                        "支持国内镜像源、下载代理与 HTTP Range 断点续传（失败重试自动续传）",
                        "Supports mirror presets, HTTP download proxy, and HTTP Range resume",
                        language: lang
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.pick("清理断点缓存", "Clear .part Cache", language: lang)) {
                    store.clearPartialDownloadCaches()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(L10n.pick("下载镜像源:", "Mirror Source:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 96, alignment: .leading)
                    Picker("", selection: $store.downloadMirrorPreset) {
                        ForEach(DownloadMirrorPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .onChange(of: store.downloadMirrorPreset) { _, _ in
                        store.saveDownloadNetworkConfig()
                    }
                    Spacer()
                }

                HStack(spacing: 12) {
                    Text(L10n.pick("HTTP 下载代理:", "HTTP Proxy:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 96, alignment: .leading)
                    TextField("http://127.0.0.1:7890", text: $store.downloadProxyURL)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: store.downloadProxyURL) { _, _ in
                            store.saveDownloadNetworkConfig()
                        }
                }

                HStack(spacing: 12) {
                    Text(L10n.pick("GitHub 加速前缀:", "GitHub Mirror:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 96, alignment: .leading)
                    TextField(
                        L10n.pick("可选，如 https://ghfast.top/（用于 scrcpy 等 GitHub 资源）", "Optional prefix e.g. https://ghfast.top/", language: lang),
                        text: $store.githubMirrorPrefix
                    )
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: store.githubMirrorPrefix) { _, _ in
                        store.saveDownloadNetworkConfig()
                    }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var aiDiagnosticsSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.pick("AI 崩溃诊断 (BYOK)", "AI Crash Diagnostics (BYOK)", language: lang))
                    .font(.headline)
                Text(L10n.pick(
                    "支持 OpenAI 兼容接口（OpenAI / DeepSeek / Gemini / 通义千问 / Claude / Ollama），API Key 加密保存在 macOS 钥匙串",
                    "Supports OpenAI-compatible APIs (OpenAI / DeepSeek / Gemini / Qwen / Claude / Ollama); API Key is stored in macOS Keychain",
                    language: lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("Endpoint:")
                        .font(.caption.weight(.medium))
                        .frame(width: 80, alignment: .leading)
                    TextField("https://api.openai.com/v1/chat/completions", text: $store.aiConfig.endpoint)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: store.aiConfig.endpoint) { _, _ in store.saveAIConfig() }
                }

                HStack(spacing: 12) {
                    Text("Model:")
                        .font(.caption.weight(.medium))
                        .frame(width: 80, alignment: .leading)

                    let selectionBinding = Binding<String>(
                        get: {
                            if useCustomAIModel || !Self.presetAIModels.contains(where: { $0.id == store.aiConfig.model }) {
                                return Self.customAIModelSentinel
                            }
                            return store.aiConfig.model
                        },
                        set: { newVal in
                            if newVal == Self.customAIModelSentinel {
                                useCustomAIModel = true
                            } else {
                                useCustomAIModel = false
                                store.aiConfig.model = newVal
                                if let preset = Self.presetAIModels.first(where: { $0.id == newVal }) {
                                    let trimmedEndpoint = store.aiConfig.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if trimmedEndpoint.isEmpty || Self.presetEndpoints.contains(trimmedEndpoint) {
                                        store.aiConfig.endpoint = preset.endpoint
                                    }
                                }
                                store.saveAIConfig()
                            }
                        }
                    )

                    Picker("", selection: selectionBinding) {
                        ForEach(Self.presetAIModels, id: \.id) { item in
                            Text(item.label).tag(item.id)
                        }
                        Divider()
                        Text(L10n.pick("自定义模型...", "Custom Model...", language: lang))
                            .tag(Self.customAIModelSentinel)
                    }
                    .labelsHidden()
                    .frame(width: 260)

                    if useCustomAIModel || !Self.presetAIModels.contains(where: { $0.id == store.aiConfig.model }) {
                        TextField(
                            L10n.pick("输入自定义模型 ID", "Enter custom model ID", language: lang),
                            text: $store.aiConfig.model
                        )
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: store.aiConfig.model) { _, _ in store.saveAIConfig() }
                    } else {
                        Spacer()
                    }
                }
                .onAppear {
                    useCustomAIModel = !Self.presetAIModels.contains(where: { $0.id == store.aiConfig.model })
                }

                HStack(spacing: 12) {
                    Text("API Key:")
                        .font(.caption.weight(.medium))
                        .frame(width: 80, alignment: .leading)
                    SecureField(L10n.pick("sk-...（本地 Ollama 可留空）", "sk-... (optional for local Ollama)", language: lang), text: $store.aiConfig.apiKey)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: store.aiConfig.apiKey) { _, _ in store.saveAIConfig() }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var diagnosticsSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("环境自检与修复", "Environment Health & Repair", language: lang))
                        .font(.headline)
                    Text(L10n.pick("排查虚拟化加速状态，或快速重启卡死的 ADB 服务", "Inspect virtualization status or restart a stuck ADB server", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button(L10n.pick("复制诊断报告", "Copy Diagnostics", language: lang)) {
                        store.copyDiagnosticReportToClipboard(hvfSupported: hvfSupported)
                    }
                    .buttonStyle(.bordered)

                    Button(L10n.pick("重启 ADB 服务", "Restart ADB Server", language: lang)) {
                        Task { await store.restartADBServer() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!store.envStatus.hasPlatformTools)

                    if !store.hasScrcpy || store.isInstallingScrcpy {
                        Button {
                            Task { _ = await store.installManagedScrcpy() }
                        } label: {
                            if store.isInstallingScrcpy {
                                let pct = Int(store.scrcpyInstallProgress * 100)
                                Text(pct > 0
                                     ? L10n.pick("下载中 \(pct)%", "Downloading \(pct)%", language: lang)
                                     : L10n.pick("下载 scrcpy...", "Downloading scrcpy...", language: lang))
                            } else {
                                Text(L10n.pick("下载 scrcpy", "Download scrcpy", language: lang))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isInstallingScrcpy)
                    }
                }
            }

            if store.isInstallingScrcpy {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: store.scrcpyInstallProgress)
                        .progressViewStyle(.linear)
                    if !store.scrcpyInstallStatus.isEmpty {
                        Text(store.scrcpyInstallStatus)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            HStack(spacing: 16) {
                Label(
                    hvfSupported == true
                    ? L10n.pick("macOS 虚拟化 (HVF) 可用", "macOS Virtualization (HVF) Ready", language: lang)
                    : (hvfSupported == false ? L10n.pick("HVF 不可用", "HVF Unavailable", language: lang) : L10n.pick("检测中...", "Checking...", language: lang)),
                    systemImage: hvfSupported == true ? "checkmark.seal.fill" : "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(hvfSupported == true ? .green : .orange)

                Label(
                    store.envStatus.hasEmulator
                    ? L10n.pick("Emulator 就绪", "Emulator Ready", language: lang)
                    : L10n.pick("Emulator 未就绪", "Emulator Missing", language: lang),
                    systemImage: store.envStatus.hasEmulator ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption)
                .foregroundStyle(store.envStatus.hasEmulator ? .green : .secondary)

                Label(
                    store.envStatus.hasPlatformTools
                    ? L10n.pick("ADB 就绪", "ADB Ready", language: lang)
                    : L10n.pick("ADB 未就绪", "ADB Missing", language: lang),
                    systemImage: store.envStatus.hasPlatformTools ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption)
                .foregroundStyle(store.envStatus.hasPlatformTools ? .green : .secondary)

                Label(
                    store.hasScrcpy
                    ? L10n.pick("scrcpy 就绪", "scrcpy Ready", language: lang)
                    : L10n.pick("scrcpy 未安装", "scrcpy Not Installed", language: lang),
                    systemImage: store.hasScrcpy ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption)
                .foregroundStyle(store.hasScrcpy ? .green : .secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var teamBundleSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("团队配置共享 (.droidbox)", "Team Bundle (.droidbox)", language: lang))
                        .font(.headline)
                    Text(L10n.pick("导出当前模拟器硬件规格、启动参数与调试场景预设，一键分享给团队成员复刻环境", "Export emulator templates, launch configs, and scene presets to share with your team", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button(L10n.pick("导入配置包", "Import Bundle", language: lang)) {
                        pickBundleToImport()
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isImportingBundle)

                    Button(L10n.pick("导出配置包", "Export Bundle", language: lang)) {
                        exportBundleWithSavePanel()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var storageSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("SDK 与存储位置", "SDK & Storage Location", language: lang))
                        .font(.headline)
                    Text(L10n.pick("默认完全隔离在专属目录，零污染本机其他开发环境", "Isolated by default to keep your host environment clean", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        Task { await store.updateSDKTools() }
                    } label: {
                        if store.isUpdatingSDKTools {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(L10n.pick("更新中...", "Updating...", language: lang))
                            }
                        } else {
                            Text(L10n.pick("检查更新 SDK", "Update SDK Tools", language: lang))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!store.envStatus.isReady || store.isUpdatingSDKTools)

                    Button(L10n.pick("在 Finder 中打开", "Reveal in Finder", language: lang)) {
                        store.revealSDKInFinder()
                    }
                    .buttonStyle(.bordered)
                }
            }

            VStack(spacing: 10) {
                modeRow(
                    title: L10n.pick("独立专属目录", "Isolated Directory", language: lang),
                    badge: L10n.pick("推荐", "Recommended", language: lang),
                    path: "~/Library/Application Support/DroidBox/sdk",
                    isSelected: store.storageMode == .isolated
                ) {
                    store.setStorageMode(.isolated)
                }

                modeRow(
                    title: L10n.pick("复用本机已有标准目录", "Standard Host SDK", language: lang),
                    badge: store.envStatus.detectedStandardSDK ? L10n.pick("已检测到", "Detected", language: lang) : nil,
                    path: store.standardSDKPath,
                    isSelected: store.storageMode == .standardExisting
                ) {
                    store.setStorageMode(.standardExisting)
                }

                modeRow(
                    title: L10n.pick("自定义目录", "Custom Directory", language: lang),
                    badge: isCustomMode ? L10n.pick("已选择", "Selected", language: lang) : nil,
                    path: customModePath ?? L10n.pick("点击选择一个本地 Android SDK 目录...", "Click to choose a local Android SDK folder...", language: lang),
                    isSelected: isCustomMode
                ) {
                    pickCustomSDKFolder()
                }
            }

            Divider()

            storageBar

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("截屏 / 录屏 / 导出归档目录", "Captures & Exports Output Folder", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(store.outputDirectoryPath)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button(L10n.pick("打开", "Open", language: lang)) {
                    store.revealOutputDirectoryInFinder()
                }
                .buttonStyle(.bordered)

                Button(L10n.pick("更改...", "Change...", language: lang)) {
                    pickOutputDirectory()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private func modeRow(
        title: String,
        badge: String?,
        path: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(12)
            .background(
                isSelected ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var storageBar: some View {
        let total = max(store.storageBreakdown.totalBytes, 1)
        let sdkRatio = Double(store.storageBreakdown.sdkBytes) / Double(total)
        let avdRatio = Double(store.storageBreakdown.avdBytes) / Double(total)
        let jdkRatio = Double(store.storageBreakdown.jdkBytes) / Double(total)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.pick("已用空间总计", "Total Disk Usage", language: store.appLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(StorageBreakdown.format(store.storageBreakdown.totalBytes))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }

            GeometryReader { geo in
                HStack(spacing: 1) {
                    Rectangle().fill(Color.blue).frame(width: max(0, geo.size.width * sdkRatio))
                    Rectangle().fill(Color.green).frame(width: max(0, geo.size.width * avdRatio))
                    Rectangle().fill(Color.orange).frame(width: max(0, geo.size.width * jdkRatio))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(Capsule())
            }
            .frame(height: 10)

            HStack(spacing: 16) {
                legendItem(color: .blue, label: L10n.pick("SDK & 镜像", "SDK & Images", language: store.appLanguage) + " \(StorageBreakdown.format(store.storageBreakdown.sdkBytes))")
                legendItem(color: .green, label: L10n.pick("AVD 设备", "AVDs", language: store.appLanguage) + " \(StorageBreakdown.format(store.storageBreakdown.avdBytes))")
                legendItem(color: .orange, label: L10n.pick("内置 JDK", "Bundled JDK", language: store.appLanguage) + " \(StorageBreakdown.format(store.storageBreakdown.jdkBytes))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider().padding(.vertical, 4)

            diskHygieneSection
        }
    }

    private var diskHygieneSection: some View {
        let lang = store.appLanguage
        let selectedBytes = store.cleanupCandidates.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(L10n.pick("磁盘一键瘦身", "Disk Hygiene", language: lang), systemImage: "sparkles.rectangle.stack")
                    .font(.caption.weight(.semibold))

                Spacer()

                Button {
                    Task { await store.scanDiskCleanup() }
                } label: {
                    HStack(spacing: 4) {
                        if store.isScanningCleanup {
                            ProgressView().controlSize(.small)
                        }
                        Text(store.isScanningCleanup
                             ? L10n.pick("扫描中...", "Scanning...", language: lang)
                             : L10n.pick("扫描可清理空间", "Scan Unused", language: lang))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isScanningCleanup || store.isCleaningDisk)

                if !store.cleanupCandidates.isEmpty {
                    Button {
                        Task { await store.performSelectedDiskCleanup() }
                    } label: {
                        Text(store.isCleaningDisk
                             ? L10n.pick("清理中...", "Cleaning...", language: lang)
                             : L10n.pick("一键瘦身 (\(StorageBreakdown.format(selectedBytes)))", "Clean (\(StorageBreakdown.format(selectedBytes)))", language: lang))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                    .disabled(selectedBytes == 0 || store.isCleaningDisk)
                }
            }

            if !store.cleanupCandidates.isEmpty {
                VStack(spacing: 4) {
                    ForEach($store.cleanupCandidates) { $item in
                        HStack(spacing: 8) {
                            Toggle("", isOn: $item.isSelected)
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Text(item.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(StorageBreakdown.format(item.sizeBytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    private var behaviorSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("界面语言", "Language", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.pick("切换简体中文、英文或跟随系统", "Switch between Chinese, English, or System", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Language", selection: Binding(
                    get: { store.appLanguage },
                    set: { store.setAppLanguage($0) }
                )) {
                    ForEach(AppLanguage.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            .padding(16)

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("外观主题", "Appearance", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.pick("切换浅色、深色或跟随 macOS 系统外观", "Choose Light, Dark, or System appearance", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Appearance", selection: Binding(
                    get: { store.appAppearance },
                    set: { store.setAppAppearance($0) }
                )) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }
            .padding(16)

            Divider()

            Toggle(isOn: $store.keepEmulatorsAliveOnQuit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("退出 App 时保持运行中的模拟器不关闭", "Keep running emulators alive on quit", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.pick("关闭管理窗口后，已启动的独立模拟器继续运行", "Running emulators continue after closing DroidBox", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: store.keepEmulatorsAliveOnQuit) { _, _ in
                store.saveBehaviorPreferences()
            }
            .padding(16)

            Divider()

            Toggle(isOn: $store.showMenuBarIcon) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("在顶部菜单栏显示快捷启动图标", "Show quick launch icon in menu bar", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.pick("无需打开主窗口即可一键启停常用设备", "Start or stop devices from the macOS menu bar", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: store.showMenuBarIcon) { _, _ in
                store.saveBehaviorPreferences()
            }
            .padding(16)

            Divider()

            Toggle(isOn: Binding(
                get: { store.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("开机自动启动 DroidBox", "Launch DroidBox at login", language: lang))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.pick("登录 macOS 时自动启动应用（可在系统设置「登录项」中管理）", "Automatically start when logging into macOS", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var aboutAndUpdateSection: some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("关于与更新", "About & Updates", language: lang))
                        .font(.headline)
                    Text("DroidBox v\(store.currentAppVersion) · \(store.hostArch)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.checkForAppUpdates() }
                } label: {
                    if store.isCheckingAppUpdate {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(L10n.pick("检查中...", "Checking...", language: lang))
                        }
                    } else {
                        Text(L10n.pick("检查应用更新", "Check for Updates", language: lang))
                    }
                }
                .buttonStyle(.bordered)
                .disabled(store.isCheckingAppUpdate)
            }

            if let update = store.availableAppUpdate {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("发现新版本 v\(update.latestVersion)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        if !update.releaseNotes.isEmpty {
                            Text(update.releaseNotes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    Spacer()
                    Button("前往下载") {
                        store.openAppUpdateDownload()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let statusMsg = store.appUpdateStatusMessage {
                Text(statusMsg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private var isCustomMode: Bool {
        if case .custom = store.storageMode { return true }
        return false
    }

    private var customModePath: String? {
        if case .custom(let path) = store.storageMode { return path }
        return nil
    }

    private func pickCustomSDKFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.setStorageMode(.custom(url.path))
        }
    }

    private func pickOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.setOutputDirectoryPath(url.path)
        }
    }

    private func exportBundleWithSavePanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "droidbox") ?? .json]
        panel.nameFieldStringValue = "DroidBox_Team_Config.droidbox"
        let sanitizeCheckbox = NSButton(
            checkboxWithTitle: L10n.pick("导出时自动脱敏（移除代理、DNS 与 URL Token）", "Sanitize sensitive data (proxy, DNS, URL tokens)", language: store.appLanguage),
            target: nil,
            action: nil
        )
        sanitizeCheckbox.state = .on
        sanitizeCheckbox.sizeToFit()
        panel.accessoryView = sanitizeCheckbox
        if panel.runModal() == .OK, let url = panel.url {
            store.exportDroidBoxBundle(to: url, sanitized: sanitizeCheckbox.state == .on)
        }
    }

    private func pickBundleToImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "droidbox") ?? .json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            store.prepareImportBundle(from: url)
        }
    }
}
