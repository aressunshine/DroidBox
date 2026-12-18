import Foundation

enum SidebarTab: String, CaseIterable, Identifiable {
    case emulators = "模拟器"
    case matrix = "设备矩阵"
    case images = "系统镜像"
    case settings = "设置"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .emulators: return L10n.pick("模拟器", "Emulators")
        case .matrix: return L10n.pick("设备矩阵", "Device Matrix")
        case .images: return L10n.pick("系统镜像", "System Images")
        case .settings: return L10n.pick("设置", "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .emulators: return "iphone"
        case .matrix: return "square.grid.2x2"
        case .images: return "shippingbox"
        case .settings: return "gearshape"
        }
    }
}

enum SDKStorageMode: Equatable {
    case isolated
    case standardExisting
    case custom(String)

    var displayName: String {
        switch self {
        case .isolated: return L10n.pick("独立专属目录", "Isolated Directory")
        case .standardExisting: return L10n.pick("本机标准目录", "Standard SDK Directory")
        case .custom: return L10n.pick("自定义目录", "Custom Directory")
        }
    }
}

enum AVDRunState: Equatable {
    case stopped
    case starting
    case running(serial: String)
    case stopping

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var serial: String? {
        if case .running(let serial) = self { return serial }
        return nil
    }

    var label: String {
        switch self {
        case .stopped: return L10n.pick("已停止", "Stopped")
        case .starting: return L10n.pick("启动中", "Starting")
        case .running: return L10n.pick("运行中", "Running")
        case .stopping: return L10n.pick("停止中", "Stopping")
        }
    }
}

struct AVDDevice: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let profileName: String
    let apiDisplay: String
    let arch: String
    let isTablet: Bool
    var state: AVDRunState = .stopped
    var diskSizeBytes: Int64 = 0

    var adbTarget: ADBTarget? {
        guard let serial = state.serial else { return nil }
        return ADBTarget(serial: serial, displayName: name, isEmulator: true)
    }
}

struct ADBTarget: Identifiable, Equatable, Hashable {
    var id: String { serial }
    let serial: String
    let displayName: String
    let isEmulator: Bool
}

struct PhysicalDevice: Identifiable, Equatable {
    var id: String { serial }
    let serial: String
    let model: String
    let product: String
    let isWireless: Bool

    var displayName: String {
        model.isEmpty ? serial : model.replacingOccurrences(of: "_", with: " ")
    }

    var adbTarget: ADBTarget {
        ADBTarget(serial: serial, displayName: displayName, isEmulator: false)
    }
}

struct RemoteFileItem: Identifiable, Equatable {
    var id: String { fullPath }
    let name: String
    let fullPath: String
    let isDirectory: Bool
    let sizeText: String
    let modifiedText: String
}

struct AppUpdateInfo: Equatable {
    let latestVersion: String
    let releaseNotes: String
    let htmlURL: URL
    let dmgDownloadURL: URL?
}

struct AppPermission: Identifiable, Equatable {
    var id: String { name }
    let name: String
    var isGranted: Bool
}

struct AppPerformanceSnapshot: Equatable, Identifiable {
    let id: UUID
    let timestamp: Date
    let memoryMB: Double
    let cpuPercent: Double
    let totalFrames: Int
    let jankyFrames: Int

    var jankPercent: Double {
        guard totalFrames > 0 else { return 0 }
        return min(100, Double(jankyFrames) / Double(totalFrames) * 100.0)
    }

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        memoryMB: Double,
        cpuPercent: Double,
        totalFrames: Int,
        jankyFrames: Int
    ) {
        self.id = id
        self.timestamp = timestamp
        self.memoryMB = memoryMB
        self.cpuPercent = cpuPercent
        self.totalFrames = totalFrames
        self.jankyFrames = jankyFrames
    }
}

struct PendingAPKReinstall: Identifiable, Equatable {
    var id: String { "\(target.serial):\(url.path)" }
    let url: URL
    let target: ADBTarget
    let packageName: String?
    let isDowngrade: Bool
    let message: String
}

struct DebugScenePreset: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var darkMode: Bool = false
    var fontScale: Double = 1.0
    var networkSpeed: String = "full"
    var batteryLevel: Int = 85
    var isCharging: Bool = true
    var httpProxy: String = ""
    var mockLatitude: String = ""
    var mockLongitude: String = ""
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.pick("跟随系统", "System")
        case .light: return L10n.pick("浅色", "Light")
        case .dark: return L10n.pick("深色", "Dark")
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.pick("跟随系统", "System")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    var resolvesToEnglish: Bool {
        switch self {
        case .system:
            return !(Locale.preferredLanguages.first ?? "zh").hasPrefix("zh")
        case .zhHans:
            return false
        case .en:
            return true
        }
    }
}

enum L10n {
    nonisolated(unsafe) static var currentLanguage: AppLanguage = .system

    static func pick(_ zh: String, _ en: String, language: AppLanguage? = nil) -> String {
        let lang = language ?? currentLanguage
        return lang.resolvesToEnglish ? en : zh
    }
}

enum ImageFormFactor: String, CaseIterable, Identifiable {
    case all = "全部形态"
    case phone = "手机 / 折叠"
    case tablet = "平板"
    case desktop = "桌面"
    case tv = "TV"
    case wear = "手表"
    case autoXR = "车机 / XR"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: return L10n.pick("全部形态", "All Form Factors")
        case .phone: return L10n.pick("手机 / 折叠", "Phone / Foldable")
        case .tablet: return L10n.pick("平板", "Tablet")
        case .desktop: return L10n.pick("桌面", "Desktop")
        case .tv: return "TV"
        case .wear: return L10n.pick("手表", "Wear OS")
        case .autoXR: return L10n.pick("车机 / XR", "Auto / XR")
        }
    }
}

enum ImageTag: String, CaseIterable, Identifiable {
    case all = "全部"
    case googlePlay = "Google Play"
    case googleAPIs = "Google APIs"
    case aosp = "AOSP"
    case other = "其他"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: return L10n.pick("全部", "All")
        case .googlePlay: return "Google Play"
        case .googleAPIs: return "Google APIs"
        case .aosp: return "AOSP"
        case .other: return L10n.pick("其他", "Other")
        }
    }
}

struct SystemImagePackage: Identifiable, Equatable {
    var id: String { packagePath }
    let title: String
    let apiLevel: Int
    let formFactor: ImageFormFactor
    let tag: ImageTag
    let packagePath: String
    let sizeDescription: String
    var isInstalled: Bool
    var isInstalling: Bool = false
    var progress: Double = 0
}

struct DeviceProfile: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let isTablet: Bool
}

struct EnvironmentStatus: Equatable {
    var hasJava: Bool = false
    var javaMajorVersion: Int? = nil
    var isJavaVersionTooLow: Bool = false
    var hasAndroidCLI: Bool = false
    var hasPlatformTools: Bool = false
    var hasEmulator: Bool = false
    var detectedStandardSDK: Bool = false

    var isReady: Bool {
        hasAndroidCLI && hasPlatformTools && hasEmulator
    }

    var summaryText: String {
        if isReady {
            return L10n.pick("SDK 环境就绪", "SDK Ready")
        }
        return L10n.pick("需要初始化环境", "Setup Required")
    }
}

struct StorageBreakdown: Equatable {
    var sdkBytes: Int64 = 0
    var avdBytes: Int64 = 0
    var jdkBytes: Int64 = 0

    var totalBytes: Int64 { sdkBytes + avdBytes + jdkBytes }

    static func format(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

enum DownloadMirrorPreset: String, CaseIterable, Identifiable, Codable {
    case direct
    case tuna
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .direct: return L10n.pick("直连官方源", "Direct Official")
        case .tuna: return L10n.pick("清华 TUNA 镜像 (SDK)", "Tsinghua TUNA Mirror (SDK)")
        case .custom: return L10n.pick("自定义代理 / 镜像", "Custom Proxy / Mirror")
        }
    }
}

struct DownloadNetworkConfig: Equatable, Sendable {
    var mirrorPreset: DownloadMirrorPreset = .direct
    var proxyURL: String = ""
    var githubMirrorPrefix: String = ""
}

struct AIConfig: Codable, Equatable, Sendable {
    var endpoint: String = "https://api.openai.com/v1/chat/completions"
    var model: String = "gpt-4o-mini"
    var apiKey: String = ""

    var isConfigured: Bool {
        !endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum DiskCleanupKind: String, Codable, Equatable {
    case unusedSystemImage
    case avdCacheAndTemp
    case avdSnapshots
}

struct DiskCleanupCandidate: Identifiable, Equatable {
    var id: String { path }
    let kind: DiskCleanupKind
    let title: String
    let subtitle: String
    let path: String
    let sizeBytes: Int64
    var isSelected: Bool = true
}

enum LaunchOption {
    case normal
    case coldBoot
    case headless
    case wipeData
}

struct AVDHardwareConfig: Codable, Equatable {
    var ramMB: Int = 2048
    var vmHeapMB: Int = 256
    var dataPartitionSize: String = "6G"
    var gpuMode: String = "auto"
    var keyboardEnabled: Bool = true
    var cameraBack: String = "virtualscene"
    var cameraFront: String = "emulated"
    var sdCardSize: String = "512M"
}

struct AVDTemplate: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let profileId: String
    let systemImagePath: String
    let hardwareConfig: AVDHardwareConfig
    let launchConfig: AVDLaunchConfig
}

struct DroidBoxBundle: Codable, Equatable, Identifiable {
    var id: String { "\(bundleName)-\(exportedAt.timeIntervalSince1970)" }
    var schemaVersion: Int = 2
    var bundleName: String
    var exportedAt: Date = Date()
    var avds: [AVDTemplate]
    var scenePresets: [DebugScenePreset]
    var workflows: [AutomationWorkflow]? = nil
}

enum AutomationStepKind: String, Codable, CaseIterable, Identifiable {
    case clearData
    case installAPK
    case setDarkMode
    case setProxy
    case openDeepLink
    case takeScreenshot
    case waitSeconds
    case shellCommand
    case grantPermission
    case tapCoordinates
    case inputText

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .clearData: return L10n.pick("清除应用数据", "Clear App Data")
        case .installAPK: return L10n.pick("安装 APK", "Install APK")
        case .setDarkMode: return L10n.pick("设置深色模式", "Set Dark Mode")
        case .setProxy: return L10n.pick("设置全局代理", "Set HTTP Proxy")
        case .openDeepLink: return L10n.pick("拉起 Deep Link", "Open Deep Link")
        case .takeScreenshot: return L10n.pick("截屏保存", "Take Screenshot")
        case .waitSeconds: return L10n.pick("等待延时 (秒)", "Wait (Seconds)")
        case .shellCommand: return L10n.pick("执行 Shell 命令", "Run Shell Command")
        case .grantPermission: return L10n.pick("授予运行时权限", "Grant Permission")
        case .tapCoordinates: return L10n.pick("模拟点击坐标", "Tap Coordinates")
        case .inputText: return L10n.pick("输入文本", "Input Text")
        }
    }

    var valuePlaceholder: String {
        switch self {
        case .clearData: return "com.example.app"
        case .installAPK: return "/path/to/app.apk"
        case .setDarkMode: return "true / false"
        case .setProxy: return "127.0.0.1:8888"
        case .openDeepLink: return "myapp://home"
        case .takeScreenshot: return L10n.pick("无需参数", "No value needed")
        case .waitSeconds: return "2"
        case .shellCommand: return "input keyevent 4"
        case .grantPermission: return "com.example.app android.permission.CAMERA"
        case .tapCoordinates: return "540,1200"
        case .inputText: return "hello"
        }
    }

    var requiresValue: Bool {
        self != .takeScreenshot
    }
}

struct AutomationWorkflowStep: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var kind: AutomationStepKind
    var value: String = ""
}

struct AutomationWorkflow: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var steps: [AutomationWorkflowStep]
}

struct AVDLaunchConfig: Codable, Equatable {
    var httpProxy: String = ""
    var dnsServer: String = ""
    var gpuOverride: String = ""
    var noAudio: Bool = false
    var noSnapshotLoad: Bool = false
    var extraArgs: String = ""
    var autoApplyLocaleOnBoot: Bool = true
    var sysLocale: String = "zh-CN"
    var sysLanguage: String = "zh"
    var sysCountry: String = "CN"
    var sysTimezone: String = "Asia/Shanghai"

    enum CodingKeys: String, CodingKey {
        case httpProxy, dnsServer, gpuOverride, noAudio, noSnapshotLoad, extraArgs
        case autoApplyLocaleOnBoot, sysLocale, sysLanguage, sysCountry, sysTimezone
    }

    init(
        httpProxy: String = "",
        dnsServer: String = "",
        gpuOverride: String = "",
        noAudio: Bool = false,
        noSnapshotLoad: Bool = false,
        extraArgs: String = "",
        autoApplyLocaleOnBoot: Bool = true,
        sysLocale: String = "zh-CN",
        sysLanguage: String = "zh",
        sysCountry: String = "CN",
        sysTimezone: String = "Asia/Shanghai"
    ) {
        self.httpProxy = httpProxy
        self.dnsServer = dnsServer
        self.gpuOverride = gpuOverride
        self.noAudio = noAudio
        self.noSnapshotLoad = noSnapshotLoad
        self.extraArgs = extraArgs
        self.autoApplyLocaleOnBoot = autoApplyLocaleOnBoot
        self.sysLocale = sysLocale
        self.sysLanguage = sysLanguage
        self.sysCountry = sysCountry
        self.sysTimezone = sysTimezone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        httpProxy = try c.decodeIfPresent(String.self, forKey: .httpProxy) ?? ""
        dnsServer = try c.decodeIfPresent(String.self, forKey: .dnsServer) ?? ""
        gpuOverride = try c.decodeIfPresent(String.self, forKey: .gpuOverride) ?? ""
        noAudio = try c.decodeIfPresent(Bool.self, forKey: .noAudio) ?? false
        noSnapshotLoad = try c.decodeIfPresent(Bool.self, forKey: .noSnapshotLoad) ?? false
        extraArgs = try c.decodeIfPresent(String.self, forKey: .extraArgs) ?? ""
        autoApplyLocaleOnBoot = try c.decodeIfPresent(Bool.self, forKey: .autoApplyLocaleOnBoot) ?? true
        sysLocale = try c.decodeIfPresent(String.self, forKey: .sysLocale) ?? "zh-CN"
        sysLanguage = try c.decodeIfPresent(String.self, forKey: .sysLanguage) ?? "zh"
        sysCountry = try c.decodeIfPresent(String.self, forKey: .sysCountry) ?? "CN"
        sysTimezone = try c.decodeIfPresent(String.self, forKey: .sysTimezone) ?? "Asia/Shanghai"
    }
}

struct AVDSnapshot: Identifiable, Equatable {
    var id: String { tag }
    let tag: String
    let sizeText: String
    let dateText: String
}

struct InstalledApp: Identifiable, Equatable {
    var id: String { packageName }
    let packageName: String
}

enum LogcatLevel: String, CaseIterable, Identifiable {
    case verbose = "V"
    case debug = "D"
    case info = "I"
    case warn = "W"
    case error = "E"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .verbose: return "Verbose"
        case .debug: return "Debug"
        case .info: return "Info"
        case .warn: return "Warn"
        case .error: return "Error"
        }
    }
}

struct DetectedProxyTool: Identifiable, Equatable {
    var id: Int { port }
    let name: String
    let port: Int
    let isListening: Bool
}

struct LogcatEntry: Identifiable, Equatable {
    let id = UUID()
    let rawLine: String
    let timestamp: String
    let levelChar: String
    let tag: String
    let pid: String
    let message: String

    var isErrorOrFatal: Bool {
        levelChar == "E" || levelChar == "F"
    }

    var isCrashHighlight: Bool {
        levelChar == "F"
            || rawLine.contains("FATAL EXCEPTION")
            || rawLine.contains("ANR in ")
            || rawLine.contains("Fatal signal")
            || rawLine.contains("Caused by:")
    }

    static func parse(_ rawLine: String) -> LogcatEntry {
        // Matches `logcat -v time`: `12-15 22:17:51.123 E/AndroidRuntime( 1234): message`
        let pattern = #"^(\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\.\d{3})\s+([VDIWEF])/([^\(]+)\(\s*(\d+)\):\s?(.*)$"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: rawLine, range: NSRange(rawLine.startIndex..., in: rawLine)),
           match.numberOfRanges == 6,
           let tsRange = Range(match.range(at: 1), in: rawLine),
           let lvlRange = Range(match.range(at: 2), in: rawLine),
           let tagRange = Range(match.range(at: 3), in: rawLine),
           let pidRange = Range(match.range(at: 4), in: rawLine),
           let msgRange = Range(match.range(at: 5), in: rawLine) {
            return LogcatEntry(
                rawLine: rawLine,
                timestamp: String(rawLine[tsRange]),
                levelChar: String(rawLine[lvlRange]),
                tag: String(rawLine[tagRange]).trimmingCharacters(in: .whitespaces),
                pid: String(rawLine[pidRange]),
                message: String(rawLine[msgRange])
            )
        }
        return LogcatEntry(
            rawLine: rawLine,
            timestamp: "",
            levelChar: "",
            tag: "",
            pid: "",
            message: rawLine
        )
    }
}

struct UIHierarchyNode: Identifiable, Equatable {
    let id: String
    let index: Int
    let text: String
    let resourceId: String
    let className: String
    let packageName: String
    let contentDesc: String
    let bounds: CGRect
    let rawBounds: String
    let isClickable: Bool
    let isEnabled: Bool
    let isFocused: Bool
    let depth: Int

    var shortClassName: String {
        className.split(separator: ".").last.map(String.init) ?? className
    }

    var displayTitle: String {
        if !text.isEmpty {
            return "\(shortClassName) · \"\(text)\""
        }
        if !resourceId.isEmpty {
            let shortId = resourceId.split(separator: "/").last.map(String.init) ?? resourceId
            return "\(shortClassName) · #\(shortId)"
        }
        if !contentDesc.isEmpty {
            return "\(shortClassName) · [\(contentDesc)]"
        }
        return shortClassName
    }

    var centerPoint: CGPoint {
        CGPoint(x: bounds.midX, y: bounds.midY)
    }

    static func parseBounds(_ raw: String) -> CGRect? {
        // Parses Android uiautomator bounds format: "[x1,y1][x2,y2]"
        let nums = raw.split(whereSeparator: { !$0.isNumber && $0 != "-" }).compactMap { Double($0) }
        guard nums.count == 4 else { return nil }
        let x1 = nums[0], y1 = nums[1], x2 = nums[2], y2 = nums[3]
        guard x2 >= x1, y2 >= y1 else { return nil }
        return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
    }

    static func parseUIHierarchy(from xmlString: String) -> [UIHierarchyNode] {
        guard let data = xmlString.data(using: .utf8) else { return [] }
        let delegate = UIHierarchyXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.nodes
    }
}

private final class UIHierarchyXMLParserDelegate: NSObject, XMLParserDelegate {
    var nodes: [UIHierarchyNode] = []
    private var depth = 0
    private var pathCounters: [Int] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName == "node" else { return }
        while pathCounters.count <= depth {
            pathCounters.append(0)
        }
        let currentIdx = pathCounters[depth]
        pathCounters[depth] = currentIdx + 1
        if pathCounters.count > depth + 1 {
            pathCounters[(depth + 1)...].indices.forEach { pathCounters[$0] = 0 }
        }

        let rawBounds = attributeDict["bounds"] ?? ""
        let rect = UIHierarchyNode.parseBounds(rawBounds) ?? .zero
        let node = UIHierarchyNode(
            id: "\(nodes.count)-\(depth)-\(currentIdx)",
            index: Int(attributeDict["index"] ?? "0") ?? 0,
            text: attributeDict["text"] ?? "",
            resourceId: attributeDict["resource-id"] ?? "",
            className: attributeDict["class"] ?? "",
            packageName: attributeDict["package"] ?? "",
            contentDesc: attributeDict["content-desc"] ?? "",
            bounds: rect,
            rawBounds: rawBounds,
            isClickable: attributeDict["clickable"] == "true",
            isEnabled: attributeDict["enabled"] == "true",
            isFocused: attributeDict["focused"] == "true",
            depth: depth
        )
        nodes.append(node)
        depth += 1
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "node", depth > 0 {
            depth -= 1
        }
    }
}

enum MatrixRunStatus: Equatable {
    case idle
    case running(String)
    case completed
    case failed(String)

    var isFinished: Bool {
        switch self {
        case .completed, .failed: return true
        case .idle, .running: return false
        }
    }
}

struct MatrixDeviceResult: Identifiable, Equatable {
    let id: String
    let target: ADBTarget
    var status: MatrixRunStatus = .idle
    var installSucceeded: Bool? = nil
    var workflowSucceeded: Bool? = nil
    var screenshotPath: String? = nil
    var performance: AppPerformanceSnapshot? = nil
    var durationSeconds: Double? = nil
    var errorMessage: String? = nil

    init(target: ADBTarget) {
        self.id = target.serial
        self.target = target
    }
}
