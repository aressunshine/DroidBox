import Foundation

enum SidebarTab: String, CaseIterable, Identifiable {
    case emulators = "模拟器"
    case images = "系统镜像"
    case settings = "设置"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .emulators: return "iphone"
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
        case .isolated: return "独立专属目录"
        case .standardExisting: return "本机标准目录"
        case .custom: return "自定义目录"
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
        case .stopped: return "已停止"
        case .starting: return "启动中"
        case .running: return "运行中"
        case .stopping: return "停止中"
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

enum ImageFormFactor: String, CaseIterable, Identifiable {
    case all = "全部形态"
    case phone = "手机 / 折叠"
    case tablet = "平板"
    case desktop = "桌面"
    case tv = "TV"
    case wear = "手表"
    case autoXR = "车机 / XR"

    var id: String { rawValue }
}

enum ImageTag: String, CaseIterable, Identifiable {
    case all = "全部"
    case googlePlay = "Google Play"
    case googleAPIs = "Google APIs"
    case aosp = "AOSP"
    case other = "其他"

    var id: String { rawValue }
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
            return "SDK 环境就绪"
        }
        return "需要初始化环境"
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

enum LaunchOption {
    case normal
    case coldBoot
    case headless
    case wipeData
}

struct AVDHardwareConfig: Equatable {
    var ramMB: Int = 2048
    var vmHeapMB: Int = 256
    var dataPartitionSize: String = "6G"
    var gpuMode: String = "auto"
    var keyboardEnabled: Bool = true
    var cameraBack: String = "virtualscene"
    var cameraFront: String = "emulated"
    var sdCardSize: String = "512M"
}

struct AVDLaunchConfig: Codable, Equatable {
    var httpProxy: String = ""
    var dnsServer: String = ""
    var gpuOverride: String = ""
    var noAudio: Bool = false
    var noSnapshotLoad: Bool = false
    var extraArgs: String = ""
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
