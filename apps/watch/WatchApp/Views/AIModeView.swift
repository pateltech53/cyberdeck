import SwiftUI

/// AI mode: Berry fills the screen; a Liquid Glass pill under him names the state.
/// Text is secondary on purpose.
struct AIModeView: View {
    @Environment(StatusRepository.self) private var repo
    @Environment(AppSettings.self) private var settings
    @State private var showResponse = false
    @Namespace private var glass

    private var mood: CompanionMood { repo.mood }

    private var statusLine: String {
        switch mood {
        case .offline:
            if repo.isLive { return "AI offline" }
            return repo.error?.short ?? (repo.link == .connecting ? "Connecting…" : "Pi unreachable")
        case .error:
            return repo.ai?.message.flatMap { $0.isEmpty ? nil : $0 } ?? "Assistant error"
        case .thinking: return "Thinking…"
        case .listening: return "Listening…"
        case .responding: return "Answering"
        case .idle: return "Ready"
        }
    }

    private var preview: String? {
        guard mood == .responding else { return nil }
        return repo.ai?.preview
    }

    var body: some View {
        GeometryReader { geo in
            // Berry always gets the same share of the screen; the pill floats
            // over his feet and grows upward for a preview, never shrinking him.
            ZStack(alignment: .bottom) {
                BerryBotView(mood: mood, intensity: settings.intensity)
                    .frame(width: geo.size.width + 16, height: geo.size.height * 0.86)
                    .frame(maxHeight: .infinity, alignment: .top)

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 6) {
                        Button { showResponse = true } label: { pill }
                            .buttonStyle(.plain)
                            .disabled(repo.lastAnswer == nil && mood != .error && !repo.isLive)
                            .glassEffectID("pill", in: glass)

                        if repo.isDemo {
                            Button {
                                advanceDemo()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.footnote.weight(.semibold))
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .glassEffectID("demo", in: glass)
                            .accessibilityLabel("Next AI state")
                            .accessibilityHint("Demo mode only")
                        }
                    }
                }
                // Clear of the rounded screen corners.
                .padding(.horizontal, 8)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(.smooth(duration: 0.35), value: mood)
        .animation(.smooth(duration: 0.35), value: preview)
        .sensoryFeedback(.error, trigger: mood) { _, new in new == .error }
        .sheet(isPresented: $showResponse) { ResponseSheet() }
        .overlay(alignment: .topLeading) {
            if repo.isDemo { DemoBadge().padding(.leading, 4) }
        }
    }

    private var pill: some View {
        let tint: Color? = switch mood {
        case .error: Deck.high
        case .listening: Deck.voice
        case .offline: nil
        default: nil
        }
        // Always two lines, so the pill never grows over Berry's face.
        return VStack(spacing: 0) {
            if preview == nil {
                Text("Berry")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(Deck.ink)
            }
            HStack(spacing: 4) {
                Image(systemName: mood.symbol)
                    .symbolEffect(.pulse, isActive: mood == .thinking || mood == .listening)
                    .imageScale(.small)
                    .foregroundStyle(Deck.color(for: mood))
                Text(statusLine)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            .font(.system(.caption2, design: .rounded, weight: .medium))
            .foregroundStyle(mood == .error ? Deck.high : Deck.inkDim)
            if let preview {
                HStack(spacing: 2) {
                    Text(preview)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .foregroundStyle(Deck.inkDim)
                }
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Deck.ink)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minWidth: 96)
        .glassEffect(tint.map { .regular.tint($0.opacity(0.28)).interactive() } ?? .regular.interactive(), in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Berry: \(statusLine)\(preview.map { ". \($0)" } ?? "")")
        .accessibilityHint("Shows the latest answer")
    }

    private func advanceDemo() {
        let order: [BackendAIState] = [.idle, .listening, .thinking, .responding, .error, .offline]
        let current = repo.demoForced ?? repo.ai?.state ?? .idle
        let i = order.firstIndex(of: current == .processing ? .thinking : current) ?? 0
        repo.demoForced = order[(i + 1) % order.count]
    }
}

struct DemoBadge: View {
    var body: some View {
        Text("DEMO")
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .foregroundStyle(Deck.voice)
            .overlay(Capsule().strokeBorder(Deck.voice.opacity(0.7), lineWidth: 1))
            .accessibilityLabel("Demo mode: simulated data")
    }
}

/// The latest answer, or the error in full.
struct ResponseSheet: View {
    @Environment(StatusRepository.self) private var repo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if repo.mood == .error {
                    Label("Assistant error", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Deck.high)
                    Text(repo.ai?.message ?? "No details from the Pi.")
                } else {
                    Text("Latest answer")
                        .font(.system(.caption2, design: .monospaced, weight: .medium))
                        .foregroundStyle(Deck.inkDim)
                    Text(repo.lastAnswer ?? "No answer yet.")
                }
                if let model = repo.ai?.model {
                    Text(model)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Deck.inkDim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Berry")
        .task { await repo.loadLatestAnswer() }
    }
}
