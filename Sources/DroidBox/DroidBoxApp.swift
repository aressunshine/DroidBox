import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: DroidBoxStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.terminateManagedProcessesIfNeeded()
    }
}

@main
struct DroidBoxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = DroidBoxStore()

    var body: some Scene {
        Window("DroidBox", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 820, minHeight: 560)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 960, height: 640)

        MenuBarExtra("DroidBox", systemImage: "iphone.gen3", isInserted: $store.showMenuBarIcon) {
            MenuBarView(store: store)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("ADB 调试", id: "adb-debug", for: String.self) { $identifier in
            if let identifier, let target = store.adbTarget(for: identifier) {
                ADBDebugSheet(store: store, target: target, isStandaloneWindow: true)
            } else {
                Text("未找到指定设备或设备已离线")
                    .foregroundStyle(.secondary)
                    .frame(width: 420, height: 220)
            }
        }
        .defaultSize(width: 720, height: 540)
    }
}
