import Foundation

// The JSON contract with the Pi (PiBackend/app/models/schemas.py).
// Every hardware metric is optional: the Pi sends null for what it cannot read,
// and the watch shows "unavailable" rather than a made-up number.

nonisolated struct Usage: Codable, Hashable, Sendable {
    var usedBytes: Int64?
    var totalBytes: Int64?
    var percent: Double?
}

nonisolated struct NetworkInterface: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var ipv4: String?
    var isUp: Bool
    var kind: String
    var id: String { name }
}

nonisolated struct NetworkInfo: Codable, Hashable, Sendable {
    var connected: Bool
    var interfaces: [NetworkInterface]
}

nonisolated struct SystemStatus: Codable, Hashable, Sendable {
    var hostname: String
    var cpuPercent: Double?
    var cpuTempC: Double?
    var memory: Usage
    var storage: Usage
    var uptimeSeconds: Int?
    var bootTime: Date?
    var network: NetworkInfo
    var serviceStatus: String
    var aiService: BackendAIState
    var measuredAt: Date
}

/// States exactly as the Pi names them. Unknown future values decode as `.unknown`
/// instead of failing the whole response.
nonisolated enum BackendAIState: String, Codable, Hashable, Sendable, CaseIterable {
    case idle, listening, processing, thinking, responding, error, offline, unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BackendAIState(rawValue: raw) ?? .unknown
    }
}

nonisolated struct AIStateDTO: Codable, Hashable, Sendable {
    var state: BackendAIState
    var message: String?
    var model: String?
    var generating: Bool
    var preview: String?
    var changedAt: Date
}

nonisolated struct AIResponseDTO: Codable, Hashable, Sendable {
    var preview: String?
    var complete: Bool
    var updatedAt: Date?
}

nonisolated struct HealthDTO: Codable, Hashable, Sendable {
    var ok: Bool
    var service: String
    var version: String
    var time: Date
}

nonisolated enum APICoding {
    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = parseISO8601(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Bad date: \(raw)"))
        }
        return d
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        return e
    }

    /// Python sends microseconds ("…42.682099Z") or none ("…27Z"), with Z or an offset.
    static func parseISO8601(_ raw: String) -> Date? {
        var s = raw
        if s.hasSuffix("+00:00") { s = String(s.dropLast(6)) + "Z" }
        // Trim fractional seconds to milliseconds, which every parser accepts.
        if let dot = s.firstIndex(of: ".") {
            let afterDot = s[s.index(after: dot)...]
            let digits = afterDot.prefix(while: \.isNumber)
            let rest = afterDot.dropFirst(digits.count)
            s = String(s[..<dot]) + "." + String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0) + rest
        }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: s)
    }
}

// MARK: Pairing (a 6-digit code instead of typing the token)

nonisolated struct PairClaimDTO: Codable, Sendable {
    var code: String
}

nonisolated struct PairResultDTO: Codable, Sendable {
    var token: String
    var service: String
}
