import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension ADBDebugSheet {
    var appsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("搜索包名...", text: $appSearch)
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task { await reloadApps() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingApps)
            }

            if isLoadingApps {
                ProgressView("正在读取已安装应用...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                Text(apps.isEmpty ? "未检测到第三方应用" : "没有匹配的应用")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredApps) { app in
                    HStack {
                        Button {
                            store.toggleFavoriteApp(app.packageName)
                        } label: {
                            Image(systemName: store.isFavoriteApp(app.packageName) ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(store.isFavoriteApp(app.packageName) ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)

                        Text(app.packageName)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Button(L10n.pick("清数据重启", "Reset & Run", language: store.appLanguage)) {
                            Task { await store.clearAndRestartApp(packageName: app.packageName, on: target) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(L10n.pick("权限", "Perms", language: store.appLanguage)) {
                            permissionsApp = app
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(L10n.pick("版本", "Ver", language: store.appLanguage)) {
                            Task {
                                if let info = await store.getAppVersionInfo(packageName: app.packageName, on: target) {
                                    store.showToast("\(app.packageName): \(info)")
                                } else {
                                    store.showToast("未获取到版本信息")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("导出 APK") {
                            Task { await store.exportAPK(packageName: app.packageName, on: target) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("强行停止") {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "am", "force-stop", app.packageName])
                                store.showToast(res?.exitCode == 0 ? "已强行停止 \(app.packageName)" : "停止应用失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("清除数据") {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["shell", "pm", "clear", app.packageName])
                                store.showToast(res?.exitCode == 0 ? "已清除 \(app.packageName) 数据" : "清除数据失败")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("卸载", role: .destructive) {
                            Task {
                                let res = await store.runADB(serial: target.serial, arguments: ["uninstall", app.packageName])
                                if res?.exitCode == 0 {
                                    store.showToast("已卸载 \(app.packageName)")
                                    await reloadApps()
                                } else {
                                    store.showToast("卸载失败: \(app.packageName)")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .task {
            if apps.isEmpty {
                await reloadApps()
            }
        }
    }


    func permissionsSheet(for app: InstalledApp) -> some View {
        let lang = store.appLanguage
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("运行时权限管理", "Runtime Permissions", language: lang))
                        .font(.headline)
                    Text(app.packageName)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.pick("关闭", "Close", language: lang)) {
                    permissionsApp = nil
                }
                .buttonStyle(.borderless)
            }

            if isLoadingPermissions {
                ProgressView(L10n.pick("正在读取权限...", "Loading permissions...", language: lang))
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else if appPermissions.isEmpty {
                Text(L10n.pick("未检测到运行时权限", "No runtime permissions found", language: lang))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                List($appPermissions) { $perm in
                    Toggle(isOn: Binding(
                        get: { perm.isGranted },
                        set: { newVal in
                            let permName = perm.name
                            perm.isGranted = newVal
                            Task {
                                let ok = await store.setAppPermission(permName, granted: newVal, packageName: app.packageName, on: target)
                                if !ok, let idx = appPermissions.firstIndex(where: { $0.name == permName }) {
                                    appPermissions[idx].isGranted = !newVal
                                }
                            }
                        }
                    )) {
                        Text(perm.name)
                            .font(.system(.caption, design: .monospaced))
                    }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(20)
        .frame(width: 480)
        .task {
            isLoadingPermissions = true
            appPermissions = await store.listAppPermissions(packageName: app.packageName, on: target)
            isLoadingPermissions = false
        }
    }

}
