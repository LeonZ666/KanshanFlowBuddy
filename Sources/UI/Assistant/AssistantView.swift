import SwiftUI

struct AssistantView: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        VStack(spacing: 0) {
            AssistantHeader(session: session)
                .padding(.horizontal, 24)
                .padding(.top, 37)
                .padding(.bottom, 12)

            AssistantContent(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            AssistantComposer(session: session)
                .frame(maxWidth: 650)
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
        }
        .frame(minWidth: 550, minHeight: 440)
        .background { KanshanWindowBackdrop() }
    }
}

private struct AssistantHeader: View {
    @ObservedObject var session: AssistantSession
    @State private var showPreferences = false

    var body: some View {
        HStack(spacing: KanshanTheme.controlSpacing) {
            Image("KanshanStates/kanshan_mini_idle_01")
                .resizable().scaledToFit()
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            Text("看山").font(.system(size: 19, weight: .semibold))
            Spacer()
            Button(action: session.selectDirectory) {
                Label(session.directory ?? "授权目录", systemImage: "folder")
                    .lineLimit(1)
                    .frame(maxWidth: 146)
            }
            .assistantGlassButton()

            Button {
                showPreferences.toggle()
            } label: {
                Label("设置与账号", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: KanshanTheme.controlHeight, minHeight: KanshanTheme.controlHeight)
                    .assistantGlassSurface(radius: KanshanTheme.controlHeight / 2, interactive: true)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showPreferences, arrowEdge: .top) {
                AssistantPreferencesMenu(session: session) { showPreferences = false }
            }
        }
        .controlSize(.large)
    }
}

private struct AssistantPreferencesMenu: View {
    @ObservedObject var session: AssistantSession
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KanshanTheme.controlSpacing) {
            Text(session.loggedIn ? "知乎账号 · 已登录" : "访客")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if session.loggedIn {
                Button("退出知乎账号", systemImage: "rectangle.portrait.and.arrow.right") {
                    dismiss()
                    session.logout()
                }
                .assistantGlassButton()
            } else {
                Button("用知乎登录", systemImage: "person.crop.circle") {
                    dismiss()
                    session.login()
                }
                .assistantGlassButton()
            }
            Divider()
            if let directory = session.directory {
                Label(directory, systemImage: "folder")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Button("撤销目录授权", systemImage: "minus.circle") {
                    dismiss()
                    session.revokeDirectory()
                }
                .assistantGlassButton()
            }
            Button("打开设置", systemImage: "gearshape") {
                dismiss()
                session.openSettings?()
            }
            .assistantGlassButton()
        }
        .padding(KanshanTheme.panelInset)
    }
}

private struct AssistantContent: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        GeometryReader { geometry in
            if session.draft.isEmpty && session.turns.isEmpty {
                ScrollView {
                    AssistantWelcome(
                        title: session.welcomeTitle,
                        message: session.message,
                        transcript: session.transcript,
                        activity: session.petActivity
                    )
                    .frame(minHeight: max(0, geometry.size.height - 20))
                }
                .contentMargins(.horizontal, 32, for: .scrollContent)
                .defaultScrollAnchor(.top)
            } else if session.draft.isEmpty {
                AssistantConversation(session: session)
            } else {
                ScrollView {
                    AssistantDraft(session: session)
                }
                .contentMargins(.horizontal, 32, for: .scrollContent)
                .defaultScrollAnchor(.top)
            }
        }
    }
}

private struct AssistantWelcome: View {
    let title: String
    let message: String
    let transcript: String
    let activity: LivingKanshanView.Activity

    var body: some View {
        VStack(spacing: 12) {
            LivingKanshanView(activity: activity, size: 108)
                .padding(9)
                .assistantGlassSurface(radius: 60)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 30, weight: .semibold))
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if !transcript.isEmpty {
                Text(transcript)
                    .font(.system(size: 15, weight: .medium))
                    .textSelection(.enabled)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 520)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }
}

private struct AssistantConversation: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        LivingKanshanView(activity: session.petActivity, size: 44)
                            .padding(4)
                            .assistantGlassSurface(radius: 26)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("看山")
                                .font(.system(size: 14, weight: .semibold))
                            Text(statusSubtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.bottom, 4)

                    ForEach(session.turns.filter { !$0.text.isEmpty }) { turn in
                        HStack {
                            if turn.role == .user { Spacer(minLength: 56) }
                            VStack(alignment: turn.role == .user ? .trailing : .leading, spacing: 5) {
                                Text(turn.text)
                                    .font(.system(size: 14.5))
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                                    .foregroundStyle(turn.role == .user ? .white : .primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(
                                        turn.role == .user
                                            ? AnyShapeStyle(KanshanTheme.zhihuBlue)
                                            : AnyShapeStyle(.background.opacity(0.76)),
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    )
                                    .overlay {
                                        if turn.role == .assistant {
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .strokeBorder(.primary.opacity(0.07))
                                        }
                                    }
                                if turn.usedZhihu {
                                    Label("已参考知乎语料", systemImage: "sparkles")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 4)
                                }
                            }
                            if turn.role == .assistant { Spacer(minLength: 56) }
                        }
                        .id(turn.id)
                    }

                    if session.phase == .processing {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(session.message)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.background.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .id("processing-indicator")
                    } else if session.phase == .listening, !session.transcript.isEmpty {
                        HStack {
                            Spacer(minLength: 56)
                            Text(session.transcript)
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .id("live-transcript")
                    }
                }
                .frame(maxWidth: 650)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .contentMargins(.horizontal, 32, for: .scrollContent)
            .onChange(of: session.turns.count) { _, _ in
                if let lastID = session.turns.last?.id {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: session.phase) { _, phase in
                if phase == .processing {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("processing-indicator", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var statusSubtitle: String {
        switch session.phase {
        case .listening: "正在听你说…"
        case .processing: session.message
        case .speaking: "正在回应你…"
        case .idle, .paused: "随时可以接着聊"
        }
    }
}

private struct AssistantDraft: View {
    @ObservedObject var session: AssistantSession
    @State private var expandedSourceIDs: Set<URL> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Label("看山归纳与交付稿", systemImage: "doc.text")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("回到聊天", systemImage: "bubble.left.and.bubble.right", action: session.dismissDraftToChat)
                    .assistantGlassButton()
            }

            if !session.transcript.isEmpty {
                Text(session.transcript)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            Text(session.message)
                .font(.callout)
                .textSelection(.enabled)
            VStack(alignment: .leading, spacing: 14) {
                Text(session.draft)
                    .font(.body)
                    .lineSpacing(7)
                    .textSelection(.enabled)

                if !session.sources.isEmpty {
                    Divider()
                    HStack {
                        Text("知乎来源与原文摘录")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("共 \(session.sources.count) 条可核对来源")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(session.sources.enumerated()), id: \.element.id) { index, source in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Link(destination: source.url) {
                                    Label(
                                        "[\(index + 1)] \(source.title)\(source.author.isEmpty ? "" : " · \(source.author)")",
                                        systemImage: "arrow.up.right"
                                    )
                                    .font(.callout)
                                }
                                Spacer(minLength: 8)
                                if !source.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button(expandedSourceIDs.contains(source.id) ? "收起摘录" : "查看原文摘录") {
                                        if expandedSourceIDs.contains(source.id) {
                                            expandedSourceIDs.remove(source.id)
                                        } else {
                                            expandedSourceIDs.insert(source.id)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .font(.caption)
                                    .foregroundStyle(KanshanTheme.zhihuBlue)
                                }
                            }
                            if expandedSourceIDs.contains(source.id) {
                                Text(String(source.text.prefix(420)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.07))
            }
            if let file = session.savedFile {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                } label: {
                    Label(file.lastPathComponent, systemImage: "doc")
                }
                .assistantGlassButton()
            }
        }
        .frame(maxWidth: 650)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }
}

private struct AssistantComposer: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        VStack(spacing: 10) {
            if session.proposedSave != nil {
                Button("确认保存", systemImage: "checkmark", action: session.confirmSave)
                    .assistantGlassButton(prominent: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else if !session.draft.isEmpty && session.phase != .processing {
                Button("另存新稿", systemImage: "square.and.arrow.down", action: session.proposeSave)
                    .assistantGlassButton()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            HStack(spacing: 10) {
                AssistantVoiceControl(session: session)
                Divider().frame(height: 22)
                TextField("随便聊聊，或输入你想解决的问题", text: $session.typedText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .onSubmit(session.sendTyped)
                Button(action: session.sendTyped) {
                    Label("发送", systemImage: "arrow.up")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: ComposerButtonStyle.height)
                }
                .buttonStyle(ComposerButtonStyle(prominent: true))
                .disabled(session.typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
            .assistantGlassSurface(radius: 29)
        }
    }
}

private struct AssistantVoiceControl: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        switch session.phase {
        case .idle, .paused, .speaking:
            Button(action: session.resume) {
                Label(title, systemImage: session.phase == .speaking ? "speaker.slash" : "mic.fill")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
            }
            .buttonStyle(ComposerButtonStyle())
        case .listening, .processing:
            Button(action: session.end) {
                Label(session.phase.rawValue, systemImage: session.phase == .listening ? "waveform" : "stop.fill")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
            }
            .buttonStyle(ComposerButtonStyle())
            .accessibilityLabel("结束会话")
            .help("结束会话")
        }
    }

    private var title: String {
        switch session.phase {
        case .idle: "开始说话"
        case .speaking: "停止播报"
        default: "继续聆听"
        }
    }
}

private struct ComposerButtonStyle: ButtonStyle {
    static let height = KanshanTheme.controlHeight
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(height: Self.height)
            .foregroundStyle(prominent && isEnabled ? KanshanTheme.zhihuBlue : .primary)
            .assistantGlassSurface(radius: Self.height / 2, interactive: isEnabled)
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.43)
    }
}

extension View {
    @ViewBuilder
    func assistantGlassSurface(radius: CGFloat, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.interactive(interactive), in: .rect(cornerRadius: radius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
                .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.09)) }
        }
    }

    @ViewBuilder
    func assistantGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent).tint(KanshanTheme.zhihuBlue) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent).tint(KanshanTheme.zhihuBlue) } else { buttonStyle(.bordered) }
        }
    }
}
