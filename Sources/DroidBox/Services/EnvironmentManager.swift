import Foundation

final class EnvironmentManager: @unchecked Sendable {
    let appSupportRoot: URL
    let isolatedSDKURL: URL
    let isolatedAVDURL: URL
    let isolatedJDKURL: URL
    let standardSDKURL: URL
    let standardAVDURL: URL

    private let hostJDKCandidateOverride: [URL]?
    private let hostJDKCacheLock = NSLock()
    private var cachedHostJDK: (url: URL, major: Int)?
    private var hasCachedHostJDKScan = false

    init(appSupportRoot appSupportRootOverride: URL? = nil, hostJDKCandidates: [URL]? = nil) {
        let fm = FileManager.default
        let appSupport = appSupportRootOverride
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("DroidBox", isDirectory: true)
        self.appSupportRoot = appSupport
        self.isolatedSDKURL = appSupportRoot.appendingPathComponent("sdk", isDirectory: true)
        self.isolatedAVDURL = appSupportRoot.appendingPathComponent(".android/avd", isDirectory: true)
        self.isolatedJDKURL = appSupportRoot.appendingPathComponent("jdk", isDirectory: true)

        let home = fm.homeDirectoryForCurrentUser
        self.standardSDKURL = home.appendingPathComponent("Library/Android/sdk", isDirectory: true)
        self.standardAVDURL = home.appendingPathComponent(".android/avd", isDirectory: true)
        self.hostJDKCandidateOverride = hostJDKCandidates
    }

    var hostArch: String {
        #if arch(arm64)
        return "arm64-v8a"
        #else
        return "x86_64"
        #endif
    }

    func sdkURL(for mode: SDKStorageMode) -> URL {
        switch mode {
        case .isolated:
            return isolatedSDKURL
        case .standardExisting:
            return standardSDKURL
        case .custom(let path):
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    func avdURL(for mode: SDKStorageMode) -> URL {
        switch mode {
        case .isolated:
            return isolatedAVDURL
        case .standardExisting, .custom:
            return standardAVDURL
        }
    }

    func javaHomeURL(for mode: SDKStorageMode) -> URL? {
        if let isolated = validIsolatedJDKHome() {
            return isolated
        }
        // Strict isolation: do not read host Java when in isolated mode
        if mode == .isolated {
            return nil
        }

        if let best = selectBestHostJDK(), best.major >= 17 {
            return best.url
        }
        return nil
    }

    private func selectBestHostJDK() -> (url: URL, major: Int)? {
        hostJDKCacheLock.lock()
        let cached = hasCachedHostJDKScan ? cachedHostJDK : nil
        hostJDKCacheLock.unlock()
        return cached
    }

    private func refreshHostJDKCache() -> (url: URL, major: Int)? {
        let best = discoverBestHostJDK()
        cacheHostJDKScan(best)
        return best
    }

    private func discoverBestHostJDK() -> (url: URL, major: Int)? {
        var best: (url: URL, major: Int)?
        for home in hostJDKHomeCandidates() {
            guard let major = readJavaMajorVersion(javaHome: home) else { continue }
            if best == nil || major > best!.major {
                best = (home, major)
            }
        }
        return best
    }

    private func cacheHostJDKScan(_ result: (url: URL, major: Int)?) {
        hostJDKCacheLock.lock()
        cachedHostJDK = result
        hasCachedHostJDKScan = true
        hostJDKCacheLock.unlock()
    }

    private func validIsolatedJDKHome() -> URL? {
        let fm = FileManager.default
        let bundledHome = isolatedJDKURL.appendingPathComponent("Contents/Home", isDirectory: true)
        if fm.isExecutableFile(atPath: bundledHome.appendingPathComponent("bin/java").path) {
            return bundledHome
        }
        if fm.isExecutableFile(atPath: isolatedJDKURL.appendingPathComponent("bin/java").path) {
            return isolatedJDKURL
        }
        return nil
    }

    private func hostJDKHomeCandidates() -> [URL] {
        if let hostJDKCandidateOverride {
            return hostJDKCandidateOverride
        }

        let fm = FileManager.default
        var results: [URL] = []
        let staticPaths = [
            "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
            "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home",
            "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"
        ]
        for path in staticPaths where fm.isExecutableFile(atPath: "\(path)/bin/java") {
            results.append(URL(fileURLWithPath: path, isDirectory: true))
        }

        let jvmRoot = URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(at: jvmRoot, includingPropertiesForKeys: nil) {
            for entry in entries {
                let home = entry.appendingPathComponent("Contents/Home", isDirectory: true)
                if fm.isExecutableFile(atPath: home.appendingPathComponent("bin/java").path) {
                    results.append(home)
                }
            }
        }
        return results
    }

    private func readJavaMajorVersion(javaHome: URL) -> Int? {
        let javaBin = javaHome.appendingPathComponent("bin/java").path
        guard FileManager.default.isExecutableFile(atPath: javaBin) else { return nil }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: javaBin)
        proc.arguments = ["-version"]
        let pipe = Pipe()
        proc.standardError = pipe
        proc.standardOutput = pipe
        guard (try? proc.run()) != nil else { return nil }
        proc.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8),
              let match = text.range(of: #"version \"(\d+)"#, options: .regularExpression) else {
            return nil
        }
        let numStr = String(text[match]).replacingOccurrences(of: "version \"", with: "")
        if let major = Int(numStr) {
            // Handle "1.8" -> 8
            if major == 1, text.contains("1.8") { return 8 }
            return major
        }
        return nil
    }

    func androidCLIPath(for mode: SDKStorageMode) -> String? {
        let sdk = sdkURL(for: mode)
        let fm = FileManager.default
        let candidates = [
            sdk.appendingPathComponent("cmdline-tools/latest/bin/android").path,
            sdk.appendingPathComponent("cmdline-tools/bin/android").path,
            "/opt/homebrew/bin/android",
            "/usr/local/bin/android"
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    func sdkManagerPath(for mode: SDKStorageMode) -> String? {
        let sdk = sdkURL(for: mode)
        let fm = FileManager.default
        let candidates = [
            sdk.appendingPathComponent("cmdline-tools/latest/bin/sdkmanager").path,
            sdk.appendingPathComponent("cmdline-tools/bin/sdkmanager").path,
            "/opt/homebrew/bin/sdkmanager"
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    func avdManagerPath(for mode: SDKStorageMode) -> String? {
        let sdk = sdkURL(for: mode)
        let fm = FileManager.default
        let candidates = [
            sdk.appendingPathComponent("cmdline-tools/latest/bin/avdmanager").path,
            sdk.appendingPathComponent("cmdline-tools/bin/avdmanager").path,
            "/opt/homebrew/bin/avdmanager"
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    func adbPath(for mode: SDKStorageMode) -> String? {
        let path = sdkURL(for: mode).appendingPathComponent("platform-tools/adb").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    func emulatorPath(for mode: SDKStorageMode) -> String? {
        let path = sdkURL(for: mode).appendingPathComponent("emulator/emulator").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    func buildEnvironment(for mode: SDKStorageMode) -> [String: String] {
        let sdk = sdkURL(for: mode).path
        let avd = avdURL(for: mode).path

        var pathComponents = [
            "\(sdk)/cmdline-tools/latest/bin",
            "\(sdk)/platform-tools",
            "\(sdk)/emulator",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ]

        var env: [String: String] = [
            "ANDROID_HOME": sdk,
            "ANDROID_SDK_ROOT": sdk,
            "ANDROID_AVD_HOME": avd
        ]
        if mode == .isolated {
            env["ANDROID_USER_HOME"] = appSupportRoot.appendingPathComponent(".android", isDirectory: true).path
        }

        if let javaHome = javaHomeURL(for: mode) {
            env["JAVA_HOME"] = javaHome.path
            pathComponents.insert("\(javaHome.path)/bin", at: 0)
        }

        env["PATH"] = pathComponents.joined(separator: ":")
        return env
    }

    func inspectStatus(for mode: SDKStorageMode) async -> EnvironmentStatus {
        await Task.detached(priority: .utility) {
            self.inspectStatusSynchronously(for: mode)
        }.value
    }

    private func inspectStatusSynchronously(for mode: SDKStorageMode) -> EnvironmentStatus {
        var hasJava = false
        var javaMajor: Int? = nil
        var isJavaTooLow = false

        if let isolated = validIsolatedJDKHome() {
            hasJava = true
            javaMajor = readJavaMajorVersion(javaHome: isolated)
            if let major = javaMajor, major < 17 {
                isJavaTooLow = true
            }
        } else if mode != .isolated {
            if let best = refreshHostJDKCache() {
                if best.major >= 17 {
                    hasJava = true
                    javaMajor = best.major
                } else {
                    hasJava = false
                    javaMajor = best.major
                    isJavaTooLow = true
                }
            }
        }

        let hasCLI = androidCLIPath(for: mode) != nil || sdkManagerPath(for: mode) != nil
        let hasADB = adbPath(for: mode) != nil
        let hasEmu = emulatorPath(for: mode) != nil
        let hasStandard = FileManager.default.fileExists(atPath: standardSDKURL.path)

        return EnvironmentStatus(
            hasJava: hasJava,
            javaMajorVersion: javaMajor,
            isJavaVersionTooLow: isJavaTooLow,
            hasAndroidCLI: hasCLI,
            hasPlatformTools: hasADB,
            hasEmulator: hasEmu,
            detectedStandardSDK: hasStandard
        )
    }

    func ensureBaseDirectories(for mode: SDKStorageMode) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: sdkURL(for: mode), withIntermediateDirectories: true)
        try fm.createDirectory(at: avdURL(for: mode), withIntermediateDirectories: true)
        try fm.createDirectory(at: isolatedJDKURL, withIntermediateDirectories: true)
    }

    func computeStorageBreakdown(for mode: SDKStorageMode) -> StorageBreakdown {
        StorageBreakdown(
            sdkBytes: directorySize(at: sdkURL(for: mode)),
            avdBytes: directorySize(at: avdURL(for: mode)),
            jdkBytes: directorySize(at: isolatedJDKURL)
        )
    }

    func computeStorageBreakdownAsync(for mode: SDKStorageMode) async -> StorageBreakdown {
        await Task.detached(priority: .utility) { [self] in
            computeStorageBreakdown(for: mode)
        }.value
    }

    func avdDirectorySizes(for names: [String], mode: SDKStorageMode) async -> [String: Int64] {
        let avdBaseURL = avdURL(for: mode)
        return await Task.detached(priority: .utility) { [self] in
            var sizes: [String: Int64] = [:]
            sizes.reserveCapacity(names.count)
            for name in names {
                let folder = avdBaseURL.appendingPathComponent("\(name).avd", isDirectory: true)
                sizes[name] = directorySize(at: folder)
            }
            return sizes
        }.value
    }

    func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }

    func downloadAndInstallCmdlineTools(
        to sdkURL: URL,
        runner: any CLIRunning,
        onStatus: @Sendable (String) -> Void
    ) async throws {
        let fm = FileManager.default
        let cmdlineDir = sdkURL.appendingPathComponent("cmdline-tools", isDirectory: true)
        let latestDir = cmdlineDir.appendingPathComponent("latest", isDirectory: true)
        if fm.isExecutableFile(atPath: latestDir.appendingPathComponent("bin/android").path) {
            return
        }

        // Dynamically resolve the latest commandlinetools-mac-*_latest.zip from Google's repository XML
        onStatus("正在查询最新版 Android Command-line Tools...")
        let downloadURL = await resolveLatestCmdlineToolsURL()
        onStatus("正在下载 \(downloadURL.lastPathComponent)...")
        let (tempZip, _) = try await URLSession.shared.download(from: downloadURL)

        let stagingDir = fm.temporaryDirectory.appendingPathComponent("droidbox-cmdline-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        onStatus("正在解压 Command-line Tools...")
        let unzipResult = try await runner.run(
            executablePath: "/usr/bin/ditto",
            arguments: ["-x", "-k", tempZip.path, stagingDir.path],
            environment: [:]
        )
        if unzipResult.exitCode != 0 {
            throw NSError(domain: "DroidBox", code: Int(unzipResult.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "解压 Command-line Tools 失败: \(unzipResult.combinedOutput)"
            ])
        }

        try fm.createDirectory(at: cmdlineDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: latestDir.path) {
            try fm.removeItem(at: latestDir)
        }
        let extractedRoot = stagingDir.appendingPathComponent("cmdline-tools", isDirectory: true)
        try fm.moveItem(at: extractedRoot, to: latestDir)
    }

    private func resolveLatestCmdlineToolsURL() async -> URL {
        #if arch(arm64)
        let archToken = "mac_arm64"
        #else
        let archToken = "mac_x86_64"
        #endif
        let fallback = URL(string: "https://dl.google.com/android/repository/commandlinetools-\(archToken)-17093898_latest.zip")!

        guard let repoURL = URL(string: "https://dl.google.com/android/repository/repository2-3.xml"),
              let (data, _) = try? await URLSession.shared.data(from: repoURL),
              let xml = String(data: data, encoding: .utf8) else {
            return fallback
        }

        let pattern = #"commandlinetools-\#(archToken)-(\d+)_latest\.zip"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return fallback
        }

        let nsRange = NSRange(xml.startIndex..., in: xml)
        var bestBuild = 0
        var bestFilename: String?
        for match in regex.matches(in: xml, range: nsRange) {
            guard match.numberOfRanges >= 2,
                  let fullRange = Range(match.range(at: 0), in: xml),
                  let numRange = Range(match.range(at: 1), in: xml),
                  let buildNum = Int(xml[numRange]) else { continue }
            if buildNum > bestBuild {
                bestBuild = buildNum
                bestFilename = String(xml[fullRange])
            }
        }

        if let bestFilename, let resolved = URL(string: "https://dl.google.com/android/repository/\(bestFilename)") {
            return resolved
        }
        return fallback
    }

    private struct AdoptiumReleasesResponse: Decodable {
        let available_lts_releases: [Int]
        let most_recent_lts: Int
    }

    func fetchAvailableJDKLTSReleases() async -> (versions: [Int], latestLTS: Int) {
        let fallback = ([25, 21, 17], 25)
        guard let url = URL(string: "https://api.adoptium.net/v3/info/available_releases"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(AdoptiumReleasesResponse.self, from: data) else {
            return fallback
        }
        let supported = decoded.available_lts_releases.filter { $0 >= 17 }.sorted(by: >)
        if supported.isEmpty {
            return fallback
        }
        let latest = supported.contains(decoded.most_recent_lts) ? decoded.most_recent_lts : supported[0]
        return (supported, latest)
    }

    func downloadAndInstallTemurinJDK(
        majorVersion: Int,
        runner: any CLIRunning,
        onStatus: @Sendable (String) -> Void
    ) async throws {
        if let existing = validIsolatedJDKHome(),
           readJavaMajorVersion(javaHome: existing) == majorVersion {
            return
        }

        let fm = FileManager.default
        #if arch(arm64)
        let arch = "aarch64"
        #else
        let arch = "x64"
        #endif

        let url = URL(string: "https://api.adoptium.net/v3/binary/latest/\(majorVersion)/ga/mac/\(arch)/jdk/hotspot/normal/eclipse")!
        onStatus("正在下载 Eclipse Temurin JDK \(majorVersion) (\(arch))...")
        let (tempTarGz, _) = try await URLSession.shared.download(from: url)

        if fm.fileExists(atPath: isolatedJDKURL.path) {
            try fm.removeItem(at: isolatedJDKURL)
        }
        try fm.createDirectory(at: isolatedJDKURL, withIntermediateDirectories: true)

        onStatus("正在解压独立 JDK \(majorVersion)...")
        let tarResult = try await runner.run(
            executablePath: "/usr/bin/tar",
            arguments: ["-xzf", tempTarGz.path, "--strip-components=1", "-C", isolatedJDKURL.path],
            environment: [:]
        )
        if tarResult.exitCode != 0 {
            throw NSError(domain: "DroidBox", code: Int(tarResult.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "解压 JDK \(majorVersion) 失败: \(tarResult.combinedOutput)"
            ])
        }
    }
}
