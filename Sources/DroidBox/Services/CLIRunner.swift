import Foundation

struct CLIResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String

    var combinedOutput: String {
        [stdout, stderr]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()

    func append(_ data: Data, isError: Bool) {
        lock.lock()
        if isError {
            stderrData.append(data)
        } else {
            stdoutData.append(data)
        }
        lock.unlock()
    }

    func snapshot() -> (stdout: String, stderr: String) {
        lock.lock()
        let out = String(data: stdoutData, encoding: .utf8) ?? ""
        let err = String(data: stderrData, encoding: .utf8) ?? ""
        lock.unlock()
        return (out, err)
    }
}

private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?

    func set(_ process: Process) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func terminate() {
        lock.lock()
        let proc = process
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

protocol CLIRunning: Sendable {
    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        autoAcceptLicenses: Bool,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CLIResult

    func launchDetached(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onOutputLine: (@Sendable (String) -> Void)?
    ) throws -> Process
}

extension CLIRunning {
    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        autoAcceptLicenses: Bool = false,
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CLIResult {
        try await run(
            executablePath: executablePath,
            arguments: arguments,
            environment: environment,
            autoAcceptLicenses: autoAcceptLicenses,
            onOutputLine: onOutputLine
        )
    }

    func launchDetached(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) throws -> Process {
        try launchDetached(
            executablePath: executablePath,
            arguments: arguments,
            environment: environment,
            onOutputLine: onOutputLine
        )
    }
}

final class CLIRunner: CLIRunning, @unchecked Sendable {
    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        autoAcceptLicenses: Bool = false,
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> CLIResult {
        let processBox = ProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                for (k, v) in environment {
                    env[k] = v
                }
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                let stdinPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = stdinPipe

                let collector = OutputCollector()

                @Sendable func handleChunk(_ data: Data, isError: Bool) {
                    guard !data.isEmpty else { return }
                    collector.append(data, isError: isError)

                    if let text = String(data: data, encoding: .utf8) {
                        let lines = text.components(separatedBy: .newlines)
                        for line in lines where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                            onOutputLine?(line)
                        }

                        if autoAcceptLicenses {
                            let lower = text.lowercased()
                            if lower.contains("(y/n)") || lower.contains("accept?") || lower.contains("review licenses") {
                                if let yesData = "y\n".data(using: .utf8) {
                                    try? stdinPipe.fileHandleForWriting.write(contentsOf: yesData)
                                }
                            }
                        }
                    }
                }

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    handleChunk(handle.availableData, isError: false)
                }
                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    handleChunk(handle.availableData, isError: true)
                }

                process.terminationHandler = { proc in
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil

                    let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    handleChunk(remainingOut, isError: false)
                    handleChunk(remainingErr, isError: true)

                    try? stdinPipe.fileHandleForWriting.close()

                    let result = collector.snapshot()
                    continuation.resume(returning: CLIResult(
                        exitCode: proc.terminationStatus,
                        stdout: result.stdout,
                        stderr: result.stderr
                    ))
                }

                do {
                    processBox.set(process)
                    try process.run()
                    if Task.isCancelled && process.isRunning {
                        process.terminate()
                    }
                    if autoAcceptLicenses {
                        // Pre-seed several confirmations in case prompts are buffered without trailing newline.
                        let seed = String(repeating: "y\n", count: 16)
                        if let seedData = seed.data(using: .utf8) {
                            try? stdinPipe.fileHandleForWriting.write(contentsOf: seedData)
                        }
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            processBox.terminate()
        }
    }

    func launchDetached(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onOutputLine: (@Sendable (String) -> Void)? = nil
    ) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        for (k, v) in environment {
            env[k] = v
        }
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            for line in text.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                onOutputLine?(line)
            }
        }

        try process.run()
        return process
    }
}
