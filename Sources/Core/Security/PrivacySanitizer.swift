import Foundation

/// 剪贴板敏感信息脱敏结果
public struct SanitizationResult: Equatable, Sendable {
    public let sanitizedText: String
    public let redactedCount: Int
    public let wasTruncated: Bool

    public var hasRedactions: Bool { redactedCount > 0 }
}

/// 剪贴板自动脱敏引擎：截断超长文本并拦截 API Key、JWT、Bearer Token、密钥变量赋值等敏感内容
public enum PrivacySanitizer {
    public static let maxInputLength = 600
    public static let placeholder = "[已脱敏凭证]"

    private struct PatternRule {
        let name: String
        let regex: NSRegularExpression
        let template: String
    }

    private static let rules: [PatternRule] = {
        let defs: [(String, String, String)] = [
            // Bearer Token（含 JWT 或长字符串）
            ("Bearer", "(?i)(Bearer\\s+)[A-Za-z0-9\\-._~+/=]{12,}", "$1" + placeholder),
            // JWT Token (eyJ...)
            ("JWT", "eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}", placeholder),
            // Google API Key (AIza...)
            ("GoogleKey", "AIza[0-9A-Za-z_-]{20,}", placeholder),
            // OpenAI / DeepSeek / Anthropic 等 sk- 前缀密钥
            ("SkKey", "sk-[A-Za-z0-9_-]{16,}", placeholder),
            // GitHub PAT / OAuth Token
            ("GitHubToken", "(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}", placeholder),
            // AWS Access Key ID
            ("AWSKey", "AKIA[0-9A-Z]{16}", placeholder),
            // 常见密码或秘钥键值对赋值
            ("SecretAssign", "(?i)((?:api_?key|access_?secret|secret_?key|password|passwd|token|app_?secret)\\s*[:=]\\s*[\"']?)([^\\s\"'`,;]{8,})([\"']?)", "$1" + placeholder + "$3")
        ]

        return defs.compactMap { name, pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return PatternRule(name: name, regex: regex, template: template)
        }
    }()

    public static func sanitize(_ rawText: String, maxLength: Int = maxInputLength) -> SanitizationResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SanitizationResult(sanitizedText: "", redactedCount: 0, wasTruncated: false)
        }

        let wasTruncated = trimmed.count > maxLength
        var current = wasTruncated ? String(trimmed.prefix(maxLength)) : trimmed
        var totalMatches = 0

        for rule in rules {
            let fullRange = NSRange(current.startIndex..<current.endIndex, in: current)
            let matches = rule.regex.numberOfMatches(in: current, range: fullRange)
            if matches > 0 {
                totalMatches += matches
                current = rule.regex.stringByReplacingMatches(
                    in: current,
                    range: fullRange,
                    withTemplate: rule.template
                )
            }
        }

        return SanitizationResult(
            sanitizedText: current,
            redactedCount: totalMatches,
            wasTruncated: wasTruncated
        )
    }
}
