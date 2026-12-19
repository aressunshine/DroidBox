import Foundation

final class EnvironmentManager: @unchecked Sendable {
    let appSupportRoot: URL
    let isolatedSDKURL: URL
    let isolatedAVDURL: URL
    let isolatedJDKURL: URL
    let isolatedScrcpyURL: URL
    let standardSDKURL: URL
    let standardAVDURL: URL

    private let hostJDKCandidateOverride: [URL]?
    private let hostJDKCacheLock = NSLock()
    private var cachedHostJDK: (url: URL, major: Int)?
    private var hasCachedHostJDKScan = false

    private let downloadConfigLock = NSLock()
    private var _downloadConfig = DownloadNetworkConfig()

    var downloadConfig: DownloadNetworkConfig {
        get {
            downloadConfigLock.lock()
            defer { downloadConfigLock.unlock() }
            return _downloadConfig
        }
        set {
            downloadConfigLock.lock()
            _downloadConfig = newValue
            downloadConfigLock.unlock()
        }
    }

    init(appSupportRoot appSupportRootOverride: URL? = nil, hostJDKCandidates: [URL]? = nil) {
        let fm = FileManager.default
        let appSupport = appSupportRootOverride
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("DroidBox", isDirectory: true)
        self.appSupportRoot = appSupport
        self.isolatedSDKURL = appSupportRoot.appendingPathComponent("sdk", isDirectory: true)
        self.isolatedAVDURL = appSupportRoot.appendingPathComponent(".android/avd", isDirectory: true)
        self.isolatedJDKURL = appSupportRoot.appendingPathComponent("jdk", isDirectory: true)
        self.isolatedScrcpyURL = appSupportRoot.appendingPathComponent("tools/scrcpy", isDirectory: true)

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
        if let adb = adbPath(for: mode) {
            env["ADB"] = adb
        }
        let cfg = downloadConfig
        if let proxy = Self.parseProxyHostPort(cfg.proxyURL) {
            let proxyString = "http://\(proxy.host):\(proxy.port)"
            env["HTTP_PROXY"] = proxyString
            env["HTTPS_PROXY"] = proxyString
            env["http_proxy"] = proxyString
            env["https_proxy"] = proxyString
        }
        return env
    }

    static func parseProxyHostPort(_ raw: String) -> (host: String, port: Int)? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "http://\(trimmed)"
        }
        guard let comps = URLComponents(string: trimmed),
              let host = comps.host, !host.isEmpty,
              let port = comps.port, port > 0 && port <= 65535 else {
            return nil
        }
        return (host, port)
    }

    static func rewriteDownloadURL(_ url: URL, config: DownloadNetworkConfig) -> URL {
        let abs = url.absoluteString
        if config.mirrorPreset == .tuna,
           abs.hasPrefix("https://dl.google.com/android/repository/") {
            let rewritten = abs.replacingOccurrences(
                of: "https://dl.google.com/android/repository/",
                with: "https://mirrors.tuna.tsinghua.edu.cn/android/repository/"
            )
            if let mirrorURL = URL(string: rewritten) {
                return mirrorURL
            }
        }
        let ghPrefix = config.githubMirrorPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ghPrefix.isEmpty, url.host?.lowercased() == "github.com" {
            let normalizedPrefix = ghPrefix.hasSuffix("/") ? ghPrefix : "\(ghPrefix)/"
            if let mirrorURL = URL(string: "\(normalizedPrefix)\(abs)") {
                return mirrorURL
            }
        }
        return url
    }

    func sdkManagerProxyArguments() -> [String] {
        guard let proxy = Self.parseProxyHostPort(downloadConfig.proxyURL) else { return [] }
        return ["--proxy=http", "--proxy_host=\(proxy.host)", "--proxy_port=\(proxy.port)"]
    }

    func makeConfiguredURLSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        if let proxy = Self.parseProxyHostPort(downloadConfig.proxyURL) {
            config.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: true,
                kCFNetworkProxiesHTTPProxy as String: proxy.host,
                kCFNetworkProxiesHTTPPort as String: proxy.port,
                kCFNetworkProxiesHTTPSEnable as String: true,
                kCFNetworkProxiesHTTPSProxy as String: proxy.host,
                kCFNetworkProxiesHTTPSPort as String: proxy.port
            ]
        }
        return URLSession(configuration: config)
    }

    func downloadFileWithResume(
        from originalURL: URL,
        cacheKey: String,
        onStatus: @Sendable (String) -> Void,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let fm = FileManager.default
        let targetURL = Self.rewriteDownloadURL(originalURL, config: downloadConfig)
        let safeKey = cacheKey.replacingOccurrences(of: "/", with: "_")
        let partURL = fm.temporaryDirectory.appendingPathComponent("droidbox-dl-\(safeKey).part")
        let finalURL = fm.temporaryDirectory.appendingPathComponent("droidbox-dl-\(safeKey)-\(UUID().uuidString)")

        let existingBytes: Int64 = (try? partURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        var request = URLRequest(url: targetURL)
        if existingBytes > 0 {
            request.setValue("bytes=\(existingBytes)-", forHTTPHeaderField: "Range")
            onStatus("正在断点续传 \(targetURL.lastPathComponent) (已有 \(StorageBreakdown.format(existingBytes)))...")
        } else {
            onStatus("正在下载 \(targetURL.lastPathComponent)...")
        }

        let session = makeConfiguredURLSession()
        let (bytesStream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            if status == 416 {
                // Range already satisfied or stale; restart fresh
                try? fm.removeItem(at: partURL)
            }
            throw NSError(domain: "DroidBox", code: status, userInfo: [
                NSLocalizedDescriptionKey: "下载失败 (HTTP \(status)): \(targetURL.lastPathComponent)"
            ])
        }

        let isResume = (http.statusCode == 206 && existingBytes > 0)
        if !isResume {
            try Data().write(to: partURL, options: .atomic)
        }

        let expectedRemaining = http.expectedContentLength
        let totalExpected = expectedRemaining > 0 ? (isResume ? existingBytes + expectedRemaining : expectedRemaining) : -1
        var receivedBytes: Int64 = isResume ? existingBytes : 0
        var lastReportedBytes = receivedBytes

        let handle = try FileHandle(forWritingTo: partURL)
        defer { try? handle.close() }
        if isResume {
            try handle.seekToEnd()
        }

        var buffer = Data()
        buffer.reserveCapacity(262_144)
        for try await byte in bytesStream {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 262_144 {
                try handle.write(contentsOf: buffer)
                receivedBytes += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if receivedBytes - lastReportedBytes >= 262_144 {
                    lastReportedBytes = receivedBytes
                    if totalExpected > 0 {
                        let fraction = min(1.0, max(0.0, Double(receivedBytes) / Double(totalExpected)))
                        let pct = Int(fraction * 100)
                        onProgress?(fraction)
                        onStatus("正在下载 \(targetURL.lastPathComponent) (\(StorageBreakdown.format(receivedBytes)) / \(StorageBreakdown.format(totalExpected)) · \(pct)%)")
                    } else {
                        onStatus("正在下载 \(targetURL.lastPathComponent) (\(StorageBreakdown.format(receivedBytes)))")
                    }
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            receivedBytes += Int64(buffer.count)
        }
        onProgress?(1.0)

        if fm.fileExists(atPath: finalURL.path) {
            try fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: partURL, to: finalURL)
        return finalURL
    }

    func clearPartialDownloads() -> Int64 {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        let entries = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var freed: Int64 = 0
        for entry in entries where entry.lastPathComponent.hasPrefix("droidbox-dl-") && entry.pathExtension == "part" {
            let size = (try? entry.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            if (try? fm.removeItem(at: entry)) != nil {
                freed += size
            }
        }
        return freed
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
        onStatus: @Sendable (String) -> Void,
        onProgress: (@Sendable (Double) -> Void)? = nil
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
        let tempZip = try await downloadFileWithResume(from: downloadURL, cacheKey: downloadURL.lastPathComponent, onStatus: onStatus, onProgress: onProgress)
        defer { try? fm.removeItem(at: tempZip) }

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

        let rawRepoURL = URL(string: "https://dl.google.com/android/repository/repository2-3.xml")!
        let repoURL = Self.rewriteDownloadURL(rawRepoURL, config: downloadConfig)
        guard let (data, _) = try? await makeConfiguredURLSession().data(from: repoURL),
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
        onStatus: @Sendable (String) -> Void,
        onProgress: (@Sendable (Double) -> Void)? = nil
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
        let tempTarGz = try await downloadFileWithResume(from: url, cacheKey: "temurin-jdk-\(majorVersion)-\(arch).tar.gz", onStatus: onStatus, onProgress: onProgress)
        defer { try? fm.removeItem(at: tempTarGz) }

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

    // MARK: - Managed scrcpy

    func isolatedScrcpyExecutablePath() -> String? {
        let fm = FileManager.default
        let direct = isolatedScrcpyURL.appendingPathComponent("scrcpy").path
        if fm.isExecutableFile(atPath: direct) {
            return direct
        }
        return nil
    }

    func scrcpyServerPath(nextTo executablePath: String) -> String? {
        let dir = URL(fileURLWithPath: executablePath).deletingLastPathComponent()
        let server = dir.appendingPathComponent("scrcpy-server").path
        return FileManager.default.fileExists(atPath: server) ? server : nil
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let assets: [Asset]
    }

    static func parseScrcpyReleaseAssetURL(from data: Data, isArm64: Bool) -> URL? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data) else {
            return nil
        }
        let archToken = isArm64 ? "macos-aarch64" : "macos-x86_64"
        if let exact = payload.assets.first(where: {
            $0.name.lowercased().contains(archToken) && $0.name.hasSuffix(".tar.gz")
        }) {
            return URL(string: exact.browser_download_url)
        }
        if let fallback = payload.assets.first(where: {
            $0.name.lowercased().contains("macos") && $0.name.hasSuffix(".tar.gz")
        }) {
            return URL(string: fallback.browser_download_url)
        }
        return nil
    }

    static func parseScrcpyAssetURL(fromRedirectURL url: URL, isArm64: Bool) -> URL? {
        guard url.path.contains("/releases/tag/") else { return nil }
        let tag = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return nil }
        let archToken = isArm64 ? "macos-aarch64" : "macos-x86_64"
        return URL(string: "https://github.com/Genymobile/scrcpy/releases/download/\(tag)/scrcpy-\(archToken)-\(tag).tar.gz")
    }

    private func resolveLatestScrcpyAssetURL(isArm64: Bool) async throws -> URL? {
        let session = makeConfiguredURLSession()

        // 1. Try GitHub REST API first
        var apiReq = URLRequest(url: URL(string: "https://api.github.com/repos/Genymobile/scrcpy/releases/latest")!)
        apiReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        apiReq.setValue("DroidBox", forHTTPHeaderField: "User-Agent")
        if let (data, response) = try? await session.data(for: apiReq),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let apiURL = Self.parseScrcpyReleaseAssetURL(from: data, isArm64: isArm64) {
            return apiURL
        }

        // 2. Fallback to GitHub web redirect (avoids unauthenticated api.github.com 60 req/hr rate limits)
        var headReq = URLRequest(url: URL(string: "https://github.com/Genymobile/scrcpy/releases/latest")!)
        headReq.httpMethod = "HEAD"
        headReq.setValue("DroidBox", forHTTPHeaderField: "User-Agent")
        let (_, headResponse) = try await session.data(for: headReq)
        if let finalURL = headResponse.url,
           let redirectURL = Self.parseScrcpyAssetURL(fromRedirectURL: finalURL, isArm64: isArm64) {
            return redirectURL
        }

        return nil
    }

    func downloadAndInstallScrcpy(
        runner: any CLIRunning,
        onStatus: @Sendable (String) -> Void,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        if isolatedScrcpyExecutablePath() != nil {
            return
        }

        let fm = FileManager.default
        onStatus("正在查询最新版 scrcpy...")
        #if arch(arm64)
        let isArm64 = true
        #else
        let isArm64 = false
        #endif

        guard let assetURL = try await resolveLatestScrcpyAssetURL(isArm64: isArm64) else {
            throw NSError(domain: "DroidBox", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "未找到适配当前架构的 scrcpy macOS 安装包"
            ])
        }

        let tempTarGz = try await downloadFileWithResume(from: assetURL, cacheKey: assetURL.lastPathComponent, onStatus: onStatus, onProgress: onProgress)
        defer { try? fm.removeItem(at: tempTarGz) }

        let stagingDir = fm.temporaryDirectory.appendingPathComponent("droidbox-scrcpy-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        onStatus("正在解压 scrcpy...")
        let tarResult = try await runner.run(
            executablePath: "/usr/bin/tar",
            arguments: ["-xzf", tempTarGz.path, "-C", stagingDir.path],
            environment: [:]
        )
        if tarResult.exitCode != 0 {
            throw NSError(domain: "DroidBox", code: Int(tarResult.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "解压 scrcpy 失败: \(tarResult.combinedOutput)"
            ])
        }

        // Locate extracted folder containing the `scrcpy` binary
        let contents = (try? fm.contentsOfDirectory(at: stagingDir, includingPropertiesForKeys: nil)) ?? []
        let sourceDir: URL? = contents.first(where: {
            fm.fileExists(atPath: $0.appendingPathComponent("scrcpy").path)
        }) ?? (fm.fileExists(atPath: stagingDir.appendingPathComponent("scrcpy").path) ? stagingDir : nil)

        guard let sourceDir else {
            throw NSError(domain: "DroidBox", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "解压目录中未找到 scrcpy 可执行文件"
            ])
        }

        try fm.createDirectory(at: isolatedScrcpyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: isolatedScrcpyURL.path) {
            try fm.removeItem(at: isolatedScrcpyURL)
        }
        try fm.moveItem(at: sourceDir, to: isolatedScrcpyURL)
        _ = try? await runner.run(
            executablePath: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", isolatedScrcpyURL.path],
            environment: [:]
        )
    }

    // MARK: - Disk Hygiene & Cleanup

    func scanDiskCleanupCandidates(
        for mode: SDKStorageMode,
        runningAVDNames: Set<String>
    ) async -> [DiskCleanupCandidate] {
        let sdkRoot = sdkURL(for: mode)
        let avdRoot = avdURL(for: mode)
        return await Task.detached(priority: .utility) { [self] in
            let fm = FileManager.default
            var candidates: [DiskCleanupCandidate] = []
            var referencedImagePaths: Set<String> = []

            let avdEntries = (try? fm.contentsOfDirectory(at: avdRoot, includingPropertiesForKeys: nil)) ?? []
            for entry in avdEntries where entry.pathExtension == "avd" {
                let avdName = entry.deletingPathExtension().lastPathComponent
                let configURL = entry.appendingPathComponent("config.ini")
                if let content = try? String(contentsOf: configURL, encoding: .utf8) {
                    for line in content.components(separatedBy: .newlines) {
                        let parts = line.split(separator: "=", maxSplits: 1)
                        if parts.count == 2,
                           parts[0].trimmingCharacters(in: .whitespaces) == "image.sysdir.1" {
                            let rel = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                            let normalized = rel.hasSuffix("/") ? String(rel.dropLast()) : rel
                            if !normalized.isEmpty {
                                referencedImagePaths.insert(normalized)
                            }
                        }
                    }
                }

                guard !runningAVDNames.contains(avdName) else { continue }

                for cacheFile in ["cache.img", "cache.img.qcow2", "multiinstance.lock"] {
                    let cacheURL = entry.appendingPathComponent(cacheFile)
                    if fm.fileExists(atPath: cacheURL.path) {
                        let size = (try? cacheURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                        if size > 0 {
                            candidates.append(DiskCleanupCandidate(
                                kind: .avdCacheAndTemp,
                                title: "\(avdName) · \(cacheFile)",
                                subtitle: "模拟器缓存文件",
                                path: cacheURL.path,
                                sizeBytes: size
                            ))
                        }
                    }
                }

                let snapshotsDir = entry.appendingPathComponent("snapshots", isDirectory: true)
                let snapEntries = (try? fm.contentsOfDirectory(at: snapshotsDir, includingPropertiesForKeys: nil)) ?? []
                for snap in snapEntries {
                    let snapName = snap.lastPathComponent
                    guard snapName != "default_boot" else { continue }
                    let size = directorySize(at: snap)
                    if size > 0 {
                        candidates.append(DiskCleanupCandidate(
                            kind: .avdSnapshots,
                            title: "\(avdName) · 快照 \(snapName)",
                            subtitle: "历史状态快照",
                            path: snap.path,
                            sizeBytes: size,
                            isSelected: false
                        ))
                    }
                }
            }

            let sysImagesRoot = sdkRoot.appendingPathComponent("system-images", isDirectory: true)
            let apiDirs = (try? fm.contentsOfDirectory(at: sysImagesRoot, includingPropertiesForKeys: nil)) ?? []
            for apiDir in apiDirs where apiDir.lastPathComponent.hasPrefix("android-") {
                let tagDirs = (try? fm.contentsOfDirectory(at: apiDir, includingPropertiesForKeys: nil)) ?? []
                for tagDir in tagDirs {
                    let archDirs = (try? fm.contentsOfDirectory(at: tagDir, includingPropertiesForKeys: nil)) ?? []
                    for archDir in archDirs where fm.fileExists(atPath: archDir.appendingPathComponent("system.img").path)
                        || fm.fileExists(atPath: archDir.appendingPathComponent("build.prop").path) {
                        let rel = "system-images/\(apiDir.lastPathComponent)/\(tagDir.lastPathComponent)/\(archDir.lastPathComponent)"
                        if !referencedImagePaths.contains(rel) {
                            let size = directorySize(at: archDir)
                            if size > 0 {
                                candidates.append(DiskCleanupCandidate(
                                    kind: .unusedSystemImage,
                                    title: "\(apiDir.lastPathComponent) · \(tagDir.lastPathComponent) (\(archDir.lastPathComponent))",
                                    subtitle: "未被任何模拟器引用的闲置镜像",
                                    path: archDir.path,
                                    sizeBytes: size
                                ))
                            }
                        }
                    }
                }
            }

            return candidates.sorted { $0.sizeBytes > $1.sizeBytes }
        }.value
    }
}
