import SwiftUI

/// SYSTEM mode, compact: four gauges, uptime, network and the AI service.
struct SystemOverviewView: View {
    @Environment(StatusRepository.self) private var repo
    @Environment(AppSettings.self) private var settings

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let stale = repo.isStale(at: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    header(stale: stale)
                    LinkBanner(error: repo.error, stale: stale && repo.error == nil && repo.status != nil)

                    if let s = repo.status {
                        gauges(s, stale: stale)
                        footer(s, stale: stale)
                        NavigationLink {
                            SystemDetailView()
                        } label: {
                            Label("Details", systemImage: "list.bullet.rectangle")
                                .font(.footnote)
                                .frame(maxWidth: .infinity)
                        }
                        .tint(Deck.graphiteHi)
                    } else {
                        emptyState
                    }
                }
            }
        }
    }

    private func header(stale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(repo.status?.hostname.replacingOccurrences(of: ".local", with: "") ?? settings.host)
                    .font(.system(.headline, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if repo.isDemo { DemoBadge() }
            }
            FreshnessLabel(updatedAt: repo.statusAt, stale: stale, demo: repo.isDemo)
        }
        .accessibilityElement(children: .combine)
    }

    private func gauges(_ s: SystemStatus, stale: Bool) -> some View {
        let cols = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: cols, spacing: 6) {
            GaugeRing(label: "CPU", value: s.cpuPercent, display: DeckFormat.percent(s.cpuPercent), unit: "%",
                      level: .cpu(s.cpuPercent), stale: stale)
            GaugeRing(label: "TEMP", value: s.cpuTempC.map { min(100, $0) },
                      display: DeckFormat.temperature(s.cpuTempC, celsius: settings.celsius),
                      unit: s.cpuTempC == nil ? "" : (settings.celsius ? "C" : "F"),
                      level: .temperature(s.cpuTempC), stale: stale)
            GaugeRing(label: "RAM", value: s.memory.percent, display: DeckFormat.percent(s.memory.percent), unit: "%",
                      level: .memory(s.memory.percent), stale: stale)
            GaugeRing(label: "DISK", value: s.storage.percent, display: DeckFormat.percent(s.storage.percent), unit: "%",
                      level: .storage(s.storage.percent), stale: stale)
        }
    }

    private func footer(_ s: SystemStatus, stale: Bool) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 4) {
                UptimeReadout(status: s, live: !stale)
                let wifi = s.network.interfaces.first { $0.ipv4 != nil }
                ReadoutRow(label: "NET", value: s.network.connected ? (wifi?.ipv4 ?? "Up") : "Down",
                           level: s.network.connected ? .normal : .high)
                ReadoutRow(label: "AI", value: CompanionMood.from(s.aiService, reachable: true).title,
                           level: s.aiService == .offline ? .unavailable : s.aiService == .error ? .high : .normal)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "cpu")
                .font(.title2)
                .foregroundStyle(Deck.inkDim)
            Text(repo.link == .connecting ? "Connecting to the Pi…" : "No data from the Pi yet.")
                .font(.footnote)
                .multilineTextAlignment(.center)
            Text("Check the address and token in Settings, or turn on Demo mode.")
                .font(.caption2)
                .foregroundStyle(Deck.inkDim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}

/// Uptime ticks every second from the Pi's boot time: the TimelineView date
/// drives it, not a network request. When data is cached it freezes and says so.
struct UptimeReadout: View {
    let status: SystemStatus
    let live: Bool

    var body: some View {
        if live, let boot = status.bootTime {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ReadoutRow(label: "UP", value: DeckFormat.duration(Int(context.date.timeIntervalSince(boot))))
            }
        } else if let up = status.uptimeSeconds {
            ReadoutRow(label: "UP", value: DeckFormat.duration(up) + (live ? "" : " *"))
                .accessibilityHint(live ? "" : "As of the last update")
        } else {
            ReadoutRow(label: "UP", value: "--", level: .unavailable)
        }
    }
}

/// SYSTEM mode, detailed.
struct SystemDetailView: View {
    @Environment(StatusRepository.self) private var repo
    @Environment(AppSettings.self) private var settings

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let stale = repo.isStale(at: context.date)
            List {
                if let s = repo.status {
                    Section {
                        FreshnessLabel(updatedAt: repo.statusAt, stale: stale, demo: repo.isDemo)
                        if let statusAt = repo.statusAt {
                            ReadoutRow(label: "MEASURED", value: statusAt.formatted(date: .omitted, time: .standard))
                        }
                    }
                    Section("Processor") {
                        ReadoutRow(label: "LOAD", value: s.cpuPercent.map { "\(DeckFormat.percent($0))%" } ?? "Unavailable",
                                   level: .cpu(s.cpuPercent), bar: s.cpuPercent)
                        ReadoutRow(label: "TEMP",
                                   value: s.cpuTempC == nil ? "Unavailable"
                                       : DeckFormat.temperature(s.cpuTempC, celsius: settings.celsius) + (settings.celsius ? "C" : "F"),
                                   level: .temperature(s.cpuTempC), bar: s.cpuTempC.map { min(100, $0) })
                        ReadoutRow(label: "STATE", value: MetricLevel.temperature(s.cpuTempC).label)
                    }
                    Section("Memory") {
                        usage("RAM", s.memory, level: .memory(s.memory.percent))
                        usage("DISK", s.storage, level: .storage(s.storage.percent))
                    }
                    Section("System") {
                        UptimeReadout(status: s, live: !stale)
                        ReadoutRow(label: "HOST", value: s.hostname)
                        ReadoutRow(label: "SERVICE", value: s.serviceStatus.uppercased())
                        ReadoutRow(label: "AI", value: CompanionMood.from(s.aiService, reachable: true).title)
                        if let model = repo.ai?.model { ReadoutRow(label: "MODEL", value: model) }
                    }
                    Section("Network") {
                        ReadoutRow(label: "LINK", value: s.network.connected ? "Connected" : "Disconnected",
                                   level: s.network.connected ? .normal : .high)
                        ForEach(s.network.interfaces) { i in
                            ReadoutRow(label: i.name.uppercased(), value: i.ipv4 ?? (i.isUp ? "Up" : "Down"))
                        }
                    }
                } else {
                    Text("No data yet.")
                }
            }
        }
        .navigationTitle("Diagnostics")
    }

    private func usage(_ label: String, _ u: Usage, level: MetricLevel) -> some View {
        let value: String = if let used = u.usedBytes, let total = u.totalBytes {
            "\(DeckFormat.bytes(used)) / \(DeckFormat.bytes(total))"
        } else { "Unavailable" }
        return ReadoutRow(label: label, value: value, level: level, bar: u.percent)
    }
}
