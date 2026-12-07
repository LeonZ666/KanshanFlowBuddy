import AppKit
import SwiftUI

@MainActor
final class AssistantSession: ObservableObject {
    struct ChatTurn: Identifiable, Equatable {
        enum Role: Equatable {
            case user
            case assistant
        }

        let id: UUID
        let role: Role
        let text: String
        let usedZhihu: Bool

        init(id: UUID = UUID(), role: Role, text: String, usedZhihu: Bool = false) {
            self.id = id
            self.role = role
            self.text = text
            self.usedZhihu = usedZhihu
        }
    }

    enum Phase: String {
        case idle = "会话已结束"
        case listening = "正在听"
        case processing = "正在想"
        case speaking = "正在说"
        case paused = "已暂停"
    }

    var petActivity: LivingKanshanView.Activity {
        switch phase {
        case .idle: .resting
        case .listening: .listening
        case .processing: .thinking
        case .speaking: .speaking
        case .paused: .paused
        }
    }

    var welcomeTitle: String {
        ConversationRouter.TimePeriod.current().welcomeTitle
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var directory: String?
    @Published private(set) var transcript = ""
    @Published private(set) var message = "随便聊聊，或者直接说说想解决的问题。"
    @Published private(set) var turns: [ChatTurn] = []
    @Published private(set) var draft = ""
    @Published private(set) var sources: [AssistantEvidence] = []
    @Published private(set) var savedFile: URL?
    @Published private(set) var proposedSave: String?
    @Published private(set) var loggedIn = false
    @Published private(set) var personalMemories: [PersonalMemoryStore.Item] = []
    @Published private(set) var projectPreferences: [String] = []
    @Published private(set) var projectDeliveries: [AssistantMemory.Record] = []
    @Published var typedText = ""

    private let account = AssistantAccount()
    private let memory = AssistantMemory()
    private let personalMemory = PersonalMemoryStore()
    private let voice = AssistantVoice()
    private let workspace = AssistantWorkspace()
    private let research: AssistantResearch
    private let preferences: AppPreferences
    private var task: Task<Void, Never>?
    private var requestID = UUID()
    private var voiceEnabled = false
    private var history: [String] = []
    private var greetingCount = 0
    private var sourceText: String?
    private var taskSummary = ""
    private var zhihuUserContext: AssistantAccount.UserContext?
    var openSettings: (() -> Void)?

    init(coordinator: FlowCoordinator) {
        research = AssistantResearch(search: coordinator.searchService)
        preferences = coordinator.preferences
        directory = workspace.root?.lastPathComponent
        loggedIn = account.accountID != nil
        reloadMemories()
        if loggedIn {
            refreshZhihuUserContext()
        }
        voice.onPartial = { [weak self] in self?.transcript = $0 }
        voice.onTurn = { [weak self] in self?.submit($0) }
        voice.onError = { [weak self] error in
            self?.phase = .paused
            self?.message = error
        }
    }

    func start() {
        guard phase == .idle else { return }
        phase = .paused
        let id = requestID
        task = Task { [weak self] in
            guard let self else { return }
            let granted = await self.voice.authorize()
            guard self.requestID == id, !Task.isCancelled else { return }
            self.voiceEnabled = granted
            if granted {
                self.resume()
            } else {
                self.message = "请在系统设置中开启麦克风和语音识别，或输入文字。"
            }
        }
    }

    func resume() {
        if phase == .idle { start(); return }
        cancelCurrent()
        guard voiceEnabled else {
            phase = .idle
            start()
            return
        }
        transcript = ""
        phase = .listening
        voice.listen()
    }

    func end() {
        cancelCurrent()
        voiceEnabled = false
        account.cancel()
        taskSummary = ""
        phase = .idle
        history = []
        turns = []
        sourceText = nil
        draft = ""
        sources = []
        savedFile = nil
        proposedSave = nil
        typedText = ""
        transcript = ""
        message = "随便聊聊，或者直接说说想解决的问题。"
    }

    func login() {
        cancelCurrent()
        phase = .paused
        account.login { [weak self] error in
            guard let self else { return }
            self.loggedIn = self.account.accountID != nil
            self.reloadMemories()
            if self.loggedIn {
                self.refreshZhihuUserContext()
            }
            self.report(error ?? "已通过知乎登录，已切换到你的专属长期记忆空间。")
        }
    }

    func logout() {
        if account.logout() {
            end()
            loggedIn = false
            zhihuUserContext = nil
            reloadMemories()
            message = "已退出知乎账号。"
        } else {
            message = "退出失败，请重试。"
        }
    }

    func refreshZhihuUserContext() {
        Task { [weak self] in
            guard let self else { return }
            let context = await self.account.fetchUserContext()
            self.zhihuUserContext = context
        }
    }

    func reloadMemories() {
        personalMemories = (try? personalMemory.load(accountID: account.accountID)) ?? []
        if let accountID = account.accountID, let folder = workspace.root,
           let project = try? memory.load(account: accountID, directory: folder) {
            projectPreferences = project.preferences
            projectDeliveries = project.deliveries
        } else {
            projectPreferences = []
            projectDeliveries = []
        }
    }

    func addPersonalMemory(_ text: String) {
        _ = try? personalMemory.add(text, accountID: account.accountID)
        reloadMemories()
    }

    func removePersonalMemory(id: UUID) {
        try? personalMemory.remove(id: id, accountID: account.accountID)
        reloadMemories()
    }

    func clearPersonalMemories() {
        try? personalMemory.clear(accountID: account.accountID)
        reloadMemories()
    }

    func removeProjectPreference(_ preference: String) {
        guard let accountID = account.accountID, let folder = workspace.root else { return }
        if var project = try? memory.load(account: accountID, directory: folder) {
            project.preferences.removeAll { $0 == preference }
            try? memory.save(project, account: accountID, directory: folder)
            reloadMemories()
        }
    }

    func clearProjectMemory() {
        guard let accountID = account.accountID, let folder = workspace.root else { return }
        try? memory.delete(account: accountID, directory: folder)
        reloadMemories()
    }

    func dismissDraftToChat() {
        draft = ""
        sources = []
        proposedSave = nil
        savedFile = nil
    }

    private func handleMemoryCommand(_ command: String, rawInput: String) -> Bool {
        let query = ["你记住了什么", "查看项目记忆", "查看记忆", "查看长期记忆", "你记得什么"].contains(command)
        let resetProject = command == "删除本项目记忆"
        let resetPersonal = ["清空长期记忆", "删除长期记忆", "清空个人记忆", "清空记忆"].contains(command)
        let restore = ["恢复上次稿件", "打开上次稿件", "接着改上次那版", "接着改上次的稿"].contains(command)

        let forgetPrefixes = ["忘掉", "忘记", "删除记忆"]
        let forgetPrefix = forgetPrefixes.first { command.hasPrefix($0) }

        let rememberPrefixes = ["帮我记住", "请记住", "记住", "记一下", "更正项目偏好"]
        let rememberPrefix = rememberPrefixes.first { command.hasPrefix($0) }

        guard query || resetProject || resetPersonal || restore || forgetPrefix != nil || rememberPrefix != nil else {
            return false
        }

        appendTurn(role: .user, text: rawInput)

        if resetPersonal {
            clearPersonalMemories()
            let reply = "好的，已经帮你清空个人长期记忆了。"
            appendTurn(role: .assistant, text: reply)
            report(reply)
            return true
        }

        if let forgetPrefix {
            let keyword = String(command.dropFirst(forgetPrefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !keyword.isEmpty else {
                let reply = "你想让我忘掉哪一条记忆呢？"
                appendTurn(role: .assistant, text: reply)
                report(reply)
                return true
            }
            let removed = (try? personalMemory.removeMatching(keyword, accountID: account.accountID)) ?? 0
            reloadMemories()
            let reply = removed > 0 ? "好的，已经把关于「\(keyword)」的记忆删掉了。" : "我这边好像还没记过关于「\(keyword)」的内容。"
            appendTurn(role: .assistant, text: reply)
            report(reply)
            return true
        }

        if resetProject || restore {
            guard let accountID = account.accountID, let folder = workspace.root else {
                let reply = "项目记忆和上次稿件需要先登录知乎账号并选择授权目录。"
                appendTurn(role: .assistant, text: reply)
                report(reply)
                return true
            }
            do {
                if resetProject {
                    try memory.delete(account: accountID, directory: folder)
                    reloadMemories()
                    let reply = "已清除当前项目的记忆。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                    return true
                }
                let project = try memory.load(account: accountID, directory: folder)
                guard let delivery = project.latest else {
                    let reply = "这个项目还没有交付记录。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                    return true
                }
                do {
                    let previousDraft = try workspace.read(delivery.filename)
                    sourceText = previousDraft
                    draft = previousDraft
                    sources = []
                    savedFile = nil
                    taskSummary = delivery.task
                    let reply = "已打开\(delivery.filename)。你想从哪里继续改？"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                } catch {
                    let reply = "找不到上次保存的稿件，请检查文件是否仍在授权目录。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                }
            } catch {
                let reply = "项目记忆暂时无法读取。"
                appendTurn(role: .assistant, text: reply)
                report(reply)
            }
            return true
        }

        if query {
            reloadMemories()
            var parts: [String] = []
            if !personalMemories.isEmpty {
                let summary = personalMemories.suffix(5).map(\.content).joined(separator: "；")
                parts.append("关于你我记着：\(summary)。")
            }
            if !projectPreferences.isEmpty {
                parts.append("当前项目约定：\(projectPreferences.joined(separator: "；"))。")
            }
            let recentFiles = projectDeliveries.suffix(3).reversed().map(\.filename)
            if !recentFiles.isEmpty {
                parts.append("最近交付：\(recentFiles.joined(separator: "、"))。")
            }
            let reply = parts.isEmpty
                ? "我目前还没记下特别的内容。你可以随时对我说「记住我叫什么」或「记住回答简短点」，也可以在设置里的「长期记忆」管理。"
                : parts.joined(separator: " ")
            appendTurn(role: .assistant, text: reply)
            report(reply)
            return true
        }

        if let rememberPrefix {
            let content = String(command.dropFirst(rememberPrefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !content.isEmpty else {
                let reply = "你希望我记住什么呀？直接告诉我就可以。"
                appendTurn(role: .assistant, text: reply)
                report(reply)
                return true
            }
            let isExplicitProject = rememberPrefix == "更正项目偏好"
                || content.hasPrefix("本项目")
                || content.hasPrefix("这个项目")
            if isExplicitProject, let accountID = account.accountID, let folder = workspace.root {
                do {
                    var project = try memory.load(account: accountID, directory: folder)
                    if rememberPrefix == "更正项目偏好" { project.preferences = [] }
                    if !project.preferences.contains(content) { project.preferences.append(content) }
                    try memory.save(project, account: accountID, directory: folder)
                    reloadMemories()
                    let reply = "好嘞，已经记到当前项目里了：\(content)。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                } catch {
                    let reply = "项目记忆暂时无法保存。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                }
            } else {
                do {
                    _ = try personalMemory.add(content, accountID: account.accountID)
                    reloadMemories()
                    let reply = "好嘞，我记住了：\(content)。以后聊天都会记得的。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                } catch {
                    let reply = "刚刚没存上这条记忆，可以再说一次试试。"
                    appendTurn(role: .assistant, text: reply)
                    report(reply)
                }
            }
            return true
        }
        return false
    }

    func selectDirectory() {
        cancelCurrent()
        phase = .paused
        do {
            if try workspace.select() {
                directory = workspace.root?.lastPathComponent
                sourceText = nil
                proposedSave = nil
                reloadMemories()
                message = "目录已授权。你可以继续说要读取或保存的文件。"
            }
        } catch {
            message = "目录授权失败。"
        }
        if voiceEnabled { resume() }
    }

    func revokeDirectory() {
        cancelCurrent()
        workspace.revoke()
        directory = nil
        sourceText = nil
        proposedSave = nil
        reloadMemories()
        phase = .paused
        message = "已撤销目录授权。"
    }

    func sendTyped() {
        let text = typedText
        typedText = ""
        submit(text)
    }

    private func submit(_ text: String) {
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return }
        cancelCurrent()
        transcript = spoken
        let command = spoken.trimmingCharacters(in: .punctuationCharacters)
        if ["结束对话", "结束会话", "结束"].contains(command) { end(); return }
        if ["确认保存", "确认", "保存吧"].contains(command), proposedSave != nil {
            confirmSave()
            return
        }
        proposedSave = nil
        if handleMemoryCommand(command, rawInput: spoken) { return }
        if ["看看我的知乎收藏", "我的知乎收藏", "我最近收藏了什么", "看看我的知乎创作", "我的知乎创作"].contains(command) {
            handleZhihuContextQuery(rawInput: spoken)
            return
        }
        if ["授权目录", "选择目录", "选择授权目录"].contains(command) {
            selectDirectory()
            return
        }

        // 1. 纯问候 / 呼唤：零延迟本地自然回应（按当前时段问好）
        let route = ConversationRouter.route(spoken, hasActiveDraft: !draft.isEmpty, variantIndex: greetingCount)
        if case let .instantGreeting(reply) = route {
            greetingCount += 1
            appendTurn(role: .user, text: spoken)
            appendTurn(role: .assistant, text: reply)
            remember(spoken, reply: reply)
            report(reply)
            return
        }

        let onlineConfig = currentOnlineLLMConfig()
        let zhihuCredential = currentZhihuCredential()

        guard onlineConfig != nil || zhihuCredential != nil else {
            report("请先在右上角用知乎账号登录，或在设置中配置在线模型 API Key，然后重试。")
            return
        }

        appendTurn(role: .user, text: spoken)
        phase = .processing
        message = "正在想…"
        let id = requestID
        task = Task { [weak self] in
            guard let self else { return }
            do {
                switch route {
                case .casualChat:
                    let streamingTurnID: UUID? = onlineConfig != nil ? self.appendStreamingAssistantTurn() : nil
                    let currentMemories = self.personalMemories.map(\.content)
                    let reply = try await self.research.chat(
                        input: spoken,
                        history: self.history,
                        timePeriod: .current(),
                        memories: currentMemories,
                        onlineConfig: onlineConfig,
                        credential: zhihuCredential,
                        onDelta: streamingTurnID.map { targetID in
                            { @Sendable [weak self] partial in
                                await MainActor.run {
                                    guard let self, self.requestID == id else { return }
                                    self.updateTurnText(id: targetID, text: partial)
                                }
                            }
                        }
                    )
                    try self.check(id)
                    if let streamingTurnID {
                        self.updateTurnText(id: streamingTurnID, text: reply)
                    } else {
                        self.appendTurn(role: .assistant, text: reply)
                    }
                    self.remember(spoken, reply: reply)
                    self.report(reply)
                case .needsPlanning, .instantGreeting:
                    try await self.process(spoken, onlineConfig: onlineConfig, credential: zhihuCredential, id: id)
                }
            } catch {
                guard self.requestID == id, !Task.isCancelled else { return }
                let fallbackMessage: String
                if let onlineError = error as? OpenAICompatibleChatService.ServiceError {
                    fallbackMessage = onlineError.localizedDescription
                } else if let researchError = error as? AssistantResearchError {
                    fallbackMessage = researchError.localizedDescription
                } else if let workspaceError = error as? AssistantWorkspace.WorkspaceError {
                    fallbackMessage = workspaceError.localizedDescription
                } else {
                    fallbackMessage = "刚刚没接上，可以再说一次试试。"
                }
                self.removeEmptyStreamingTurnIfNeeded()
                self.appendTurn(role: .assistant, text: fallbackMessage)
                self.report(fallbackMessage)
            }
        }
    }

    private func process(
        _ text: String,
        onlineConfig: OpenAICompatibleChatService.Configuration?,
        credential: ZhihuAuthCredential?,
        id: UUID
    ) async throws {
        let files = try workspace.files()
        let model = preferences.zhidaModel
        let project: AssistantMemory.Project?
        if let accountID = account.accountID, let folder = workspace.root {
            project = try? memory.load(account: accountID, directory: folder)
        } else {
            project = nil
        }
        let zhihuProfileSummary = zhihuUserContext?.promptSummary() ?? ""
        let context = """
        当前时段：\(ConversationRouter.TimePeriod.current().label)
        当前请求：\(text)
        用户个人长期记忆：\(personalMemories.map(\.content).joined(separator: "；"))
        用户知乎创作与收藏线索：\(zhihuProfileSummary)
        授权目录中的文件：\(files.prefix(150).joined(separator: "、"))
        当前稿件：\(draft)
        项目偏好：\(project?.preferences.joined(separator: "、") ?? "")
        最近交付文件（由新到旧）：\(project?.deliveries.suffix(3).reversed().map(\.filename).joined(separator: "、") ?? "")
        最近对话：\(history.suffix(8).joined(separator: "\n"))
        """
        let plan = try await research.plan(context: context, model: model, onlineConfig: onlineConfig, credential: credential)
        try check(id)
        if let chatReply = plan.chatReply?.trimmingCharacters(in: .whitespacesAndNewlines),
           !chatReply.isEmpty,
           plan.queries.isEmpty,
           plan.file == nil,
           plan.saveOnly != true {
            let cleaned = AssistantResearch.cleanSpokenText(chatReply)
            appendTurn(role: .assistant, text: cleaned)
            remember(text, reply: cleaned)
            report(cleaned)
            return
        }
        if let clarification = plan.clarification, !clarification.isEmpty {
            appendTurn(role: .assistant, text: clarification)
            remember(text, reply: clarification)
            report(clarification)
            return
        }
        let requestsSave = text.contains("保存") || text.contains("另存")
        if plan.saveOnly == true, let name = plan.saveName, !draft.isEmpty, requestsSave {
            guard directory != nil else { throw AssistantWorkspace.WorkspaceError.noDirectory }
            guard AssistantWorkspace.validName(name), AssistantWorkspace.supported(name) else {
                throw AssistantWorkspace.WorkspaceError.invalidFilename
            }
            proposedSave = name
            let prompt = "将另存为\(name)。请说确认保存。"
            appendTurn(role: .assistant, text: prompt)
            report(prompt)
            return
        }
        if let file = plan.file {
            guard files.contains(file) else { throw AssistantWorkspace.WorkspaceError.invalidFilename }
            sourceText = try workspace.read(file)
        }
        var warning: String?
        var evidence = sources
        var searchedZhihu = false
        if !plan.queries.isEmpty, let credential {
            searchedZhihu = true
            message = "去知乎翻翻相关经验…"
            let result = try await research.collect(plan.queries, credential: credential)
            try check(id)
            evidence = Array(result.0.prefix(10))
            if evidence.isEmpty { warning = "这次没有获取到可核对的知乎来源。" }
            else if result.1 > 0 { warning = "部分检索未成功，回答基于已取得的资料。" }
        }
        let result = try await research.reply(
            context: context,
            fileText: sourceText,
            evidence: evidence,
            model: model,
            onlineConfig: onlineConfig,
            credential: credential
        )
        try check(id)
        if let newDraft = result.draft, !newDraft.isEmpty {
            if taskSummary.isEmpty { taskSummary = String(text.prefix(240)) }
            draft = newDraft
            savedFile = nil
            sources = evidence
        }
        var savePrompt: String?
        if let plannedName = plan.saveName, requestsSave, let newDraft = result.draft, !newDraft.isEmpty {
            if directory == nil {
                savePrompt = "选定授权目录后即可保存。"
            } else if AssistantWorkspace.validName(plannedName), AssistantWorkspace.supported(plannedName) {
                proposedSave = plannedName
                savePrompt = "将另存为\(plannedName)。请说确认保存。"
            }
        }
        let reply = [warning, result.spoken, savePrompt].compactMap { $0 }.joined(separator: " ")
        appendTurn(role: .assistant, text: reply, usedZhihu: searchedZhihu && !evidence.isEmpty)
        remember(text, reply: reply)
        report(reply)
    }

    func confirmSave() {
        guard let name = proposedSave, !draft.isEmpty else { return }
        cancelCurrent()
        do {
            let output = draftWithReferences(filename: name)
            let file = try workspace.save(output, as: name)
            proposedSave = nil
            savedFile = file
            var result = "已保存新文件：\(file.lastPathComponent)。"
            if let accountID = account.accountID, let folder = workspace.root {
                do {
                    var project = try memory.load(account: accountID, directory: folder)
                    project.deliveries.append(.init(task: taskSummary, filename: file.lastPathComponent, sources: sources.map(\.url)))
                    try memory.save(project, account: accountID, directory: folder)
                    reloadMemories()
                } catch {
                    result += "交付记录未能保存。"
                }
            }
            report(result)
        } catch {
            report("保存失败。草稿仍在，可以重新确认保存。")
        }
    }

    private func draftWithReferences(filename: String) -> String {
        guard !sources.isEmpty else { return draft }
        let markdown = filename.lowercased().hasSuffix(".md")
        let references = sources.enumerated().map { index, source in
            let label = source.author.isEmpty ? source.title : "\(source.title) · \(source.author)"
            return "[\(index + 1)] \(label) \(source.url.absoluteString)"
        }
        let heading = markdown ? "## 知乎来源" : "知乎来源"
        return draft + "\n\n" + heading + "\n\n" + references.joined(separator: "\n")
    }

    func proposeSave() {
        guard !draft.isEmpty else { return }
        guard directory != nil else { selectDirectory(); return }
        cancelCurrent()
        proposedSave = "看山稿件.md"
        report("将另存为看山稿件.md。请说确认保存。")
    }

    private func appendTurn(role: ChatTurn.Role, text: String, usedZhihu: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        turns.append(ChatTurn(role: role, text: trimmed, usedZhihu: usedZhihu))
        if turns.count > 40 {
            turns = Array(turns.suffix(40))
        }
    }

    private func appendStreamingAssistantTurn() -> UUID {
        let turn = ChatTurn(role: .assistant, text: "", usedZhihu: false)
        turns.append(turn)
        if turns.count > 40 {
            turns = Array(turns.suffix(40))
        }
        return turn.id
    }

    private func updateTurnText(id: UUID, text: String) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        let existing = turns[index]
        turns[index] = ChatTurn(id: existing.id, role: existing.role, text: text, usedZhihu: existing.usedZhihu)
    }

    private func removeEmptyStreamingTurnIfNeeded() {
        turns.removeAll { $0.role == .assistant && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func currentZhihuCredential() -> ZhihuAuthCredential? {
        if let secret = KeychainHelper.loadAccessSecret(), !secret.isEmpty {
            return .directSecret(secret)
        }
        return account.proxyCredential
    }

    private func currentOnlineLLMConfig() -> OpenAICompatibleChatService.Configuration? {
        guard preferences.useOnlineLLM,
              let apiKey = KeychainHelper.loadOnlineLLMAPIKey(),
              !apiKey.isEmpty else {
            return nil
        }
        let config = OpenAICompatibleChatService.Configuration(
            baseURL: preferences.onlineLLMBaseURL,
            model: preferences.onlineLLMModel,
            apiKey: apiKey
        )
        return config.isReady ? config : nil
    }

    private func currentSpeechOptions() -> OnlineSpeechService.RequestOptions {
        let ttsKey = KeychainHelper.loadOnlineTTSAPIKey() ?? KeychainHelper.loadOnlineLLMAPIKey()
        return OnlineSpeechService.RequestOptions(
            engineMode: preferences.ttsEngineMode,
            edgeVoice: preferences.edgeVoice,
            speechRate: preferences.speechRate,
            openAIBaseURL: preferences.openAITTSBaseURL,
            openAIModel: preferences.openAITTSModel,
            openAIVoice: preferences.openAITTSVoice,
            openAIAPIKey: ttsKey
        )
    }

    private func handleZhihuContextQuery(rawInput: String) {
        appendTurn(role: .user, text: rawInput)
        guard loggedIn else {
            let reply = "先在右上角菜单用知乎账号登录后，我才能帮你读取收藏夹和创作记录。"
            appendTurn(role: .assistant, text: reply)
            report(reply)
            return
        }
        phase = .processing
        message = "正在同步你的知乎创作与收藏…"
        let id = requestID
        task = Task { [weak self] in
            guard let self else { return }
            let fetched = await self.account.fetchUserContext()
            guard self.requestID == id, !Task.isCancelled else { return }
            self.zhihuUserContext = fetched
            let reply: String
            if let fetched, !fetched.isEmpty {
                reply = "我帮你看了一下，\(fetched.promptSummary(limit: 3))。想基于哪一条接着聊或写点什么？"
            } else {
                reply = "暂时没拉到你的知乎收藏或创作数据，可能是登录会话过期或服务端尚未更新，重新用知乎登录一次再试试。"
            }
            self.appendTurn(role: .assistant, text: reply)
            self.remember(rawInput, reply: reply)
            self.report(reply)
        }
    }

    private func remember(_ input: String, reply: String) {
        history = Array((history + ["用户：\(input)", "看山：\(reply)"]).suffix(8))
    }

    private func report(_ text: String) {
        message = text
        guard voiceEnabled else { phase = .paused; return }
        phase = .speaking
        voice.speak(String(text.prefix(450)), options: currentSpeechOptions()) { [weak self] in
            self?.resume()
        }
    }

    private func cancelCurrent() {
        requestID = UUID()
        task?.cancel()
        task = nil
        voice.stopListening()
        voice.stopSpeaking()
    }

    private func check(_ id: UUID) throws {
        guard id == requestID else { throw CancellationError() }
        try Task.checkCancellation()
    }
}
