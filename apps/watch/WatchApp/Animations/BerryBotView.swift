import SwiftUI

/// A continuous clock for Berry's motion, measured from app launch so the
/// numbers stay small and precise.
nonisolated enum BerryClock {
    static let origin = Date()
    static func t(_ date: Date) -> Double { date.timeIntervalSince(origin) }
}

/// Berry, the cyberdeck's companion. Draws one frame per timeline tick from the
/// date TimelineView supplies, so a frame for any date (present or future) is
/// the same frame.
///
/// Stops moving, and shows a still pose with the same expression, when:
/// the app is not active, the wrist is down (luminance reduced), the timeline
/// cadence drops below live, Reduce Motion is on, or animation is set to Off.
struct BerryBotView: View {
    let mood: CompanionMood
    var intensity: AnimationIntensity = .full

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.scenePhase) private var scenePhase

    @State private var previous: CompanionMood?
    @State private var changedAt = BerryClock.t(.now)

    private var canMove: Bool {
        intensity != .off && !reduceMotion && !luminanceReduced && scenePhase == .active
    }

    /// A moment in each state's loop where every prop is visible, for the still pose.
    private static let stillT = 2.6 * 100 + 1.56

    var body: some View {
        // 30 fps: on a watch, at rest, this reads the same as 60 and costs half.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !canMove)) { context in
            let live = canMove && context.cadence == .live
            let t = live ? BerryClock.t(context.date) : Self.stillT
            let pose = live
                ? BerryMotion.pose(at: t, mood: mood, previous: previous, changedAt: changedAt, amp: intensity.amplitude)
                : BerryMotion.pose(mood, t: t, since: 10, previous: nil, amp: 0)
            Canvas(rendersAsynchronously: false) { ctx, size in
                BerryRenderer.draw(pose, t: t, in: &ctx, size: size)
            }
        }
        .onChange(of: mood) { old, _ in
            previous = old
            changedAt = BerryClock.t(.now)
        }
        .accessibilityElement()
        .accessibilityLabel("Berry, your assistant")
        .accessibilityValue(mood.title)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

#Preview("All moods") {
    ScrollView {
        ForEach(CompanionMood.allCases) { mood in
            VStack(spacing: 0) {
                BerryBotView(mood: mood).frame(height: 150)
                Text(mood.title).font(.caption2)
            }
        }
    }
}
