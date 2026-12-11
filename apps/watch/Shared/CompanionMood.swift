import Foundation

/// What the watch shows. Every mapping from the Pi's words to the watch's
/// faces lives in this file and nowhere else.
nonisolated enum CompanionMood: String, CaseIterable, Codable, Sendable, Identifiable {
    case idle, listening, thinking, responding, error, offline
    var id: String { rawValue }

    /// Pi state → watch state. `reachable` is false when the watch cannot reach the Pi.
    static func from(_ backend: BackendAIState?, reachable: Bool) -> CompanionMood {
        guard reachable, let backend else { return .offline }
        switch backend {
        case .idle: return .idle
        case .listening: return .listening
        case .processing, .thinking: return .thinking
        case .responding: return .responding
        case .error: return .error
        case .offline: return .offline
        case .unknown: return .idle
        }
    }

    var title: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .responding: "Responding"
        case .error: "Error"
        case .offline: "Offline"
        }
    }

    var symbol: String {
        switch self {
        case .idle: "circle.fill"
        case .listening: "waveform"
        case .thinking: "gearshape"
        case .responding: "text.bubble"
        case .error: "exclamationmark.triangle.fill"
        case .offline: "wifi.slash"
        }
    }
}

/// Threshold bands for gauges. Values chosen for a Pi 5, which starts to
/// throttle at 80 °C and hard-limits at 85 °C.
nonisolated enum MetricLevel: Sendable, Equatable {
    case normal, elevated, high, unavailable

    static func cpu(_ v: Double?) -> MetricLevel { band(v, 60, 85) }
    static func temperature(_ c: Double?) -> MetricLevel { band(c, 65, 78) }
    static func memory(_ v: Double?) -> MetricLevel { band(v, 75, 90) }
    static func storage(_ v: Double?) -> MetricLevel { band(v, 80, 95) }

    static func band(_ value: Double?, _ elevated: Double, _ high: Double) -> MetricLevel {
        guard let value, value.isFinite else { return .unavailable }
        if value >= high { return .high }
        if value >= elevated { return .elevated }
        return .normal
    }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .elevated: "Elevated"
        case .high: "High"
        case .unavailable: "Unavailable"
        }
    }
}
