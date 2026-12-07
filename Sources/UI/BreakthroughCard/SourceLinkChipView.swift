import SwiftUI
import AppKit

/// 知乎原帖溯源标签，点击调用默认浏览器打开真实知乎原帖
public struct SourceLinkChipView: View {
    public let title: String
    public let urlString: String

    @State private var isHovering = false

    public init(title: String, urlString: String) {
        self.title = title
        self.urlString = urlString
    }

    public var body: some View {
        Button {
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(KanshanTheme.zhihuBlue)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(KanshanTheme.zhihuBlue.opacity(isHovering ? 0.14 : 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("在浏览器中打开知乎原帖")
    }
}
