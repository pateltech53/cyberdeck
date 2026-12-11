import SwiftUI

/// The design tokens. Dark by design: watchOS has no light appearance.
/// Contrast figures (WCAG 2.x, computed): first against black, then against graphite #131417.
nonisolated enum Deck {
    // Surfaces
    static let void = Color.black
    static let graphite = Color(red: 0.075, green: 0.078, blue: 0.090)      // #131417
    static let graphiteHi = Color(red: 0.125, green: 0.129, blue: 0.145)    // #202125
    static let hairline = Color.white.opacity(0.10)

    // Content
    static let ink = Color(red: 0.95, green: 0.95, blue: 0.97)              // #F2F2F7, 18.8:1 / 16.5:1
    static let inkDim = Color(red: 0.62, green: 0.63, blue: 0.68)           // #9EA1AD, 8.2:1 / 7.2:1

    // Brand: the berry. Saved for the companion and the one key accent.
    static let berry = Color(red: 0.91, green: 0.20, blue: 0.38)            // #E83361, 5.1:1 / 4.5:1
    static let berryDeep = Color(red: 0.55, green: 0.05, blue: 0.20)
    static let leaf = Color(red: 0.55, green: 0.80, blue: 0.24)             // #8CCC3D
    static let eyeGlow = Color(red: 0.96, green: 0.95, blue: 1.0)
    static let voice = Color(red: 0.70, green: 0.58, blue: 1.0)             // #B394FF, 8.6:1 / 7.5:1

    // Signals: one meaning each.
    static let normal = Color(red: 0.24, green: 0.86, blue: 0.59)           // #3DDC97, 11.9:1 / 10.4:1
    static let elevated = Color(red: 1.0, green: 0.69, blue: 0.13)          // #FFB020, 11.5:1 / 10.1:1
    static let high = Color(red: 1.0, green: 0.33, blue: 0.40)              // #FF5466, 6.7:1 / 5.9:1
    static let unavailable = Color(red: 0.518, green: 0.529, blue: 0.573)   // #848792, 5.8:1 / 5.1:1

    static func color(for level: MetricLevel) -> Color {
        switch level {
        case .normal: normal
        case .elevated: elevated
        case .high: high
        case .unavailable: unavailable
        }
    }

    static func color(for mood: CompanionMood) -> Color {
        switch mood {
        case .idle: normal
        case .listening: voice
        case .thinking: elevated
        case .responding: eyeGlow
        case .error: high
        case .offline: unavailable
        }
    }
}

nonisolated enum DeckFormat {
    static func percent(_ v: Double?) -> String {
        guard let v else { return "--" }
        return "\(Int(v.rounded()))"
    }

    static func temperature(_ c: Double?, celsius: Bool) -> String {
        guard let c else { return "--" }
        return celsius ? "\(Int(c.rounded()))°" : "\(Int((c * 9 / 5 + 32).rounded()))°"
    }

    static func bytes(_ b: Int64?) -> String {
        guard let b else { return "--" }
        let gb = Double(b) / 1_073_741_824
        return gb >= 100 ? String(format: "%.0fG", gb) : String(format: "%.1fG", gb)
    }

    /// "3d 04h", "4h 12m", "12m 09s"
    static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let d = s / 86_400, h = (s % 86_400) / 3_600, m = (s % 3_600) / 60, sec = s % 60
        if d > 0 { return String(format: "%dd %02dh", d, h) }
        if h > 0 { return String(format: "%dh %02dm", h, m) }
        return String(format: "%dm %02ds", m, sec)
    }
}
