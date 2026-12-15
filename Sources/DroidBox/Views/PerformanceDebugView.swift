import SwiftUI

struct PerformanceDebugView: View {
    enum ChartMetric: String, CaseIterable, Identifiable {
        case all
        case memory
        case cpu
        case jank

        var id: String { rawValue }

        func title(language: AppLanguage) -> String {
            switch self {
            case .all: return L10n.pick("三合一总览", "All", language: language)
            case .memory: return L10n.pick("内存 (MB)", "Memory", language: language)
            case .cpu: return "CPU (%)"
            case .jank: return L10n.pick("掉帧率 (%)", "Jank %", language: language)
            }
        }
    }

    @Bindable var store: DroidBoxStore
    let target: ADBTarget
    let apps: [InstalledApp]
    @Binding var perfPackageName: String
    @Binding var perfSamples: [AppPerformanceSnapshot]
    @Binding var isSamplingPerf: Bool
    let onStart: () -> Void
    let onStop: () -> Void

    @State private var selectedMetric: ChartMetric = .all

    var body: some View {
        let lang = store.appLanguage
        let latest = perfSamples.last
        let peakMem = perfSamples.map(\.memoryMB).max() ?? 0
        let peakCPU = perfSamples.map(\.cpuPercent).max() ?? 0
        let avgJank = perfSamples.isEmpty ? 0 : perfSamples.map(\.jankPercent).reduce(0, +) / Double(perfSamples.count)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField(
                    L10n.pick("输入要监控的应用包名（如 com.example.app）", "Target package name (e.g. com.example.app)", language: lang),
                    text: $perfPackageName
                )
                .textFieldStyle(.roundedBorder)

                if !apps.isEmpty {
                    Menu(L10n.pick("选择应用", "Pick App", language: lang)) {
                        ForEach(apps) { app in
                            Button(app.packageName) {
                                perfPackageName = app.packageName
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }

                Button(isSamplingPerf ? L10n.pick("停止采样", "Stop", language: lang) : L10n.pick("开始采样", "Start", language: lang)) {
                    if isSamplingPerf {
                        onStop()
                    } else {
                        onStart()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(isSamplingPerf ? .orange : nil)
                .disabled(perfPackageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(L10n.pick("清空", "Clear", language: lang)) {
                    perfSamples.removeAll()
                }
                .buttonStyle(.bordered)
                .disabled(perfSamples.isEmpty)

                Button(L10n.pick("导出 CSV", "Export CSV", language: lang)) {
                    exportCSV(lang: lang)
                }
                .buttonStyle(.bordered)
                .disabled(perfSamples.isEmpty)
            }

            HStack(spacing: 12) {
                perfMetricCard(
                    title: L10n.pick("内存 (PSS)", "Memory (PSS)", language: lang),
                    value: latest.map { String(format: "%.1f MB", $0.memoryMB) } ?? "-",
                    subtitle: perfSamples.isEmpty ? nil : L10n.pick("峰值 \(String(format: "%.1f MB", peakMem))", "Peak \(String(format: "%.1f MB", peakMem))", language: lang),
                    color: .blue
                )
                perfMetricCard(
                    title: "CPU",
                    value: latest.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "-",
                    subtitle: perfSamples.isEmpty ? nil : L10n.pick("峰值 \(String(format: "%.1f%%", peakCPU))", "Peak \(String(format: "%.1f%%", peakCPU))", language: lang),
                    color: .green
                )
                perfMetricCard(
                    title: L10n.pick("掉帧 (Janky)", "Janky Frames", language: lang),
                    value: latest.map { String(format: "%.1f%% (\($0.jankyFrames)/\($0.totalFrames))", $0.jankPercent) } ?? "-",
                    subtitle: perfSamples.isEmpty ? nil : L10n.pick("均值 \(String(format: "%.1f%%", avgJank))", "Avg \(String(format: "%.1f%%", avgJank))", language: lang),
                    color: .orange
                )
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L10n.pick("实时趋势图（最近 \(perfSamples.count)/60 次采样）", "Live Trend (\(perfSamples.count)/60 samples)", language: lang))
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Picker("", selection: $selectedMetric) {
                            ForEach(ChartMetric.allCases) { metric in
                                Text(metric.title(language: lang)).tag(metric)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 280)
                    }

                    if perfSamples.isEmpty {
                        Text(L10n.pick("点击「开始采样」每 2 秒采集一次内存、CPU 与掉帧率", "Click Start to sample Memory, CPU & Jank every 2s", language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 170)
                    } else {
                        trendChart
                            .frame(maxWidth: .infinity, minHeight: 170, maxHeight: 190)

                        HStack(spacing: 14) {
                            if selectedMetric == .all || selectedMetric == .memory {
                                legendDot(color: .blue, label: L10n.pick("内存 PSS", "Memory", language: lang))
                            }
                            if selectedMetric == .all || selectedMetric == .cpu {
                                legendDot(color: .green, label: "CPU %")
                            }
                            if selectedMetric == .all || selectedMetric == .jank {
                                legendDot(color: .orange, label: L10n.pick("掉帧率 %", "Jank %", language: lang))
                            }
                            Spacer()
                            if let first = perfSamples.first, let last = perfSamples.last {
                                Text("\(timeLabel(first.timestamp)) – \(timeLabel(last.timestamp))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(6)
            }

            Spacer()
        }
    }

    private var trendChart: some View {
        Canvas { context, size in
            let padX: CGFloat = 6
            let padY: CGFloat = 10
            let w = max(1, size.width - padX * 2)
            let h = max(1, size.height - padY * 2)

            // Horizontal reference grid lines
            for step in 0...3 {
                let y = padY + h * CGFloat(step) / 3.0
                var grid = Path()
                grid.move(to: CGPoint(x: padX, y: y))
                grid.addLine(to: CGPoint(x: padX + w, y: y))
                context.stroke(grid, with: .color(.secondary.opacity(0.18)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            }

            let memMax = max(perfSamples.map(\.memoryMB).max() ?? 100, 50)
            let cpuMax = max(perfSamples.map(\.cpuPercent).max() ?? 100, 20)
            let jankMax = max(perfSamples.map(\.jankPercent).max() ?? 25, 10)

            if selectedMetric == .all || selectedMetric == .memory {
                drawSeries(
                    values: perfSamples.map(\.memoryMB),
                    maxVal: memMax,
                    color: .blue,
                    fillArea: selectedMetric == .memory,
                    in: context,
                    rect: CGRect(x: padX, y: padY, width: w, height: h)
                )
            }
            if selectedMetric == .all || selectedMetric == .cpu {
                drawSeries(
                    values: perfSamples.map(\.cpuPercent),
                    maxVal: cpuMax,
                    color: .green,
                    fillArea: selectedMetric == .cpu,
                    in: context,
                    rect: CGRect(x: padX, y: padY, width: w, height: h)
                )
            }
            if selectedMetric == .all || selectedMetric == .jank {
                drawSeries(
                    values: perfSamples.map(\.jankPercent),
                    maxVal: jankMax,
                    color: .orange,
                    fillArea: selectedMetric == .jank,
                    in: context,
                    rect: CGRect(x: padX, y: padY, width: w, height: h)
                )
            }
        }
    }

    private func drawSeries(
        values: [Double],
        maxVal: Double,
        color: Color,
        fillArea: Bool,
        in context: GraphicsContext,
        rect: CGRect
    ) {
        guard !values.isEmpty, maxVal > 0 else { return }
        let points: [CGPoint] = values.enumerated().map { idx, val in
            let xRatio = values.count == 1 ? 0.5 : CGFloat(idx) / CGFloat(values.count - 1)
            let yRatio = min(1, max(0, CGFloat(val / maxVal)))
            return CGPoint(
                x: rect.minX + xRatio * rect.width,
                y: rect.maxY - yRatio * rect.height
            )
        }

        var line = Path()
        line.addLines(points)

        if fillArea, let first = points.first, let last = points.last {
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            area.addLine(to: CGPoint(x: first.x, y: rect.maxY))
            area.closeSubpath()
            context.fill(area, with: .color(color.opacity(0.16)))
        }

        context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        for pt in points {
            let dot = Path(ellipseIn: CGRect(x: pt.x - 2.5, y: pt.y - 2.5, width: 5, height: 5))
            context.fill(dot, with: .color(color))
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func perfMetricCard(title: String, value: String, subtitle: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let subtitle {
                Text(subtitle)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.22), lineWidth: 1))
    }

    private func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    private func exportCSV(lang: AppLanguage) {
        let dir = store.outputDirectoryURL()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let pkgClean = perfPackageName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileURL = dir.appendingPathComponent("perf-\(pkgClean)-\(formatter.string(from: Date())).csv")

        var rows = ["timestamp,memory_mb,cpu_percent,janky_frames,total_frames,jank_percent"]
        let iso = ISO8601DateFormatter()
        for sample in perfSamples {
            rows.append(
                "\(iso.string(from: sample.timestamp)),\(String(format: "%.2f", sample.memoryMB)),\(String(format: "%.2f", sample.cpuPercent)),\(sample.jankyFrames),\(sample.totalFrames),\(String(format: "%.2f", sample.jankPercent))"
            )
        }
        do {
            try rows.joined(separator: "\n").write(to: fileURL, atomically: true, encoding: .utf8)
            store.showToast(L10n.pick("已导出性能数据 \(fileURL.lastPathComponent)", "Exported \(fileURL.lastPathComponent)", language: lang))
        } catch {
            store.showToast(L10n.pick("导出性能数据失败", "Failed to export CSV", language: lang))
        }
    }
}
