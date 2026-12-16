import SwiftUI
import AppKit

struct LogcatDebugView: View {
    @Bindable var store: DroidBoxStore
    let target: ADBTarget
    let apps: [InstalledApp]
    @Binding var logcatLevel: LogcatLevel
    @Binding var logcatFilter: String
    @Binding var logcatEntries: [LogcatEntry]
    @Binding var isStreaming: Bool
    let onStart: (String?) -> Void
    let onStop: () -> Void
    let onClear: () -> Void

    @State private var filterPackage: String = ""
    @State private var resolvedPID: String?
    @State private var useRegex: Bool = false
    @State private var errorsOnly: Bool = false
    @State private var autoScroll: Bool = true
    @State private var isResolvingPID: Bool = false

    private var isRegexValid: Bool {
        guard useRegex, !logcatFilter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return true
        }
        return (try? NSRegularExpression(pattern: logcatFilter, options: [.caseInsensitive])) != nil
    }

    private var filteredEntries: [LogcatEntry] {
        let query = logcatFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        let regex: NSRegularExpression? = (useRegex && !query.isEmpty)
            ? try? NSRegularExpression(pattern: query, options: [.caseInsensitive])
            : nil

        return logcatEntries.filter { entry in
            if errorsOnly && !entry.isErrorOrFatal && !entry.isCrashHighlight {
                return false
            }
            if let pid = resolvedPID, !pid.isEmpty, !entry.pid.isEmpty, entry.pid != pid {
                return false
            }
            guard !query.isEmpty else { return true }
            if let regex {
                let range = NSRange(entry.rawLine.startIndex..., in: entry.rawLine)
                return regex.firstMatch(in: entry.rawLine, range: range) != nil
            }
            return entry.rawLine.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let lang = store.appLanguage
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("", selection: $logcatLevel) {
                    ForEach(LogcatLevel.allCases) { lvl in
                        Text(lvl.label).tag(lvl)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
                .onChange(of: logcatLevel) { _, _ in
                    if isStreaming {
                        onStart(resolvedPID)
                    }
                }

                TextField(
                    useRegex
                        ? L10n.pick("正则过滤（如 Exception|ANR）...", "Regex filter (e.g. Exception|ANR)...", language: lang)
                        : L10n.pick("过滤关键词、Tag 或 PID...", "Filter keyword, Tag, or PID...", language: lang),
                    text: $logcatFilter
                )
                .textFieldStyle(.roundedBorder)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isRegexValid ? Color.clear : Color.red, lineWidth: 1)
                )

                Toggle("Regex", isOn: $useRegex)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help(L10n.pick("启用正则表达式匹配", "Enable regular expression matching", language: lang))

                Toggle(L10n.pick("仅错误/崩溃", "Errors", language: lang), isOn: $errorsOnly)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .tint(.red)

                Button(isStreaming ? L10n.pick("暂停", "Pause", language: lang) : L10n.pick("开始", "Start", language: lang)) {
                    if isStreaming {
                        onStop()
                    } else {
                        onStart(resolvedPID)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(isStreaming ? .orange : nil)

                Button(L10n.pick("清空", "Clear", language: lang)) {
                    onClear()
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 8) {
                TextField(
                    L10n.pick("按包名过滤 PID（留空看全部）", "Filter by package PID (empty = all)", language: lang),
                    text: $filterPackage
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    Task { await applyPackagePIDFilter() }
                }

                if !apps.isEmpty {
                    Menu(L10n.pick("选应用", "Apps", language: lang)) {
                        Button(L10n.pick("全部进程", "All Processes", language: lang)) {
                            filterPackage = ""
                            resolvedPID = nil
                            if isStreaming { onStart(nil) }
                        }
                        Divider()
                        ForEach(apps) { app in
                            Button(app.packageName) {
                                filterPackage = app.packageName
                                Task { await applyPackagePIDFilter() }
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }

                Button(isResolvingPID ? "..." : L10n.pick("匹配 PID", "Match PID", language: lang)) {
                    Task { await applyPackagePIDFilter() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isResolvingPID)

                if let pid = resolvedPID {
                    HStack(spacing: 4) {
                        Text("PID: \(pid)")
                            .font(.caption.monospacedDigit())
                        Button {
                            resolvedPID = nil
                            filterPackage = ""
                            if isStreaming { onStart(nil) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                }

                Spacer()

                Toggle(L10n.pick("自动滚动", "Auto-scroll", language: lang), isOn: $autoScroll)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Button(L10n.pick("复制", "Copy", language: lang)) {
                    let text = filteredEntries.map(\.rawLine).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    store.showToast(L10n.pick("已复制 \(filteredEntries.count) 行日志", "Copied \(filteredEntries.count) log lines", language: lang))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(filteredEntries.isEmpty)

                Button(L10n.pick("导出", "Export", language: lang)) {
                    exportLogs(lang: lang)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(filteredEntries.isEmpty)

                Button {
                    let crashLines = filteredEntries.filter { $0.isCrashHighlight || $0.isErrorOrFatal }
                    let source = crashLines.isEmpty ? Array(filteredEntries.suffix(80)) : Array(crashLines.suffix(80))
                    let text = source.map(\.rawLine).joined(separator: "\n")
                    Task {
                        await store.analyzeWithAI(
                            title: L10n.pick("Logcat 崩溃/异常分析", "Logcat Crash Analysis", language: lang),
                            logs: text,
                            context: "Device: \(target.displayName) (\(target.serial))"
                        )
                    }
                } label: {
                    Label(L10n.pick("AI 诊断", "AI Diagnose", language: lang), systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.small)
                .disabled(filteredEntries.isEmpty)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredEntries) { entry in
                            logRow(entry)
                                .id(entry.id)
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
                .onChange(of: filteredEntries.last?.id) { _, lastID in
                    if autoScroll, let lastID {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }

            HStack {
                Text(L10n.pick(
                    "显示 \(filteredEntries.count) / \(logcatEntries.count) 行",
                    "Showing \(filteredEntries.count) / \(logcatEntries.count) lines",
                    language: lang
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func logRow(_ entry: LogcatEntry) -> some View {
        HStack(alignment: .top, spacing: 6) {
            if !entry.levelChar.isEmpty {
                Text(entry.levelChar)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(levelColor(entry.levelChar), in: RoundedRectangle(cornerRadius: 3))
            }

            if !entry.timestamp.isEmpty {
                Text(entry.timestamp)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if !entry.tag.isEmpty {
                Text("\(entry.tag)(\(entry.pid)):")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(levelColor(entry.levelChar))
            }

            Text(entry.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(entry.isErrorOrFatal ? levelColor(entry.levelChar) : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textSelection(.enabled)
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(entry.isCrashHighlight ? Color.red.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
    }

    private func levelColor(_ levelChar: String) -> Color {
        switch levelChar {
        case "F", "E": return .red
        case "W": return .orange
        case "I": return .green
        case "D": return .blue
        default: return .secondary
        }
    }

    private func applyPackagePIDFilter() async {
        let pkg = filterPackage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pkg.isEmpty else {
            resolvedPID = nil
            if isStreaming { onStart(nil) }
            return
        }
        isResolvingPID = true
        let pid = await store.resolvePID(for: pkg, on: target)
        isResolvingPID = false
        resolvedPID = pid
        if let pid {
            store.showToast("已锁定 \(pkg) (PID: \(pid))")
            if isStreaming { onStart(pid) }
        } else {
            store.showToast("未检测到 \(pkg) 运行中进程")
        }
    }

    private func exportLogs(lang: AppLanguage) {
        let dir = store.outputDirectoryURL()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileURL = dir.appendingPathComponent("logcat-\(target.displayName.replacingOccurrences(of: " ", with: "_"))-\(formatter.string(from: Date())).log")
        let content = filteredEntries.map(\.rawLine).joined(separator: "\n")
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            store.showToast(L10n.pick("已导出日志到 \(fileURL.lastPathComponent)", "Exported \(fileURL.lastPathComponent)", language: lang))
        } catch {
            store.showToast(L10n.pick("导出日志失败", "Failed to export logs", language: lang))
        }
    }
}
