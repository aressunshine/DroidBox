import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: DroidBoxStore? {
        didSet { flushPendingURLs() }
    }
    private var pendingURLs: [URL] = []
    var openMainWindowHandler: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        store?.applyNSAppearance()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let store else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        handle(urls: urls, with: store)
    }

    private func flushPendingURLs() {
        guard let store, !pendingURLs.isEmpty else { return }
        let urls = pendingURLs
        pendingURLs.removeAll()
        handle(urls: urls, with: store)
    }

    private func handle(urls: [URL], with store: DroidBoxStore) {
        for url in urls {
            if url.isFileURL && url.pathExtension.lowercased() == "droidbox" {
                Task { @MainActor in
                    store.prepareImportBundle(from: url)
                }
            } else {
                Task { @MainActor in
                    await store.handleIncomingURL(url)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let hasVisibleMain = sender.windows.contains {
            $0.isVisible && $0.title == "DroidBox" && $0.canBecomeMain
        }
        if !hasVisibleMain {
            if let existing = sender.windows.first(where: { $0.title == "DroidBox" && $0.canBecomeMain }) {
                existing.makeKeyAndOrderFront(nil)
            } else {
                Task { @MainActor in
                    openMainWindowHandler?()
                }
            }
            sender.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.terminateManagedProcessesIfNeeded()
    }
}

@main
struct DroidBoxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let store = DroidBoxStore()

    var body: some Scene {
        Window("DroidBox", id: "main") {
            MainWindowRoot(store: store, appDelegate: appDelegate)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 960, height: 640)

        MenuBarExtra(
            "DroidBox",
            systemImage: "iphone.gen3",
            isInserted: Binding(
                get: { store.showMenuBarIcon },
                set: { store.showMenuBarIcon = $0 }
            )
        ) {
            MenuBarView(store: store)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("ADB 调试", id: "adb-debug", for: String.self) { $identifier in
            if let identifier, let target = store.adbTarget(for: identifier) {
                ADBDebugSheet(store: store, target: target, isStandaloneWindow: true)
            } else {
                Text(L10n.pick("未找到指定设备或设备已离线", "Device not found or offline", language: store.appLanguage))
                    .foregroundStyle(.secondary)
                    .frame(width: 420, height: 220)
            }
        }
        .defaultSize(width: 720, height: 540)
    }
}

private struct MainWindowRoot: View {
    @Environment(\.openWindow) private var openWindow
    let store: DroidBoxStore
    let appDelegate: AppDelegate

    var body: some View {
        ContentView(store: store)
            .frame(minWidth: 820, minHeight: 560)
            .onAppear {
                appDelegate.store = store
                appDelegate.openMainWindowHandler = { [openWindow] in
                    openWindow(id: "main")
                }
                DispatchQueue.main.async {
                    store.applyNSAppearance()
                }
            }
    }
}
