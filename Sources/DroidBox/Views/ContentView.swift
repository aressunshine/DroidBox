import SwiftUI

struct ContentView: View {
    @Bindable var store: DroidBoxStore

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if !store.envStatus.isReady {
                    environmentAlertBanner
                }

                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if store.showConsoleDrawer {
                    consoleDrawer
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 1))
                        .shadow(radius: 8, y: 4)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: store.toastMessage)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.showCommandPalette = true
                } label: {
                    Image(systemName: "command")
                }
                .accessibilityLabel(L10n.pick("命令面板", "Commands", language: store.appLanguage))
                .keyboardShortcut("k", modifiers: .command)
                .help(L10n.pick("打开全局命令面板 (⌘K)", "Open Command Palette (⌘K)", language: store.appLanguage))

                Button {
                    store.refreshAll(userInitiated: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel(L10n.pick("刷新", "Refresh", language: store.appLanguage))
                .help(L10n.pick("刷新设备与环境状态", "Refresh devices & environment", language: store.appLanguage))

                Button {
                    withAnimation(.snappy) {
                        store.showConsoleDrawer.toggle()
                    }
                } label: {
                    Image(systemName: "terminal")
                }
                .accessibilityLabel(L10n.pick("日志", "Logs", language: store.appLanguage))
                .help(L10n.pick("展开/收起后台 CLI 日志", "Toggle CLI console", language: store.appLanguage))

                Button {
                    store.showNewAVDSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(L10n.pick("新建模拟器", "New Emulator", language: store.appLanguage))
                .help(L10n.pick("新建模拟器", "New Emulator", language: store.appLanguage))
                .buttonStyle(.borderedProminent)
                .disabled(!store.envStatus.isReady)
            }
        }
        .sheet(isPresented: $store.showNewAVDSheet) {
            NewAVDSheet(store: store)
        }
        .sheet(isPresented: $store.showOnboardingSheet) {
            OnboardingSheet(store: store)
        }
        .sheet(isPresented: $store.showCommandPalette) {
            CommandPaletteSheet(store: store)
        }
        .sheet(isPresented: $store.showAIDiagnosisSheet) {
            AIDiagnosisSheet(store: store)
        }
        .alert(
            L10n.pick("APK 安装冲突处理", "APK Install Conflict", language: store.appLanguage),
            isPresented: Binding(
                get: { store.pendingAPKReinstall != nil },
                set: { if !$0 { store.pendingAPKReinstall = nil } }
            ),
            presenting: store.pendingAPKReinstall
        ) { pending in
            if pending.isDowngrade {
                Button(L10n.pick("允许降级安装 (-r -d)", "Allow Downgrade (-r -d)", language: store.appLanguage)) {
                    store.pendingAPKReinstall = nil
                    Task { await store.installAPK(url: pending.url, on: pending.target, allowDowngrade: true) }
                }
            }
            if pending.packageName != nil {
                Button(L10n.pick("卸载旧版并重装", "Uninstall & Reinstall", language: store.appLanguage), role: .destructive) {
                    store.pendingAPKReinstall = nil
                    Task { await store.uninstallAndReinstallAPK(pending) }
                }
            }
            Button(L10n.pick("取消", "Cancel", language: store.appLanguage), role: .cancel) {
                store.pendingAPKReinstall = nil
            }
        } message: { pending in
            Text(pending.message)
        }
        .alert(
            L10n.pick("导入 DroidBox 配置包", "Import DroidBox Bundle", language: store.appLanguage),
            isPresented: Binding(
                get: { store.pendingImportBundle != nil },
                set: { if !$0 { store.pendingImportBundle = nil } }
            ),
            presenting: store.pendingImportBundle
        ) { bundle in
            Button(L10n.pick("开始导入", "Import", language: store.appLanguage)) {
                store.pendingImportBundle = nil
                Task { await store.importDroidBoxBundle(bundle) }
            }
            Button(L10n.pick("取消", "Cancel", language: store.appLanguage), role: .cancel) {
                store.pendingImportBundle = nil
            }
        } message: { bundle in
            Text(L10n.pick(
                "配置包「\(bundle.bundleName)」包含 \(bundle.avds.count) 台模拟器模板与 \(bundle.scenePresets.count) 个调试场景预设。缺失的系统镜像将自动下载（需 SDK 就绪）。",
                "Bundle \"\(bundle.bundleName)\" contains \(bundle.avds.count) emulator template(s) and \(bundle.scenePresets.count) scene preset(s).",
                language: store.appLanguage
            ))
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $store.selectedTab) {
                Section(L10n.pick("工作台", "Workspace", language: store.appLanguage)) {
                    ForEach(SidebarTab.allCases) { tab in
                        NavigationLink(value: tab) {
                            HStack {
                                HStack(spacing: 8) {
                                    Image(systemName: tab.systemImage)
                                        .frame(width: 16, alignment: .center)
                                    Text(tab.localizedTitle)
                                }
                                Spacer()
                                if tab == .emulators {
                                    let runningCount = store.avds.filter { $0.state.isRunning }.count
                                    if runningCount > 0 {
                                        Text(L10n.pick("\(runningCount) 运行中", "\(runningCount) running", language: store.appLanguage))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.15), in: Capsule())
                                            .foregroundStyle(.green)
                                    }
                                } else if tab == .matrix {
                                    let onlineCount = store.onlineADBTargets.count
                                    if onlineCount > 0 {
                                        Text(L10n.pick("\(onlineCount) 在线", "\(onlineCount) online", language: store.appLanguage))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                } else if tab == .images {
                                    let installed = store.systemImages.filter(\.isInstalled).count
                                    Text(L10n.pick("\(installed) 已装", "\(installed) installed", language: store.appLanguage))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            Button {
                store.showOnboardingSheet = true
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill((store.envStatus.isReady ? Color.green : Color.orange).opacity(0.2))
                            .frame(width: 24, height: 24)
                        Circle()
                            .fill(store.envStatus.isReady ? Color.green : Color.orange)
                            .frame(width: 9, height: 9)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.envStatus.summaryText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.envStatus.isReady ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.orange))
                        Text(store.envStatus.isReady
                             ? "\(store.storageMode.displayName) · \(store.hostArch)"
                             : L10n.pick("点击立即初始化 ›", "Click to Initialize ›", language: store.appLanguage))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(store.envStatus.isReady ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.orange))
                }
                .padding(10)
                .background(
                    (store.envStatus.isReady ? Color.green.opacity(0.08) : Color.orange.opacity(0.14)),
                    in: RoundedRectangle(cornerRadius: 12)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            (store.envStatus.isReady ? Color.green.opacity(0.25) : Color.orange.opacity(0.45)),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .padding(10)
        }
    }

    private var environmentAlertBanner: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [.orange, .pink.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: store.isInitializingEnvironment ? "arrow.down.circle.fill" : "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                Text(store.isInitializingEnvironment
                     ? L10n.pick("正在初始化 Android 运行环境...", "Initializing Android Environment...", language: store.appLanguage)
                     : L10n.pick("需要初始化 Android 运行环境", "Android Environment Setup Required", language: store.appLanguage))
                    .font(.subheadline.weight(.semibold))
                if store.isInitializingEnvironment {
                    HStack(spacing: 8) {
                        ProgressView(value: store.initializationProgress)
                            .frame(width: 160)
                        Text(store.initializationStepText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(L10n.pick("缺少核心命令行工具或模拟器组件，初始化后即可下载镜像并启动设备。", "Missing CLI tools or emulator. Initialize to download images and start devices.", language: store.appLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(store.isInitializingEnvironment
                   ? L10n.pick("查看进度", "View Progress", language: store.appLanguage)
                   : L10n.pick("立即初始化环境", "Initialize Now", language: store.appLanguage)) {
                store.showOnboardingSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            LinearGradient(
                colors: [Color.orange.opacity(0.16), Color.pink.opacity(0.08)],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.orange.opacity(0.4), lineWidth: 1)
        )
        .padding(.horizontal, 22)
        .padding(.top, 14)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.selectedTab {
        case .emulators:
            EmulatorsView(store: store)
        case .matrix:
            DeviceMatrixView(store: store)
        case .images:
            SystemImagesView(store: store)
        case .settings:
            SettingsView(store: store)
        }
    }

    private var consoleDrawer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text(L10n.pick("底层 CLI 实时输出", "Live CLI Output", language: store.appLanguage))
                        .font(.caption.weight(.semibold))
                }
                Spacer()
                Button(L10n.pick("清空", "Clear", language: store.appLanguage)) {
                    store.consoleLines.removeAll()
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Button(L10n.pick("收起", "Hide", language: store.appLanguage)) {
                    withAnimation(.snappy) {
                        store.showConsoleDrawer = false
                    }
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(store.consoleLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .id(idx)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .frame(height: 120)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary, lineWidth: 1))
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
                .onChange(of: store.consoleLines.count) { _, newCount in
                    if newCount > 0 {
                        proxy.scrollTo(newCount - 1, anchor: .bottom)
                    }
                }
            }
        }
        .background(.bar)
    }
}
