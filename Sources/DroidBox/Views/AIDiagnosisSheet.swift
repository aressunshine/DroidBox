import SwiftUI
import AppKit

struct AIDiagnosisSheet: View {
    @Bindable var store: DroidBoxStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let lang = store.appLanguage
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.purple)
                    Text(store.aiDiagnosisTitle.isEmpty
                         ? L10n.pick("AI 崩溃诊断", "AI Crash Diagnostics", language: lang)
                         : store.aiDiagnosisTitle)
                        .font(.headline)
                }
                Spacer()
                if !store.aiDiagnosisResult.isEmpty && !store.isAnalyzingWithAI {
                    Button(L10n.pick("复制结果", "Copy", language: lang)) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.aiDiagnosisResult, forType: .string)
                        store.showToast(L10n.pick("已复制 AI 诊断结果", "Copied AI diagnosis", language: lang))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button(L10n.pick("关闭", "Close", language: lang)) {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            if store.isAnalyzingWithAI {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(L10n.pick("正在调用 \(store.aiConfig.model) 分析日志...", "Analyzing logs with \(store.aiConfig.model)...", language: lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(store.aiDiagnosisResult)
                        .font(.system(.callout))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
            }

            if !store.aiConfig.isConfigured || (store.aiConfig.apiKey.isEmpty && !store.aiConfig.endpoint.contains("localhost") && !store.aiConfig.endpoint.contains("127.0.0.1")) {
                HStack {
                    Text(L10n.pick("提示：可在「设置 → AI 崩溃诊断 (BYOK)」配置 OpenAI / DeepSeek / 本地 Ollama。", "Tip: Configure OpenAI / DeepSeek / local Ollama in Settings.", language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.pick("去设置", "Open Settings", language: lang)) {
                        dismiss()
                        store.selectedTab = .settings
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(18)
        .frame(width: 620, height: 460)
    }
}
