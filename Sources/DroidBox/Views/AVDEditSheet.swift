import SwiftUI

struct AVDEditSheet: View {
    @Bindable var store: DroidBoxStore
    let avd: AVDDevice
    @Environment(\.dismiss) private var dismiss

    @State private var config = AVDHardwareConfig()
    @State private var launchConfig = AVDLaunchConfig()

    private let ramOptions = [1024, 1536, 2048, 3072, 4096, 6144, 8192]
    private let heapOptions = [128, 256, 512, 768, 1024]
    private let storageOptions = ["2G", "4G", "6G", "8G", "16G", "32G"]
    private let sdCardOptions = ["", "256M", "512M", "1024M", "2048M", "4096M"]
    private let gpuOptions: [(value: String, label: String)] = [
        ("auto", "自动 (auto)"),
        ("host", "硬件加速 (host)"),
        ("swiftshader_indirect", "软件渲染 (swiftshader)"),
        ("off", "关闭 (off)")
    ]
    private let backCameraOptions = ["virtualscene", "emulated", "webcam0", "none"]
    private let frontCameraOptions = ["emulated", "webcam0", "none"]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick("硬件配置 · \(avd.name)", "Hardware & Launch Config · \(avd.name)", language: store.appLanguage))
                        .font(.headline)
                    Text(L10n.pick("修改后需重启模拟器生效", "Restart emulator for hardware changes to take effect", language: store.appLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.pick("关闭", "Close", language: store.appLanguage)) { dismiss() }
                    .buttonStyle(.borderless)
            }

            Form {
                Section("内存与存储") {
                    Picker("运行内存 (RAM)", selection: $config.ramMB) {
                        ForEach(ramOptions, id: \.self) { mb in
                            Text("\(mb) MB").tag(mb)
                        }
                    }

                    Picker("VM Heap 大小", selection: $config.vmHeapMB) {
                        ForEach(heapOptions, id: \.self) { mb in
                            Text("\(mb) MB").tag(mb)
                        }
                    }

                    Picker("内部存储 (Data)", selection: $config.dataPartitionSize) {
                        ForEach(storageOptions, id: \.self) { size in
                            Text(size).tag(size)
                        }
                    }

                    Picker("SD 卡容量", selection: $config.sdCardSize) {
                        ForEach(sdCardOptions, id: \.self) { size in
                            Text(size.isEmpty ? "不挂载" : size).tag(size)
                        }
                    }
                }

                Section("图形与外设") {
                    Picker("GPU 渲染模式", selection: $config.gpuMode) {
                        ForEach(gpuOptions, id: \.value) { opt in
                            Text(opt.label).tag(opt.value)
                        }
                    }

                    Toggle("启用实体键盘输入 (hw.keyboard)", isOn: $config.keyboardEnabled)

                    Picker("后置摄像头", selection: $config.cameraBack) {
                        ForEach(backCameraOptions, id: \.self) { cam in
                            Text(cam).tag(cam)
                        }
                    }

                    Picker("前置摄像头", selection: $config.cameraFront) {
                        ForEach(frontCameraOptions, id: \.self) { cam in
                            Text(cam).tag(cam)
                        }
                    }
                }

                Section("系统语言与时区（-prop，新建或冷启动生效）") {
                    Toggle("开机自动应用系统语言与时区", isOn: $launchConfig.autoApplyLocaleOnBoot)

                    HStack(spacing: 6) {
                        Text("快捷预设")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("简体中文") {
                            launchConfig.sysLocale = "zh-CN"
                            launchConfig.sysLanguage = "zh"
                            launchConfig.sysCountry = "CN"
                            launchConfig.sysTimezone = "Asia/Shanghai"
                        }
                        .buttonStyle(.bordered).controlSize(.mini)

                        Button("繁體中文") {
                            launchConfig.sysLocale = "zh-TW"
                            launchConfig.sysLanguage = "zh"
                            launchConfig.sysCountry = "TW"
                            launchConfig.sysTimezone = "Asia/Taipei"
                        }
                        .buttonStyle(.bordered).controlSize(.mini)

                        Button("English") {
                            launchConfig.sysLocale = "en-US"
                            launchConfig.sysLanguage = "en"
                            launchConfig.sysCountry = "US"
                            launchConfig.sysTimezone = "UTC"
                        }
                        .buttonStyle(.bordered).controlSize(.mini)

                        Button("日本語") {
                            launchConfig.sysLocale = "ja-JP"
                            launchConfig.sysLanguage = "ja"
                            launchConfig.sysCountry = "JP"
                            launchConfig.sysTimezone = "Asia/Tokyo"
                        }
                        .buttonStyle(.bordered).controlSize(.mini)

                        Button("清空") {
                            launchConfig.sysLocale = ""
                            launchConfig.sysLanguage = ""
                            launchConfig.sysCountry = ""
                            launchConfig.sysTimezone = ""
                        }
                        .buttonStyle(.bordered).controlSize(.mini)
                    }

                    TextField("persist.sys.locale（如 zh-CN / zh-TW / en-US）", text: $launchConfig.sysLocale)
                        .disabled(!launchConfig.autoApplyLocaleOnBoot)
                    TextField("persist.sys.language（如 zh / en / ja）", text: $launchConfig.sysLanguage)
                        .disabled(!launchConfig.autoApplyLocaleOnBoot)
                    TextField("persist.sys.country（如 CN / TW / US / JP）", text: $launchConfig.sysCountry)
                        .disabled(!launchConfig.autoApplyLocaleOnBoot)
                    TextField("persist.sys.timezone（如 Asia/Shanghai / UTC）", text: $launchConfig.sysTimezone)
                        .disabled(!launchConfig.autoApplyLocaleOnBoot)

                    Text("提示：关闭后将完全跟随系统镜像默认语言；开启后会在开机就绪时自动写入（Google Play 镜像请使用调试面板「语言设置」）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("启动参数与网络（按设备保存）") {
                    TextField("HTTP 代理（如 127.0.0.1:8888）", text: $launchConfig.httpProxy)
                    TextField("自定义 DNS（如 8.8.8.8）", text: $launchConfig.dnsServer)
                    Picker("启动 GPU 覆盖 (-gpu)", selection: $launchConfig.gpuOverride) {
                        Text("跟随硬件配置").tag("")
                        Text("host").tag("host")
                        Text("swiftshader_indirect").tag("swiftshader_indirect")
                        Text("auto").tag("auto")
                        Text("off").tag("off")
                    }
                    Toggle("静音启动 (-no-audio)", isOn: $launchConfig.noAudio)
                    Toggle("默认冷启动 (-no-snapshot-load)", isOn: $launchConfig.noSnapshotLoad)
                    TextField("附加启动参数（如 -timezone Asia/Shanghai）", text: $launchConfig.extraArgs)
                }
            }
            .formStyle(.grouped)
            .frame(height: 520)

            HStack {
                Spacer()
                Button(L10n.pick("取消", "Cancel", language: store.appLanguage)) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button(L10n.pick("保存配置", "Save", language: store.appLanguage)) {
                    store.saveLaunchConfig(launchConfig, for: avd.name)
                    if store.saveAVDConfig(config, for: avd.name) {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear {
            config = store.loadAVDConfig(for: avd.name)
            launchConfig = store.loadLaunchConfig(for: avd.name)
        }
    }
}
