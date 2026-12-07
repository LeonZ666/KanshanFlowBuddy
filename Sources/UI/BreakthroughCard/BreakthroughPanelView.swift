import SwiftUI
import AppKit

/// 380pt 宽毛玻璃「15 秒知乎微型圆桌」主面板视图
public struct BreakthroughPanelView: View {
    @ObservedObject public var coordinator: FlowCoordinator
    @ObservedObject private var preferences: AppPreferences

    @State private var copiedToast = false
    @FocusState private var isFollowUpFieldFocused: Bool
    /// 中部内容自然高度，用于判断是否需要启用滚动
    @State private var middleContentHeight: CGFloat = 0

    public static let panelWidth: CGFloat = 380
    /// 中部滚动区最大高度：超过后固定高度并可滚动，保证顶栏与底部操作栏始终可见
    public static let maxMiddleHeight: CGFloat = 420

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
        self.preferences = coordinator.preferences
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶栏与上下文输入固定可见，避免长内容把输入框顶出屏幕
            headerBar
            contextInputSection

            // 中部滚动区：高度取「内容自然高度」与 maxMiddleHeight 的较小值。
            // 正常 3 席位远低于上限，高度等于内容本身 → 不滚动、面板照常贴合；
            // 双席位同时展开追问超过 420pt 时钳到上限 → 平滑滚动且不裁掉底部操作栏。
            ScrollView(.vertical, showsIndicators: isMiddleContentScrollable) {
                middleSection
                    .fixedSize(horizontal: false, vertical: true)
                    .background(
                        // 量取的是中部内容自身高度，不能挂在外层 VStack 上（那会量到整个面板）
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear {
                                    updateMiddleContentHeight(proxy.size.height)
                                }
                                .onChange(of: proxy.size.height) { _, newValue in
                                    updateMiddleContentHeight(newValue)
                                }
                        }
                    )
            }
            .scrollDisabled(!isMiddleContentScrollable)
            .frame(height: middleContentHeight > 0
                   ? min(middleContentHeight, Self.maxMiddleHeight)
                   : nil)

            bottomActionBar
        }
        .padding(16)
        .frame(width: Self.panelWidth)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
        .animation(.easeInOut(duration: 0.22), value: coordinator.activeFollowUpRole)
        .animation(.easeInOut(duration: 0.22), value: coordinator.followUps.count)
    }

    /// 中部内容高度变化时同步面板窗口尺寸（去抖：小于 0.5pt 的抖动忽略）
    private func updateMiddleContentHeight(_ newHeight: CGFloat) {
        guard abs(newHeight - middleContentHeight) > 0.5 else { return }
        middleContentHeight = newHeight
        coordinator.relayoutPanelAction?()
    }

    /// 中部内容自然高度是否已超出可滚动阈值
    private var isMiddleContentScrollable: Bool {
        middleContentHeight > Self.maxMiddleHeight
    }

    @ViewBuilder
    private var middleSection: some View {
        if coordinator.isLoading {
            loadingSection
        } else if let card = coordinator.currentCard {
            roundtableSection(card)
        } else {
            emptyPresetSection
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.3.sequence.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(KanshanTheme.zhihuBlue)

            Text("看山·微型破局圆桌")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            if coordinator.probeRound > 1 {
                Text("第 \(coordinator.probeRound) 轮深挖")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(KanshanTheme.amberText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(KanshanTheme.amberPulse.opacity(0.14))
                    .clipShape(Capsule())
            }

            Spacer()

            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 10))
                Text("今日破局 \(preferences.dailyBreakthroughCount)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(KanshanTheme.actionEmerald)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(KanshanTheme.actionEmerald.opacity(0.12))
            .clipShape(Capsule())

            Button {
                coordinator.closePanel()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("收起面板 (Esc)")
        }
    }

    // MARK: - 上下文输入 + 诚实状态条

    private var contextInputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("粘贴或输入当前报错 / 卡壳问题...", text: $coordinator.inputQuery, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...3)
                    .onSubmit {
                        coordinator.submitManualQuery()
                    }

                if !coordinator.inputQuery.isEmpty {
                    Button {
                        coordinator.inputQuery = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空输入")
                }

                Button {
                    coordinator.submitManualQuery()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(KanshanTheme.zhihuBlue)
                }
                .buttonStyle(.plain)
                .disabled(coordinator.inputQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coordinator.isLoading)
                .help("重新召集知乎圆桌")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(KanshanTheme.cardSubSurface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(KanshanTheme.cardSubBorder, lineWidth: 0.6)
            )

            statusStrip
        }
    }

    private var statusStrip: some View {
        HStack(spacing: 6) {
            if coordinator.lastRedactedCount > 0 {
                Label("已自动拦截 \(coordinator.lastRedactedCount) 处敏感凭证", systemImage: "lock.shield.fill")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(KanshanTheme.actionEmerald)
                    .lineLimit(1)
            }

            if let status = coordinator.dataSourceStatus {
                HStack(spacing: 4) {
                    Circle()
                        .fill(status.isDegraded ? KanshanTheme.amberPulse : KanshanTheme.zhihuBlue)
                        .frame(width: 5.5, height: 5.5)
                    Text(status.badgeText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(status.isDegraded ? KanshanTheme.amberText : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if status.needsConfigAction {
                    Button("去配置") {
                        coordinator.openSettingsAction?()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(KanshanTheme.zhihuBlue)
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var loadingSection: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(coordinator.probeRound > 1
                 ? "上一步没通，看山正在换角度深挖知乎..."
                 : "看山正在召集知乎高赞与精选评论开圆桌...")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KanshanTheme.cardSubSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 三席位圆桌

    private func roundtableSection(_ card: BreakthroughCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !card.problemSummary.isEmpty {
                Text(card.problemSummary)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 席位一 · 一线实操派（知乎蓝浅底）
            seatCard(
                role: .practical,
                accent: KanshanTheme.zhihuBlue,
                textAccent: KanshanTheme.zhihuBlue,
                backgroundOpacity: 0.05,
                borderOpacity: 0.14,
                body: card.practicalView
            ) {
                SourceLinkChipView(title: card.sourceTitle, urlString: card.sourceURL)
            }

            // 席位二 · 评论区泼冷水派（暖琥珀浅底，小字用加深琥珀保证浅色模式可读）
            seatCard(
                role: .skeptic,
                accent: KanshanTheme.amberPulse,
                textAccent: KanshanTheme.amberText,
                backgroundOpacity: 0.07,
                borderOpacity: 0.18,
                body: card.skepticView
            ) {
                EmptyView()
            }

            // 席位三 · 刘看山拍板（行动绿浅底）
            kanshanSeatCard(card)

            // 看山补刀
            HStack(spacing: 8) {
                Rectangle()
                    .fill(KanshanTheme.zhihuBlue.opacity(0.6))
                    .frame(width: 2.5)
                    .clipShape(Capsule())

                Text("看山补刀：\(card.kanshanRemark)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    /// 可追问席位（一线实操派 / 评论区泼冷水派）
    private func seatCard<Footer: View>(
        role: RoundtableRole,
        accent: Color,
        textAccent: Color,
        backgroundOpacity: Double,
        borderOpacity: Double,
        body text: String,
        @ViewBuilder footer: () -> Footer
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: role.systemImageName)
                    .font(.system(size: 10.5))
                Text("\(role.emoji) \(role.displayName)")
                    .font(.system(size: 11, weight: .bold))

                Spacer(minLength: 6)

                if role.supportsFollowUp {
                    followUpToggleButton(role: role, accent: textAccent)
                }
            }
            .foregroundStyle(textAccent)

            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineSpacing(3.5)
                .fixedSize(horizontal: false, vertical: true)

            footer()

            if coordinator.activeFollowUpRole == role {
                followUpEditor(role: role, accent: textAccent)
            }

            if coordinator.loadingFollowUpRole == role {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在向\(role.displayName)追问...")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 1)
            }

            if let reply = coordinator.followUp(for: role) {
                followUpReplyView(reply, accent: accent)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(backgroundOpacity))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(accent.opacity(borderOpacity), lineWidth: 0.6)
        )
    }

    private func followUpToggleButton(role: RoundtableRole, accent: Color) -> some View {
        Button {
            coordinator.toggleFollowUpEditor(for: role)
            isFollowUpFieldFocused = coordinator.activeFollowUpRole == role
        } label: {
            HStack(spacing: 3) {
                Image(systemName: coordinator.activeFollowUpRole == role
                      ? "chevron.up"
                      : "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text("追问他")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(accent.opacity(0.14))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(coordinator.loadingFollowUpRole != nil || coordinator.isLoading)
        .help("带着新的约束条件向\(role.displayName)定向追问或抬一杠")
    }

    private func followUpEditor(role: RoundtableRole, accent: Color) -> some View {
        HStack(spacing: 6) {
            TextField("补一个约束条件或直接反驳他...", text: $coordinator.followUpDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($isFollowUpFieldFocused)
                .onSubmit { coordinator.submitFollowUp() }

            Button {
                coordinator.submitFollowUp()
            } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .disabled(coordinator.followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("发送追问")

            Button {
                coordinator.collapseFollowUpEditor()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("取消追问")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(accent.opacity(0.28), lineWidth: 0.7)
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func followUpReplyView(_ item: RoundtableFollowUp, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 8.5))
                Text("你问：\(item.userQuestion)")
                    .font(.system(size: 11))
                    .lineLimit(2)
            }
            .foregroundStyle(.secondary)

            Text(item.reply)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if item.hasCitation, let title = item.citationTitle, let url = item.citationURL {
                SourceLinkChipView(title: title, urlString: url)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            HStack {
                Rectangle()
                    .fill(accent.opacity(0.55))
                    .frame(width: 2)
                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// 席位三 · 刘看山拍板 5 分钟最小动作
    private func kanshanSeatCard(_ card: BreakthroughCard) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: RoundtableRole.kanshan.systemImageName)
                    .font(.system(size: 10.5))
                Text("\(RoundtableRole.kanshan.emoji) 刘看山拍板 · 5 分钟最小破局动作")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(KanshanTheme.actionEmerald)

            Text(card.microAction)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineSpacing(3.5)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                coordinator.startSprint()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11))
                    Text(preferences.isDemoSpeedEnabled ? "开始这 1 步（15 秒演示版）" : "开始这 1 步（5:00）")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(KanshanTheme.actionEmerald)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KanshanTheme.actionEmerald.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KanshanTheme.actionEmerald.opacity(0.16), lineWidth: 0.6)
        )
    }

    // MARK: - 空剪贴板三胶囊

    private var emptyPresetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("剪贴板暂无上下文，试试这 3 个高频破局场景：")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                ForEach(PresetScenario.defaults) { scenario in
                    Button {
                        coordinator.triggerPresetScenario(scenario)
                    } label: {
                        Text(scenario.chipTitle)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(KanshanTheme.zhihuBlue)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(KanshanTheme.zhihuBlue.opacity(0.09))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KanshanTheme.cardSubSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 底部操作栏

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            if coordinator.currentCard != nil {
                Button {
                    coordinator.switchPerspective()
                } label: {
                    Label("换个视角", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(coordinator.isLoading)

                Button {
                    if let card = coordinator.currentCard {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            card.toMarkdown(followUps: coordinator.followUps),
                            forType: .string
                        )
                        copiedToast = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.6))
                            copiedToast = false
                        }
                    }
                } label: {
                    Label(copiedToast ? "已复制" : "复制圆桌", systemImage: copiedToast ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(copiedToast ? KanshanTheme.actionEmerald : .secondary)
                .help("复制整桌圆桌为 Markdown")
            }

            Spacer()

            Button("收起") {
                coordinator.closePanel()
            }
            .font(.system(size: 11.5, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.top, 2)
    }
}
