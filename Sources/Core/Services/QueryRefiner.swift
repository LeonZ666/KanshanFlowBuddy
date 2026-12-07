import Foundation

/// Stage 1 轻量检索词提炼器：去除内存地址、文件路径与噪声符号，输出高信噪比知乎搜索词（无额外 API 往返延迟）
public enum QueryRefiner {
    /// 知乎站内搜索词上限（过长会显著降低召回命中率）
    public static let maxQueryLength = 28

    public static func refineForZhihuSearch(_ rawText: String) -> String {
        var text = normalizeNoise(rawText)

        // 如果是堆栈报错，优先提取包含 Error / Exception / 报错 / 无法 / 失败 等关键行的核心短语
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count > 1,
           let priorityLine = lines.first(where: { line in
               let lower = line.lowercased()
               return lower.contains("error") || lower.contains("exception") || lower.contains("failed")
                   || line.contains("报错") || line.contains("失败") || line.contains("无法")
           }) {
            text = normalizeNoise(priorityLine)
        }

        return clampPreservingWords(text, limit: maxQueryLength)
    }

    /// 清理内存地址、绝对路径、Xcode 诊断前缀、行列号与冗余空白
    private static func normalizeNoise(_ input: String) -> String {
        input
            .replacingOccurrences(of: PrivacySanitizer.placeholder, with: " ")
            // 0x7ff8... 之类内存地址
            .replacingOccurrences(of: #"0x[0-9a-fA-F]{6,}"#, with: " ", options: .regularExpression)
            // Xcode 报错常见的 "/path/File.swift:42:17: error:" 前缀，连带行列号一起去掉
            .replacingOccurrences(
                of: #"(?:[\w.\-]*/)+[\w.\-]+:\d+(?::\d+)?:?\s*(?:error|warning|note)?:?"#,
                with: " ",
                options: [.regularExpression, .caseInsensitive]
            )
            // 其余绝对/相对多级路径
            .replacingOccurrences(of: #"(?:/[\w.\-]+){2,}"#, with: " ", options: .regularExpression)
            // UUID 噪声
            .replacingOccurrences(
                of: #"[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}"#,
                with: " ",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 截断到长度上限，但不把 ASCII 单词/标识符切成两半（中日韩字符逐字截断不受影响）
    static func clampPreservingWords(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }

        let head = String(text.prefix(limit))
        // 若截断点正好落在 ASCII 词中间，回退到最后一个分隔符
        let nextIndex = text.index(text.startIndex, offsetBy: limit)
        let boundaryBroken = isWordCharacter(text[nextIndex])
            && head.last.map(isWordCharacter) == true

        if boundaryBroken,
           let lastSeparator = head.lastIndex(where: { !isWordCharacter($0) }) {
            let trimmed = String(head[head.startIndex..<lastSeparator])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // 回退后若过短则宁可保留硬截断，避免丢掉主干语义
            if trimmed.count >= limit / 2 {
                return trimmed
            }
        }

        return head.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ASCII 字母、数字、下划线、点与连字符视为同一个词的组成部分
    private static func isWordCharacter(_ char: Character) -> Bool {
        guard let ascii = char.asciiValue else { return false }
        let scalar = Character(UnicodeScalar(ascii))
        return scalar.isLetter || scalar.isNumber || scalar == "_" || scalar == "." || scalar == "-"
    }
}
