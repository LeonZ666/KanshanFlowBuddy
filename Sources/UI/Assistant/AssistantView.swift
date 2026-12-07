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
            ScrollView {
                if session.draft.isEmpty {
                    AssistantWelcome(message: session.message, transcript: session.transcript, activity: session.petActivity)
                        .frame(minHeight: max(0, geometry.size.height - 20))
                } else {
                    AssistantDraft(session: session)
                }
            }
            .contentMargins(.horizontal, 32, for: .scrollContent)
            .defaultScrollAnchor(.top)
        }
    }
}

private struct AssistantWelcome: View {
    let message: String
    let transcript: String
    let activity: LivingKanshanView.Activity

    var body: some View {
        VStack(spacing: 12) {
            LivingKanshanView(activity: activity, size: 108)
                .padding(9)
                .assistantGlassSurface(radius: 60)
                .accessibilityHidden(true)
            Text("想一起做点什么？")
                .font(.system(size: 32, weight: .semibold))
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

private struct AssistantDraft: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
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
                    Text("知乎来源")
                        .font(.subheadline.weight(.semibold))
                    ForEach(Array(session.sources.enumerated()), id: \.element.id) { index, source in
                        Link(destination: source.url) {
                            Label("[\(index + 1)] \(source.title) \(source.author)", systemImage: "arrow.up.right")
                                .font(.callout)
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
                TextField("输入文字", text: $session.typedText)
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
