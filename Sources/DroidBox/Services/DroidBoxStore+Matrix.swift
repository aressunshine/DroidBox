import Foundation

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
}
