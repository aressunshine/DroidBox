import Foundation
import AppKit

enum MatrixReportFormat: String {
    case markdown = "md"
    case html = "html"
}

extension DroidBoxStore {
    func clearMatrixResults() {
        guard !isRunningMatrix else { return }
        matrixResults = []
        matrixProgressSummary = ""
    }

    /// Concurrently executes APK installation, automation workflow, screenshot capture,
    /// and optional performance sampling across all selected online `ADBTarget`s.
    func runDeviceMatrix(
        targets: [ADBTarget],
        apkURL: URL? = nil,
        allowDowngrade: Bool = false,
        workflow: AutomationWorkflow? = nil,
        packageName: String = "",
        captureScreenshot: Bool = true
    ) async {
        guard !targets.isEmpty, !isRunningMatrix else { return }

        isRunningMatrix = true
        matrixResults = targets.map { MatrixDeviceResult(target: $0) }
        matrixProgressSummary = L10n.pick(
            "正在并发执行 0/\(targets.count) 台设备...",
            "Running concurrently on 0/\(targets.count) devices...",
            language: appLanguage
        )
        defer { isRunningMatrix = false }

        let trimmedPkg = packageName.trimmingCharacters(in: .whitespacesAndNewlines)

        await withTaskGroup(of: MatrixDeviceResult.self) { group in
            for target in targets {
                group.addTask { @MainActor in
                    await self.executeMatrixSingleTarget(
                        target: target,
                        apkURL: apkURL,
                        allowDowngrade: allowDowngrade,
                        workflow: workflow,
                        packageName: trimmedPkg,
                        captureScreenshot: captureScreenshot
                    )
                }
            }

            var finishedCount = 0
            for await result in group {
                finishedCount += 1
                updateMatrixResult(result)
                matrixProgressSummary = L10n.pick(
                    "并发完成 \(finishedCount)/\(targets.count) 台设备",
                    "Completed \(finishedCount)/\(targets.count) devices",
                    language: appLanguage
                )
            }
        }

        let passedCount = matrixResults.filter {
            if case .completed = $0.status { return true }
            return false
        }.count
        showToast(L10n.pick(
            "矩阵测试完成：\(passedCount)/\(targets.count) 台通过",
            "Matrix run finished: \(passedCount)/\(targets.count) passed",
            language: appLanguage
        ))
    }

    private func executeMatrixSingleTarget(
        target: ADBTarget,
        apkURL: URL?,
        allowDowngrade: Bool,
        workflow: AutomationWorkflow?,
        packageName: String,
        captureScreenshot: Bool
    ) async -> MatrixDeviceResult {
        let startedAt = Date()
        var result = MatrixDeviceResult(target: target)

        if let apkURL {
            result.status = .running(L10n.pick("安装 APK...", "Installing APK...", language: appLanguage))
            updateMatrixResult(result)

            let installArgs = (allowDowngrade ? ["install", "-r", "-d"] : ["install", "-r"]) + [apkURL.path]
            let installRes = await runADB(serial: target.serial, arguments: installArgs)
            let ok = installRes?.exitCode == 0
            result.installSucceeded = ok
            if !ok {
                let errText = installRes?.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                result.errorMessage = (errText?.isEmpty == false)
                    ? errText
                    : L10n.pick("APK 安装失败", "APK install failed", language: appLanguage)
                result.durationSeconds = Date().timeIntervalSince(startedAt)
                result.status = .failed(L10n.pick("安装失败", "Install failed", language: appLanguage))
                updateMatrixResult(result)
                return result
            }
        }

        if let workflow {
            result.status = .running(L10n.pick("执行流水线...", "Running workflow...", language: appLanguage))
            updateMatrixResult(result)
            await runAutomationWorkflow(workflow, on: target, showCompletionToast: false) { idx, total, step in
                Task { @MainActor in
                    var intermediate = result
                    intermediate.status = .running("\(idx)/\(total) \(step.kind.displayName)")
                    self.updateMatrixResult(intermediate)
                }
            }
            result.workflowSucceeded = true
        }

        if captureScreenshot {
            result.status = .running(L10n.pick("截取对比画面...", "Capturing screenshot...", language: appLanguage))
            updateMatrixResult(result)
            if let fileURL = await takeScreenshotFile(of: target, filePrefix: "Matrix") {
                result.screenshotPath = fileURL.path
            }
        }

        if !packageName.isEmpty {
            result.status = .running(L10n.pick("采集性能指标...", "Sampling metrics...", language: appLanguage))
            updateMatrixResult(result)
            result.performance = await fetchPerformanceSnapshot(for: packageName, on: target)
        }

        result.durationSeconds = Date().timeIntervalSince(startedAt)
        result.status = .completed
        updateMatrixResult(result)
        return result
    }

    private func updateMatrixResult(_ updated: MatrixDeviceResult) {
        if let idx = matrixResults.firstIndex(where: { $0.id == updated.id }) {
            matrixResults[idx] = updated
        }
    }

    nonisolated static func renderMatrixMarkdownReport(results: [MatrixDeviceResult], generatedAt: Date = Date()) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var lines: [String] = [
            "# DroidBox 多设备并发矩阵测试报告",
            "",
            "- 生成时间：\(df.string(from: generatedAt))",
            "- 设备总数：\(results.count)",
            ""
        ]
        lines.append("| 设备 | Serial | 状态 | 耗时 | 内存 (MB) | CPU (%) | Jank (%) | 截图 |")
        lines.append("| --- | --- | --- | --- | --- | --- | --- | --- |")

        for item in results {
            let statusText: String = switch item.status {
            case .idle: "等待中"
            case .running(let s): s
            case .completed: "✅ 通过"
            case .failed(let r): "❌ \(r)"
            }
            let durationText = item.durationSeconds.map { String(format: "%.1fs", $0) } ?? "-"
            let memText = item.performance.map { String(format: "%.1f", $0.memoryMB) } ?? "-"
            let cpuText = item.performance.map { String(format: "%.1f", $0.cpuPercent) } ?? "-"
            let jankText = item.performance.map { String(format: "%.1f", $0.jankPercent) } ?? "-"
            let shotText = item.screenshotPath.map { "`\(URL(fileURLWithPath: $0).lastPathComponent)`" } ?? "-"
            lines.append("| \(item.target.displayName) | `\(item.target.serial)` | \(statusText) | \(durationText) | \(memText) | \(cpuText) | \(jankText) | \(shotText) |")
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    nonisolated static func renderMatrixHTMLReport(results: [MatrixDeviceResult], generatedAt: Date = Date()) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        func escapeHTML(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }

        var rowsHTML = ""
        var shotsHTML = ""
        for item in results {
            let statusText: String = switch item.status {
            case .idle: "等待中"
            case .running(let s): s
            case .completed: "通过"
            case .failed(let r): "失败: \(r)"
            }
            let durationText = item.durationSeconds.map { String(format: "%.1fs", $0) } ?? "-"
            let memText = item.performance.map { String(format: "%.1f MB", $0.memoryMB) } ?? "-"
            let cpuText = item.performance.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "-"
            let jankText = item.performance.map { String(format: "%.1f%%", $0.jankPercent) } ?? "-"
            rowsHTML += "<tr><td>\(escapeHTML(item.target.displayName))</td><td><code>\(escapeHTML(item.target.serial))</code></td><td>\(escapeHTML(statusText))</td><td>\(durationText)</td><td>\(memText)</td><td>\(cpuText)</td><td>\(jankText)</td></tr>\n"

            if let path = item.screenshotPath, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                let b64 = data.base64EncodedString()
                shotsHTML += """
                <div class="shot-card">
                  <img src="data:image/png;base64,\(b64)" alt="\(escapeHTML(item.target.displayName))" />
                  <div class="shot-meta"><strong>\(escapeHTML(item.target.displayName))</strong><br/><code>\(escapeHTML(item.target.serial))</code></div>
                </div>
                """
            }
        }

        return """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8" />
        <title>DroidBox Matrix Report</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; margin: 32px; background: #f5f7fa; color: #1f2329; }
          h1 { margin-bottom: 6px; }
          .meta { color: #646a73; margin-bottom: 20px; font-size: 14px; }
          table { width: 100%; border-collapse: collapse; background: #fff; border-radius: 10px; overflow: hidden; box-shadow: 0 2px 8px rgba(0,0,0,.06); margin-bottom: 28px; }
          th, td { padding: 10px 14px; border-bottom: 1px solid #ebedf0; text-align: left; font-size: 14px; }
          th { background: #f7f8fa; font-weight: 600; }
          .shots { display: grid; grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); gap: 16px; }
          .shot-card { background: #fff; border-radius: 10px; padding: 12px; box-shadow: 0 2px 8px rgba(0,0,0,.06); }
          .shot-card img { width: 100%; border-radius: 8px; display: block; margin-bottom: 8px; }
          .shot-meta { font-size: 12px; color: #646a73; }
        </style>
        </head>
        <body>
          <h1>DroidBox 多设备并发矩阵测试报告</h1>
          <div class="meta">生成时间：\(df.string(from: generatedAt)) · 共 \(results.count) 台设备</div>
          <table>
            <thead><tr><th>设备</th><th>Serial</th><th>状态</th><th>耗时</th><th>内存</th><th>CPU</th><th>Jank</th></tr></thead>
            <tbody>\(rowsHTML)</tbody>
          </table>
          \(shotsHTML.isEmpty ? "" : "<h2>横向对比截图墙</h2><div class=\"shots\">\(shotsHTML)</div>")
        </body>
        </html>
        """
    }

    func exportMatrixReport(format: MatrixReportFormat) {
        guard !matrixResults.isEmpty else { return }
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        let outURL = outputDirectoryURL().appendingPathComponent("DroidBox_Matrix_\(df.string(from: Date())).\(format.rawValue)")
        let content: String = switch format {
        case .markdown: Self.renderMatrixMarkdownReport(results: matrixResults)
        case .html: Self.renderMatrixHTMLReport(results: matrixResults)
        }
        do {
            try content.write(to: outURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([outURL])
            showToast(L10n.pick("已导出矩阵报告: \(outURL.lastPathComponent)", "Exported matrix report: \(outURL.lastPathComponent)", language: appLanguage))
        } catch {
            showToast(L10n.pick("导出矩阵报告失败: \(error.localizedDescription)", "Failed to export report: \(error.localizedDescription)", language: appLanguage))
        }
    }
}
