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
}
