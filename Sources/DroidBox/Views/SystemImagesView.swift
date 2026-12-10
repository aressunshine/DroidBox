import SwiftUI

struct SystemImagesView: View {
    @Bindable var store: DroidBoxStore
    @State private var selectedFormFactor: ImageFormFactor = .all
    @State private var selectedTag: ImageTag = .all

    private var filteredImages: [SystemImagePackage] {
        store.systemImages.filter { pkg in
            let matchForm = selectedFormFactor == .all || pkg.formFactor == selectedFormFactor
            let matchTag = selectedTag == .all || pkg.tag == selectedTag
            return matchForm && matchTag
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 8) {
                            Text(store.hostArch)
                                .font(.system(.caption, design: .monospaced).weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(.green)

                            Text("已自动匹配当前 Mac 架构原生加速镜像（折叠屏复用「手机 / 折叠」镜像）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if store.isLoadingImages {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }

                    HStack(spacing: 12) {
                        Picker("设备形态", selection: $selectedFormFactor) {
                            ForEach(ImageFormFactor.allCases) { factor in
                                Text(factor.rawValue).tag(factor)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 170)

                        Spacer()

                        Picker("类型", selection: $selectedTag) {
                            ForEach(ImageTag.allCases) { tag in
                                Text(tag.rawValue).tag(tag)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 340)
                    }
                }
                .padding(14)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))

                if !store.envStatus.hasAndroidCLI {
                    missingCLIBanner
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredImages) { pkg in
                            imageCard(pkg)
                        }
                    }
                }
            }
            .padding(22)
        }
        .navigationTitle(L10n.pick("系统镜像", "System Images", language: store.appLanguage))
    }

    private var missingCLIBanner: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.and.arrow.backward")
                .font(.system(size: 34))
                .foregroundStyle(.orange)
            Text("未检测到 Android CLI (cmdline-tools)")
                .font(.headline)
            Text("需要先完成环境初始化，才能在线获取和下载系统镜像。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("立即初始化环境") {
                store.showOnboardingSheet = true
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
    }

    private func imageCard(_ pkg: SystemImagePackage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(pkg.title)
                            .font(.headline)
                        Text(pkg.formFactor.rawValue)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(Color.accentColor)
                        Text(pkg.tag.rawValue)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(.secondary)
                    }

                    Text("\(pkg.packagePath) · \(pkg.sizeDescription)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if pkg.isInstalled {
                    HStack(spacing: 8) {
                        Label(L10n.pick("已安装", "Installed", language: store.appLanguage), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                        Button(role: .destructive) {
                            Task { await store.uninstallSystemImage(pkg) }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .help(L10n.pick("卸载此系统镜像以释放磁盘空间", "Uninstall this image to free disk space", language: store.appLanguage))
                    }
                } else if pkg.isInstalling {
                    HStack(spacing: 8) {
                        Text(L10n.pick("\(Int(pkg.progress * 100))% 下载中...", "\(Int(pkg.progress * 100))% Downloading...", language: store.appLanguage))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.accentColor)

                        Button(L10n.pick("取消", "Cancel", language: store.appLanguage)) {
                            store.cancelSystemImageInstall(pkg)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    Button(L10n.pick("下载安装", "Install", language: store.appLanguage)) {
                        Task { await store.installSystemImage(pkg) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.envStatus.hasAndroidCLI)
                }
            }

            if pkg.isInstalling {
                ProgressView(value: pkg.progress)
                    .progressViewStyle(.linear)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1))
    }
}
