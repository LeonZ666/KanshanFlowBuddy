import Foundation
import Security
import os

/// 使用 macOS Keychain 安全持久化知乎开放平台 Access Secret，绝不以明文落盘至源码或 plist
public enum KeychainHelper {
    private static let service = "com.kanshan.FlowBuddy"
    private static let account = "zhihu_access_secret"
    private static let onlineLLMAccount = "online_llm_api_key"
    private static let onlineTTSAccount = "online_tts_api_key"
    private static let cache = OSAllocatedUnfairLock<[String: String?]>(initialState: [:])

    @discardableResult
    public static func saveAccessSecret(_ secret: String) -> Bool {
        save(secret, account: account)
    }

    @discardableResult
    public static func saveOnlineLLMAPIKey(_ key: String) -> Bool {
        save(key, account: onlineLLMAccount)
    }

    public static func loadOnlineLLMAPIKey() -> String? {
        load(account: onlineLLMAccount)
    }

    @discardableResult
    public static func deleteOnlineLLMAPIKey() -> Bool {
        delete(account: onlineLLMAccount)
    }

    @discardableResult
    public static func saveOnlineTTSAPIKey(_ key: String) -> Bool {
        save(key, account: onlineTTSAccount)
    }

    public static func loadOnlineTTSAPIKey() -> String? {
        load(account: onlineTTSAccount)
    }

    @discardableResult
    public static func deleteOnlineTTSAPIKey() -> Bool {
        delete(account: onlineTTSAccount)
    }

    @discardableResult
    static func save(_ secret: String, account: String) -> Bool {
        save(secret, account: account, persistToKeychain: persistKeychainItem)
    }

    @discardableResult
    static func save(
        _ secret: String,
        account: String,
        persistToKeychain: (String, String) -> Bool
    ) -> Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return delete(account: account)
        }
        guard persistToKeychain(trimmed, account) else {
            return false
        }
        cache.withLock { _ = $0.updateValue(trimmed, forKey: account) }
        return true
    }

    private static func persistKeychainItem(_ secret: String, account: String) -> Bool {
        guard let data = secret.data(using: .utf8) else { return false }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(baseQuery as CFDictionary)

        var insertQuery = baseQuery
        insertQuery[kSecValueData as String] = data
        insertQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(insertQuery as CFDictionary, nil)
        return status == errSecSuccess
    }

    public static func loadAccessSecret() -> String? {
        load(account: account)
    }

    static func load(account: String) -> String? {
        load(account: account, fetchFromKeychain: fetchKeychainItem)
    }

    static func load(
        account: String,
        fetchFromKeychain: (String) -> String?
    ) -> String? {
        if let cached = cache.withLock({ $0[account] }) {
            return cached
        }

        let result = fetchFromKeychain(account)
        cache.withLock { _ = $0.updateValue(result, forKey: account) }
        return result
    }

    private static func fetchKeychainItem(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let secret = String(data: data, encoding: .utf8),
              !secret.isEmpty else {
            return nil
        }
        return secret
    }

    @discardableResult
    public static func deleteAccessSecret() -> Bool {
        delete(account: account)
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        delete(account: account, deleteFromKeychain: deleteKeychainItem)
    }

    @discardableResult
    static func delete(
        account: String,
        deleteFromKeychain: (String) -> Bool
    ) -> Bool {
        guard deleteFromKeychain(account) else {
            return false
        }
        cache.withLock { _ = $0.updateValue(nil, forKey: account) }
        return true
    }

    private static func deleteKeychainItem(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    static func clearCacheForTesting(account: String? = nil) {
        cache.withLock {
            if let account {
                _ = $0.removeValue(forKey: account)
            } else {
                $0.removeAll()
            }
        }
    }

    /// 供设置界面展示脱敏预览（仅保留首尾各 4 位），严禁暴露完整凭证
    public static func maskedPreview(_ secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return trimmed.isEmpty ? "未配置" : "••••" }
        return "\(trimmed.prefix(4))••••\(trimmed.suffix(4))"
    }
}
