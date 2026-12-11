import Foundation
import Observation

nonisolated enum StartMode: String, CaseIterable, Sendable, Identifiable {
    case ai, system
    var id: String { rawValue }
    var title: String { self == .ai ? "AI" : "System" }
}

nonisolated enum AnimationIntensity: String, CaseIterable, Sendable, Identifiable {
    case off, subtle, full
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Scales every motion amplitude of the companion.
    var amplitude: Double {
        switch self {
        case .off: 0
        case .subtle: 0.55
        case .full: 1
        }
    }
}

/// Where the Pi lives and how the app behaves. Plain preferences go to
/// UserDefaults; the token goes to the Keychain.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var host: String { didSet { defaults.set(host, forKey: Keys.host) } }
    var port: Int { didSet { defaults.set(port, forKey: Keys.port) } }
    var refreshSeconds: Double { didSet { defaults.set(refreshSeconds, forKey: Keys.refresh) } }
    var startMode: StartMode { didSet { defaults.set(startMode.rawValue, forKey: Keys.startMode) } }
    var intensity: AnimationIntensity { didSet { defaults.set(intensity.rawValue, forKey: Keys.intensity) } }
    var celsius: Bool { didSet { defaults.set(celsius, forKey: Keys.celsius) } }
    var demoMode: Bool { didSet { defaults.set(demoMode, forKey: Keys.demo) } }
    /// Whether a token is saved. The token itself is never read back into the UI.
    private(set) var hasToken: Bool

    static let refreshChoices: [Double] = [2, 5, 10, 30]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        host = defaults.string(forKey: Keys.host) ?? "raspberrypi.local"
        port = (defaults.object(forKey: Keys.port) as? Int) ?? 8765
        refreshSeconds = (defaults.object(forKey: Keys.refresh) as? Double) ?? 5
        startMode = StartMode(rawValue: defaults.string(forKey: Keys.startMode) ?? "") ?? .ai
        intensity = AnimationIntensity(rawValue: defaults.string(forKey: Keys.intensity) ?? "") ?? .full
        celsius = (defaults.object(forKey: Keys.celsius) as? Bool) ?? true
        demoMode = defaults.bool(forKey: Keys.demo)
        hasToken = KeychainStore.readToken() != nil
    }

    func setToken(_ token: String) {
        KeychainStore.saveToken(token)
        hasToken = KeychainStore.readToken() != nil
    }

    func reset() {
        for key in [Keys.host, Keys.port, Keys.refresh, Keys.startMode, Keys.intensity, Keys.celsius, Keys.demo] {
            defaults.removeObject(forKey: key)
        }
        KeychainStore.deleteToken()
        host = "raspberrypi.local"
        port = 8765
        refreshSeconds = 5
        startMode = .ai
        intensity = .full
        celsius = true
        demoMode = false
        hasToken = false
    }

    /// A snapshot that can cross into the network layer.
    var endpoint: Endpoint { Endpoint(host: host, port: port) }

    private enum Keys {
        static let host = "pi.host", port = "pi.port", refresh = "pi.refresh"
        static let startMode = "ui.startMode", intensity = "ui.intensity", celsius = "ui.celsius"
        static let demo = "ui.demo"
    }
}

/// Validated server address.
nonisolated struct Endpoint: Sendable, Equatable {
    var host: String
    var port: Int

    enum Problem: Error, Equatable { case emptyHost, badHost, badPort }

    func baseURL() throws(Problem) -> URL {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !h.isEmpty else { throw .emptyHost }
        guard (1...65_535).contains(port) else { throw .badPort }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-:[]"))
        guard h.unicodeScalars.allSatisfy(allowed.contains), !h.contains(" ") else { throw .badHost }
        guard let url = URL(string: "http://\(h):\(port)/api/v1/") else { throw .badHost }
        return url
    }
}
