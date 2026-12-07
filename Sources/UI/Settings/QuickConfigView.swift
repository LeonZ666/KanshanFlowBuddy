import SwiftUI
import AVFoundation
import Speech

public struct QuickConfigView: View {
    private let coordinator: FlowCoordinator
    @ObservedObject private var preferences: AppPreferences
    @State private var selected: Page = .connection

    private enum Page: String, CaseIterable, Identifiable {
        case connection = "知乎连接"
        case appearance = "外观"
        case privacy = "隐私与权限"

        var id: Self { self }

        var icon: String {
            switch self {
            case .connection: "link"
            case .appearance: "macwindow"
            case .privacy: "lock.shield"
            }
        }
    }

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
        self.preferences = coordinator.preferences
    }

    public var body: some View {
        HStack(alignment: .top, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("设置").font(.title2.weight(.semibold))
                    .padding(.bottom, KanshanTheme.controlSpacing)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Page.allCases) { page in
                    Button {
                        selected = page
                    } label: {
                        Label(page.rawValue, systemImage: page.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, KanshanTheme.controlSpacing)
                            .frame(minHeight: KanshanTheme.controlHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(page == selected ? KanshanTheme.zhihuBlue : .primary)
                    .background(page == selected ? KanshanTheme.zhihuBlue.opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: KanshanTheme.controlRadius))
                    .accessibilityAddTraits(page == selected ? .isSelected : [])
                }
            }
            .padding(KanshanTheme.panelInset)
            .frame(width: KanshanTheme.settingsSidebarWidth)
            .assistantGlassSurface(radius: KanshanTheme.panelRadius)

            ScrollView {
                VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
                    Label(selected.rawValue, systemImage: selected.icon)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    switch selected {
                    case .connection:
                        ZhihuConnectionSettings(search: coordinator.searchService)
                    case .appearance:
                        AssistantAppearanceSettings(preferences: preferences) {
                            coordinator.requestDisplayModeApply?()
                        }
                    case .privacy:
                        AssistantPrivacySettings()
                    }
                }
                .padding(KanshanTheme.panelInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: KanshanTheme.panelRadius))
        }
        .padding(KanshanTheme.panelInset)
        .padding(.top, KanshanTheme.titlebarInset)
        .frame(minWidth: KanshanTheme.settingsMinWidth, minHeight: KanshanTheme.settingsMinHeight)
        .background { KanshanWindowBackdrop() }
    }
}

private struct ZhihuConnectionSettings: View {
    let search: ZhihuSearchService
    @State private var secretInput = ""
    @State private var maskedSecret: String?
    @State private var status: String?
    @State private var quotaItems: [ZhihuQuotaItem] = []
    @State private var quotaTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Access Secret").font(.headline)
                    Spacer()
                    Text(maskedSecret ?? "未配置")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text("用于知乎搜索和直答。凭证存储在系统钥匙串。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: KanshanTheme.controlSpacing) {
                    SecureField("输入知乎 Access Secret", text: $secretInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit(saveSecret)
                    Button("保存", action: saveSecret)
                        .assistantGlassButton(prominent: true)
                        .disabled(secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                HStack(spacing: KanshanTheme.controlSpacing) {
                    if maskedSecret != nil {
                        Button("清除凭证", action: clearSecret)
                            .assistantGlassButton()
                    }
                    Spacer(minLength: 0)
                    Button(quotaTask == nil ? "查询今日额度" : "查询中…", systemImage: "gauge.with.dots.needle.50percent",
                           action: verifyQuota)
                        .assistantGlassButton()
                        .disabled(quotaTask != nil || maskedSecret == nil)
                }
                if let status {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            if !quotaItems.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                    Text("今日剩余额度").font(.headline)
                    ForEach(quotaItems) { item in
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.apiName)
                            Spacer()
                            Text("\(item.remainingQuota) / \(item.totalQuota)")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .onAppear { maskedSecret = KeychainHelper.loadAccessSecret().map(KeychainHelper.maskedPreview) }
        .onDisappear { cancelQuota() }
    }

    private func saveSecret() {
        let secret = secretInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { return }
        cancelQuota()
        guard KeychainHelper.saveAccessSecret(secret) else {
            status = "凭证保存失败，请检查系统钥匙串。"
            return
        }
        maskedSecret = KeychainHelper.maskedPreview(secret)
        secretInput = ""
        quotaItems = []
        status = "已保存到钥匙串。"
        verifyQuota()
    }

    private func clearSecret() {
        cancelQuota()
        guard KeychainHelper.deleteAccessSecret() else {
            status = "无法清除凭证，请检查系统钥匙串。"
            return
        }
        maskedSecret = nil
        quotaItems = []
        status = "已清除凭证。"
    }

    private func verifyQuota() {
        guard quotaTask == nil, let secret = KeychainHelper.loadAccessSecret() else { return }
        quotaTask = Task { @MainActor in
            do {
                let items = try await search.fetchQuota(accessSecret: secret)
                guard !Task.isCancelled else { return }
                quotaItems = items
                status = items.isEmpty ? "连接正常，接口未返回可显示的额度。" : "连接正常。"
            } catch {
                guard !Task.isCancelled else { return }
                status = (error as? ZhihuAPIError)?.userFacingReason ?? "无法连接知乎开放平台，请重试。"
            }
            quotaTask = nil
        }
    }

    private func cancelQuota() {
        quotaTask?.cancel()
        quotaTask = nil
    }
}

private struct AssistantAppearanceSettings: View {
    @ObservedObject var preferences: AppPreferences
    let applyDisplayMode: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("桌面形态").font(.headline)
                Picker("桌面形态", selection: $preferences.petDisplayMode) {
                    Text("悬浮桌宠").tag(PetDisplayMode.floatingPet)
                    Text("顶部胶囊").tag(PetDisplayMode.topCapsule)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: preferences.petDisplayMode) { _, _ in applyDisplayMode() }
            }
            Divider()
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("知乎直答").font(.headline)
                Picker("知乎直答模型", selection: $preferences.zhidaModel) {
                    Text("快速回答").tag("zhida-fast-1p5")
                    Text("深度思考").tag("zhida-thinking-1p5")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

private struct AssistantPrivacySettings: View {
    @Environment(\.openURL) private var openURL
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var speech = SFSpeechRecognizer.authorizationStatus()

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Label("麦克风 · \(microphoneLabel)", systemImage: "mic")
                Label("语音识别 · \(speechLabel)", systemImage: "waveform")
                Button("打开系统隐私设置", systemImage: "arrow.up.right") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension") {
                        openURL(url)
                    }
                }
                .assistantGlassButton()
            }
            Divider()
            Text("麦克风在语音会话的聆听阶段使用。设备支持时在本机识别中文，否则由 Apple 语音识别服务处理。")
            Text("知乎直答会收到本轮请求和相关文档内容，用于生成回答与稿件。")
        }
        .font(.callout)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
            speech = SFSpeechRecognizer.authorizationStatus()
        }
    }

    private var microphoneLabel: String {
        switch microphone {
        case .authorized: "已允许"
        case .notDetermined: "尚未申请"
        default: "未允许"
        }
    }

    private var speechLabel: String {
        switch speech {
        case .authorized: "已允许"
        case .notDetermined: "尚未申请"
        default: "未允许"
        }
    }
}
