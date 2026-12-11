import SwiftUI
import WidgetKit

/// Watch-face complication. It shows what the app last saw (written to the App
/// Group by the app and by background refresh); it does not poll the Pi itself.
/// Entries at +0, +10 and +20 minutes let it turn grey on its own once the data
/// is old, so a stale number is never shown as live.
struct DeckEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedSnapshot?
}

struct DeckProvider: TimelineProvider {
    func placeholder(in context: Context) -> DeckEntry { DeckEntry(date: .now, snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (DeckEntry) -> Void) {
        completion(DeckEntry(date: .now, snapshot: context.isPreview ? .placeholder : SharedSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeckEntry>) -> Void) {
        let snap = SharedSnapshot.load()
        let now = Date.now
        let entries = [0, 10, 20].map { DeckEntry(date: now.addingTimeInterval(Double($0) * 60), snapshot: snap) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct DeckComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeckEntry

    private var stale: Bool { entry.snapshot?.isStale(at: entry.date) ?? true }
    private var cpu: Double? { stale ? nil : entry.snapshot?.cpuPercent }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: cpu ?? 0, in: 0...100) {
                Image(systemName: "cpu")
            } currentValueLabel: {
                Text(cpu.map { "\(Int($0))" } ?? "--")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(stale ? Deck.unavailable : Deck.color(for: .cpu(cpu)))
            .widgetAccentable()

        case .accessoryCorner:
            Image(systemName: entry.snapshot.map { stale ? "wifi.slash" : $0.mood.symbol } ?? "cpu")
                .font(.title3)
                .widgetLabel {
                    Text(cpu.map { "CPU \(Int($0))%" } ?? "Pi offline")
                }

        case .accessoryInline:
            if let s = entry.snapshot, !stale {
                Text("\(s.isDemo ? "Demo " : "")CPU \(DeckFormat.percent(s.cpuPercent))% · \(s.mood.title)")
            } else {
                Text("Cyberdeck offline")
            }

        default: // .accessoryRectangular
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: stale ? "wifi.slash" : "dot.radiowaves.left.and.right")
                    Text(entry.snapshot?.hostname.replacingOccurrences(of: ".local", with: "") ?? "Cyberdeck")
                        .lineLimit(1)
                    if entry.snapshot?.isDemo == true { Text("DEMO").font(.caption2) }
                }
                .font(.headline)
                .widgetAccentable()
                if let s = entry.snapshot {
                    Text(stale ? "Offline · last data" : "CPU \(DeckFormat.percent(s.cpuPercent))% · \(DeckFormat.temperature(s.cpuTempC, celsius: true))")
                    HStack(spacing: 3) {
                        Text("AI \(stale ? "–" : s.mood.title) ·")
                        Text(s.updatedAt, style: .relative)
                    }
                    .foregroundStyle(.secondary)
                } else {
                    Text("Open the app to connect").foregroundStyle(.secondary)
                }
            }
            .font(.system(.caption, design: .monospaced))
        }
    }
}

@main
struct CyberdeckWidgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CyberdeckStatus", provider: DeckProvider()) { entry in
            DeckComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Cyberdeck")
        .description("Pi online state, CPU and the assistant's state, as of the last update.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
