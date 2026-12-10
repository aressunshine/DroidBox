import SwiftUI

struct NewAVDSheet: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = "medium_phone"
    @State private var hasEditedName: Bool = false
    @State private var selectedProfileID: String = "medium_phone"
    @State private var selectedPackagePath: String = ""
    @State private var isCreating: Bool = false

    private var installedImages: [SystemImagePackage] {
        store.systemImages.filter(\.isInstalled)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
    }

    private var isDuplicateName: Bool {
        !trimmedName.isEmpty && store.avds.contains { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(L10n.pick("新建模拟器", "New Emulator", language: store.appLanguage))
                    .font(.headline)
                Spacer()
                Button(L10n.pick("取消", "Cancel", language: store.appLanguage)) { dismiss() }
                    .buttonStyle(.borderless)
            }

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.pick("设备名称", "Device Name", language: store.appLanguage))
                        .font(.caption.weight(.medium))
                    TextField("例如 medium_phone_API_35", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: name) { _, newValue in
                            if newValue != computeSuggestedName() {
                                hasEditedName = true
                            }
                        }
                    if isDuplicateName {
                        Text("已存在同名模拟器「\(trimmedName)」，请换一个名称以免覆盖。")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("设备外观模板")
                        .font(.caption.weight(.medium))
                    Picker("设备模板", selection: $selectedProfileID) {
                        ForEach(store.availableProfiles) { profile in
                            Text("\(profile.name) (\(profile.subtitle))").tag(profile.id)
                        }
                    }
                    .labelsHidden()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("系统镜像")
                        .font(.caption.weight(.medium))
                    if installedImages.isEmpty {
                        Text("暂无已安装的系统镜像，请先前往「系统镜像」页面下载，或尝试使用命令行默认配置。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Picker("系统镜像", selection: $selectedPackagePath) {
                            ForEach(installedImages) { img in
                                Text("\(img.title) · \(img.tag.rawValue)").tag(img.packagePath)
                            }
                        }
                        .labelsHidden()
                    }
                }
            }

            if isCreating && !store.creationStatusText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(store.creationStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            HStack {
                Button(L10n.pick("一键创建推荐设备", "Quick Create Recommended", language: store.appLanguage)) {
                    dismiss()
                    Task { await store.quickCreateRecommendedAVD() }
                }
                .buttonStyle(.bordered)
                .disabled(isCreating)

                Spacer()
                Button(L10n.pick("取消", "Cancel", language: store.appLanguage)) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button(isCreating ? L10n.pick("创建中...", "Creating...", language: store.appLanguage) : L10n.pick("创建设备", "Create", language: store.appLanguage)) {
                    Task {
                        isCreating = true
                        let pkg = selectedPackagePath.isEmpty
                            ? (installedImages.first?.packagePath ?? "system-images;android-35;google_apis;\(store.hostArch)")
                            : selectedPackagePath
                        await store.createAVD(name: name, profileId: selectedProfileID, packagePath: pkg)
                        isCreating = false
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty || isDuplicateName || isCreating)
            }
        }
        .padding(22)
        .frame(width: 420)
        .onChange(of: selectedProfileID) { _, _ in
            if !hasEditedName { updateSuggestedName() }
        }
        .onChange(of: selectedPackagePath) { _, _ in
            if !hasEditedName { updateSuggestedName() }
        }
        .onAppear {
            if let firstProfile = store.availableProfiles.first(where: { $0.id == "medium_phone" }) ?? store.availableProfiles.first {
                selectedProfileID = firstProfile.id
            }
            if let first = installedImages.first {
                selectedPackagePath = first.packagePath
            }
            updateSuggestedName()
            hasEditedName = false
        }
    }

    private func computeSuggestedName() -> String {
        let selectedImg = installedImages.first(where: { $0.packagePath == selectedPackagePath }) ?? installedImages.first
        if let api = selectedImg?.apiLevel, api > 0 {
            return "\(selectedProfileID)_API_\(api)"
        }
        return selectedProfileID
    }

    private func updateSuggestedName() {
        name = computeSuggestedName()
    }
}
