import XCTest
import Observation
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

    func testHostJDKInspectionDoesNotBlockMainActor() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DroidBoxTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let javaHome = root.appendingPathComponent("jdk/Contents/Home", isDirectory: true)
        let javaBin = javaHome.appendingPathComponent("bin/java")
        try FileManager.default.createDirectory(at: javaBin.deletingLastPathComponent(), withIntermediateDirectories: true)

        let startedMarker = root.appendingPathComponent("java-started")
        let finishedMarker = root.appendingPathComponent("java-finished")
        let script = """
        #!/bin/sh
        touch "\(startedMarker.path)"
        sleep 1
        touch "\(finishedMarker.path)"
        echo 'openjdk version "17.0.1"' >&2
        """
        try script.write(to: javaBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: javaBin.path)

        let manager = EnvironmentManager(
            appSupportRoot: root.appendingPathComponent("app-support", isDirectory: true),
            hostJDKCandidates: [javaHome]
        )
        let inspection = await MainActor.run {
            Task { await manager.inspectStatus(for: .standardExisting) }
        }
        let mainActorProbe = Task { @MainActor in
            for _ in 0..<200 {
                if FileManager.default.fileExists(atPath: startedMarker.path) {
                    return manager.javaHomeURL(for: .standardExisting) == nil
                        && !FileManager.default.fileExists(atPath: finishedMarker.path)
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }

        let actorStayedResponsive = await mainActorProbe.value
        XCTAssertTrue(actorStayedResponsive)
        let status = await inspection.value
        XCTAssertTrue(status.hasJava)
        XCTAssertEqual(status.javaMajorVersion, 17)
        XCTAssertEqual(manager.javaHomeURL(for: .standardExisting), javaHome)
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

        let revOut = """
        UsbFfs tcp:8081 tcp:8081
        localabstract:chrome_devtools_remote tcp:9222 tcp:9222
        """
        let ports = DroidBoxStore.parseReversePorts(from: revOut)
        XCTAssertEqual(ports, [8081, 9222])
    }

    func testIsNewerVersion() {
        XCTAssertTrue(DroidBoxStore.isNewerVersion("v1.0.1", than: "1.0.0"))
        XCTAssertTrue(DroidBoxStore.isNewerVersion("1.2.0", than: "1.1.9"))
        XCTAssertTrue(DroidBoxStore.isNewerVersion("2.0", than: "1.9.9"))
        XCTAssertFalse(DroidBoxStore.isNewerVersion("1.0.0", than: "1.0.0"))
        XCTAssertFalse(DroidBoxStore.isNewerVersion("v0.9.9", than: "1.0.0"))
    }

    func testParseForegroundActivityAndAPKPath() {
        let dumpsys = """
        WINDOW MANAGER DISPLAY CONTENTS (dumpsys window displays)
          Display: mDisplayId=0
          mCurrentFocus=Window{a1b2c3d u0 com.example.app/com.example.app.MainActivity}
        """
        XCTAssertEqual(
            DroidBoxStore.parseForegroundActivity(from: dumpsys),
            "com.example.app/com.example.app.MainActivity"
        )

        let pmPath = "package:/data/app/~~abc/com.example.app-xyz/base.apk\npackage:/data/app/~~abc/split_config.arm64_v8a.apk\n"
        XCTAssertEqual(
            DroidBoxStore.parseAPKPath(from: pmPath),
            "/data/app/~~abc/com.example.app-xyz/base.apk"
        )
    }

    func testDebugScenePresetCodableRoundTrip() throws {
        let preset = DebugScenePreset(
            name: "弱网夜间",
            darkMode: true,
            fontScale: 1.15,
            networkSpeed: "edge",
            batteryLevel: 15,
            isCharging: false,
            httpProxy: "127.0.0.1:8888",
            mockLatitude: "31.2304",
            mockLongitude: "121.4737"
        )
        let data = try JSONEncoder().encode([preset])
        let decoded = try JSONDecoder().decode([DebugScenePreset].self, from: data)
        XCTAssertEqual(decoded, [preset])
    }

    func testParseIncomingURL() {
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://start?avd=pixel_35&option=cold")!),
            .start(avdName: "pixel_35", option: .coldBoot)
        )
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://start?avd=pixel_35&option=scrcpy")!),
            .start(avdName: "pixel_35", option: .scrcpy)
        )
        let scrcpyArgs = DroidBoxStore.emulatorLaunchArguments(for: "pixel_35", option: .scrcpy, launchConfig: AVDLaunchConfig())
        XCTAssertTrue(scrcpyArgs.contains("-no-window"))
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://stop?avd=pixel_35")!),
            .stop(avdName: "pixel_35")
        )
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://install?path=/tmp/app.apk&avd=pixel_35")!),
            .install(path: "/tmp/app.apk", avdName: "pixel_35")
        )
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://connect?host=192.168.1.20:5555")!),
            .connect(hostPort: "192.168.1.20:5555")
        )
        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://refresh")!),
            .refresh
        )
        XCTAssertNil(DroidBoxStore.parseIncomingURL(URL(string: "https://example.com")!))
        XCTAssertNil(DroidBoxStore.parseIncomingURL(URL(string: "droidbox://start")!))
    }

    func testParseRealSnapshotOutputWithDashDashID() {
        let realOutput = """
        List of snapshots present on all disks:
        ID        TAG                 VM SIZE                DATE       VM CLOCK
        --        e2e_snap                68M 2026-12-10 23:37:00   00:00:44.848
        OK
        """
        let snaps = DroidBoxStore.parseSnapshots(from: realOutput)
        XCTAssertEqual(snaps.count, 1)
        XCTAssertEqual(snaps[0].tag, "e2e_snap")
        XCTAssertEqual(snaps[0].sizeText, "68M")
    }

    func testParseReleaseTagFromRedirectURL() {
        XCTAssertEqual(
            DroidBoxStore.parseReleaseTag(fromRedirectURL: URL(string: "https://github.com/aressunshine/DroidBox/releases/tag/v1.0.1")!),
            "v1.0.1"
        )
        XCTAssertNil(
            DroidBoxStore.parseReleaseTag(fromRedirectURL: URL(string: "https://github.com/aressunshine/DroidBox/releases")!)
        )
    }

    func testAPKFailureAndPermissionAndPerfParsers() {
        XCTAssertEqual(
            DroidBoxStore.classifyAPKInstallFailure("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]"),
            .downgrade
        )
        XCTAssertEqual(
            DroidBoxStore.classifyAPKInstallFailure("Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Package com.example.demo signatures do not match]"),
            .signatureMismatch
        )
        XCTAssertEqual(
            DroidBoxStore.extractPackageNameFromInstallError("Package com.example.demo signatures do not match"),
            "com.example.demo"
        )

        let dumpsysPkg = """
        runtime permissions:
          android.permission.CAMERA: granted=true, flags=[ USER_SET ]
          android.permission.READ_CONTACTS: granted=false
        """
        let perms = DroidBoxStore.parseRuntimePermissions(from: dumpsysPkg)
        XCTAssertEqual(perms.count, 2)
        XCTAssertEqual(perms[0].name, "android.permission.CAMERA")
        XCTAssertTrue(perms[0].isGranted)
        XCTAssertEqual(perms[1].name, "android.permission.READ_CONTACTS")
        XCTAssertFalse(perms[1].isGranted)

        let mem = DroidBoxStore.parseMemoryMB(from: "TOTAL PSS:   102400   TOTAL RSS: 120000")
        XCTAssertEqual(mem, 100.0, accuracy: 0.1)

        let frames = DroidBoxStore.parseJankyFrames(from: "Total frames rendered: 1200\nJanky frames: 24 (2.00%)")
        XCTAssertEqual(frames.total, 1200)
        XCTAssertEqual(frames.janky, 24)

        let cpu = DroidBoxStore.parseCPUPercent(from: "1234 u0_a100 10 0 1.2G 80M 40M S 12.5 1.0 0:05.10 com.example.demo", packageName: "com.example.demo")
        XCTAssertEqual(cpu, 12.5, accuracy: 0.1)

        XCTAssertEqual(DroidBoxStore.translateToastToEnglish("ADB 服务已重启"), "ADB server restarted")
        XCTAssertEqual(DroidBoxStore.translateToastToEnglish("已安装 Android 15"), "Installed Android 15")
    }

    func testDroidBoxBundleCodableRoundTrip() throws {
        let tpl = AVDTemplate(
            name: "qa_pixel_35",
            profileId: "medium_phone",
            systemImagePath: "system-images/android-35/google_apis/arm64-v8a",
            hardwareConfig: AVDHardwareConfig(ramMB: 4096, vmHeapMB: 512, gpuMode: "host"),
            launchConfig: AVDLaunchConfig(httpProxy: "127.0.0.1:8888", noAudio: true)
        )
        let preset = DebugScenePreset(name: "QA 抓包预设", darkMode: true, httpProxy: "127.0.0.1:8888")
        let bundle = DroidBoxBundle(
            bundleName: "QA Team",
            exportedAt: Date(timeIntervalSince1970: 1_700_000_000),
            avds: [tpl],
            scenePresets: [preset]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bundle)
        let decoded = try DroidBoxStore.decodeDroidBoxBundle(from: data)
        XCTAssertEqual(decoded, bundle)
    }

    func testAutomationWorkflowCodableAndURLParse() throws {
        let wf = AutomationWorkflow(
            name: "QA_Flow",
            steps: [
                AutomationWorkflowStep(kind: .clearData, value: "com.example.demo"),
                AutomationWorkflowStep(kind: .setDarkMode, value: "true"),
                AutomationWorkflowStep(kind: .openDeepLink, value: "myapp://home")
            ]
        )
        let data = try JSONEncoder().encode([wf])
        let decoded = try JSONDecoder().decode([AutomationWorkflow].self, from: data)
        XCTAssertEqual(decoded, [wf])

        XCTAssertEqual(
            DroidBoxStore.parseIncomingURL(URL(string: "droidbox://workflow?name=QA_Flow&avd=pixel_35")!),
            .workflow(name: "QA_Flow", avdName: "pixel_35")
        )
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

    private func recordAndGetHandler(
        executablePath: String,
        arguments: [String]
    ) -> (@Sendable (String, [String]) -> CLIResult)? {
        lock.withLock {
            calls.append(RecordedCall(executablePath: executablePath, arguments: arguments))
            return handler
        }
    }

    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        autoAcceptLicenses: Bool,
        onOutputLine: (@Sendable (String) -> Void)?
    ) async throws -> CLIResult {
        let h = recordAndGetHandler(executablePath: executablePath, arguments: arguments)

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

private final class ObservationChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var changed: Bool {
        lock.withLock { value }
    }

    func markChanged() {
        lock.withLock { value = true }
    }
}

@MainActor
final class DroidBoxStoreMockTests: XCTestCase {
    private var tempSDK: URL!
    private var mockRunner: MockCLIRunner!
    private var store: DroidBoxStore!

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: "droidbox.favoriteAppPackages")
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
        try? await Task.sleep(for: .milliseconds(150))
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

    func testSendTextAndApplyScenePreset() async {
        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel_test", isEmulator: true)
        await store.sendText("hello world", to: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "input", "text", "hello%sworld"]
        })

        let preset = DebugScenePreset(
            name: "测试预设",
            darkMode: true,
            fontScale: 1.15,
            networkSpeed: "lte",
            batteryLevel: 20,
            isCharging: false,
            httpProxy: "127.0.0.1:8888",
            mockLatitude: "39.9042",
            mockLongitude: "116.4074"
        )
        await store.applyScenePreset(preset, on: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "cmd", "uimode", "night", "yes"]
        })
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "emu", "network", "speed", "lte"]
        })
    }

    func testFavoriteToggleAndURLConnect() async {
        XCTAssertFalse(store.isFavoriteAVD("fav_test_avd"))
        store.toggleFavoriteAVD("fav_test_avd")
        XCTAssertTrue(store.isFavoriteAVD("fav_test_avd"))
        store.toggleFavoriteAVD("fav_test_avd")
        XCTAssertFalse(store.isFavoriteAVD("fav_test_avd"))

        await store.handleIncomingURL(URL(string: "droidbox://connect?host=192.168.1.88:5555")!)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["connect", "192.168.1.88:5555"] })
    }

    func testRefreshingAVDAndDeviceSnapshotPublishesOnlyDifferences() async throws {
        let avdName = "poll_test_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())"
        let secondAVDName = "\(avdName)_second"
        let thirdAVDName = "\(avdName)_third"
        let androidURL = tempSDK.appendingPathComponent("cmdline-tools/latest/bin/android")
        try FileManager.default.createDirectory(at: androidURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: androidURL.path,
            contents: Data(),
            attributes: [.posixPermissions: 0o755]
        )

        let physicalDevice = PhysicalDevice(
            serial: "TEST-\(UUID().uuidString)",
            model: "Pixel_8_Pro",
            product: "husky",
            isWireless: false
        )
        let secondPhysicalDevice = PhysicalDevice(
            serial: "192.0.2.\(Int.random(in: 1...254)):5555",
            model: "Pixel_9",
            product: "tokay",
            isWireless: true
        )
        let avd = AVDDevice(
            name: avdName,
            profileName: "Android Device",
            apiDisplay: "Android",
            arch: store.hostArch,
            isTablet: false
        )
        let secondAVD = AVDDevice(
            name: secondAVDName,
            profileName: "Android Device",
            apiDisplay: "Android",
            arch: store.hostArch,
            isTablet: false
        )
        let thirdAVD = AVDDevice(
            name: thirdAVDName,
            profileName: "Android Device",
            apiDisplay: "Android",
            arch: store.hostArch,
            isTablet: false
        )
        store.avds = [avd]
        store.physicalDevices = [physicalDevice]
        store.avdLaunchErrors = [:]

        func setRunnerSnapshot(avdNames: [String], devices: [PhysicalDevice]) {
            mockRunner.handler = { _, args in
                if args.contains("emulator"), args.contains("list") {
                    return CLIResult(exitCode: 0, stdout: avdNames.joined(separator: "\n") + "\n", stderr: "")
                }
                if args == ["devices", "-l"] {
                    let lines = devices.map {
                        "\($0.serial) device product:\($0.product) model:\($0.model) transport_id:1"
                    }
                    return CLIResult(
                        exitCode: 0,
                        stdout: (["List of devices attached"] + lines).joined(separator: "\n") + "\n",
                        stderr: ""
                    )
                }
                return CLIResult(exitCode: 0, stdout: "", stderr: "")
            }
        }
        setRunnerSnapshot(avdNames: [avdName], devices: [physicalDevice])

        func observeRefreshState() -> (avds: ObservationChangeFlag, devices: ObservationChangeFlag, errors: ObservationChangeFlag) {
            let avdChanges = ObservationChangeFlag()
            let deviceChanges = ObservationChangeFlag()
            let errorChanges = ObservationChangeFlag()
            withObservationTracking { _ = store.avds } onChange: { avdChanges.markChanged() }
            withObservationTracking { _ = store.physicalDevices } onChange: { deviceChanges.markChanged() }
            withObservationTracking { _ = store.avdLaunchErrors } onChange: { errorChanges.markChanged() }
            return (avdChanges, deviceChanges, errorChanges)
        }

        let unchangedSnapshot = observeRefreshState()
        await store.refreshAVDs()

        XCTAssertTrue(mockRunner.calls.contains { $0.arguments.contains("emulator") && $0.arguments.contains("list") })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["devices", "-l"] })
        XCTAssertEqual(store.avds, [avd])
        XCTAssertEqual(store.physicalDevices, [physicalDevice])
        XCTAssertFalse(unchangedSnapshot.avds.changed, "An unchanged AVD snapshot should not invalidate observers.")
        XCTAssertFalse(unchangedSnapshot.devices.changed, "An unchanged device snapshot should not invalidate observers.")
        XCTAssertFalse(unchangedSnapshot.errors.changed, "Unchanged launch errors should not invalidate observers.")

        setRunnerSnapshot(avdNames: [avdName, secondAVDName], devices: [physicalDevice, secondPhysicalDevice])
        let combinedChanges = observeRefreshState()
        await store.refreshAVDs()
        XCTAssertEqual(store.avds, [avd, secondAVD])
        XCTAssertEqual(store.physicalDevices, [physicalDevice, secondPhysicalDevice])
        XCTAssertTrue(combinedChanges.avds.changed, "A changed AVD list should be published.")
        XCTAssertTrue(combinedChanges.devices.changed, "A changed physical-device list should be published.")
        XCTAssertFalse(combinedChanges.errors.changed, "Unchanged launch errors should not be published.")

        setRunnerSnapshot(avdNames: [avdName, secondAVDName], devices: [secondPhysicalDevice])
        let physicalOnlyChanges = observeRefreshState()
        await store.refreshAVDs()
        XCTAssertEqual(store.avds, [avd, secondAVD])
        XCTAssertEqual(store.physicalDevices, [secondPhysicalDevice])
        XCTAssertFalse(physicalOnlyChanges.avds.changed, "An unchanged AVD list should not be published.")
        XCTAssertTrue(physicalOnlyChanges.devices.changed, "A changed physical-device list should be published.")

        setRunnerSnapshot(avdNames: [avdName, secondAVDName, thirdAVDName], devices: [secondPhysicalDevice])
        let avdOnlyChanges = observeRefreshState()
        await store.refreshAVDs()
        XCTAssertEqual(store.avds, [avd, secondAVD, thirdAVD])
        XCTAssertEqual(store.physicalDevices, [secondPhysicalDevice])
        XCTAssertTrue(avdOnlyChanges.avds.changed, "A changed AVD list should be published.")
        XCTAssertFalse(avdOnlyChanges.devices.changed, "An unchanged physical-device list should not be published.")

        let stableAfterChanges = observeRefreshState()
        await store.refreshAVDs()
        XCTAssertFalse(stableAfterChanges.avds.changed)
        XCTAssertFalse(stableAfterChanges.devices.changed)
        XCTAssertFalse(stableAfterChanges.errors.changed)
    }

    func testAppAppearancePersistence() {
        store.setAppAppearance(.dark)
        XCTAssertEqual(store.appAppearance, .dark)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "droidbox.appAppearance"), "dark")

        store.setAppAppearance(.light)
        XCTAssertEqual(store.appAppearance, .light)

        store.setAppAppearance(.system)
        XCTAssertEqual(store.appAppearance, .system)
    }

    func testBugreportRebootAndBatchInstallWithPhysicalDevice() async {
        store.avds = [
            AVDDevice(
                name: "pixel_test",
                profileName: "Medium Phone",
                apiDisplay: "API 35",
                arch: "arm64-v8a",
                isTablet: false,
                state: .running(serial: "emulator-5554")
            )
        ]
        let physicalDevice = PhysicalDevice(serial: "R5CT12345AB", model: "SM_S9180", product: "dm3q", isWireless: false)
        store.physicalDevices = [physicalDevice]

        let apkURL = URL(fileURLWithPath: "/tmp/sample.apk")
        await store.batchInstallAPKToConnectedDevices(url: apkURL)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "install", "-r", "/tmp/sample.apk"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R5CT12345AB", "install", "-r", "/tmp/sample.apk"] })

        let physicalTarget = physicalDevice.adbTarget
        await store.exportBugreport(for: physicalTarget)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments.count >= 4 && $0.arguments[0] == "-s" && $0.arguments[1] == "R5CT12345AB" && $0.arguments[2] == "bugreport"
        })

        await store.rebootDevice(physicalTarget, mode: "bootloader")
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "R5CT12345AB", "reboot", "bootloader"]
        })
    }

    func testAppLanguageAndLocalization() {
        store.setAppLanguage(.en)
        XCTAssertEqual(store.appLanguage, .en)
        XCTAssertEqual(L10n.pick("模拟器", "Emulators", language: store.appLanguage), "Emulators")

        store.setAppLanguage(.zhHans)
        XCTAssertEqual(store.appLanguage, .zhHans)
        XCTAssertEqual(L10n.pick("模拟器", "Emulators", language: store.appLanguage), "模拟器")

        store.setAppLanguage(.system)
        XCTAssertEqual(store.appLanguage, .system)
    }

    func testPermissionsAndPerfMonitorStoreFlows() async {
        mockRunner.handler = { _, args in
            if args.contains("meminfo") {
                return CLIResult(exitCode: 0, stdout: "TOTAL PSS:   51200   TOTAL RSS: 60000", stderr: "")
            }
            if args.contains("gfxinfo") {
                return CLIResult(exitCode: 0, stdout: "Total frames rendered: 500\nJanky frames: 10 (2.00%)", stderr: "")
            }
            if args.contains("top") {
                return CLIResult(exitCode: 0, stdout: "100 u0_a1 10 0 1G 50M 20M R 8.5 0.5 0:01 com.example.demo", stderr: "")
            }
            if args.contains("package") {
                return CLIResult(exitCode: 0, stdout: "runtime permissions:\n  android.permission.CAMERA: granted=false\n", stderr: "")
            }
            return CLIResult(exitCode: 0, stdout: "Success", stderr: "")
        }

        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel_test", isEmulator: true)
        let perms = await store.listAppPermissions(packageName: "com.example.demo", on: target)
        XCTAssertEqual(perms.count, 1)
        XCTAssertFalse(perms[0].isGranted)

        let granted = await store.setAppPermission("android.permission.CAMERA", granted: true, packageName: "com.example.demo", on: target)
        XCTAssertTrue(granted)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "pm", "grant", "com.example.demo", "android.permission.CAMERA"]
        })

        let perf = await store.fetchPerformanceSnapshot(for: "com.example.demo", on: target)
        XCTAssertEqual(perf.memoryMB, 50.0, accuracy: 0.1)
        XCTAssertEqual(perf.totalFrames, 500)
        XCTAssertEqual(perf.jankyFrames, 10)
        XCTAssertEqual(perf.cpuPercent, 8.5, accuracy: 0.1)
    }

    func testExportAndImportDroidBoxBundle() async throws {
        let bundleFile = tempSDK.appendingPathComponent("team.droidbox")
        store.saveScenePresets([DebugScenePreset(name: "ExistingPreset", darkMode: false)])
        store.exportDroidBoxBundle(to: bundleFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleFile.path))

        let incoming = DroidBoxBundle(
            bundleName: "ImportedTeam",
            avds: [
                AVDTemplate(
                    name: "bundle_test_avd",
                    profileId: "medium_phone",
                    systemImagePath: "system-images/android-35/google_apis/arm64-v8a",
                    hardwareConfig: AVDHardwareConfig(ramMB: 4096),
                    launchConfig: AVDLaunchConfig(httpProxy: "127.0.0.1:9090", noAudio: true)
                )
            ],
            scenePresets: [DebugScenePreset(name: "TeamPreset", darkMode: true, httpProxy: "127.0.0.1:9090")]
        )

        await store.importDroidBoxBundle(incoming)
        let presets = store.loadScenePresets()
        XCTAssertTrue(presets.contains { $0.name == "ExistingPreset" })
        XCTAssertTrue(presets.contains { $0.name == "TeamPreset" && $0.darkMode })

        let launch = store.loadLaunchConfig(for: "bundle_test_avd")
        XCTAssertEqual(launch.httpProxy, "127.0.0.1:9090")
        XCTAssertTrue(launch.noAudio)
    }

    func testResetAndRelaunchAndCertAndBatchDarkMode() async {
        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel_test", isEmulator: true)
        await store.clearAndRestartApp(packageName: "com.example.demo", on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "am", "force-stop", "com.example.demo"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "pm", "clear", "com.example.demo"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "monkey", "-p", "com.example.demo", "-c", "android.intent.category.LAUNCHER", "1"] })

        await store.installProxyCertificate(url: URL(fileURLWithPath: "/tmp/charles.pem"), on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "push", "/tmp/charles.pem", "/sdcard/Download/charles.pem"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "am", "start", "-a", "android.settings.SECURITY_SETTINGS"] })

        store.physicalDevices = [PhysicalDevice(serial: "R5CT12345AB", model: "Pixel", product: "p", isWireless: false)]
        await store.batchSetDarkMode(true)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R5CT12345AB", "shell", "cmd", "uimode", "night", "yes"] })
    }

    func testRemoteBarAndDiagnosticReport() async {
        mockRunner.handler = { _, args in
            if args.contains("user_rotation") && args.contains("get") {
                return CLIResult(exitCode: 0, stdout: "1\n", stderr: "")
            }
            return CLIResult(exitCode: 0, stdout: "", stderr: "")
        }

        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel_test", isEmulator: true)
        await store.sendKeyEvent("4", on: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "input", "keyevent", "4"]
        })

        await store.rotateScreen(on: target)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.arguments == ["-s", "emulator-5554", "shell", "settings", "put", "system", "user_rotation", "2"]
        })

        let report = store.generateDiagnosticReport(hvfSupported: true)
        XCTAssertTrue(report.contains("DroidBox Diagnostic Report"))
        XCTAssertTrue(report.contains("Available"))
        XCTAssertFalse(report.contains(FileManager.default.homeDirectoryForCurrentUser.path))
    }

    func testOutputDirAppFavoritesAndRunWorkflow() async {
        let customOut = tempSDK.appendingPathComponent("Captures", isDirectory: true)
        store.setOutputDirectoryPath(customOut.path)
        XCTAssertEqual(store.outputDirectoryURL().path, customOut.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: customOut.path))

        let avd = AVDDevice(
            name: "pixel_test",
            profileName: "Medium Phone",
            apiDisplay: "API 35",
            arch: "arm64-v8a",
            isTablet: false,
            state: .running(serial: "emulator-5554")
        )
        await store.takeScreenshot(of: avd)
        XCTAssertTrue(mockRunner.calls.contains {
            $0.executablePath == "/bin/zsh" &&
            ($0.arguments.last?.contains(customOut.path) ?? false)
        })

        XCTAssertFalse(store.isFavoriteApp("com.example.demo"))
        store.toggleFavoriteApp("com.example.demo")
        XCTAssertTrue(store.isFavoriteApp("com.example.demo"))

        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel_test", isEmulator: true)
        let wf = AutomationWorkflow(
            name: "Regression",
            steps: [
                AutomationWorkflowStep(kind: .clearData, value: "com.example.demo"),
                AutomationWorkflowStep(kind: .setDarkMode, value: "true"),
                AutomationWorkflowStep(kind: .setProxy, value: "127.0.0.1:8888"),
                AutomationWorkflowStep(kind: .openDeepLink, value: "myapp://test")
            ]
        )
        await store.runAutomationWorkflow(wf, on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "pm", "clear", "com.example.demo"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "cmd", "uimode", "night", "yes"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "settings", "put", "global", "http_proxy", "127.0.0.1:8888"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "am", "start", "-a", "android.intent.action.VIEW", "-d", "myapp://test"] })
    }

    func testLogcatEntryParsingAndPerfSnapshotJankPercent() {
        let crash = LogcatEntry.parse("12-15 22:17:51.123 E/AndroidRuntime( 4321): FATAL EXCEPTION: main")
        XCTAssertEqual(crash.timestamp, "12-15 22:17:51.123")
        XCTAssertEqual(crash.levelChar, "E")
        XCTAssertEqual(crash.tag, "AndroidRuntime")
        XCTAssertEqual(crash.pid, "4321")
        XCTAssertEqual(crash.message, "FATAL EXCEPTION: main")
        XCTAssertTrue(crash.isErrorOrFatal)
        XCTAssertTrue(crash.isCrashHighlight)

        let plain = LogcatEntry.parse("--------- beginning of main")
        XCTAssertEqual(plain.levelChar, "")
        XCTAssertEqual(plain.message, "--------- beginning of main")
        XCTAssertFalse(plain.isCrashHighlight)

        let snap = AppPerformanceSnapshot(memoryMB: 120, cpuPercent: 18.5, totalFrames: 200, jankyFrames: 10)
        XCTAssertEqual(snap.jankPercent, 5.0, accuracy: 0.001)

        let emptySnap = AppPerformanceSnapshot(memoryMB: 50, cpuPercent: 1.0, totalFrames: 0, jankyFrames: 0)
        XCTAssertEqual(emptySnap.jankPercent, 0.0, accuracy: 0.001)
    }

    func testParseScrcpyReleaseAssetURL() throws {
        let json = """
        {
          "assets": [
            { "name": "scrcpy-win64-v3.1.zip", "browser_download_url": "https://example.com/win64.zip" },
            { "name": "scrcpy-macos-aarch64-v3.1.tar.gz", "browser_download_url": "https://example.com/macos-arm64.tar.gz" },
            { "name": "scrcpy-macos-x86_64-v3.1.tar.gz", "browser_download_url": "https://example.com/macos-x86_64.tar.gz" }
          ]
        }
        """.data(using: .utf8)!

        let armURL = EnvironmentManager.parseScrcpyReleaseAssetURL(from: json, isArm64: true)
        XCTAssertEqual(armURL?.absoluteString, "https://example.com/macos-arm64.tar.gz")

        let redirectURL = URL(string: "https://github.com/Genymobile/scrcpy/releases/tag/v3.2")!
        XCTAssertEqual(
            EnvironmentManager.parseScrcpyAssetURL(fromRedirectURL: redirectURL, isArm64: true)?.absoluteString,
            "https://github.com/Genymobile/scrcpy/releases/download/v3.2/scrcpy-macos-aarch64-v3.2.tar.gz"
        )
        XCTAssertEqual(
            EnvironmentManager.parseScrcpyAssetURL(fromRedirectURL: redirectURL, isArm64: false)?.absoluteString,
            "https://github.com/Genymobile/scrcpy/releases/download/v3.2/scrcpy-macos-x86_64-v3.2.tar.gz"
        )

        let x86URL = EnvironmentManager.parseScrcpyReleaseAssetURL(from: json, isArm64: false)
        XCTAssertEqual(x86URL?.absoluteString, "https://example.com/macos-x86_64.tar.gz")
    }

    func testParseUIHierarchyXML() {
        let xml = """
        <?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
        <hierarchy rotation="0">
          <node index="0" text="" resource-id="" class="android.widget.FrameLayout" package="com.example.app" content-desc="" clickable="false" enabled="true" focused="false" bounds="[0,0][1080,2400]">
            <node index="0" text="Sign In" resource-id="com.example.app:id/btn_login" class="android.widget.Button" package="com.example.app" content-desc="Login Button" clickable="true" enabled="true" focused="false" bounds="[100,500][980,640]" />
          </node>
        </hierarchy>
        """
        let nodes = UIHierarchyNode.parseUIHierarchy(from: xml)
        XCTAssertEqual(nodes.count, 2)
        XCTAssertEqual(nodes[0].depth, 0)
        XCTAssertEqual(nodes[0].bounds, CGRect(x: 0, y: 0, width: 1080, height: 2400))

        XCTAssertEqual(nodes[1].depth, 1)
        XCTAssertEqual(nodes[1].text, "Sign In")
        XCTAssertEqual(nodes[1].resourceId, "com.example.app:id/btn_login")
        XCTAssertEqual(nodes[1].shortClassName, "Button")
        XCTAssertEqual(nodes[1].contentDesc, "Login Button")
        XCTAssertTrue(nodes[1].isClickable)
        XCTAssertEqual(nodes[1].bounds, CGRect(x: 100, y: 500, width: 880, height: 140))
        XCTAssertEqual(nodes[1].centerPoint, CGPoint(x: 540, y: 570))
    }

    func testExpandedWorkflowStepsAndBundleSanitization() async {
        let cleanDeepLink = DroidBoxStore.sanitizeDeepLink("myapp://login?token=secret123&page=home&api_key=abc")
        XCTAssertTrue(cleanDeepLink.contains("page=home"))
        XCTAssertTrue(cleanDeepLink.contains("token=%3CREDACTED%3E") || cleanDeepLink.contains("token=<REDACTED>"))
        XCTAssertFalse(cleanDeepLink.contains("secret123"))
        XCTAssertFalse(cleanDeepLink.contains("abc"))

        store.saveScenePresets([
            DebugScenePreset(name: "Corp", darkMode: true, httpProxy: "10.0.0.2:8888")
        ])
        store.saveAutomationWorkflows([
            AutomationWorkflow(name: "SanitizedWF", steps: [
                AutomationWorkflowStep(kind: .setProxy, value: "10.0.0.2:8888"),
                AutomationWorkflowStep(kind: .openDeepLink, value: "myapp://open?token=secret999&tab=2")
            ])
        ])

        let sanitizedBundle = store.buildDroidBoxBundle(name: "Team", sanitized: true)
        XCTAssertEqual(sanitizedBundle.schemaVersion, 2)
        XCTAssertEqual(sanitizedBundle.scenePresets.first?.httpProxy, "")
        XCTAssertEqual(sanitizedBundle.workflows?.first?.steps.first?.value, "")
        XCTAssertFalse(sanitizedBundle.workflows?.first?.steps.last?.value.contains("secret999") ?? true)

        let target = ADBTarget(serial: "emulator-5554", displayName: "pixel", isEmulator: true)
        let wf = AutomationWorkflow(name: "Extended", steps: [
            AutomationWorkflowStep(kind: .waitSeconds, value: "0.1"),
            AutomationWorkflowStep(kind: .shellCommand, value: "input keyevent 4"),
            AutomationWorkflowStep(kind: .grantPermission, value: "com.example.app android.permission.CAMERA"),
            AutomationWorkflowStep(kind: .tapCoordinates, value: "540,1200"),
            AutomationWorkflowStep(kind: .inputText, value: "hello")
        ])
        await store.runAutomationWorkflow(wf, on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "input keyevent 4"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "pm", "grant", "com.example.app", "android.permission.CAMERA"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "emulator-5554", "shell", "input", "tap", "540", "1200"] })
    }

    func testTrafficCaptureTunnelAndProxyPortParsing() async {
        XCTAssertEqual(DroidBoxStore.parseProxyPort(from: "127.0.0.1:8888"), 8888)
        XCTAssertEqual(DroidBoxStore.parseProxyPort(from: "9090"), 9090)
        XCTAssertNil(DroidBoxStore.parseProxyPort(from: "bad:port"))

        let target = ADBTarget(serial: "R58M123", displayName: "Pixel", isEmulator: false)
        await store.enableTrafficCaptureTunnel(hostPort: "127.0.0.1:9090", on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R58M123", "reverse", "tcp:9090", "tcp:9090"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R58M123", "shell", "settings", "put", "global", "http_proxy", "127.0.0.1:9090"] })

        await store.disableTrafficCaptureTunnel(hostPort: "127.0.0.1:9090", on: target)
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R58M123", "reverse", "--remove", "tcp:9090"] })
        XCTAssertTrue(mockRunner.calls.contains { $0.arguments == ["-s", "R58M123", "shell", "settings", "delete", "global", "http_proxy"] })
    }

    func testDiskCleanupScanDetectsUnusedImageAndCache() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("droidbox-cleanup-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let envMgr = EnvironmentManager(appSupportRoot: root)
        try envMgr.ensureBaseDirectories(for: .isolated)

        // Create two system images: android-35 (referenced) and android-34 (unused)
        let usedImgDir = envMgr.isolatedSDKURL.appendingPathComponent("system-images/android-35/google_apis/arm64-v8a", isDirectory: true)
        let unusedImgDir = envMgr.isolatedSDKURL.appendingPathComponent("system-images/android-34/aosp_atd/arm64-v8a", isDirectory: true)
        try fm.createDirectory(at: usedImgDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: unusedImgDir, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 1024).write(to: usedImgDir.appendingPathComponent("system.img"))
        try Data(repeating: 0xBB, count: 2048).write(to: unusedImgDir.appendingPathComponent("system.img"))

        // Create AVD referencing android-35 + cache.img + custom snapshot
        let avdDir = envMgr.isolatedAVDURL.appendingPathComponent("pixel.avd", isDirectory: true)
        let snapDir = avdDir.appendingPathComponent("snapshots/snap_1", isDirectory: true)
        try fm.createDirectory(at: snapDir, withIntermediateDirectories: true)
        try "image.sysdir.1=system-images/android-35/google_apis/arm64-v8a/\n".write(
            to: avdDir.appendingPathComponent("config.ini"),
            atomically: true,
            encoding: .utf8
        )
        try Data(repeating: 0xCC, count: 512).write(to: avdDir.appendingPathComponent("cache.img"))
        try Data(repeating: 0xDD, count: 256).write(to: snapDir.appendingPathComponent("ram.bin"))

        let candidates = await envMgr.scanDiskCleanupCandidates(for: .isolated, runningAVDNames: [])
        XCTAssertTrue(candidates.contains { $0.kind == .unusedSystemImage && $0.path.hasSuffix("system-images/android-34/aosp_atd/arm64-v8a") && $0.sizeBytes == 2048 })
        XCTAssertFalse(candidates.contains { $0.path.hasSuffix("system-images/android-35/google_apis/arm64-v8a") })
        XCTAssertTrue(candidates.contains { $0.kind == .avdCacheAndTemp && $0.sizeBytes == 512 })
        XCTAssertTrue(candidates.contains { $0.kind == .avdSnapshots && $0.isSelected == false && $0.sizeBytes == 256 })
    }

    func testDownloadAccelerationURLRewriteAndProxyParsing() {
        let p1 = EnvironmentManager.parseProxyHostPort("http://127.0.0.1:7890")
        XCTAssertEqual(p1?.host, "127.0.0.1")
        XCTAssertEqual(p1?.port, 7890)

        let p2 = EnvironmentManager.parseProxyHostPort("127.0.0.1:8888")
        XCTAssertEqual(p2?.host, "127.0.0.1")
        XCTAssertEqual(p2?.port, 8888)
        XCTAssertNil(EnvironmentManager.parseProxyHostPort("invalid"))

        let tunaConfig = DownloadNetworkConfig(
            mirrorPreset: .tuna,
            proxyURL: "http://127.0.0.1:7890",
            githubMirrorPrefix: "https://ghfast.top"
        )
        let googleURL = URL(string: "https://dl.google.com/android/repository/commandlinetools-mac-123_latest.zip")!
        XCTAssertEqual(
            EnvironmentManager.rewriteDownloadURL(googleURL, config: tunaConfig).absoluteString,
            "https://mirrors.tuna.tsinghua.edu.cn/android/repository/commandlinetools-mac-123_latest.zip"
        )

        let ghURL = URL(string: "https://github.com/Genymobile/scrcpy/releases/download/v3.1/scrcpy-macos-aarch64-v3.1.tar.gz")!
        XCTAssertEqual(
            EnvironmentManager.rewriteDownloadURL(ghURL, config: tunaConfig).absoluteString,
            "https://ghfast.top/https://github.com/Genymobile/scrcpy/releases/download/v3.1/scrcpy-macos-aarch64-v3.1.tar.gz"
        )

        let envMgr = EnvironmentManager()
        envMgr.downloadConfig = tunaConfig
        XCTAssertEqual(envMgr.sdkManagerProxyArguments(), ["--proxy=http", "--proxy_host=127.0.0.1", "--proxy_port=7890"])
    }

    func testAIDiagnosticsRequestAndResponseParsing() throws {
        let req = AIDiagnosticsService.buildChatRequest(
            endpoint: "https://api.deepseek.com/v1/chat/completions",
            model: "deepseek-chat",
            apiKey: "sk-test-123",
            prompt: "FATAL EXCEPTION: NullPointerException"
        )
        XCTAssertNotNil(req)
        XCTAssertEqual(req?.httpMethod, "POST")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test-123")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let respJSON = """
        {
          "choices": [
            {
              "message": {
                "role": "assistant",
                "content": "1. Root Cause: NullPointerException in MainActivity."
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let parsed = AIDiagnosticsService.parseChatResponse(data: respJSON)
        XCTAssertEqual(parsed, "1. Root Cause: NullPointerException in MainActivity.")

        let workflowJSON = """
        ```json
        {
          "name": "Dark Mode Check",
          "steps": [
            { "kind": "setDarkMode", "value": "true" },
            { "kind": "waitSeconds", "value": "2" },
            { "kind": "takeScreenshot", "value": "" }
          ]
        }
        ```
        """
        let wf = AIDiagnosticsService.parseWorkflowResponse(content: workflowJSON)
        XCTAssertEqual(wf?.name, "Dark Mode Check")
        XCTAssertEqual(wf?.steps.count, 3)
        XCTAssertEqual(wf?.steps[0].kind, .setDarkMode)
        XCTAssertEqual(wf?.steps[1].value, "2")
        XCTAssertEqual(wf?.steps[2].kind, .takeScreenshot)
    }

    func testRunDeviceMatrixConcurrentExecution() async {
        let mock = MockCLIRunner()
        let store = DroidBoxStore(runner: mock, startPolling: false)
        let targets = [
            ADBTarget(serial: "emulator-5554", displayName: "Pixel_8", isEmulator: true),
            ADBTarget(serial: "emulator-5556", displayName: "Pixel_Fold", isEmulator: true)
        ]
        let workflow = AutomationWorkflow(
            name: "Smoke",
            steps: [AutomationWorkflowStep(kind: .setDarkMode, value: "true")]
        )

        await store.runDeviceMatrix(
            targets: targets,
            apkURL: nil,
            workflow: workflow,
            packageName: "com.example.app",
            captureScreenshot: false
        )

        XCTAssertFalse(store.isRunningMatrix)
        XCTAssertEqual(store.matrixResults.count, 2)
        for item in store.matrixResults {
            XCTAssertEqual(item.status, .completed)
            XCTAssertEqual(item.workflowSucceeded, true)
            XCTAssertNotNil(item.performance)
            XCTAssertNotNil(item.durationSeconds)
        }

        store.clearMatrixResults()
        XCTAssertTrue(store.matrixResults.isEmpty)
    }

    func testFramedScreenshotComposerAndMatrixReportRender() throws {
        // Create a tiny 100x200 PNG in temp dir
        let rawURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-raw-\(UUID().uuidString).png")
        let framedURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-framed-\(UUID().uuidString).png")
        defer {
            try? FileManager.default.removeItem(at: rawURL)
            try? FileManager.default.removeItem(at: framedURL)
        }

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 100,
            pixelsHigh: 200,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        let pngData = rep.representation(using: .png, properties: [:])!
        try pngData.write(to: rawURL)

        let meta = ScreenshotComposer.Metadata(
            deviceName: "Pixel_8",
            serial: "emulator-5554",
            resolution: "1080x2400",
            androidVersion: "15",
            foregroundActivity: "com.example/.MainActivity"
        )
        let ok = ScreenshotComposer.composeFramedScreenshot(rawImageURL: rawURL, outputURL: framedURL, metadata: meta)
        XCTAssertTrue(ok)
        XCTAssertTrue(FileManager.default.fileExists(atPath: framedURL.path))

        var item = MatrixDeviceResult(target: ADBTarget(serial: "emulator-5554", displayName: "Pixel_8", isEmulator: true))
        item.status = .completed
        item.durationSeconds = 3.2
        item.performance = AppPerformanceSnapshot(memoryMB: 120.5, cpuPercent: 14.2, totalFrames: 100, jankyFrames: 2)
        let md = DroidBoxStore.renderMatrixMarkdownReport(results: [item])
        XCTAssertTrue(md.contains("Pixel_8"))
        XCTAssertTrue(md.contains("120.5"))
        let html = DroidBoxStore.renderMatrixHTMLReport(results: [item])
        XCTAssertTrue(html.contains("DroidBox 多设备并发矩阵测试报告"))
        XCTAssertTrue(html.contains("120.5 MB"))

        XCTAssertEqual(DroidBoxStore.foldableStateADBArguments(stateCode: 2), ["shell", "cmd", "device_state", "state", "2"])
        XCTAssertEqual(DroidBoxStore.foldableStateADBArguments(stateCode: nil), ["shell", "cmd", "device_state", "reset"])
    }
}
