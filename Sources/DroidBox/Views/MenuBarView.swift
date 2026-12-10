import SwiftUI
import UniformTypeIdentifiers

struct MenuBarView: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DroidBox 快捷启动")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    store.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            Divider()

            if store.avds.isEmpty {
                Text("暂无模拟器")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ForEach(store.avds) { avd in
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
                            .help("截屏到桌面")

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
                Button("打开主窗口") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Spacer()

                Button("退出") {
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
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "apk") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.installAPK(url: url, on: avd) }
        }
    }
}
