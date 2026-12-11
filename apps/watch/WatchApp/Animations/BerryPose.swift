import Foundation

/// Berry's whole body language at one instant. Every field is a plain number,
/// so two poses can be blended field by field during a state change.
///
/// Motion design ported from the Frogurt three.js mascot: a pure pose(t)
/// function, a 0.45 s smootherstep blend between states, breathing,
/// look-around saccades, scheduled blinks, the "done" hop, the "limit" shake,
/// rising thought bubbles and an orbiting companion that passes behind the head.
nonisolated struct BerryPose: Sendable, Equatable {
    // Body (pivoting from the seat between the feet)
    var x = 0.0, hop = 0.0, tilt = 0.0, sx = 1.0, sy = 1.0, yaw = 0.0
    // Eyes
    var lookX = 0.0, lookY = 0.0, blink = 0.0, eyeScale = 1.0
    var pill = 1.0, happy = 0.0, bar = 0.0, cross = 0.0
    var eyeDim = 0.0
    // Body colour
    var gloom = 0.0, wilt = 0.0, droop = 0.0, leafSway = 0.0
    // Limbs
    var wave = 0.0, waveSwing = 0.0, chin = 0.0
    // Props
    var think = 0.0, orbit = 0.0, waveform = 0.0, sparkle = 0.0, speak = 0.0, warn = 0.0, sleep = 0.0
    var ventGlow = 0.35

    static func mix(_ a: BerryPose, _ b: BerryPose, _ f: Double) -> BerryPose {
        func m(_ k: WritableKeyPath<BerryPose, Double>, _ r: inout BerryPose) { r[keyPath: k] = a[keyPath: k] + (b[keyPath: k] - a[keyPath: k]) * f }
        var r = b
        for k in BerryPose.fields { m(k, &r) }
        return r
    }

    // Key paths to immutable stored properties; never mutated.
    nonisolated(unsafe) static let fields: [WritableKeyPath<BerryPose, Double>] = [
        \.x, \.hop, \.tilt, \.sx, \.sy, \.yaw, \.lookX, \.lookY, \.blink, \.eyeScale,
        \.pill, \.happy, \.bar, \.cross, \.eyeDim, \.gloom, \.wilt, \.droop, \.leafSway,
        \.wave, \.waveSwing, \.chin, \.think, \.orbit, \.waveform, \.sparkle, \.speak, \.warn, \.sleep, \.ventGlow,
    ]
}

nonisolated enum BerryMotion {
    static let blendDuration = 0.45

    // MARK: helpers

    @inline(__always) static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, v)) }

    static func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
        let t = clamp((v - a) / (b - a))
        return t * t * (3 - 2 * t)
    }

    /// 6t⁵ − 15t⁴ + 10t³: starts and ends with zero velocity and acceleration.
    static func smootherstep(_ s: Double) -> Double {
        let t = clamp(s)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// Deterministic 0…1 noise. A function of time, not of a random generator,
    /// so a TimelineView can render any date (including future ones) the same way.
    static func hash01(_ n: Int, _ salt: Int = 0) -> Double {
        var z = UInt64(bitPattern: Int64(n &* 0x9E37 &+ salt &* 0x85EB))
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z % 10_000) / 10_000
    }

    /// Eyes wander: a new target every 2.8 s, with a quick eased saccade to it.
    static func gaze(_ t: Double) -> (Double, Double) {
        let seg = 2.8
        let k = Int(floor(t / seg))
        let f = smooth(0, 0.22, (t / seg) - floor(t / seg))
        func at(_ i: Int) -> (Double, Double) { (hash01(i, 1) - 0.5, (hash01(i, 2) - 0.5) * 0.7) }
        let a = at(k - 1), b = at(k)
        return (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f)
    }

    /// 0…1…0 over 0.15 s, scheduled at a pseudo-random moment in each window.
    static func blink(_ t: Double, every window: Double) -> Double {
        let k = Int(floor(t / window))
        let start = Double(k) * window + hash01(k, 7) * (window - 0.4)
        let b = (t - start) / 0.15
        guard b >= 0, b <= 1 else { return 0 }
        return b < 0.4 ? b / 0.4 : 1 - (b - 0.4) / 0.6
    }

    // MARK: the pose

    /// - Parameters:
    ///   - t: seconds on a continuous clock.
    ///   - since: seconds since this mood began.
    ///   - previous: the mood before, for one-off gestures such as the greeting wave.
    ///   - amp: motion amplitude, 0 (still) to 1 (full).
    static func pose(_ mood: CompanionMood, t: Double, since: Double,
                     previous: CompanionMood?, amp: Double) -> BerryPose {
        var p = BerryPose()
        let breath = sin(t * 1.6)
        let g = gaze(t)

        switch mood {
        case .idle:
            p.lookX = g.0 * 0.9
            p.lookY = g.1 * 0.8
            p.hop = 1.5 * max(0, sin(t * 1.1))
            p.sy = 1 + 0.02 * breath
            p.sx = 1 - 0.012 * breath
            p.tilt = 0.025 * sin(t * 0.7)
            p.yaw = 0.25 * sin(t * 0.45)
            p.leafSway = sin(t * 1.3)
            p.blink = blink(t, every: 4.2)
            // Hello again: a wave when the Pi comes back.
            if previous == .offline || previous == .error {
                p.wave = 1 - smooth(1.8, 2.3, since)
                p.waveSwing = sin(since * 9)
                p.happy = 1 - smooth(1.6, 2.0, since)
                p.pill = 1 - p.happy
            }

        case .listening:
            p.eyeScale = 1.12
            p.lookY = -0.1
            p.lookX = 0.12 * sin(t * 0.8)
            p.sy = 1 + 0.015 * breath
            p.tilt = 0.05 * sin(t * 0.9)
            p.waveform = 1
            p.ventGlow = 0.6 + 0.4 * max(0, sin(t * 6))
            p.leafSway = sin(t * 2.1) * 0.6
            p.blink = blink(t, every: 5)

        case .thinking:
            p.pill = 0
            p.bar = 1
            p.lookX = 0.35 + 0.08 * sin(t * 0.9)
            p.lookY = -0.25
            p.tilt = 0.07 + 0.015 * sin(t * 0.8)
            p.yaw = 0.35
            p.sy = 1 + 0.014 * breath
            p.chin = 1
            p.think = 1
            p.orbit = 1
            p.leafSway = sin(t * 0.9) * 0.4

        case .responding:
            p.pill = 0
            p.happy = 1
            p.sparkle = 1
            p.speak = 1
            p.leafSway = sin(t * 2.4)
            p.sy = 1 + 0.015 * breath
            // One happy hop as the answer arrives: crouch, up, land with a squash.
            let u = since / 1.2
            if u < 0.15 {
                let s = sin((u / 0.15) * .pi)
                p.sy = 1 - 0.13 * s; p.sx = 1 + 0.1 * s
            } else if u < 0.72 {
                let v = (u - 0.15) / 0.57
                p.hop = 22 * 4 * v * (1 - v)
                p.sy = 1 + 0.08 * sin(v * .pi); p.sx = 1 - 0.05 * sin(v * .pi)
            } else if u < 0.9 {
                let s = sin(((u - 0.72) / 0.18) * .pi)
                p.sy = 1 - 0.11 * s; p.sx = 1 + 0.09 * s
            } else {
                // Then a gentle talking bob.
                p.hop = 1.2 * max(0, sin(t * 5))
            }
            p.tilt = u < 1 ? -0.07 * sin(u * .pi * 2) : 0.03 * sin(t * 1.7)

        case .error:
            p.pill = 0
            p.cross = 1
            p.gloom = 1
            p.wilt = 1
            p.droop = 1
            p.warn = 1
            p.eyeScale = 1.05
            // Startled shake every 2.2 s, dying away.
            let u = since.truncatingRemainder(dividingBy: 2.2)
            let shake = u < 0.6 ? 1 - u / 0.6 : 0
            p.x = 3.5 * sin(u * 38) * shake
            p.sx = 1.01; p.sy = 0.97
            p.ventGlow = 0.1

        case .offline:
            p.pill = 0
            p.bar = 1
            p.eyeDim = 1
            p.lookY = 0.3
            p.gloom = 0.55
            p.droop = 0.6
            p.wilt = 0.25
            p.sleep = 1
            p.ventGlow = 0.05
            // Slow, sleepy breathing; nothing else moves.
            let slow = sin(t * 0.8)
            p.sy = 1 + 0.018 * slow
            p.sx = 1 - 0.01 * slow
            p.tilt = -0.04
        }

        // Scale every movement (not the expression) by the intensity setting.
        if amp < 1 {
            let rest = BerryPose()
            for k in [\BerryPose.x, \.hop, \.tilt, \.yaw, \.leafSway] as [WritableKeyPath<BerryPose, Double>] {
                p[keyPath: k] *= amp
            }
            p.sx = rest.sx + (p.sx - rest.sx) * amp
            p.sy = rest.sy + (p.sy - rest.sy) * amp
            if amp == 0 { p.blink = 0; p.wave = 0 }
        }
        return p
    }

    /// The pose at `date`, blended from the previous mood for 0.45 s after a change.
    static func pose(at t: Double, mood: CompanionMood, previous: CompanionMood?,
                     changedAt: Double, amp: Double) -> BerryPose {
        let since = max(0, t - changedAt)
        let target = pose(mood, t: t, since: since, previous: previous, amp: amp)
        guard let previous, previous != mood, since < blendDuration else { return target }
        let from = pose(previous, t: t, since: since + 10, previous: nil, amp: amp)
        return BerryPose.mix(from, target, smootherstep(since / blendDuration))
    }
}
