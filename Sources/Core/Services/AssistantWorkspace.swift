import AppKit

@MainActor
final class AssistantWorkspace {
    private static let bookmarkKey = "assistant.workspace.bookmark"
    private(set) var root: URL?
    private let defaults: UserDefaults
    private var isAccessing = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return }
        var stale = false
        guard let directory = try? URL(resolvingBookmarkData: data, options: [.withoutUI],
                                       relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale else { return }
        activate(directory)
    }

    func select() throws -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "授权目录"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try authorize(url)
        return true
    }

    func authorize(_ url: URL) throws {
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: Self.bookmarkKey)
        activate(url)
    }

    func revoke() {
        if isAccessing { root?.stopAccessingSecurityScopedResource() }
        isAccessing = false
        root = nil
        defaults.removeObject(forKey: Self.bookmarkKey)
    }

    private func activate(_ url: URL) {
        if isAccessing { root?.stopAccessingSecurityScopedResource() }
        root = url
        isAccessing = url.startAccessingSecurityScopedResource()
    }

    func files() throws -> [String] {
        guard let root else { return [] }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                           options: [.skipsHiddenFiles])
            .filter { (try? checkedFile($0)) != nil }
            .map(\.lastPathComponent).sorted()
    }

    func read(_ name: String) throws -> String {
        guard let root, Self.validName(name), Self.supported(name) else { throw WorkspaceError.invalidFilename }
        let file = try checkedFile(root.appendingPathComponent(name))
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 128_000 else { throw WorkspaceError.tooLarge }
        return try String(contentsOf: file, encoding: .utf8)
    }

    func save(_ draft: String, as name: String) throws -> URL {
        guard let root else { throw WorkspaceError.noDirectory }
        guard Self.validName(name), Self.supported(name) else { throw WorkspaceError.invalidFilename }
        let folder = root.resolvingSymlinksInPath().standardizedFileURL
        let requested = folder.appendingPathComponent(name)
        let base = requested.deletingPathExtension().lastPathComponent
        let ext = requested.pathExtension
        for index in 1...100 {
            let candidate = index == 1 ? requested : folder.appendingPathComponent("\(base)-\(index).\(ext)")
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: candidate.path)) != nil { continue }
            do {
                try Data(draft.utf8).write(to: candidate, options: .withoutOverwriting)
                return candidate
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw WorkspaceError.nameUnavailable
    }

    private func checkedFile(_ file: URL) throws -> URL {
        guard let root, Self.supported(file.lastPathComponent) else { throw WorkspaceError.invalidFilename }
        let resolved = file.resolvingSymlinksInPath().standardizedFileURL
        let folder = root.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.deletingLastPathComponent().path == folder.path,
              try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw WorkspaceError.invalidFilename
        }
        return resolved
    }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 200 &&
        name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil
    }

    static func supported(_ name: String) -> Bool {
        ["md", "txt"].contains((name as NSString).pathExtension.lowercased())
    }

    enum WorkspaceError: LocalizedError {
        case noDirectory, invalidFilename, tooLarge, nameUnavailable

        var errorDescription: String? {
            switch self {
            case .noDirectory: "请先选择授权目录。"
            case .invalidFilename: "请选择授权目录中的 Markdown 或纯文本文件。"
            case .tooLarge: "文件超过此版本可读取的大小。"
            case .nameUnavailable: "当前文件名已被占用，请换一个名称。"
            }
        }
    }
}
