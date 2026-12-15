import SwiftUI
import AppKit

struct InspectorDebugView: View {
    @Bindable var store: DroidBoxStore
    let target: ADBTarget

    @State private var screenshot: NSImage?
    @State private var nodes: [UIHierarchyNode] = []
    @State private var selectedNodeID: String?
    @State private var searchText: String = ""
    @State private var clickableOnly: Bool = false
    @State private var showBoxes: Bool = true
    @State private var isCapturing: Bool = false
    @State private var errorMessage: String?

    private var screenSize: CGSize {
        if let root = nodes.first, root.bounds.width > 0, root.bounds.height > 0 {
            return root.bounds.size
        }
        if let imgSize = screenshot?.size, imgSize.width > 0, imgSize.height > 0 {
            return imgSize
        }
        return CGSize(width: 1080, height: 2400)
    }

    private var filteredNodes: [UIHierarchyNode] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return nodes.filter { node in
            if clickableOnly && !node.isClickable {
                return false
            }
            guard !q.isEmpty else { return true }
            return node.resourceId.lowercased().contains(q)
                || node.text.lowercased().contains(q)
                || node.className.lowercased().contains(q)
                || node.contentDesc.lowercased().contains(q)
        }
    }

    private var selectedNode: UIHierarchyNode? {
        guard let id = selectedNodeID else { return nil }
        return nodes.first(where: { $0.id == id })
    }

    var body: some View {
        let lang = store.appLanguage
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    Task { await captureSnapshot() }
                } label: {
                    HStack(spacing: 6) {
                        if isCapturing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "viewfinder")
                        }
                        Text(isCapturing
                             ? L10n.pick("抓取中...", "Capturing...", language: lang)
                             : L10n.pick("抓取当前界面", "Capture UI", language: lang))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isCapturing)

                TextField(
                    L10n.pick("搜索 resource-id / text / class...", "Search resource-id / text / class...", language: lang),
                    text: $searchText
                )
                .textFieldStyle(.roundedBorder)

                Toggle(L10n.pick("仅可点击", "Clickable", language: lang), isOn: $clickableOnly)
                    .toggleStyle(.button)
                    .controlSize(.small)

                Toggle(L10n.pick("边界框", "Boxes", language: lang), isOn: $showBoxes)
                    .toggleStyle(.button)
                    .controlSize(.small)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HSplitView {
                screenshotPreviewPane(lang: lang)
                    .frame(minWidth: 240, idealWidth: 280)

                VStack(alignment: .leading, spacing: 8) {
                    nodeTreePane(lang: lang)
                    Divider()
                    nodeDetailPane(lang: lang)
                }
                .frame(minWidth: 300)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            if nodes.isEmpty && screenshot == nil {
                await captureSnapshot()
            }
        }
    }

    private func screenshotPreviewPane(lang: AppLanguage) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))

            if let screenshot {
                GeometryReader { geo in
                    let aspect = screenSize.width / max(1, screenSize.height)
                    let availW = max(1, geo.size.width - 16)
                    let availH = max(1, geo.size.height - 16)
                    let fitW = min(availW, availH * aspect)
                    let fitH = fitW / aspect
                    let scaleX = fitW / max(1, screenSize.width)
                    let scaleY = fitH / max(1, screenSize.height)

                    ZStack(alignment: .topLeading) {
                        Image(nsImage: screenshot)
                            .resizable()
                            .frame(width: fitW, height: fitH)

                        if showBoxes {
                            ForEach(filteredNodes) { node in
                                let isSelected = node.id == selectedNodeID
                                Rectangle()
                                    .stroke(
                                        isSelected ? Color.orange : Color.accentColor.opacity(0.35),
                                        lineWidth: isSelected ? 2 : 0.75
                                    )
                                    .background(isSelected ? Color.orange.opacity(0.16) : Color.clear)
                                    .frame(
                                        width: max(1, node.bounds.width * scaleX),
                                        height: max(1, node.bounds.height * scaleY)
                                    )
                                    .offset(
                                        x: node.bounds.minX * scaleX,
                                        y: node.bounds.minY * scaleY
                                    )
                            }
                        }
                    }
                    .frame(width: fitW, height: fitH)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { value in
                                let devicePoint = CGPoint(
                                    x: value.location.x / max(0.001, scaleX),
                                    y: value.location.y / max(0.001, scaleY)
                                )
                                selectDeepestNode(at: devicePoint)
                            }
                    )
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "viewfinder")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text(L10n.pick("点击「抓取当前界面」查看布局与控件树", "Click Capture UI to inspect hierarchy", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
        }
    }

    private func nodeTreePane(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L10n.pick("控件树 (\(filteredNodes.count)/\(nodes.count))", "Hierarchy (\(filteredNodes.count)/\(nodes.count))", language: lang))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            List(filteredNodes, selection: $selectedNodeID) { node in
                HStack(spacing: 6) {
                    if searchText.isEmpty && !clickableOnly {
                        Color.clear.frame(width: CGFloat(min(node.depth, 10) * 10), height: 1)
                    }
                    Text(node.displayTitle)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    if node.isClickable {
                        Text("click")
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(.green)
                    }
                }
                .tag(node.id)
            }
            .listStyle(.plain)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
        }
    }

    private func nodeDetailPane(lang: AppLanguage) -> some View {
        Group {
            if let node = selectedNode {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(node.shortClassName)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button(L10n.pick("模拟点击中心", "Tap Center", language: lang)) {
                            Task {
                                await store.tapScreen(at: node.centerPoint, on: target)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    detailRow("resource-id", value: node.resourceId)
                    detailRow("text", value: node.text)
                    detailRow("content-desc", value: node.contentDesc)
                    detailRow("bounds", value: "\(node.rawBounds) · center(\(Int(node.centerPoint.x)), \(Int(node.centerPoint.y)))")

                    HStack(spacing: 8) {
                        statusPill("clickable", active: node.isClickable)
                        statusPill("enabled", active: node.isEnabled)
                        statusPill("focused", active: node.isFocused)
                    }
                    .padding(.top, 2)
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text(L10n.pick("在左侧截图或上方列表中点击任意控件查看详情", "Select a node on the screenshot or list", language: lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
        }
    }

    private func detailRow(_ label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
            Text(value.isEmpty ? "-" : value)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .textSelection(.enabled)
            Spacer()
            if !value.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    store.showToast("已复制 \(label)")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func statusPill(_ title: String, active: Bool) -> some View {
        Text("\(title): \(active ? "true" : "false")")
            .font(.system(size: 10, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((active ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
            .foregroundStyle(active ? .green : .secondary)
    }

    private func selectDeepestNode(at point: CGPoint) {
        let candidates = filteredNodes.filter {
            $0.bounds.width > 0 && $0.bounds.height > 0 && $0.bounds.contains(point)
        }
        let best = candidates.min {
            ($0.bounds.width * $0.bounds.height) < ($1.bounds.width * $1.bounds.height)
        }
        if let best {
            selectedNodeID = best.id
        }
    }

    private func captureSnapshot() async {
        isCapturing = true
        errorMessage = nil
        let res = await store.captureUIInspectorSnapshot(for: target)
        screenshot = res.image
        nodes = res.nodes
        errorMessage = res.error
        if let current = selectedNodeID, !nodes.contains(where: { $0.id == current }) {
            selectedNodeID = nil
        }
        isCapturing = false
    }
}
