import XCTest
@testable import DroidBox

final class DroidBoxTests: XCTestCase {
    func testParsePercentage() throws {
        let p45 = try XCTUnwrap(DroidBoxStore.parsePercentage(from: "Downloading... 45%"))
        XCTAssertEqual(p45, 0.45, accuracy: 0.001)
        let p100 = try XCTUnwrap(DroidBoxStore.parsePercentage(from: "100%"))
        XCTAssertEqual(p100, 1.0, accuracy: 0.001)
        let p120 = try XCTUnwrap(DroidBoxStore.parsePercentage(from: "Progress 120%"))
        XCTAssertEqual(p120, 1.0, accuracy: 0.001)
        XCTAssertNil(DroidBoxStore.parsePercentage(from: "No percentage here"))
    }

    func testUpdatingINIContent() {
        let original = """
        hw.ramSize=2048
        hw.gpu.mode=auto
        """
        let updated = DroidBoxStore.updatingINIContent(original, with: [
            "hw.ramSize": "4096",
            "hw.keyboard": "yes",
            "sdcard.size": ""
        ])

        XCTAssertTrue(updated.contains("hw.ramSize=4096"))
        XCTAssertTrue(updated.contains("hw.gpu.mode=auto"))
        XCTAssertTrue(updated.contains("hw.keyboard=yes"))
        XCTAssertFalse(updated.contains("sdcard.size="))
    }

    func testDiagnoseEmulatorFailure() {
        let lockMsg = DroidBoxStore.diagnoseEmulatorFailure(
            lines: ["ERROR: Running multiple emulator instances with the same AVD"],
            exitCode: 1
        )
        XCTAssertTrue(lockMsg.contains("锁定"))

        let hvfMsg = DroidBoxStore.diagnoseEmulatorFailure(
            lines: ["HVF error: failed to initialize hypervisor"],
            exitCode: 1
        )
        XCTAssertTrue(hvfMsg.contains("HVF"))

        let spaceMsg = DroidBoxStore.diagnoseEmulatorFailure(
            lines: ["write failed: No space left on device"],
            exitCode: 1
        )
        XCTAssertTrue(spaceMsg.contains("磁盘空间"))

        let gpuMsg = DroidBoxStore.diagnoseEmulatorFailure(
            lines: ["Failed to initialize Vulkan driver"],
            exitCode: 1
        )
        XCTAssertTrue(gpuMsg.contains("GPU"))

        let fallbackMsg = DroidBoxStore.diagnoseEmulatorFailure(
            lines: ["unexpected shutdown"],
            exitCode: 42
        )
        XCTAssertTrue(fallbackMsg.contains("42"))
    }

    func testParseAndroidSDKListOutput() {
        let sample = """
        Installed packages:
          system-images/android-35/google_apis_playstore/arm64-v8a   9   Google Play ARM 64 v8a System Image

        Available packages:
          system-images/android-34/google_apis/arm64-v8a             14  Google APIs ARM 64 v8a System Image
          system-images/android-34/android-tv/arm64-v8a              5   Android TV ARM 64 v8a System Image
        """

        let installing = [
            SystemImagePackage(
                title: "Android 14",
                apiLevel: 34,
                formFactor: .phone,
                tag: .googleAPIs,
                packagePath: "system-images/android-34/google_apis/arm64-v8a",
                sizeDescription: "-",
                isInstalled: false,
                isInstalling: true,
                progress: 0.6
            )
        ]

        let parsed = DroidBoxStore.parseAndroidSDKListOutput(sample, existingInstalling: installing)
        XCTAssertEqual(parsed.count, 3)

        let api35 = parsed.first { $0.packagePath.contains("android-35") }
        XCTAssertEqual(api35?.isInstalled, true)
        XCTAssertEqual(api35?.tag, .googlePlay)
        XCTAssertEqual(api35?.formFactor, .phone)

        let api34Phone = parsed.first { $0.packagePath.contains("google_apis/arm64-v8a") }
        XCTAssertEqual(api34Phone?.isInstalled, false)
        XCTAssertEqual(api34Phone?.isInstalling, true)
        XCTAssertEqual(api34Phone?.progress ?? 0, 0.6, accuracy: 0.001)

        let tv = parsed.first { $0.packagePath.contains("android-tv") }
        XCTAssertEqual(tv?.formFactor, .tv)
    }

    func testAVDLaunchConfigCodableRoundTrip() throws {
        let original = AVDLaunchConfig(
            httpProxy: "127.0.0.1:8888",
            dnsServer: "8.8.8.8",
            gpuOverride: "swiftshader_indirect",
            noAudio: true,
            noSnapshotLoad: true,
            extraArgs: "-timezone Asia/Shanghai"
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AVDLaunchConfig.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testEnvironmentAndStorageModels() {
        var status = EnvironmentStatus()
        XCTAssertFalse(status.isReady)
        status.hasAndroidCLI = true
        status.hasPlatformTools = true
        status.hasEmulator = true
        XCTAssertTrue(status.isReady)

        let breakdown = StorageBreakdown(sdkBytes: 100, avdBytes: 200, jdkBytes: 50)
        XCTAssertEqual(breakdown.totalBytes, 350)
    }

    func testParsePhysicalDevices() {
        let output = """
        List of devices attached
        emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1
        R5CT12345AB            device usb:1-1 product:dm3q model:SM_S9180 device:dm3q transport_id:2
        192.168.1.20:5555      device product:husky model:Pixel_8_Pro device:husky transport_id:3
        ABCD9999               offline transport_id:4
        """

        let devices = DroidBoxStore.parsePhysicalDevices(from: output)
        XCTAssertEqual(devices.count, 2)

        XCTAssertEqual(devices[0].serial, "R5CT12345AB")
        XCTAssertEqual(devices[0].displayName, "SM S9180")
        XCTAssertFalse(devices[0].isWireless)

        XCTAssertEqual(devices[1].serial, "192.168.1.20:5555")
        XCTAssertEqual(devices[1].displayName, "Pixel 8 Pro")
        XCTAssertTrue(devices[1].isWireless)
    }

    func testParseRemoteFiles() {
        let lsOutput = """
        total 24
        drwxrwx--x 4 root sdcard_rw 4096 2026-12-10 10:00 Download
        -rw-rw---- 1 root sdcard_rw 12345 2026-12-10 11:22 app-debug.apk
        lrwxrwxrwx 1 root root 12 2026-12-10 09:00 latest -> app-debug.apk
        """

        let items = DroidBoxStore.parseRemoteFiles(from: lsOutput, basePath: "/sdcard/")
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0].name, "Download")
        XCTAssertTrue(items[0].isDirectory)
        XCTAssertEqual(items[0].fullPath, "/sdcard/Download")

        XCTAssertEqual(items[1].name, "app-debug.apk")
        XCTAssertFalse(items[1].isDirectory)
        XCTAssertEqual(items[1].sizeText, "12345")

        XCTAssertEqual(items[2].name, "latest")
        XCTAssertEqual(items[2].fullPath, "/sdcard/latest")
    }

    func testIsNewerVersion() {
        XCTAssertTrue(DroidBoxStore.isNewerVersion("v1.0.1", than: "1.0.0"))
        XCTAssertTrue(DroidBoxStore.isNewerVersion("1.2.0", than: "1.1.9"))
        XCTAssertTrue(DroidBoxStore.isNewerVersion("2.0", than: "1.9.9"))
        XCTAssertFalse(DroidBoxStore.isNewerVersion("1.0.0", than: "1.0.0"))
        XCTAssertFalse(DroidBoxStore.isNewerVersion("v0.9.9", than: "1.0.0"))
    }
}

final class MockCLIRunner: CLIRunning, @unchecked Sendable {
    struct RecordedCall: Sendable {
        let executablePath: String
        let arguments: [String]
    }

    private let lock = NSLock()
    private(set) var calls: [RecordedCall] = []
    var handler: (@Sendable (String, [String]) -> CLIResult)?

    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        autoAcceptLicenses: Bool,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CLIResult {
        lock.lock()
        calls.append(RecordedCall(executablePath: executablePath, arguments: arguments))
        let h = handler
        lock.unlock()

        let result = h?(executablePath, arguments) ?? CLIResult(exitCode: 0, stdout: "", stderr: "")
        if !result.stdout.isEmpty {
            for line in result.stdout.components(separatedBy: .newlines) where !line.isEmpty {
                onOutputLine?(line)
            }
        }
        return result
    }

    func launchDetached(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onOutputLine: (@Sendable (String) -> Void)?
    ) throws -> Process {
        lock.lock()
        calls.append(RecordedCall(executablePath: executablePath, arguments: arguments))
        lock.unlock()
        return Process()
    }
}

@MainActor
final class DroidBoxStoreMockTests: XCTestCase {
    private var tempSDK: URL!
    private var mockRunner: MockCLIRunner!
    private var store: DroidBoxStore!

    override func setUp() async throws {
        tempSDK = FileManager.default.temporaryDirectory
            .appendingPathComponent("DroidBoxTests_\(UUID().uuidString)", isDirectory: true)
        let adbURL = tempSDK.appendingPathComponent("platform-tools/adb")
        let sdkMgrURL = tempSDK.appendingPathComponent("cmdline-tools/latest/bin/sdkmanager")
        try FileManager.default.createDirectory(at: adbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sdkMgrURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: adbURL.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        FileManager.default.createFile(atPath: sdkMgrURL.path, contents: Data(), attributes: [.posixPermissions: 0o755])

        mockRunner = MockCLIRunner()
        store = DroidBoxStore(runner: mockRunner, startPolling: false)
        store.setStorageMode(.custom(tempSDK.path))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempSDK)
    }

    func testListThirdPartyAppsAndUninstall() async {
        mockRunner.handler = { _, args in
            if args.contains("packages") {
                return CLIResult(
                    exitCode: 0,
                    stdout: "package:com.example.zeta\npackage:com.example.alpha\n",
                    stderr: ""
                )
            }
            return CLIResult(exitCode: 0, stdout: "Success", stderr: "")
        }

        let avd = AVDDevice(
            name: "pixel_test",
            profileName: "Medium Phone",
            apiDisplay: "API 35",
            arch: "arm64-v8a",
            isTablet: false,
            state: .running(serial: "emulator-5554")
        )

        let apps = await store.listThirdPartyApps(for: avd)
        XCTAssertEqual(apps.map(\.packageName), ["com.example.alpha", "com.example.zeta"])

        let uninstalled = await store.uninstallApp(packageName: "com.example.alpha", on: avd)
        XCTAssertTrue(uninstalled)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "uninstall", "com.example.alpha"] })
    }

    func testSnapshotLifecycle() async {
        mockRunner.handler = { _, args in
            if args.contains("list") {
                return CLIResult(
                    exitCode: 0,
                    stdout: """
                    List of snapshots:
                    ID        TAG                 SIZE                DATE
                    1         clean_boot          256M                2026-12-10 10:00:00
                    OK
                    """,
                    stderr: ""
                )
            }
            return CLIResult(exitCode: 0, stdout: "OK", stderr: "")
        }

        let avd = AVDDevice(
            name: "pixel_test",
            profileName: "Medium Phone",
            apiDisplay: "API 35",
            arch: "arm64-v8a",
            isTablet: false,
            state: .running(serial: "emulator-5554")
        )

        let snaps = await store.listSnapshots(for: avd)
        XCTAssertEqual(snaps.count, 1)
        XCTAssertEqual(snaps.first?.tag, "clean_boot")
        XCTAssertEqual(snaps.first?.sizeText, "256M")

        let saved = await store.saveSnapshot(tag: "my snap", on: avd)
        XCTAssertTrue(saved)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments.contains("my_snap") })

        let loaded = await store.loadSnapshot(tag: "clean_boot", on: avd)
        XCTAssertTrue(loaded)

        let deleted = await store.deleteSnapshot(tag: "clean_boot", on: avd)
        XCTAssertTrue(deleted)
    }

    func testMockLocationAndDeepLink() async {
        let avd = AVDDevice(
            name: "pixel_test",
            profileName: "Medium Phone",
            apiDisplay: "API 35",
            arch: "arm64-v8a",
            isTablet: false,
            state: .running(serial: "emulator-5554")
        )

        await store.setMockLocation(latitude: 39.9042, longitude: 116.4074, on: avd)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "emu", "geo", "fix", "116.407400", "39.904200"]
        })

        await store.openDeepLink("myapp://home", on: avd)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", "myapp://home"]
        })
    }

    func testCheckHVFSupportAndRestartADB() async {
        mockRunner.handler = { exe, args in
            if exe == "/usr/sbin/sysctl", args == ["-n", "kern.hv_support"] {
                return CLIResult(exitCode: 0, stdout: "1\n", stderr: "")
            }
            return CLIResult(exitCode: 0, stdout: "", stderr: "")
        }

        let hvf = await store.checkHVFSupport()
        XCTAssertTrue(hvf)

        await store.restartADBServer()
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["kill-server"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["start-server"] })
    }

    func testWirelessADBAndDynamicProxy() async {
        let paired = await store.pairWirelessDevice(hostPort: "192.168.1.20:37123", pairingCode: "123456")
        XCTAssertTrue(paired)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["pair", "192.168.1.20:37123", "123456"] })

        let connected = await store.connectWirelessDevice(hostPort: "192.168.1.20:5555")
        XCTAssertTrue(connected)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["connect", "192.168.1.20:5555"] })

        let target = ADBTarget(serial: "192.168.1.20:5555", displayName: "Pixel 8 Pro", isEmulator: false)
        await store.setDynamicHTTPProxy("127.0.0.1:8888", on: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "192.168.1.20:5555", "shell", "settings", "put", "global", "http_proxy", "127.0.0.1:8888"]
        })

        await store.clearDynamicHTTPProxy(on: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "192.168.1.20:5555", "shell", "settings", "put", "global", "http_proxy", ":0"]
        })
    }
}
