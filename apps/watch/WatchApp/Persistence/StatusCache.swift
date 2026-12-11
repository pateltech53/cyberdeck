import Foundation

/// The last good data, so the app opens on something instead of a spinner.
nonisolated struct CachedState: Codable, Sendable, Equatable {
    var status: SystemStatus?
    var statusAt: Date?
    var ai: AIStateDTO?
    var aiAt: Date?
}

nonisolated struct StatusCache: Sendable {
    let url: URL

    static let standard: StatusCache = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return StatusCache(url: dir.appending(path: "last-status.json"))
    }()

    func load() -> CachedState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? APICoding.decoder().decode(CachedState.self, from: data)
    }

    func save(_ state: CachedState) {
        guard let data = try? APICoding.encoder().encode(state) else { return }
        // Complete file protection is unavailable to background refresh before
        // first unlock; this data holds no secrets, so the default class is fine.
        try? data.write(to: url, options: .atomic)
    }

    func clear() { try? FileManager.default.removeItem(at: url) }
}
