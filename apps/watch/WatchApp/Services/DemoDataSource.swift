import Foundation

/// Simulated Pi for the simulator and for showing the app without hardware.
/// Everything it returns is marked as demo in the UI.
nonisolated struct DemoDataSource: PiDataSource {
    let start: Date
    /// When set, the AI stays in this state (the manual "next state" control).
    let forced: BackendAIState?

    static let script: [(BackendAIState, TimeInterval)] = [
        (.idle, 7), (.listening, 4), (.thinking, 5), (.responding, 6), (.idle, 5), (.processing, 3), (.error, 4),
    ]
    static let previews = [
        "CPU is at a comfortable load and the fan is quiet. Memory has plenty of headroom.",
        "The capital of the UAE is Abu Dhabi. Dubai is the largest city.",
        "I'm running fully offline on the Pi 5. No cloud required.",
    ]

    func health() async throws(PiError) -> HealthDTO {
        HealthDTO(ok: true, service: "demo", version: "demo", time: .now)
    }

    func status() async throws(PiError) -> SystemStatus { Self.status(at: .now, start: start) }

    func aiState() async throws(PiError) -> AIStateDTO { Self.ai(at: .now, start: start, forced: forced) }

    func aiResponse() async throws(PiError) -> AIResponseDTO {
        AIResponseDTO(preview: Self.previews[0], complete: true, updatedAt: .now)
    }

    static func status(at date: Date, start: Date) -> SystemStatus {
        let t = date.timeIntervalSince(start)
        let cpu = 22 + 14 * sin(t / 7) + 9 * sin(t / 2.3) + (Int(t / 20) % 4 == 0 ? 30 : 0)
        let temp = 51 + 6 * sin(t / 30) + cpu * 0.08
        let total: Int64 = 8 * 1_073_741_824
        let memPct = 58 + 6 * sin(t / 25)
        let diskTotal: Int64 = 128 * 1_000_000_000
        return SystemStatus(
            hostname: "demo-deck",
            cpuPercent: min(100, max(0, cpu)),
            cpuTempC: temp,
            memory: Usage(usedBytes: Int64(Double(total) * memPct / 100), totalBytes: total, percent: memPct),
            storage: Usage(usedBytes: diskTotal * 41 / 100, totalBytes: diskTotal, percent: 41),
            uptimeSeconds: 3 * 86_400 + 4 * 3_600 + Int(t),
            bootTime: start.addingTimeInterval(-(3 * 86_400 + 4 * 3_600)),
            network: NetworkInfo(connected: true, interfaces: [
                NetworkInterface(name: "wlan0", ipv4: "192.168.1.42", isUp: true, kind: "wifi"),
            ]),
            serviceStatus: "demo",
            aiService: ai(at: date, start: start, forced: nil).state,
            measuredAt: date
        )
    }

    static func ai(at date: Date, start: Date, forced: BackendAIState?) -> AIStateDTO {
        let period = script.reduce(0) { $0 + $1.1 }
        let t = date.timeIntervalSince(start).truncatingRemainder(dividingBy: period)
        var state = BackendAIState.idle
        var began = 0.0
        var acc = 0.0
        for (s, length) in script {
            if t < acc + length { state = s; began = acc; break }
            acc += length
        }
        if let forced { state = forced }
        let cycle = Int(date.timeIntervalSince(start) / period)
        let preview = state == .responding ? previews[cycle % previews.count] : nil
        return AIStateDTO(
            state: state,
            message: state == .error ? "Demo: model failed to load" : "Demo",
            model: "demo-model",
            generating: state == .responding,
            preview: preview,
            changedAt: forced == nil ? date.addingTimeInterval(-(t - began)) : date
        )
    }
}
