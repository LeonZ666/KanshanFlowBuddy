import AppKit
import SwiftUI

@MainActor
final class AssistantSession: ObservableObject {
    enum Phase: String {
        case idle = "会话已结束"
        case listening = "正在听"
        case processing = "正在处理"
        case speaking = "正在播报"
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

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var directory: String?
    @Published private(set) var transcript = ""
    @Published private(set) var message = "说出你想解决的问题，或告诉我想写什么。"
    @Published private(set) var draft = ""
    @Published private(set) var sources: [AssistantEvidence] = []
    @Published private(set) var savedFile: URL?
    @Published private(set) var proposedSave: String?
    @Published private(set) var loggedIn = false
    @Published var typedText = ""

    private let account = AssistantAccount()
    private let memory = AssistantMemory()
    private let voice = AssistantVoice()
    private let workspace = AssistantWorkspace()
    private let research: AssistantResearch
    private let preferences: AppPreferences
    private var task: Task<Void, Never>?
    private var requestID = UUID()
    private var voiceEnabled = false
    private var history: [String] = []
    private var sourceText: String?
    private var taskSummary = ""
    var openSettings: (() -> Void)?

    init(coordinator: FlowCoordinator) {
        research = AssistantResearch(search: coordinator.searchService)
        preferences = coordinator.preferences
        directory = workspace.root?.lastPathComponent
        loggedIn = account.accountID != nil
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
        sourceText = nil
        draft = ""
        sources = []
        savedFile = nil
        proposedSave = nil
        typedText = ""
        transcript = ""
        message = "说出你想解决的问题，或告诉我想写什么。"
    }

    func login() {
        cancelCurrent()
        phase = .paused
        account.login { [weak self] error in
            guard let self else { return }
            self.loggedIn = self.account.accountID != nil
            self.report(error ?? "已通过知乎登录。可以为当前项目保存长期记忆。")
        }
    }

    func logout() {
        if account.logout() {
            end()
            loggedIn = false
            message = "已退出知乎账号。"
        } else {
            message = "退出失败，请重试。"
        }
    }

    private func handleMemoryCommand(_ command: String) -> Bool {
        let query = ["你记住了什么", "查看项目记忆"].contains(command)
        let reset = command == "删除本项目记忆"
        let restore = ["恢复上次稿件", "打开上次稿件", "接着改上次那版", "接着改上次的稿"].contains(command)
        let write = command.hasPrefix("记住") || command.hasPrefix("更正项目偏好")
        guard query || reset || restore || write else { return false }
        guard let accountID = account.accountID, let folder = workspace.root else {
            report("请先用知乎账号登录并选择项目目录。")
            return true
        }
        do {
            if reset {
                try memory.delete(account: accountID, directory: folder)
                report("已清除这个项目的记忆。")
                return true
            }
            var project = try memory.load(account: accountID, directory: folder)
            if restore {
                guard let delivery = project.latest else {
                    report("这个项目还没有交付记录。")
                    return true
                }
                do {
                    let previousDraft = try workspace.read(delivery.filename)
                    sourceText = previousDraft
                    draft = previousDraft
                    sources = []
                    savedFile = nil
                    taskSummary = delivery.task
                    report("已打开\(delivery.filename)。你想从哪里继续改？")
                } catch {
                    report("找不到上次保存的稿件。请检查文件是否仍在授权目录。")
                }
                return true
            }
            if query {
                let filenames = project.deliveries.suffix(3).reversed().map(\.filename)
                let recent = filenames.isEmpty ? "暂无交付记录。" : "最近交付：\(filenames.joined(separator: "、"))。"
                report(recent + (project.preferences.isEmpty ? "暂无项目约定。" : project.preferences.joined(separator: "；")))
                return true
            }
            let prefix = command.hasPrefix("记住") ? "记住" : "更正项目偏好"
            let preference = String(command.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !preference.isEmpty else { report("你希望我记住什么？"); return true }
            if prefix == "更正项目偏好" { project.preferences = [] }
            if !project.preferences.contains(preference) { project.preferences.append(preference) }
            try memory.save(project, account: accountID, directory: folder)
            report("已记到这个项目。")
        } catch {
            report("项目记忆暂时无法读取或保存。")
        }
        return true
    }

    func selectDirectory() {
        cancelCurrent()
        phase = .paused
        do {
            if try workspace.select() {
                directory = workspace.root?.lastPathComponent
                sourceText = nil
                proposedSave = nil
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
        if handleMemoryCommand(command) { return }
        if ["授权目录", "选择目录", "选择授权目录"].contains(command) {
            selectDirectory()
            return
        }
        guard let secret = KeychainHelper.loadAccessSecret(), !secret.isEmpty else {
            report("请在设置中配置知乎 Access Secret，然后重试。")
            return
        }
        phase = .processing
        message = "正在理解任务…"
        let id = requestID
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.process(spoken, secret: secret, id: id)
            } catch {
                guard self.requestID == id, !Task.isCancelled else { return }
                if let researchError = error as? AssistantResearchError {
                    self.report(researchError.localizedDescription)
                } else if let workspaceError = error as? AssistantWorkspace.WorkspaceError {
                    self.report(workspaceError.localizedDescription)
                } else {
                    self.report("这轮处理未完成。可以重试，现有稿件仍在会话中。")
                }
            }
        }
    }

    private func process(_ text: String, secret: String, id: UUID) async throws {
        let files = try workspace.files()
        let model = preferences.zhidaModel
        let project: AssistantMemory.Project?
        if let accountID = account.accountID, let folder = workspace.root {
            project = try? memory.load(account: accountID, directory: folder)
        } else {
            project = nil
        }
        let context = """
        当前请求：\(text)
        授权目录中的文件：\(files.prefix(150).joined(separator: "、"))
        当前稿件：\(draft)
        项目偏好：\(project?.preferences.joined(separator: "、") ?? "")
        最近交付文件（由新到旧）：\(project?.deliveries.suffix(3).reversed().map(\.filename).joined(separator: "、") ?? "")
        最近对话：\(history.suffix(8).joined(separator: "\n"))
        """
        let plan = try await research.plan(context: context, model: model, secret: secret)
        try check(id)
        if let clarification = plan.clarification, !clarification.isEmpty {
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
            report("将另存为\(name)。请说确认保存。")
            return
        }
        if let file = plan.file {
            guard files.contains(file) else { throw AssistantWorkspace.WorkspaceError.invalidFilename }
            sourceText = try workspace.read(file)
        }
        var warning: String?
        var evidence = sources
        if !plan.queries.isEmpty {
            message = "正在从知乎查找相关经验…"
            let result = try await research.collect(plan.queries, secret: secret)
            try check(id)
            evidence = Array(result.0.prefix(10))
            if evidence.isEmpty { warning = "这次没有获取到可核对的知乎来源。" }
            else if result.1 > 0 { warning = "部分检索未成功，回答基于已取得的资料。" }
        }
        let result = try await research.reply(context: context, fileText: sourceText, evidence: evidence,
                                              model: model, secret: secret)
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

    private func remember(_ input: String, reply: String) {
        history = Array((history + ["用户：\(input)", "看山：\(reply)"]).suffix(8))
    }

    private func report(_ text: String) {
        message = text
        guard voiceEnabled else { phase = .paused; return }
        phase = .speaking
        voice.speak(String(text.prefix(450))) { [weak self] in self?.resume() }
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
