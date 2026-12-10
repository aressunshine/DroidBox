import SwiftUI

struct AVDSnapshotsSheet: View {
    @Bindable var store: DroidBoxStore
    let avd: AVDDevice
    @Environment(\.dismiss) private var dismiss

    @State private var snapshots: [AVDSnapshot] = []
    @State private var isLoading = false
    @State private var isBusy = false
    @State private var newTag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("快照管理 · \(avd.name)", "Snapshots · \(avd.name)", language: store.appLanguage))
                        .font(.headline)
                    Text(L10n.pick("保存当前系统与数据状态，随时一键回滚", "Save and restore device state snapshots", language: store.appLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoading || isBusy)

                Button(L10n.pick("关闭", "Close", language: store.appLanguage)) { dismiss() }
                    .buttonStyle(.borderless)
            }

            HStack(spacing: 8) {
                TextField("输入新快照名称（如 clean_login）", text: $newTag)
                    .textFieldStyle(.roundedBorder)

                Button("保存当前状态") {
                    let tag = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !tag.isEmpty else { return }
                    Task {
                        isBusy = true
                        if await store.saveSnapshot(tag: tag, on: avd) {
                            newTag = ""
                            await reload()
                        }
                        isBusy = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
            }

            if isLoading {
                ProgressView("正在读取快照列表...")
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else if snapshots.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.metering.none")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                    Text("暂无已保存的快照")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
            } else {
                List(snapshots) { snap in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.tag)
                                .font(.subheadline.weight(.semibold))
                            Text("大小: \(snap.sizeText) · 时间: \(snap.dateText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("恢复") {
                            Task {
                                isBusy = true
                                _ = await store.loadSnapshot(tag: snap.tag, on: avd)
                                isBusy = false
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBusy)

                        Button(role: .destructive) {
                            Task {
                                isBusy = true
                                if await store.deleteSnapshot(tag: snap.tag, on: avd) {
                                    await reload()
                                }
                                isBusy = false
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBusy)
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(22)
        .frame(width: 480)
        .task {
            await reload()
        }
    }

    private func reload() async {
        isLoading = true
        snapshots = await store.listSnapshots(for: avd)
        isLoading = false
    }
}
