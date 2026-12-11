import SwiftUI

/// The digits typed so far. Kept separate from the view so it can be tested.
nonisolated struct PairCodeEntry: Equatable, Sendable {
    static let length = 6
    private(set) var digits = ""

    var isComplete: Bool { digits.count == Self.length }

    mutating func append(_ d: Int) {
        guard (0...9).contains(d), !isComplete else { return }
        digits.append(String(d))
    }

    mutating func deleteLast() {
        if !digits.isEmpty { digits.removeLast() }
    }

    mutating func clear() { digits = "" }
}

/// Pair with a 6-digit code shown on the Pi, so the long token is never typed on the watch.
/// On the Pi: Cyberdeck Chat → Settings → Pair Apple Watch, or run `cyberdeck-pair`.
struct PairingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(StatusRepository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    @State private var entry = PairCodeEntry()
    @State private var busy = false
    @State private var error: PiError?
    @State private var paired = false

    private let rows: [[Int?]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [nil, 0, -1]]

    var body: some View {
        VStack(spacing: 3) {
            codeDisplay
            Text(error?.message ?? (paired ? "Paired" : "Code from the Pi · \(settings.host)"))
                .font(.system(size: 10))
                .foregroundStyle(error != nil ? Deck.high : paired ? Deck.normal : Deck.inkDim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.middle)
            keypad
        }
        .padding(.horizontal, 2)
        // The keypad uses the rounded bottom of the screen; the top stays clear for the back button.
        .ignoresSafeArea(.container, edges: .bottom)
        .sensoryFeedback(.success, trigger: paired)
        .sensoryFeedback(.error, trigger: error)
        .disabled(busy || paired)
    }

    private var codeDisplay: some View {
        HStack(spacing: 4) {
            ForEach(0..<PairCodeEntry.length, id: \.self) { i in
                let chars = Array(entry.digits)
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(i < chars.count ? Deck.berry.opacity(0.25) : Color.white.opacity(0.08))
                    if busy && i == chars.count - 1 {
                        ProgressView().scaleEffect(0.5)
                    } else if paired {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Deck.normal)
                    } else if i < chars.count {
                        Text(String(chars[i])).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                }
                .frame(height: 22)
                if i == 2 { Spacer().frame(width: 3) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pairing code, \(entry.digits.count) of 6 digits entered")
    }

    private var keypad: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 3) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r].indices, id: \.self) { c in
                        key(rows[r][c])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func key(_ value: Int?) -> some View {
        if let value {
            Button {
                error = nil
                if value == -1 { entry.deleteLast() } else { entry.append(value) }
                if entry.isComplete { Task { await claim() } }
            } label: {
                Group {
                    if value == -1 {
                        Image(systemName: "delete.left").font(.system(size: 14, weight: .medium))
                    } else {
                        Text("\(value)").font(.system(size: 18, weight: .medium, design: .rounded))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .frame(minHeight: 27)
            .background(Color.white.opacity(value == -1 ? 0.06 : 0.12), in: .rect(cornerRadius: 8))
            .accessibilityLabel(value == -1 ? "Delete" : "\(value)")
        } else {
            Color.clear.frame(minHeight: 27)
        }
    }

    private func claim() async {
        busy = true
        defer { busy = false }
        let client = PiAPIClient(endpoint: settings.endpoint, token: nil, timeout: 6)
        do {
            let result = try await client.claimPairing(code: entry.digits)
            settings.setToken(result.token)
            paired = true
            repo.restart()
            try? await Task.sleep(for: .seconds(1.2))
            dismiss()
        } catch {
            self.error = error
            entry.clear()
        }
    }
}
