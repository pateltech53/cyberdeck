import SwiftUI

/// Draws Berry into a Canvas. Everything is laid out in a 200 × 200 design box
/// and scaled to fit, so the same drawing works on 40 mm and 49 mm watches.
nonisolated enum BerryRenderer {
    // Design coordinates
    static let seatY = 170.0
    static let bodyCenter = CGPoint(x: 100, y: 112)
    static let bodyRadius = CGSize(width: 60, height: 56)

    // Palette (matches the reference renders)
    static let berryHi = Color(red: 1.0, green: 0.42, blue: 0.56)
    static let berryMid = Color(red: 0.85, green: 0.13, blue: 0.33)
    static let berryLow = Color(red: 0.45, green: 0.03, blue: 0.15)
    static let visorTop = Color(red: 0.10, green: 0.09, blue: 0.12)
    static let visorLow = Color(red: 0.02, green: 0.02, blue: 0.03)
    static let leafHi = Color(red: 0.62, green: 0.86, blue: 0.27)
    static let leafLow = Color(red: 0.33, green: 0.60, blue: 0.13)
    static let wiltHi = Color(red: 0.80, green: 0.76, blue: 0.64)
    static let wiltLow = Color(red: 0.55, green: 0.52, blue: 0.43)
    static let glowWhite = Color(red: 0.96, green: 0.95, blue: 1.0)
    static let glowViolet = Color(red: 0.72, green: 0.58, blue: 1.0)
    static let glowRed = Color(red: 1.0, green: 0.27, blue: 0.33)

    static func draw(_ p: BerryPose, t: Double, in ctx: inout GraphicsContext, size: CGSize) {
        let s = min(size.width, size.height) / 200
        ctx.translateBy(x: (size.width - 200 * s) / 2, y: (size.height - 200 * s) / 2)
        ctx.scaleBy(x: s, y: s)

        drawShadow(p, &ctx)
        drawOrbit(p, t: t, front: false, &ctx)

        // The body group pivots from the seat, so squash and tilt read as weight.
        var body = ctx
        body.translateBy(x: 100 + p.x, y: seatY - p.hop)
        body.rotate(by: .radians(p.tilt))
        body.scaleBy(x: p.sx, y: p.sy)
        body.translateBy(x: -100, y: -seatY)

        drawLegs(&body)
        drawArm(p, left: true, behind: true, &body)
        drawArm(p, left: false, behind: true, &body)
        drawTorso(p, &body)
        drawLeaves(p, &body)
        drawVisor(p, t: t, &body)
        drawArm(p, left: true, behind: false, &body)
        drawArm(p, left: false, behind: false, &body)

        drawOrbit(p, t: t, front: true, &ctx)
        drawWaveform(p, t: t, &ctx)
        drawThought(p, t: t, &ctx)
        drawSparkle(p, t: t, &ctx)
        drawWarning(p, t: t, &ctx)
        drawSleep(p, t: t, &ctx)
    }

    // MARK: Body

    private static func drawShadow(_ p: BerryPose, _ ctx: inout GraphicsContext) {
        let lift = BerryMotion.clamp(p.hop / 22)
        let w = 104 * (1 - lift * 0.35) * p.sx
        let rect = CGRect(x: 100 + p.x - w / 2, y: seatY - 5, width: w, height: 12)
        ctx.fill(Ellipse().path(in: rect), with: .radialGradient(
            Gradient(colors: [Color.white.opacity(0.10 * (1 - lift * 0.6)), .clear]),
            center: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0, endRadius: w / 2))
    }

    private static func drawLegs(_ ctx: inout GraphicsContext) {
        for x in [80.0, 120.0] {
            let leg = Path(roundedRect: CGRect(x: x - 10, y: 150, width: 20, height: 20), cornerRadius: 7)
            ctx.fill(leg, with: .linearGradient(Gradient(colors: [berryMid, berryLow]),
                                                startPoint: CGPoint(x: x, y: 150), endPoint: CGPoint(x: x, y: 170)))
        }
    }

    private static func drawArm(_ p: BerryPose, left: Bool, behind: Bool = false, _ ctx: inout GraphicsContext) {
        // The waving right arm moves in front of the body; at rest it sits behind.
        // A raised arm (wave, or hand to chin) is drawn in front of the body.
        let raised = left ? p.chin > 0.02 : p.wave > 0.02
        if behind == raised { return }
        var c = ctx
        let shoulder = CGPoint(x: left ? 50 : 150, y: 110)
        c.translateBy(x: shoulder.x, y: shoulder.y)
        var angle = left ? 0.18 : -0.18
        if left { angle -= p.chin * 1.18 }                       // hand up to the chin
        if !left {
            angle -= p.wave * 2.3                                 // arm up
            angle += 0.4 * p.wave * p.waveSwing                   // and a wave
        }
        c.rotate(by: .radians(angle))
        let arm = Path(roundedRect: CGRect(x: -11, y: -4, width: 22, height: 36), cornerRadius: 11)
        c.fill(arm, with: .linearGradient(Gradient(colors: [berryHi.opacity(0.9), berryMid, berryLow]),
                                          startPoint: CGPoint(x: left ? -11 : 11, y: -4), endPoint: CGPoint(x: left ? 11 : -11, y: 32)))
    }

    private static func drawTorso(_ p: BerryPose, _ ctx: inout GraphicsContext) {
        let r = bodyRadius
        let rect = CGRect(x: bodyCenter.x - r.width, y: bodyCenter.y - r.height, width: r.width * 2, height: r.height * 2)
        let body = Ellipse().path(in: rect)
        // Matte, soft-touch: a broad key light top-left falling to a deep crimson.
        ctx.fill(body, with: .radialGradient(
            Gradient(stops: [.init(color: berryHi, location: 0), .init(color: berryMid, location: 0.45),
                             .init(color: berryLow, location: 1)]),
            center: CGPoint(x: 78, y: 78), startRadius: 4, endRadius: 108))
        // Rim light on the right edge.
        ctx.stroke(body, with: .linearGradient(
            Gradient(colors: [.clear, Color.white.opacity(0.18)]),
            startPoint: CGPoint(x: 120, y: 100), endPoint: CGPoint(x: 162, y: 120)), lineWidth: 1.5)
        // Gloom: a drained, sickly body for error and offline.
        if p.gloom > 0.01 {
            ctx.fill(body, with: .color(Color(white: 0.25).opacity(0.45 * p.gloom)))
        }

        // Raspberry emblem on the belly.
        var e = ctx
        e.translateBy(x: 128 + p.yaw * 6, y: 138)
        let emblem = Color(red: 0.55, green: 0.04, blue: 0.17).opacity(0.85)
        for (dx, dy) in [(-4.0, -3.0), (0, -4.5), (4, -3), (-5, 1.5), (0, 0.5), (5, 1.5), (-2.5, 5.5), (2.5, 5.5)] {
            e.stroke(Circle().path(in: CGRect(x: dx - 2.4, y: dy - 2.4, width: 4.8, height: 4.8)), with: .color(emblem), lineWidth: 1)
        }

        // Three status vents, lower left. They glow brighter when Berry listens.
        ctx.drawLayer { v in
            v.addFilter(.shadow(color: glowViolet.opacity(0.9 * p.ventGlow), radius: 3))
            for (i, w) in [10.0, 8.5, 7.0].enumerated() {
                let y = 130.0 + Double(i) * 4.6
                var line = Path()
                line.move(to: CGPoint(x: 52 + (10 - w), y: y))
                line.addLine(to: CGPoint(x: 52 + 10, y: y))
                v.stroke(line, with: .color(Color(red: 0.88, green: 0.84, blue: 1).opacity(0.25 + 0.75 * p.ventGlow)),
                         style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
    }

    private static func drawLeaves(_ p: BerryPose, _ ctx: inout GraphicsContext) {
        let hi = mix(leafHi, wiltHi, p.wilt)
        let low = mix(leafLow, wiltLow, p.wilt)
        for side in [-1.0, 1.0] {
            var c = ctx
            c.translateBy(x: 100 + side * 2, y: 60)
            let base = side * (0.95 - 0.55 * p.droop)           // droop lowers the leaves
            c.rotate(by: .radians(-side * .pi / 2 + base + 0.06 * p.leafSway * side))
            // A leaf: pointed tip, full belly, pinched base.
            var leaf = Path()
            leaf.move(to: .zero)
            leaf.addQuadCurve(to: CGPoint(x: 0, y: -40), control: CGPoint(x: -19, y: -18))
            leaf.addQuadCurve(to: .zero, control: CGPoint(x: 19, y: -20))
            c.fill(leaf, with: .linearGradient(Gradient(colors: [hi, low]),
                                               startPoint: CGPoint(x: -8, y: -32), endPoint: CGPoint(x: 8, y: 0)))
            var vein = Path()
            vein.move(to: CGPoint(x: 0, y: -3))
            vein.addQuadCurve(to: CGPoint(x: 0, y: -34), control: CGPoint(x: 1.5, y: -18))
            c.stroke(vein, with: .color(low.opacity(0.7)), lineWidth: 1)
        }
    }

    private static func drawVisor(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        let shift = p.yaw * 7
        let visor = CGRect(x: 57 + shift, y: 74, width: 86 - abs(shift) * 0.4, height: 48)
        let shape = Path(roundedRect: visor, cornerRadius: 23, style: .continuous)
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [visorTop, visorLow]),
                                              startPoint: CGPoint(x: visor.midX, y: visor.minY), endPoint: CGPoint(x: visor.midX, y: visor.maxY)))
        // A faint glass reflection across the top.
        var gloss = Path()
        gloss.addRoundedRect(in: CGRect(x: visor.minX + 10, y: visor.minY + 3, width: visor.width - 26, height: 6),
                             cornerSize: CGSize(width: 3, height: 3))
        ctx.fill(gloss, with: .color(Color.white.opacity(0.06)))

        var eyes = ctx
        eyes.clip(to: shape)
        let eyeColor = p.cross > 0.5 ? glowRed : mix(glowWhite, Color(white: 0.55), p.eyeDim)
        let glowAmount = 1 - 0.75 * p.eyeDim
        eyes.drawLayer { g in
            g.addFilter(.shadow(color: eyeColor.opacity(0.85 * glowAmount), radius: 4))
            for side in [-1.0, 1.0] {
                let c = CGPoint(x: visor.midX + side * 17 + p.lookX * 7, y: 97 + p.lookY * 7)
                drawEye(p, at: c, side: side, color: eyeColor, &g)
            }
            if p.speak > 0.02 { drawMouth(p, t: t, center: CGPoint(x: visor.midX + p.lookX * 4, y: 113), &g) }
        }
    }

    private static func drawEye(_ p: BerryPose, at c: CGPoint, side: Double, color: Color, _ g: inout GraphicsContext) {
        let k = p.eyeScale
        if p.pill > 0.02 {
            let h = 19 * k * max(0.08, 1 - 0.92 * p.blink)
            let w = 9.5 * k * (1 + 0.1 * p.blink)
            let r = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
            g.fill(Path(roundedRect: r, cornerRadius: min(w, h) / 2), with: .color(color.opacity(p.pill)))
        }
        if p.happy > 0.02 {
            var arc = Path()
            arc.move(to: CGPoint(x: c.x - 7, y: c.y + 3))
            arc.addQuadCurve(to: CGPoint(x: c.x + 7, y: c.y + 3), control: CGPoint(x: c.x, y: c.y - 10 * p.happy))
            g.stroke(arc, with: .color(color.opacity(p.happy)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        }
        if p.bar > 0.02 {
            let w = 15.0 * k
            let r = CGRect(x: c.x - w / 2, y: c.y - 1.8, width: w, height: 3.6)
            g.fill(Path(roundedRect: r, cornerRadius: 1.8), with: .color(color.opacity(p.bar)))
        }
        if p.cross > 0.02 {
            let d = 6.0 * k
            var x = Path()
            x.move(to: CGPoint(x: c.x - d, y: c.y - d)); x.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
            x.move(to: CGPoint(x: c.x + d, y: c.y - d)); x.addLine(to: CGPoint(x: c.x - d, y: c.y + d))
            g.stroke(x, with: .color(glowRed.opacity(p.cross)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }
    }

    /// A three-bar equaliser under the eyes while Berry answers.
    private static func drawMouth(_ p: BerryPose, t: Double, center: CGPoint, _ g: inout GraphicsContext) {
        for i in -1...1 {
            let level = 0.35 + 0.65 * abs(sin(t * 9 + Double(i) * 1.7))
            let h = 2 + 5 * level * p.speak
            let r = CGRect(x: center.x + Double(i) * 5 - 1.3, y: center.y - h / 2, width: 2.6, height: h)
            g.fill(Path(roundedRect: r, cornerRadius: 1.3), with: .color(glowWhite.opacity(0.9 * p.speak)))
        }
    }

    // MARK: Props

    /// A spark orbiting the head while Berry thinks. It passes behind him.
    private static func drawOrbit(_ p: BerryPose, t: Double, front: Bool, _ ctx: inout GraphicsContext) {
        guard p.orbit > 0.02 else { return }
        for i in 0..<2 {
            let a = t * 2.1 + Double(i) * .pi
            let z = cos(a)
            guard (z >= 0) == front else { continue }
            let depth = 0.65 + 0.35 * (z + 1) / 2
            let c = CGPoint(x: 100 + p.x + 74 * sin(a), y: 74 - p.hop + 9 * sin(a * 2 + Double(i)) - 6 * z)
            let r = 3.4 * depth * p.orbit
            ctx.drawLayer { g in
                g.addFilter(.shadow(color: Deck.elevated.opacity(0.9), radius: 4))
                g.opacity = (front ? 1 : 0.55) * p.orbit
                g.fill(Circle().path(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 1, green: 0.85, blue: 0.5)))
            }
        }
    }

    private static func drawWaveform(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        guard p.waveform > 0.02 else { return }
        ctx.drawLayer { g in
            g.addFilter(.shadow(color: glowViolet.opacity(0.9), radius: 3))
            for side in [-1.0, 1.0] {
                for i in 0..<5 {
                    let k = Double(i)
                    let x = 100 + side * (76 + k * 5.2)
                    // Taller near the body, each bar on its own beat.
                    let level = 0.3 + 0.7 * abs(sin(t * (6.5 + k * 0.9) + k * 1.3 + (side > 0 ? 0.8 : 0)))
                    let h = (24 - k * 3.4) * level * p.waveform
                    let r = CGRect(x: x - 1.3, y: 112 - h / 2, width: 2.6, height: max(2.6, h))
                    g.fill(Path(roundedRect: r, cornerRadius: 1.3), with: .color(glowViolet.opacity(p.waveform * (1 - k * 0.13))))
                }
            }
        }
    }

    /// Rising bubbles, then a little cloud with a turning gear (from the reference).
    private static func drawThought(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        guard p.think > 0.02 else { return }
        let life = (t / 2.6).truncatingRemainder(dividingBy: 1)
        ctx.drawLayer { g in
            g.addFilter(.shadow(color: glowWhite.opacity(0.8), radius: 3))
            let dots: [(CGPoint, Double)] = [(CGPoint(x: 140, y: 58), 2.4), (CGPoint(x: 150, y: 47), 3.6)]
            for (i, (c, r)) in dots.enumerated() {
                let show = BerryMotion.smooth(0.04 + Double(i) * 0.12, 0.14 + Double(i) * 0.12, life) * (1 - BerryMotion.smooth(0.92, 1, life)) * p.think
                guard show > 0.01 else { continue }
                let rr = r * (0.5 + 0.5 * show)
                g.fill(Circle().path(in: CGRect(x: c.x - rr, y: c.y - rr + sin(t * 2 + Double(i)) * 0.8, width: rr * 2, height: rr * 2)),
                       with: .color(glowWhite.opacity(show)))
            }
            let show = BerryMotion.smooth(0.28, 0.4, life) * (1 - BerryMotion.smooth(0.92, 1, life)) * p.think
            // The cloud stays faintly visible between cycles so it never fully blinks out.
            let cloudShow = max(0.35 * p.think, show)
            let cc = CGPoint(x: 168, y: 28 + sin(t * 1.6) * 1.2)
            let sc = 0.7 + 0.3 * cloudShow
            var cloud = Path()
            for (dx, dy, r) in [(-9.0, 2.0, 8.0), (0, -4, 10), (10, 1, 8), (0, 6, 8)] {
                cloud.addEllipse(in: CGRect(x: cc.x + dx * sc - r * sc, y: cc.y + dy * sc - r * sc, width: 2 * r * sc, height: 2 * r * sc))
            }
            g.fill(cloud, with: .color(Color.black))
            g.stroke(cloud, with: .color(glowWhite.opacity(cloudShow)), lineWidth: 1.4)
            // Clean the inner arcs off so only the outline reads.
            var inner = Path()
            for (dx, dy, r) in [(-9.0, 2.0, 7.0), (0, -4, 9), (10, 1, 7), (0, 6, 7)] {
                inner.addEllipse(in: CGRect(x: cc.x + dx * sc - r * sc, y: cc.y + dy * sc - r * sc, width: 2 * r * sc, height: 2 * r * sc))
            }
            g.fill(inner, with: .color(Color.black))
            var gear = g.resolve(Image(systemName: "gearshape"))
            gear.shading = .color(glowWhite.opacity(cloudShow))
            var gg = g
            gg.translateBy(x: cc.x, y: cc.y + 1)
            gg.rotate(by: .radians(t * 1.4))
            gg.draw(gear, in: CGRect(x: -7 * sc, y: -7 * sc, width: 14 * sc, height: 14 * sc))
        }
    }

    private static func drawSparkle(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        guard p.sparkle > 0.02 else { return }
        let pulse = 0.6 + 0.4 * sin(t * 5)
        ctx.drawLayer { g in
            g.addFilter(.shadow(color: glowWhite.opacity(0.9), radius: 3))
            let lines: [(CGPoint, CGPoint)] = [
                (CGPoint(x: 150, y: 52), CGPoint(x: 155, y: 43)),
                (CGPoint(x: 158, y: 58), CGPoint(x: 168, y: 50)),
                (CGPoint(x: 162, y: 67), CGPoint(x: 172, y: 66)),
            ]
            for (i, (a, b)) in lines.enumerated() {
                var l = Path()
                l.move(to: CGPoint(x: a.x, y: a.y - p.hop * 0.5)); l.addLine(to: CGPoint(x: b.x, y: b.y - p.hop * 0.5))
                let o = p.sparkle * (0.5 + 0.5 * sin(t * 5 + Double(i) * 0.9)) * pulse
                g.stroke(l, with: .color(glowWhite.opacity(o)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
    }

    private static func drawWarning(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        guard p.warn > 0.02 else { return }
        let pulse = 0.65 + 0.35 * (0.5 + 0.5 * sin(t * 4))
        let c = CGPoint(x: 166, y: 36)
        ctx.drawLayer { g in
            g.addFilter(.shadow(color: glowRed.opacity(0.95), radius: 4))
            var tri = Path()
            tri.move(to: CGPoint(x: c.x, y: c.y - 13))
            tri.addLine(to: CGPoint(x: c.x + 14, y: c.y + 11))
            tri.addLine(to: CGPoint(x: c.x - 14, y: c.y + 11))
            tri.closeSubpath()
            let o = p.warn * pulse
            g.stroke(tri, with: .color(glowRed.opacity(o)), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
            var bang = Path()
            bang.move(to: CGPoint(x: c.x, y: c.y - 4)); bang.addLine(to: CGPoint(x: c.x, y: c.y + 3))
            g.stroke(bang, with: .color(glowRed.opacity(o)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            g.fill(Circle().path(in: CGRect(x: c.x - 1.4, y: c.y + 5.5, width: 2.8, height: 2.8)), with: .color(glowRed.opacity(o)))
        }
    }

    private static func drawSleep(_ p: BerryPose, t: Double, _ ctx: inout GraphicsContext) {
        guard p.sleep > 0.02 else { return }
        for i in 0..<2 {
            let life = ((t / 4) + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let o = BerryMotion.smooth(0, 0.2, life) * (1 - BerryMotion.smooth(0.7, 1, life)) * p.sleep * 0.55
            var text = ctx.resolve(Text("z").font(.system(size: 11 + Double(i) * 3, weight: .semibold, design: .rounded)))
            text.shading = .color(Color(white: 0.7).opacity(o))
            ctx.draw(text, at: CGPoint(x: 150 + life * 14 + Double(i) * 6, y: 60 - life * 22 - Double(i) * 6))
        }
    }

    // MARK: utilities

    static func mix(_ a: Color, _ b: Color, _ f: Double) -> Color {
        guard f > 0.001 else { return a }
        guard f < 0.999 else { return b }
        let ra = a.resolve(in: EnvironmentValues()), rb = b.resolve(in: EnvironmentValues())
        let k = Float(f)
        return Color(red: Double(ra.red + (rb.red - ra.red) * k), green: Double(ra.green + (rb.green - ra.green) * k),
                     blue: Double(ra.blue + (rb.blue - ra.blue) * k))
    }
}
