import SwiftUI

/// A ring gauge in the style of a diagnostic readout: thin track, level colour,
/// a monospaced value in the middle, and a small-caps label under it.
struct GaugeRing: View {
    let label: String
    let value: Double?          // 0…100 drives the ring
    let display: String         // what the middle says
    var unit: String = ""
    let level: MetricLevel
    var stale = false

    var body: some View {
        let color = stale ? Deck.unavailable : Deck.color(for: level)
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(Deck.graphiteHi, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: (value ?? 0) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.smooth(duration: 0.6), value: value)
                HStack(spacing: 0) {
                    Text(display)
                        .font(.system(.footnote, design: .monospaced, weight: .semibold))
                        .contentTransition(.numericText(value: value ?? 0))
                        .animation(.snappy, value: display)
                    Text(unit)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Deck.inkDim)
                }
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(.horizontal, 5)
                .foregroundStyle(value == nil ? Deck.unavailable : Deck.ink)
            }
            .frame(width: 44, height: 44)
            Text(label)
                .font(.system(.caption2, design: .monospaced, weight: .medium))
                .foregroundStyle(Deck.inkDim)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value == nil ? "Unavailable" : "\(display)\(unit), \(level.label)\(stale ? ", cached" : "")")
    }
}

/// A one-line readout row for the detail screen.
struct ReadoutRow: View {
    let label: String
    let value: String
    var level: MetricLevel? = nil
    var bar: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(.caption2, design: .monospaced, weight: .medium))
                    .foregroundStyle(Deck.inkDim)
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(.footnote, design: .monospaced, weight: .semibold))
                    .foregroundStyle(level.map { $0 == .unavailable ? Deck.unavailable : Deck.ink } ?? Deck.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let bar {
                Capsule().fill(Deck.graphiteHi)
                    .frame(height: 3)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(Deck.color(for: level ?? .normal))
                                .frame(width: geo.size.width * min(1, max(0, bar / 100)))
                        }
                    }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "LIVE", "12s ago", "CACHED 4m ago": always computed from the timeline's date.
struct FreshnessLabel: View {
    let updatedAt: Date?
    let stale: Bool
    var demo = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let text = Self.text(updatedAt: updatedAt, stale: stale, demo: demo, now: context.date)
            Label {
                Text(text)
            } icon: {
                Circle().fill(demo ? Deck.voice : stale ? Deck.elevated : Deck.normal).frame(width: 5, height: 5)
            }
            .labelStyle(DotLabelStyle())
            .font(.system(.caption2, design: .monospaced, weight: .medium))
            .foregroundStyle(stale ? Deck.elevated : Deck.inkDim)
            .monospacedDigit()
        }
    }

    nonisolated static func text(updatedAt: Date?, stale: Bool, demo: Bool, now: Date) -> String {
        if demo { return "DEMO DATA" }
        guard let updatedAt else { return "NO DATA YET" }
        let age = max(0, Int(now.timeIntervalSince(updatedAt)))
        let ago = age < 60 ? "\(age)s" : age < 3600 ? "\(age / 60)m" : age < 86_400 ? "\(age / 3600)h" : "\(age / 86_400)d"
        if stale { return "CACHED · \(ago) AGO" }
        return age < 3 ? "LIVE" : "LIVE · \(ago)"
    }
}

struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

/// A fine, technical panel: graphite fill and a hairline edge. Content, not glass.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Deck.graphite, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Deck.hairline, lineWidth: 0.5))
    }
}

/// Little amber or red strip that says the data is not live and why.
struct LinkBanner: View {
    let error: PiError?
    let stale: Bool

    var body: some View {
        if let error {
            Label(error.message, systemImage: error == .unauthorized ? "key.slash" : "wifi.exclamationmark")
                .font(.footnote)
                .foregroundStyle(Deck.high)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Connection problem: \(error.message)")
        } else if stale {
            Label("Waiting for fresh data", systemImage: "clock.arrow.circlepath")
                .font(.footnote)
                .foregroundStyle(Deck.elevated)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
