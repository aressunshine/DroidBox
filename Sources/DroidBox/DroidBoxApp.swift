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
                .preferredColorScheme(store.appAppearance.colorScheme)
                .onAppear {
                    appDelegate.store = store
                    store.applyNSAppearance()
                }
                .onOpenURL { url in
                    Task { await store.handleIncomingURL(url) }
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 960, height: 640)

        MenuBarExtra("DroidBox", systemImage: "iphone.gen3", isInserted: $store.showMenuBarIcon) {
            MenuBarView(store: store)
                .preferredColorScheme(store.appAppearance.colorScheme)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("ADB 调试", id: "adb-debug", for: String.self) { $identifier in
            if let identifier, let target = store.adbTarget(for: identifier) {
                ADBDebugSheet(store: store, target: target, isStandaloneWindow: true)
                    .preferredColorScheme(store.appAppearance.colorScheme)
            } else {
                Text("未找到指定设备或设备已离线")
                    .foregroundStyle(.secondary)
                    .frame(width: 420, height: 220)
            }
        }
        .defaultSize(width: 720, height: 540)
    }
}

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
