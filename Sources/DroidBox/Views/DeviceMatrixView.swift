import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct DeviceMatrixView: View {
    @Bindable var store: DroidBoxStore
    @State private var selectedSerials: Set<String> = []
    @State private var selectedAPKURL: URL? = nil
    @State private var allowDowngrade: Bool = false
    @State private var selectedWorkflowID: UUID? = nil
    @State private var packageName: String = ""
    @State private var captureScreenshot: Bool = true
    @State private var savedWorkflows: [AutomationWorkflow] = []
    @State private var previewImageURL: URL? = nil
    @State private var showWorkflowBuilder: Bool = false

    private var onlineTargets: [ADBTarget] {
        store.onlineADBTargets
    }

    private var selectedTargets: [ADBTarget] {
        onlineTargets.filter { selectedSerials.contains($0.serial) }
    }

    private var selectedWorkflow: AutomationWorkflow? {
        guard let id = selectedWorkflowID else { return nil }
        return savedWorkflows.first(where: { $0.id == id })
    }

    var body: some View {
        let lang = store.appLanguage
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                configurationCard(lang: lang)

                if !store.matrixResults.isEmpty {
                    metricsComparisonCard(lang: lang)
                    screenshotWallCard(lang: lang)
                }
            }
            .padding(22)
        }
        .navigationTitle(L10n.pick("多设备并发矩阵", "Device Matrix", language: lang))
        .onAppear {
            savedWorkflows = store.loadAutomationWorkflows()
            syncDefaultSelection()
        }
        .onChange(of: onlineTargets.map(\.serial)) { _, _ in
            syncDefaultSelection()
        }
        .sheet(isPresented: $showWorkflowBuilder) {
            MatrixWorkflowBuilderSheet(
                store: store,
                workflows: $savedWorkflows,
                selectedWorkflowID: $selectedWorkflowID
            )
        }
        .sheet(isPresented: Binding(
            get: { previewImageURL != nil },
            set: { if !$0 { previewImageURL = nil } }
        )) {
            if let url = previewImageURL, let nsImage = NSImage(contentsOf: url) {
                VStack(spacing: 12) {
                    HStack {
                        Text(url.lastPathComponent)
                            .font(.headline)
                        Spacer()
                        Button(L10n.pick("在访达中显示", "Reveal in Finder", language: lang)) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.bordered)
                        Button(L10n.pick("关闭", "Close", language: lang)) {
                            previewImageURL = nil
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 760, maxHeight: 560)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding(18)
            }
        }
    }

    private func syncDefaultSelection() {
        let valid = Set(onlineTargets.map(\.serial))
        selectedSerials = selectedSerials.intersection(valid)
        if selectedSerials.isEmpty && !onlineTargets.isEmpty {
            selectedSerials = valid
        }
    }

    private func configurationCard(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick("并发测试任务配置", "Concurrent Matrix Configuration", language: lang))
                        .font(.headline)
                    Text(L10n.pick(
                        "勾选多台在线设备，一键并发装包、运行自动化流水线并生成横向截图墙与性能对比",
                        "Select multiple online devices to concurrently install APKs, run workflows, and compare screenshots & metrics",
                        language: lang
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if !onlineTargets.isEmpty {
                    HStack(spacing: 8) {
                        Button(L10n.pick("全选", "Select All", language: lang)) {
                            selectedSerials = Set(onlineTargets.map(\.serial))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(L10n.pick("清空", "Clear", language: lang)) {
                            selectedSerials.removeAll()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.caption)
                Text(L10n.pick(
                    "使用流程：① 勾选多台在线设备 → ② 选填 APK、自动化流水线或性能包名 → ③ 点击「开始并发测试」生成横向对比表与截图墙",
                    "How to use: ① Select online devices → ② Optionally choose APK, workflow, or package → ③ Run Matrix to compare screenshots & metrics",
                    language: lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            if onlineTargets.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "iphone.slash")
                        .foregroundStyle(.orange)
                    Text(L10n.pick(
                        "当前没有在线设备。请先启动至少一台模拟器或连接物理真机。",
                        "No online devices. Start an emulator or connect a physical device first.",
                        language: lang
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.pick("前往模拟器列表", "Go to Emulators", language: lang)) {
                        store.selectedTab = .emulators
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(onlineTargets) { target in
                        let isSelected = selectedSerials.contains(target.serial)
                        Button {
                            if isSelected {
                                selectedSerials.remove(target.serial)
                            } else {
                                selectedSerials.insert(target.serial)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                Image(systemName: target.isEmulator ? "laptopcomputer.and.iphone" : "iphone.gen3")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(target.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text(target.serial)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.2), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text(L10n.pick("安装 APK:", "Install APK:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 90, alignment: .leading)

                    HStack(spacing: 8) {
                        Button(L10n.pick("选择 APK...", "Choose APK...", language: lang)) {
                            chooseAPK()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if let url = selectedAPKURL {
                            Text(url.lastPathComponent)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                            Button {
                                selectedAPKURL = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(L10n.pick("可选（跳过装包）", "Optional (skip install)", language: lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle(L10n.pick("允许降级 (-d)", "Allow Downgrade (-d)", language: lang), isOn: $allowDowngrade)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .disabled(selectedAPKURL == nil)
                    }
                }

                GridRow {
                    Text(L10n.pick("流水线:", "Workflow:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 90, alignment: .leading)

                    HStack(spacing: 10) {
                        Picker("", selection: $selectedWorkflowID) {
                            Text(L10n.pick("不执行自动化流水线", "None", language: lang))
                                .tag(UUID?.none)
                            ForEach(savedWorkflows) { wf in
                                Text("\(wf.name) (\(wf.steps.count) \(L10n.pick("步", "steps", language: lang)))")
                                    .tag(UUID?.some(wf.id))
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 300)

                        Button {
                            savedWorkflows = store.loadAutomationWorkflows()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(L10n.pick("刷新已保存的流水线列表", "Reload saved workflows", language: lang))

                        Button {
                            showWorkflowBuilder = true
                        } label: {
                            Label(L10n.pick("新建/管理", "New / Manage", language: lang), systemImage: "plus.square.on.square")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                GridRow {
                    Color.clear
                        .frame(width: 90, height: 1)
                    Text(L10n.pick(
                        "提示：已内置示例流水线；点击「新建/管理」可直接编排步骤，也可在设备「调试 → 预设与流水线」中创建。",
                        "Tip: Built-in sample workflows are included. Click \"New / Manage\" to create steps directly, or edit in Device Debug → Workflows.",
                        language: lang
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                GridRow {
                    Text(L10n.pick("性能包名:", "App Package:", language: lang))
                        .font(.caption.weight(.medium))
                        .frame(width: 90, alignment: .leading)

                    HStack(spacing: 12) {
                        TextField("com.example.app", text: $packageName)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 260)

                        Toggle(L10n.pick("结束时自动截屏生成对比墙", "Capture final screenshots", language: lang), isOn: $captureScreenshot)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    Task {
                        await store.runDeviceMatrix(
                            targets: selectedTargets,
                            apkURL: selectedAPKURL,
                            allowDowngrade: allowDowngrade,
                            workflow: selectedWorkflow,
                            packageName: packageName,
                            captureScreenshot: captureScreenshot
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        if store.isRunningMatrix {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "play.fill")
                        }
                        Text(store.isRunningMatrix
                             ? L10n.pick("并发执行中...", "Running...", language: lang)
                             : L10n.pick("开始并发测试 (\(selectedTargets.count) 台)", "Run Matrix (\(selectedTargets.count))", language: lang))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    store.isRunningMatrix
                    || selectedTargets.isEmpty
                    || (selectedAPKURL == nil && selectedWorkflow == nil && !captureScreenshot && packageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                )

                if !store.matrixProgressSummary.isEmpty {
                    Text(store.matrixProgressSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !store.matrixResults.isEmpty {
                    Menu(L10n.pick("导出报告", "Export Report", language: lang)) {
                        Button(L10n.pick("导出 HTML 报告（含截图）", "Export HTML Report (with screenshots)", language: lang)) {
                            store.exportMatrixReport(format: .html)
                        }
                        Button(L10n.pick("导出 Markdown 报告", "Export Markdown Report", language: lang)) {
                            store.exportMatrixReport(format: .markdown)
                        }
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .fixedSize()

                    Button(L10n.pick("打开输出目录", "Open Output Folder", language: lang)) {
                        NSWorkspace.shared.open(store.outputDirectoryURL())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(L10n.pick("清空结果", "Clear Results", language: lang)) {
                        store.clearMatrixResults()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isRunningMatrix)
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private func metricsComparisonCard(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.pick("执行状态与性能横向对比", "Execution Status & Metrics Comparison", language: lang))
                .font(.headline)

            VStack(spacing: 8) {
                ForEach(store.matrixResults) { item in
                    HStack(spacing: 12) {
                        statusBadge(item.status, lang: lang)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.target.displayName)
                                .font(.subheadline.weight(.semibold))
                            Text(item.target.serial)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 160, alignment: .leading)

                        if let installed = item.installSucceeded {
                            Label(
                                installed ? L10n.pick("装包成功", "Installed", language: lang) : L10n.pick("装包失败", "Install Failed", language: lang),
                                systemImage: installed ? "checkmark.circle" : "xmark.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(installed ? .green : .red)
                        }

                        if let perf = item.performance {
                            HStack(spacing: 10) {
                                metricPill(title: "MEM", value: String(format: "%.1f MB", perf.memoryMB))
                                metricPill(title: "CPU", value: String(format: "%.1f%%", perf.cpuPercent))
                                metricPill(title: "Jank", value: String(format: "%.1f%%", perf.jankPercent))
                            }
                        }

                        Spacer()

                        if let err = item.errorMessage, !err.isEmpty {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .lineLimit(1)
                                .frame(maxWidth: 240, alignment: .trailing)
                        } else if let duration = item.durationSeconds {
                            Text(String(format: "%.1fs", duration))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    private func screenshotWallCard(lang: AppLanguage) -> some View {
        let itemsWithShots = store.matrixResults.filter { $0.screenshotPath != nil }
        return Group {
            if !itemsWithShots.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.pick("横向对比截图墙", "Side-by-Side Screenshot Wall", language: lang))
                        .font(.headline)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                        ForEach(itemsWithShots) { item in
                            if let path = item.screenshotPath {
                                let fileURL = URL(fileURLWithPath: path)
                                VStack(alignment: .leading, spacing: 8) {
                                    if let nsImage = NSImage(contentsOf: fileURL) {
                                        Image(nsImage: nsImage)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxWidth: .infinity, maxHeight: 280)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            .onTapGesture {
                                                previewImageURL = fileURL
                                            }
                                    }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.target.displayName)
                                                .font(.caption.weight(.semibold))
                                            Text(item.target.serial)
                                                .font(.system(.caption2, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            previewImageURL = fileURL
                                        } label: {
                                            Image(systemName: "magnifyingglass")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                                .padding(10)
                                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
            }
        }
    }

    private func statusBadge(_ status: MatrixRunStatus, lang: AppLanguage) -> some View {
        let (text, color): (String, Color) = switch status {
        case .idle:
            (L10n.pick("等待中", "Queued", language: lang), .secondary)
        case .running(let step):
            (step, .blue)
        case .completed:
            (L10n.pick("完成", "Passed", language: lang), .green)
        case .failed(let reason):
            (reason, .red)
        }
        return Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func metricPill(title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }

    private func chooseAPK() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            selectedAPKURL = panel.url
        }
    }
}

private struct MatrixWorkflowBuilderSheet: View {
    @Bindable var store: DroidBoxStore
    @Binding var workflows: [AutomationWorkflow]
    @Binding var selectedWorkflowID: UUID?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var aiPrompt: String = ""
    @State private var isGeneratingAI: Bool = false
    @State private var selectedKind: AutomationStepKind = .setDarkMode
    @State private var stepValue: String = ""
    @State private var draftSteps: [AutomationWorkflowStep] = []

    var body: some View {
        let lang = store.appLanguage
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.pick("新建 / 管理自动化流水线", "New / Manage Workflows", language: lang))
                    .font(.headline)
                Spacer()
                Button(L10n.pick("完成", "Done", language: lang)) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            GroupBox(L10n.pick("新建流水线", "Create Workflow", language: lang)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField(L10n.pick("流水线名称（如 回归检查）", "Workflow name", language: lang), text: $name)
                            .textFieldStyle(.roundedBorder)

                        Button(L10n.pick("保存并选中", "Save & Select", language: lang)) {
                            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty, !draftSteps.isEmpty else { return }
                            let wf = AutomationWorkflow(name: trimmed, steps: draftSteps)
                            workflows.append(wf)
                            store.saveAutomationWorkflows(workflows)
                            selectedWorkflowID = wf.id
                            name = ""
                            draftSteps.removeAll()
                            store.showToast(L10n.pick("已保存流水线「\(trimmed)」", "Saved workflow \"\(trimmed)\"", language: lang))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftSteps.isEmpty)
                    }

                    HStack(spacing: 8) {
                        TextField(
                            L10n.pick("AI 描述生成步骤（如：打开设置，等2秒后截屏）", "AI prompt (e.g. open settings, wait 2s, screenshot)", language: lang),
                            text: $aiPrompt
                        )
                        .textFieldStyle(.roundedBorder)

                        Button {
                            isGeneratingAI = true
                            let promptText = aiPrompt
                            Task {
                                defer { isGeneratingAI = false }
                                do {
                                    let generated = try await store.generateWorkflowWithAI(instruction: promptText)
                                    draftSteps = generated.steps
                                    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                       let suggested = generated.name, !suggested.isEmpty {
                                        name = suggested
                                    }
                                    store.showToast(L10n.pick("AI 已生成 \(generated.steps.count) 个步骤", "AI generated \(generated.steps.count) steps", language: lang))
                                } catch {
                                    store.showToast(error.localizedDescription)
                                }
                            }
                        } label: {
                            if isGeneratingAI {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.pick("AI 生成", "AI Generate", language: lang), systemImage: "sparkles")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isGeneratingAI || aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 8) {
                        Picker("", selection: $selectedKind) {
                            ForEach(AutomationStepKind.allCases) { kind in
                                Text(kind.displayName).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)

                        TextField(selectedKind.valuePlaceholder, text: $stepValue)
                            .textFieldStyle(.roundedBorder)
                            .disabled(!selectedKind.requiresValue)

                        Button(L10n.pick("+ 添加步骤", "+ Add Step", language: lang)) {
                            let val = selectedKind.requiresValue ? stepValue.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                            if selectedKind.requiresValue && val.isEmpty { return }
                            draftSteps.append(AutomationWorkflowStep(kind: selectedKind, value: val))
                            stepValue = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedKind.requiresValue && stepValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !draftSteps.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(Array(draftSteps.enumerated()), id: \.element.id) { idx, step in
                                HStack {
                                    Text("\(idx + 1). \(step.kind.displayName)")
                                        .font(.caption.weight(.medium))
                                    if !step.value.isEmpty {
                                        Text(step.value)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        draftSteps.remove(at: idx)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
                .padding(8)
            }

            GroupBox(L10n.pick("已保存流水线 (\(workflows.count))", "Saved Workflows (\(workflows.count))", language: lang)) {
                if workflows.isEmpty {
                    Text(L10n.pick("暂无已保存的流水线", "No saved workflows", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(workflows) { wf in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(wf.name)
                                            .font(.subheadline.weight(.medium))
                                        Text("\(wf.steps.count) \(L10n.pick("步", "steps", language: lang))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(L10n.pick("选用", "Use", language: lang)) {
                                        selectedWorkflowID = wf.id
                                        dismiss()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button {
                                        workflows.removeAll { $0.id == wf.id }
                                        if selectedWorkflowID == wf.id {
                                            selectedWorkflowID = nil
                                        }
                                        store.saveAutomationWorkflows(workflows)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(8)
                                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 180)
                }
            }
        }
        .padding(18)
        .frame(width: 540)
    }
}
