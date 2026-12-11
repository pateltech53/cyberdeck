import Foundation

/// The small summary the app hands to the watch-face complication through the
/// App Group. No token, no response text: just what the complication draws.
nonisolated struct SharedSnapshot: Codable, Sendable, Equatable {
    var hostname: String
    var cpuPercent: Double?
    var cpuTempC: Double?
    var mood: CompanionMood
    var updatedAt: Date
    var isDemo: Bool

    static let appGroup = "group.com.cyberdeck.companion"
    static let key = "complication.snapshot.v1"
    /// After this long without a successful update the complication shows grey.
    static let staleAfter: TimeInterval = 20 * 60

    func isStale(at date: Date) -> Bool { date.timeIntervalSince(updatedAt) > Self.staleAfter }

    static func load() -> SharedSnapshot? {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SharedSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroup)?.set(data, forKey: Self.key)
    }

    static let placeholder = SharedSnapshot(hostname: "cyberdeck", cpuPercent: 23, cpuTempC: 52,
                                            mood: .idle, updatedAt: .now, isDemo: true)
}
