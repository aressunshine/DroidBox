import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: DroidBoxStore? {
        didSet { flushPendingURLs() }
    }
    private var pendingURLs: [URL] = []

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
            ContentView(store: store)
                .frame(minWidth: 820, minHeight: 560)
                .onAppear {
                    appDelegate.store = store
                    DispatchQueue.main.async {
                        store.applyNSAppearance()
                    }
                }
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
