import SwiftUI
import AVFoundation
import Speech

public struct QuickConfigView: View {
    private let coordinator: FlowCoordinator
    private let session: AssistantSession?
    @ObservedObject private var preferences: AppPreferences
    @State private var selected: Page = .onlineModel

    private enum Page: String, CaseIterable, Identifiable {
        case onlineModel = "在线模型"
        case voice = "语音与音色"
        case memory = "长期记忆"
        case connection = "知乎连接"
        case appearance = "外观"
        case privacy = "隐私与权限"

        var id: Self { self }

        var icon: String {
            switch self {
            case .onlineModel: "cpu"
            case .voice: "speaker.wave.2"
            case .memory: "brain.head.profile"
            case .connection: "link"
            case .appearance: "macwindow"
            case .privacy: "lock.shield"
            }
        }
    }

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
        self.session = nil
        self.preferences = coordinator.preferences
    }

    init(coordinator: FlowCoordinator, session: AssistantSession?) {
        self.coordinator = coordinator
        self.session = session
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
                    case .onlineModel:
                        OnlineModelSettings(preferences: preferences)
                    case .voice:
                        VoiceAndSpeechSettings(preferences: preferences)
                    case .memory:
                        LongTermMemorySettings(session: session)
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

private struct OnlineModelSettings: View {
    @ObservedObject var preferences: AppPreferences
    @State private var apiKeyInput = ""
    @State private var maskedKey: String?
    @State private var status: String?
    @State private var testTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            Toggle("优先使用在线对话模型（流式自然聊天，未配置时回退知乎直答）", isOn: $preferences.useOnlineLLM)
                .toggleStyle(.switch)

            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("服务预设").font(.headline)
                Picker("服务预设", selection: Binding(
                    get: { preferences.onlineLLMPreset },
                    set: { preferences.applyOnlineLLMPreset($0) }
                )) {
                    ForEach(OnlineLLMProviderPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.large)
            }

            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("接口地址（Base URL）").font(.headline)
                TextField("例如 https://api.deepseek.com/v1", text: $preferences.onlineLLMBaseURL)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)

                Text("模型名称（Model）").font(.headline)
                    .padding(.top, 4)
                TextField("例如 deepseek-chat / qwen-plus / gpt-4o-mini", text: $preferences.onlineLLMModel)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
            }

            Divider()

            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("API Key").font(.headline)
                    Spacer()
                    Text(maskedKey ?? "未配置")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text("凭证仅保存在 macOS 系统钥匙串。聊到具体问题时仍会自动按需检索知乎语料。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: KanshanTheme.controlSpacing) {
                    SecureField("输入在线模型 API Key", text: $apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit(saveKey)
                    Button("保存", action: saveKey)
                        .assistantGlassButton(prominent: true)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                HStack(spacing: KanshanTheme.controlSpacing) {
                    if maskedKey != nil {
                        Button("清除 Key", action: clearKey)
                            .assistantGlassButton()
                    }
                    Spacer(minLength: 0)
                    Button(testTask == nil ? "测试对话连接" : "测试中…", systemImage: "bolt.horizontal", action: testConnection)
                        .assistantGlassButton()
                        .disabled(testTask != nil || maskedKey == nil)
                }
                if let status {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .onAppear { maskedKey = KeychainHelper.loadOnlineLLMAPIKey().map(KeychainHelper.maskedPreview) }
        .onDisappear { testTask?.cancel(); testTask = nil }
    }

    private func saveKey() {
        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard KeychainHelper.saveOnlineLLMAPIKey(key) else {
            status = "API Key 保存失败，请检查系统钥匙串。"
            return
        }
        maskedKey = KeychainHelper.maskedPreview(key)
        apiKeyInput = ""
        status = "已保存到钥匙串。"
    }

    private func clearKey() {
        testTask?.cancel()
        testTask = nil
        guard KeychainHelper.deleteOnlineLLMAPIKey() else {
            status = "清除失败，请检查系统钥匙串。"
            return
        }
        maskedKey = nil
        status = "已清除在线模型 API Key。"
    }

    private func testConnection() {
        guard testTask == nil, let key = KeychainHelper.loadOnlineLLMAPIKey() else { return }
        let config = OpenAICompatibleChatService.Configuration(
            baseURL: preferences.onlineLLMBaseURL,
            model: preferences.onlineLLMModel,
            apiKey: key
        )
        guard config.isReady else {
            status = "请先填写完整的 Base URL 和模型名称。"
            return
        }
        status = "正在测试连接…"
        testTask = Task { @MainActor in
            let service = OpenAICompatibleChatService()
            do {
                let reply = try await service.complete(
                    system: "你叫看山，用一句极简短的中文向用户打招呼（不超过15字）。",
                    messages: [.init(role: "user", content: "你好")],
                    config: config,
                    temperature: 0.7
                )
                guard !Task.isCancelled else { return }
                status = "连接成功：\(reply)"
            } catch {
                guard !Task.isCancelled else { return }
                status = error.localizedDescription
            }
            testTask = nil
        }
    }
}

private struct VoiceAndSpeechSettings: View {
    @ObservedObject var preferences: AppPreferences
    @State private var ttsKeyInput = ""
    @State private var maskedTTSKey: String?
    @State private var previewStatus: String?
    @State private var isPreviewing = false
    @State private var previewVoice = AssistantVoice()

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                Text("语音引擎").font(.headline)
                Picker("语音引擎", selection: $preferences.ttsEngineMode) {
                    ForEach(TTSEngineMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .controlSize(.large)
                Text("推荐使用「在线神经语音（免 Key）」，零配置即可获得自然中文音色；网络不可用时会自动无感回退本机语音。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if preferences.ttsEngineMode == .edgeNeural {
                VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                    Text("中文神经音色").font(.headline)
                    Picker("中文神经音色", selection: $preferences.edgeVoice) {
                        ForEach(EdgeNeuralVoice.allCases) { voice in
                            Text(voice.displayName).tag(voice)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.large)
                }
            } else if preferences.ttsEngineMode == .openAICompatible {
                VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                    Text("TTS 接口地址（Base URL）").font(.headline)
                    TextField("例如 https://api.openai.com/v1", text: $preferences.openAITTSBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                    HStack(spacing: KanshanTheme.controlSpacing) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("模型").font(.callout.weight(.medium))
                            TextField("tts-1", text: $preferences.openAITTSModel)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("音色").font(.callout.weight(.medium))
                            TextField("nova", text: $preferences.openAITTSVoice)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("独立 TTS API Key（留空自动复用在线模型 Key）").font(.callout.weight(.medium))
                        Spacer()
                        Text(maskedTTSKey ?? "复用对话 Key")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: KanshanTheme.controlSpacing) {
                        SecureField("可选：输入独立 TTS API Key", text: $ttsKeyInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveTTSKey)
                        Button("保存", action: saveTTSKey)
                            .assistantGlassButton(prominent: true)
                            .disabled(ttsKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if maskedTTSKey != nil {
                            Button("清除", action: clearTTSKey)
                                .assistantGlassButton()
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                HStack {
                    Text("朗读语速").font(.headline)
                    Spacer()
                    Text(String(format: "%.2fx", preferences.speechRate))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $preferences.speechRate, in: 0.75...1.35, step: 0.05)
                HStack {
                    Text("稍慢").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("标准 1.0x").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("偏快").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: KanshanTheme.controlSpacing) {
                Button(isPreviewing ? "停止试听" : "试听当前音色", systemImage: isPreviewing ? "stop.fill" : "play.fill") {
                    togglePreview()
                }
                .assistantGlassButton(prominent: true)
                if let previewStatus {
                    Text(previewStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { maskedTTSKey = KeychainHelper.loadOnlineTTSAPIKey().map(KeychainHelper.maskedPreview) }
        .onDisappear { previewVoice.stopSpeaking(); isPreviewing = false }
    }

    private func togglePreview() {
        if isPreviewing {
            previewVoice.stopSpeaking()
            isPreviewing = false
            previewStatus = nil
            return
        }
        isPreviewing = true
        previewStatus = "正在播放试听…"
        let ttsKey = KeychainHelper.loadOnlineTTSAPIKey() ?? KeychainHelper.loadOnlineLLMAPIKey()
        let options = OnlineSpeechService.RequestOptions(
            engineMode: preferences.ttsEngineMode,
            edgeVoice: preferences.edgeVoice,
            speechRate: preferences.speechRate,
            openAIBaseURL: preferences.openAITTSBaseURL,
            openAIModel: preferences.openAITTSModel,
            openAIVoice: preferences.openAITTSVoice,
            openAIAPIKey: ttsKey
        )
        let sample = "\(ConversationRouter.TimePeriod.current().label)好呀！我是看山，有什么想跟我聊的或者要帮忙的事，尽管吩咐。"
        previewVoice.speak(
            sample,
            options: options,
            onSourceResolved: { source in
                previewStatus = "正在播放：\(source)"
            },
            completion: {
                isPreviewing = false
                previewStatus = "试听完成"
            }
        )
    }

    private func saveTTSKey() {
        let key = ttsKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if KeychainHelper.saveOnlineTTSAPIKey(key) {
            maskedTTSKey = KeychainHelper.maskedPreview(key)
            ttsKeyInput = ""
        }
    }

    private func clearTTSKey() {
        if KeychainHelper.deleteOnlineTTSAPIKey() {
            maskedTTSKey = nil
        }
    }
}

private struct LongTermMemorySettings: View {
    let session: AssistantSession?
    private let store = PersonalMemoryStore()
    @State private var newMemory = ""
    @State private var personalItems: [PersonalMemoryStore.Item] = []
    @State private var projectPrefs: [String] = []
    @State private var projectDeliveries: [AssistantMemory.Record] = []
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("个人长期记忆").font(.headline)
                    Spacer()
                    Text(session?.loggedIn == true ? "已按知乎账号隔离" : "本地访客空间")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("跨会话永久保存在本机，日常聊天与知乎问答都会自动记住。你也可以在聊天中直接说「记住…」「忘掉…」。")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: KanshanTheme.controlSpacing) {
                    TextField("例如：我叫小明，平时写 Swift 和 macOS 应用，回答尽量简短直接", text: $newMemory)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit(addItem)
                    Button("添加", action: addItem)
                        .assistantGlassButton(prominent: true)
                        .disabled(newMemory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if personalItems.isEmpty {
                    Text("还没有保存任何个人长期记忆。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(personalItems) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Text("• \(item.content)")
                                    .font(.callout)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                Button {
                                    deleteItem(item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("删除这条记忆")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    HStack {
                        Spacer()
                        Button("清空个人记忆", role: .destructive, action: clearPersonal)
                            .assistantGlassButton()
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("当前项目记忆").font(.headline)
                    Spacer()
                    Text(session?.directory ?? "未授权目录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if projectPrefs.isEmpty && projectDeliveries.isEmpty {
                    Text("登录后选择授权目录，说「记住这个项目…」或保存交付稿件时会自动记录在这里。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    if !projectPrefs.isEmpty {
                        Text("项目约定").font(.subheadline.weight(.medium))
                        ForEach(projectPrefs, id: \.self) { pref in
                            HStack(alignment: .top, spacing: 10) {
                                Text("• \(pref)")
                                    .font(.callout)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    session?.removeProjectPreference(pref)
                                    refresh()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    if !projectDeliveries.isEmpty {
                        Text("最近交付稿件").font(.subheadline.weight(.medium))
                            .padding(.top, 4)
                        ForEach(Array(projectDeliveries.suffix(5).reversed().enumerated()), id: \.offset) { _, record in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.filename)
                                    .font(.callout.weight(.medium))
                                if !record.task.isEmpty {
                                    Text(record.task)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button("清空当前项目记忆", role: .destructive) {
                            session?.clearProjectMemory()
                            refresh()
                            status = "已清空当前项目记忆。"
                        }
                        .assistantGlassButton()
                    }
                }
            }

            if let status {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        if let session {
            session.reloadMemories()
            personalItems = session.personalMemories
            projectPrefs = session.projectPreferences
            projectDeliveries = session.projectDeliveries
        } else {
            personalItems = (try? store.load(accountID: nil)) ?? []
            projectPrefs = []
            projectDeliveries = []
        }
    }

    private func addItem() {
        let trimmed = newMemory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let session {
            session.addPersonalMemory(trimmed)
        } else {
            _ = try? store.add(trimmed, accountID: nil)
        }
        newMemory = ""
        refresh()
        status = "已保存到长期记忆。"
    }

    private func deleteItem(_ id: UUID) {
        if let session {
            session.removePersonalMemory(id: id)
        } else {
            try? store.remove(id: id, accountID: nil)
        }
        refresh()
    }

    private func clearPersonal() {
        if let session {
            session.clearPersonalMemories()
        } else {
            try? store.clear(accountID: nil)
        }
        refresh()
        status = "已清空个人长期记忆。"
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
                Text("已通过知乎登录时可直接使用知乎搜索与直答，无需手动配置 Access Secret；如需使用个人独立额度，可在此填写覆盖。")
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
