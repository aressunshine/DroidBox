import SwiftUI

struct OnboardingSheet: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.dismiss) private var dismiss
    @State private var installOptionalJDK: Bool = false
    @State private var installOptionalScrcpy: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [.green, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "iphone.gen3")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("初始化 Android 运行环境", "Initialize Android Environment", language: store.appLanguage))
                        .font(.headline)
                    Text(L10n.pick("无需安装 Android Studio，自动配置独立工具链", "Configure an isolated toolchain without Android Studio", language: store.appLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(store.isInitializingEnvironment ? L10n.pick("后台运行", "Run in Background", language: store.appLanguage) : L10n.pick("关闭", "Close", language: store.appLanguage)) {
                    dismiss()
                }
                .buttonStyle(.borderless)
            }

            if store.envStatus.detectedStandardSDK && store.storageMode == .isolated {
                VStack(alignment: .leading, spacing: 6) {
                    Text("检测到本机已存在 Android SDK")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    Text(store.standardSDKPath)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("你可以选择直接复用已有镜像（零重复下载），或在独立目录全新安装（完全隔离）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.green.opacity(0.25), lineWidth: 1))
            }

            VStack(spacing: 0) {
                componentRow(title: "Android CLI (cmdline-tools)", ready: store.envStatus.hasAndroidCLI, hint: "~150 MB")
                Divider()
                componentRow(title: "Platform Tools (adb)", ready: store.envStatus.hasPlatformTools, hint: "~20 MB")
                Divider()
                componentRow(title: "Android Emulator", ready: store.envStatus.hasEmulator, hint: "~400 MB")
                Divider()
                optionalRow(title: "Java 运行时 (JDK)", status: store.envStatus)
                Divider()
                scrcpyOptionalRow(title: "scrcpy 投屏工具", status: store.envStatus)
            }
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))

            if store.isInitializingEnvironment {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: store.initializationProgress)
                    Text(store.initializationStepText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("继续安装即代表您同意 Android SDK 许可协议（后台将自动静默完成所有确认）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if store.storageMode != .isolated && !store.envStatus.isReady {
                    Button("切回独立目录") {
                        store.setStorageMode(.isolated)
                    }
                    .buttonStyle(.borderless)
                    .disabled(store.isInitializingEnvironment)
                }

                Spacer()

                if store.isInitializingEnvironment {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在安装...")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                } else if store.envStatus.isReady {
                    Button(L10n.pick("完成", "Done", language: store.appLanguage)) {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    if store.envStatus.detectedStandardSDK && store.storageMode == .isolated {
                        Button(L10n.pick("复用已有 SDK", "Use Existing SDK", language: store.appLanguage)) {
                            store.setStorageMode(.standardExisting)
                            if store.envStatus.isReady {
                                dismiss()
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    Button(primaryInstallButtonTitle) {
                        Task {
                            await store.initializeIsolatedEnvironment(
                                installOptionalJDK: store.storageMode == .isolated && installOptionalJDK,
                                installOptionalScrcpy: installOptionalScrcpy
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 510)
    }

    private var primaryInstallButtonTitle: String {
        switch store.storageMode {
        case .isolated:
            return "独立目录一键安装"
        case .standardExisting, .custom:
            return "一键补齐缺失组件"
        }
    }

    private func optionalRow(title: String, status: EnvironmentStatus) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .fixedSize()
            Spacer()
            if status.hasJava {
                let verText = status.javaMajorVersion.map { "JDK \($0)" } ?? "已就绪"
                Text("已检测到 (\(verText))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else if store.storageMode == .isolated {
                HStack(spacing: 8) {
                    if status.isReady {
                        Picker("JDK 版本", selection: $store.selectedJDKVersion) {
                            ForEach(store.availableJDKLTSVersions, id: \.self) { ver in
                                Text(ver == store.latestJDKLTSVersion ? "JDK \(ver) (最新 LTS)" : "JDK \(ver) LTS").tag(ver)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                        .disabled(store.isInitializingEnvironment)

                        Button("安装") {
                            Task { await store.installOptionalIsolatedJDK() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.isInitializingEnvironment)
                    } else {
                        Toggle("同时安装", isOn: $installOptionalJDK)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .lineLimit(1)
                            .fixedSize()
                            .disabled(store.isInitializingEnvironment)

                        Picker("JDK 版本", selection: $store.selectedJDKVersion) {
                            ForEach(store.availableJDKLTSVersions, id: \.self) { ver in
                                Text(ver == store.latestJDKLTSVersion ? "JDK \(ver) (最新 LTS)" : "JDK \(ver) LTS").tag(ver)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                        .disabled(store.isInitializingEnvironment || !installOptionalJDK)
                    }
                }
            } else if status.isJavaVersionTooLow, let ver = status.javaMajorVersion {
                Text("JDK \(ver) 版本过低（旧版工具需 17+）· 可选")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("未安装 · 可选（仅旧版工具需要）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func scrcpyOptionalRow(title: String, status: EnvironmentStatus) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .fixedSize()
            Spacer()
            if store.hasScrcpy {
                Text("已就绪")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else if store.isInstallingScrcpy {
                HStack(spacing: 8) {
                    ProgressView(value: store.scrcpyInstallProgress)
                        .progressViewStyle(.linear)
                        .frame(width: 90)
                    let pct = Int(store.scrcpyInstallProgress * 100)
                    Text(pct > 0 ? "\(pct)%" : "下载中...")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else if status.isReady {
                Button("安装") {
                    Task { _ = await store.installManagedScrcpy() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isInitializingEnvironment)
            } else {
                Toggle("同时安装", isOn: $installOptionalScrcpy)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize()
                    .disabled(store.isInitializingEnvironment)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func componentRow(title: String, ready: Bool, hint: String) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.medium))
            Spacer()
            if ready {
                Text("已就绪")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Text("待安装 · \(hint)")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
