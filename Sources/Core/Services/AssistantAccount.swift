import AppKit
import AuthenticationServices
import CryptoKit

/// The application backend owns the registered Zhihu redirect and exchanges the
/// provider authorization code. Only this application's session reaches the Mac.
@MainActor
final class AssistantAccount: NSObject, ASWebAuthenticationPresentationContextProviding {
    struct Identity: Codable {
        let accountID: String
        let sessionToken: String
        let expiresAt: Double
    }

    struct UserContextItem: Codable, Equatable, Sendable {
        let title: String
        let summary: String
        let url: String
    }

    struct UserContext: Codable, Equatable, Sendable {
        let contents: [UserContextItem]
        let favlists: [UserContextItem]
        let collections: [UserContextItem]

        var isEmpty: Bool {
            contents.isEmpty && favlists.isEmpty && collections.isEmpty
        }

        func promptSummary(limit: Int = 5) -> String {
            var lines: [String] = []
            if !contents.isEmpty {
                let titles = contents.prefix(limit).map(\.title).filter { !$0.isEmpty }
                if !titles.isEmpty { lines.append("近期知乎创作：\(titles.joined(separator: "；"))") }
            }
            if !collections.isEmpty {
                let titles = collections.prefix(limit).map(\.title).filter { !$0.isEmpty }
                if !titles.isEmpty { lines.append("近期知乎收藏：\(titles.joined(separator: "；"))") }
            }
            if !favlists.isEmpty {
                let titles = favlists.prefix(limit).map(\.title).filter { !$0.isEmpty }
                if !titles.isEmpty { lines.append("收藏夹：\(titles.joined(separator: "、"))") }
            }
            return lines.joined(separator: "\n")
        }
    }

    private static let keychainAccount = "assistant.zhihu.session"
    private static let callbackScheme = "kanshan-assistant"
    private var webSession: ASWebAuthenticationSession?
    private var request: Task<Void, Never>?
    private var generation = UUID()
    private weak var window: NSWindow?
    private let backend: URL? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "KanshanOAuthBackendURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }()

    var accountID: String? {
        currentIdentity?.accountID
    }

    /// 已通过知乎 OAuth 登录时，可直接通过公网 Workers 鉴权代理调用知乎搜索与直答，免手动配置 Access Secret
    var proxyCredential: ZhihuAuthCredential? {
        guard let backend, let identity = currentIdentity, !identity.sessionToken.isEmpty else {
            return nil
        }
        return .oauthProxy(backend: backend, sessionToken: identity.sessionToken)
    }

    private var currentIdentity: Identity? {
        guard let stored = KeychainHelper.load(account: Self.keychainAccount),
              let identity = try? JSONDecoder().decode(Identity.self, from: Data(stored.utf8)),
              identity.expiresAt > Date().timeIntervalSince1970 else { return nil }
        return identity
    }

    func fetchUserContext() async -> UserContext? {
        guard let backend, let identity = currentIdentity, !identity.sessionToken.isEmpty else {
            return nil
        }
        var request = URLRequest(
            url: backend.appendingPathComponent("api/desktop/context"),
            timeoutInterval: 15
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(identity.sessionToken)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try? JSONDecoder().decode(UserContext.self, from: data)
        } catch {
            return nil
        }
    }

    func login(completion: @escaping (String?) -> Void) {
        cancel()
        guard let backend else {
            completion("此版本尚未配置知乎登录服务，仍可使用游客会话。")
            return
        }
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let state = UUID().uuidString
        let attempt = generation
        var url = URLComponents(url: backend.appendingPathComponent("start"), resolvingAgainstBaseURL: false)
        url?.queryItems = [.init(name: "state", value: state), .init(name: "code_challenge", value: challenge)]
        guard let address = url?.url else { completion("登录服务地址无效。"); return }
        window = NSApp.keyWindow
        let handler = Self.makeCallbackHandler { [weak self] callback in
            guard let self, self.generation == attempt else { return }
            self.webSession = nil
            guard let callback, callback.scheme == Self.callbackScheme, callback.host == "oauth",
                  callback.path == "/callback",
                  let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
                  items.filter({ $0.name == "state" }).map(\.value) == [state],
                  let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
                completion("知乎授权未完成。")
                return
            }
            self.exchange(code, verifier: verifier, state: state, backend: backend,
                          attempt: attempt, completion: completion)
        }
        let session = ASWebAuthenticationSession(
            url: address,
            callbackURLScheme: Self.callbackScheme,
            completionHandler: handler
        )
        session.presentationContextProvider = self
        webSession = session
        if !session.start() {
            webSession = nil
            completion("无法打开知乎授权窗口。")
        }
    }

    private nonisolated static func makeCallbackHandler(
        _ onCallback: @escaping @MainActor @Sendable (URL?) -> Void
    ) -> ASWebAuthenticationSession.CompletionHandler {
        { callback, _ in
            Task { @MainActor in
                onCallback(callback)
            }
        }
    }

    private func exchange(_ code: String, verifier: String, state: String, backend: URL,
                          attempt: UUID, completion: @escaping (String?) -> Void) {
        request = Task {
            do {
                var request = URLRequest(url: backend.appendingPathComponent("exchange"), timeoutInterval: 20)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(["code": code, "verifier": verifier, "state": state])
                let (data, response) = try await URLSession.shared.data(for: request)
                guard generation == attempt, !Task.isCancelled else { return }
                guard let status = response as? HTTPURLResponse, status.statusCode == 200,
                      let identity = try? JSONDecoder().decode(Identity.self, from: data),
                      !identity.accountID.isEmpty, !identity.sessionToken.isEmpty,
                      identity.expiresAt > Date().timeIntervalSince1970,
                      KeychainHelper.save(String(decoding: data, as: UTF8.self), account: Self.keychainAccount) else {
                    completion("登录会话无效或无法保存。")
                    return
                }
                completion(nil)
            } catch {
                if generation == attempt { completion("无法连接知乎登录服务。") }
            }
        }
    }

    func cancel() {
        generation = UUID()
        request?.cancel()
        request = nil
        webSession?.cancel()
        webSession = nil
    }

    func logout() -> Bool {
        cancel()
        return KeychainHelper.delete(account: Self.keychainAccount)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window ?? NSApp.keyWindow ?? ASPresentationAnchor()
    }
}

@MainActor
final class AssistantMemory {
    struct Record: Codable, Equatable {
        let task: String
        let filename: String
        let sources: [URL]
    }

    struct Project: Codable {
        var preferences: [String] = []
        var deliveries: [Record] = []
        var latest: Record? { deliveries.last }

        init() {}

        private enum CodingKeys: String, CodingKey {
            case preferences, deliveries, latest
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            preferences = try container.decodeIfPresent([String].self, forKey: .preferences) ?? []
            if let stored = try container.decodeIfPresent([Record].self, forKey: .deliveries) {
                deliveries = stored
            } else if let legacy = try container.decodeIfPresent(Record.self, forKey: .latest) {
                deliveries = [legacy]
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(preferences, forKey: .preferences)
            try container.encode(deliveries, forKey: .deliveries)
        }
    }

    private let root: URL?

    init(root: URL? = nil) { self.root = root }

    func load(account: String, directory: URL) throws -> Project {
        let file = try storageURL(account: account, directory: directory)
        do {
            return try JSONDecoder().decode(Project.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return Project()
        }
    }

    func save(_ project: Project, account: String, directory: URL) throws {
        let file = try storageURL(account: account, directory: directory)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(project).write(to: file, options: .atomic)
    }

    func delete(account: String, directory: URL) throws {
        let file = try storageURL(account: account, directory: directory)
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            // Removing an already absent project is successful.
        }
    }

    private func storageURL(account: String, directory: URL) throws -> URL {
        let memoryRoot: URL
        if let root {
            memoryRoot = root
        } else {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
            memoryRoot = support.appendingPathComponent("KanshanFlowBuddy/Memory", isDirectory: true)
        }
        let accountKey = digest(account)
        let projectKey = digest(directory.resolvingSymlinksInPath().standardizedFileURL.path)
        return memoryRoot.appendingPathComponent(accountKey, isDirectory: true)
            .appendingPathComponent("\(projectKey).json")
    }

    private func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
