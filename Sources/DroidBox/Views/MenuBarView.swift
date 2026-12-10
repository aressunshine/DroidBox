import SwiftUI
import UniformTypeIdentifiers

struct MenuBarView: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.openWindow) private var openWindow

    private var displayedAVDs: [AVDDevice] {
        let base = store.menuBarFavoritesOnly
            ? store.avds.filter { store.isFavoriteAVD($0.name) }
            : store.avds
        return base.sorted { lhs, rhs in
            let lFav = store.isFavoriteAVD(lhs.name)
            let rFav = store.isFavoriteAVD(rhs.name)
            if lFav != rFav { return lFav && !rFav }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.pick("DroidBox 快捷启动", "DroidBox Quick Launch", language: store.appLanguage))
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    store.setMenuBarFavoritesOnly(!store.menuBarFavoritesOnly)
                } label: {
                    Image(systemName: store.menuBarFavoritesOnly ? "star.fill" : "star")
                        .font(.caption)
                        .foregroundStyle(store.menuBarFavoritesOnly ? .yellow : .secondary)
                }
                .buttonStyle(.borderless)
                .help(store.menuBarFavoritesOnly ? "当前仅显示收藏设备，点击显示全部" : "只显示收藏设备")

                Button {
                    store.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            Divider()

            if displayedAVDs.isEmpty && store.physicalDevices.isEmpty {
                Text(store.menuBarFavoritesOnly ? L10n.pick("暂无收藏设备", "No favorite devices", language: store.appLanguage) : L10n.pick("暂无设备", "No devices", language: store.appLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ForEach(store.physicalDevices) { device in
                    let target = device.adbTarget
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 7, height: 7)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(device.displayName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text(device.isWireless ? L10n.pick("无线真机", "Wireless", language: store.appLanguage) : "USB")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            Task { await store.takeScreenshot(of: target) }
                        } label: {
                            Image(systemName: "camera")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            pickAPKAndInstall(onTarget: target)
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                ForEach(displayedAVDs) { avd in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(avd.state.isRunning ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 7, height: 7)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(avd.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text(avd.apiDisplay)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if avd.state.isRunning {
                            Button {
                                Task { await store.takeScreenshot(of: avd) }
                            } label: {
                                Image(systemName: "camera")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(L10n.pick("截屏到导出目录", "Screenshot to Output Folder", language: store.appLanguage))

                            Button {
                                pickAPKAndInstall(on: avd)
                            } label: {
                                Image(systemName: "square.and.arrow.down")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("安装 APK")

                            Button("停止") {
                                Task { await store.stopAVD(avd) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button("启动") {
                                store.startAVD(avd)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button(L10n.pick("打开主窗口", "Open Main Window", language: store.appLanguage)) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Spacer()

                Button(L10n.pick("退出", "Quit", language: store.appLanguage)) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 310)
    }

    private func pickAPKAndInstall(on avd: AVDDevice) {
        guard let target = avd.adbTarget else { return }
        pickAPKAndInstall(onTarget: target)
    }

    private func pickAPKAndInstall(onTarget target: ADBTarget) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.installAPK(url: url, on: target) }
        }
    }
}
