import SwiftUI

// MARK: - Efekty czasteczkowe przelaczania ukladu i serwera

struct LayoutDissolveParticlesView: View {
    let hiddenServerId: String
    let isGather: Bool
    let startDate: Date

    private struct ShardSpec {
        let xFrac: Double
        let yFrac: Double
        let size: Double
        let dx: Double
        let dy: Double
        let rot: Double
        let delay: Double
        let duration: Double
        let isSpark: Bool
    }

    private static let shards: [ShardSpec] = [
        ShardSpec(xFrac: 0.10, yFrac: 0.08, size: 7, dx: -58, dy: -48, rot: -55, delay: 0.000, duration: 1.08, isSpark: false),
        ShardSpec(xFrac: 0.26, yFrac: 0.12, size: 5, dx: -32, dy: -68, rot: 42, delay: 0.035, duration: 1.12, isSpark: true),
        ShardSpec(xFrac: 0.48, yFrac: 0.09, size: 8, dx: -4, dy: -72, rot: 68, delay: 0.070, duration: 1.15, isSpark: false),
        ShardSpec(xFrac: 0.72, yFrac: 0.11, size: 6, dx: 38, dy: -60, rot: 85, delay: 0.025, duration: 1.06, isSpark: false),
        ShardSpec(xFrac: 0.89, yFrac: 0.16, size: 5, dx: 66, dy: -42, rot: -74, delay: 0.090, duration: 1.18, isSpark: true),
        ShardSpec(xFrac: 0.15, yFrac: 0.22, size: 9, dx: -72, dy: -24, rot: -62, delay: 0.050, duration: 1.14, isSpark: false),
        ShardSpec(xFrac: 0.37, yFrac: 0.24, size: 6, dx: -24, dy: -44, rot: 30, delay: 0.120, duration: 1.20, isSpark: true),
        ShardSpec(xFrac: 0.61, yFrac: 0.21, size: 7, dx: 26, dy: -48, rot: 54, delay: 0.045, duration: 1.10, isSpark: false),
        ShardSpec(xFrac: 0.83, yFrac: 0.27, size: 8, dx: 64, dy: -22, rot: 78, delay: 0.110, duration: 1.16, isSpark: false),
        ShardSpec(xFrac: 0.08, yFrac: 0.36, size: 6, dx: -78, dy: -6, rot: -90, delay: 0.080, duration: 1.12, isSpark: true),
        ShardSpec(xFrac: 0.29, yFrac: 0.35, size: 8, dx: -42, dy: -18, rot: -45, delay: 0.015, duration: 1.08, isSpark: false),
        ShardSpec(xFrac: 0.52, yFrac: 0.34, size: 10, dx: 4, dy: -38, rot: 45, delay: 0.060, duration: 1.18, isSpark: false),
        ShardSpec(xFrac: 0.74, yFrac: 0.37, size: 5, dx: 48, dy: -14, rot: 60, delay: 0.145, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.92, yFrac: 0.41, size: 7, dx: 78, dy: -4, rot: 82, delay: 0.040, duration: 1.09, isSpark: false),
        ShardSpec(xFrac: 0.18, yFrac: 0.48, size: 7, dx: -64, dy: 8, rot: -68, delay: 0.130, duration: 1.21, isSpark: false),
        ShardSpec(xFrac: 0.40, yFrac: 0.47, size: 5, dx: -18, dy: -16, rot: 36, delay: 0.190, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.63, yFrac: 0.49, size: 8, dx: 34, dy: 10, rot: 58, delay: 0.085, duration: 1.15, isSpark: false),
        ShardSpec(xFrac: 0.85, yFrac: 0.52, size: 6, dx: 72, dy: 14, rot: 92, delay: 0.165, duration: 1.20, isSpark: true),
        ShardSpec(xFrac: 0.11, yFrac: 0.60, size: 8, dx: -74, dy: 24, rot: -76, delay: 0.055, duration: 1.13, isSpark: false),
        ShardSpec(xFrac: 0.32, yFrac: 0.58, size: 6, dx: -36, dy: 22, rot: -42, delay: 0.175, duration: 1.23, isSpark: true),
        ShardSpec(xFrac: 0.54, yFrac: 0.61, size: 9, dx: 8, dy: 32, rot: 28, delay: 0.100, duration: 1.17, isSpark: false),
        ShardSpec(xFrac: 0.77, yFrac: 0.63, size: 7, dx: 56, dy: 26, rot: 72, delay: 0.030, duration: 1.09, isSpark: false),
        ShardSpec(xFrac: 0.22, yFrac: 0.71, size: 5, dx: -62, dy: 44, rot: -84, delay: 0.155, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.44, yFrac: 0.72, size: 8, dx: -18, dy: 52, rot: -38, delay: 0.075, duration: 1.14, isSpark: false),
        ShardSpec(xFrac: 0.68, yFrac: 0.74, size: 6, dx: 36, dy: 48, rot: 49, delay: 0.205, duration: 1.25, isSpark: true),
        ShardSpec(xFrac: 0.88, yFrac: 0.76, size: 7, dx: 68, dy: 42, rot: 88, delay: 0.095, duration: 1.16, isSpark: false),
        ShardSpec(xFrac: 0.14, yFrac: 0.84, size: 6, dx: -54, dy: 60, rot: -60, delay: 0.140, duration: 1.19, isSpark: false),
        ShardSpec(xFrac: 0.36, yFrac: 0.86, size: 5, dx: -26, dy: 66, rot: -32, delay: 0.225, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.58, yFrac: 0.85, size: 7, dx: 20, dy: 64, rot: 40, delay: 0.115, duration: 1.17, isSpark: false),
        ShardSpec(xFrac: 0.80, yFrac: 0.88, size: 5, dx: 54, dy: 58, rot: 65, delay: 0.185, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.49, yFrac: 0.18, size: 4, dx: 10, dy: -82, rot: 22, delay: 0.210, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.24, yFrac: 0.42, size: 4, dx: -52, dy: -36, rot: -52, delay: 0.240, duration: 1.25, isSpark: true),
        ShardSpec(xFrac: 0.72, yFrac: 0.44, size: 4, dx: 54, dy: -30, rot: 52, delay: 0.220, duration: 1.23, isSpark: true),
        ShardSpec(xFrac: 0.46, yFrac: 0.54, size: 5, dx: -6, dy: -26, rot: 18, delay: 0.255, duration: 1.26, isSpark: true),
        ShardSpec(xFrac: 0.30, yFrac: 0.78, size: 4, dx: -46, dy: 34, rot: -44, delay: 0.200, duration: 1.21, isSpark: true),
        ShardSpec(xFrac: 0.66, yFrac: 0.81, size: 4, dx: 46, dy: 38, rot: 44, delay: 0.235, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.19, yFrac: 0.92, size: 5, dx: -40, dy: 72, rot: -58, delay: 0.160, duration: 1.18, isSpark: false),
        ShardSpec(xFrac: 0.75, yFrac: 0.93, size: 5, dx: 44, dy: 70, rot: 62, delay: 0.170, duration: 1.19, isSpark: false)
    ]

    var body: some View {
        let isUltra = (hiddenServerId == "ultra")
        let accent = isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let core = isUltra ? Color(red: 0.85, green: 1.0, blue: 0.74) : Color(red: 1.0, green: 0.94, blue: 0.76)

        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { ctx, size in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                let maxLife = isGather ? 0.92 : 0.98
                guard elapsed >= 0, elapsed <= maxLife else { return }

                let cardW: Double = 256
                let cardTop: Double = 16
                let cardH: Double = max(120, Double(size.height) - 30)
                let cardLeft: Double = isUltra ? (Double(size.width) - 22 - cardW) : 22

                // Soft energy flash over card bounds (dissolve outline fades quickly right with the exiting card)
                let flashDur = isGather ? 0.54 : 0.34
                if elapsed < flashDur {
                    let fp = elapsed / flashDur
                    let peak = isGather ? 0.44 : 0.24
                    let maxA = isGather ? 0.34 : 0.32
                    let flashAlpha = fp < peak ? (fp / peak) * maxA : (1.0 - (fp - peak) / (1.0 - peak)) * maxA
                    let scale = isGather ? (0.94 + 0.06 * fp) : (1.0 - 0.045 * fp)
                    let scaledW = cardW * scale
                    let scaledH = cardH * scale
                    let rect = CGRect(
                        x: cardLeft + (cardW - scaledW) * 0.5,
                        y: cardTop + (cardH - scaledH) * 0.5,
                        width: scaledW,
                        height: scaledH
                    )
                    let path = Path(roundedRect: rect, cornerRadius: 10)
                    ctx.opacity = max(0, flashAlpha)
                    ctx.fill(path, with: .color(accent.opacity(0.28)))
                    ctx.stroke(path, with: .color(accent.opacity(0.90)), lineWidth: 1.5)
                }

                for s in Self.shards {
                    let delay = s.delay * 0.55
                    let dur = isGather ? (s.duration * 0.62) : (s.duration * 0.64)
                    let localT = elapsed - delay
                    guard localT > 0, localT < dur else { continue }
                    let p = min(1.0, localT / dur)

                    let eased: Double
                    let alpha: Double
                    let scale: Double
                    let x: Double
                    let y: Double
                    let angle: Double

                    if isGather {
                        eased = 1.0 - pow(1.0 - p, 2.6)
                        let inv = 1.0 - eased
                        alpha = p < 0.26 ? (p / 0.26) * 0.95 : max(0.0, (1.0 - (p - 0.26) / 0.74) * 0.95)
                        scale = p < 0.26 ? (0.30 + (p / 0.26) * 0.75) : max(0.20, 1.05 - (p - 0.26) * 0.85)
                        x = cardLeft + s.xFrac * cardW + s.dx * 0.92 * inv
                        y = cardTop + s.yFrac * cardH + s.dy * 0.92 * inv
                        angle = s.rot * inv
                    } else {
                        eased = 1.0 - pow(1.0 - p, 3.0)
                        alpha = p < 0.14 ? (p / 0.14) : (p < 0.58 ? (1.0 - (p - 0.14) * 0.30) : max(0.0, 0.86 * (1.0 - (p - 0.58) / 0.42)))
                        scale = p < 0.14 ? (0.42 + (p / 0.14) * 0.74) : max(0.16, 1.16 - (p - 0.14) * 1.06)
                        x = cardLeft + s.xFrac * cardW + s.dx * 1.18 * eased
                        y = cardTop + s.yFrac * cardH + (s.dy * 1.18 - 10.0) * eased
                        angle = s.rot * 1.12 * eased
                    }

                    let w = (s.isSpark ? s.size * 0.85 : s.size) * scale
                    let h = (s.isSpark ? s.size * 0.85 : s.size * 1.15) * scale

                    var shardCtx = ctx
                    shardCtx.opacity = alpha
                    shardCtx.translateBy(x: x, y: y)
                    shardCtx.rotate(by: .degrees(angle))

                    let glowRect = CGRect(x: -w * 1.25, y: -h * 1.25, width: w * 2.5, height: h * 2.5)
                    shardCtx.fill(Path(ellipseIn: glowRect), with: .color(accent.opacity(0.38)))

                    let bodyRect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                    let shape = s.isSpark ? Path(ellipseIn: bodyRect) : Path(roundedRect: bodyRect, cornerRadius: 1.8)
                    shardCtx.fill(shape, with: .color(s.isSpark ? core : accent))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SingleSwitchParticlesView: View {
    let fromServerId: String
    let toServerId: String
    let startDate: Date

    private struct SwitchSpark {
        let xFrac: Double
        let yFrac: Double
        let size: Double
        let driftX: Double
        let driftY: Double
        let rot: Double
        let delay: Double
        let isSpark: Bool
    }

    private static let sparks: [SwitchSpark] = [
        SwitchSpark(xFrac: 0.42, yFrac: 0.14, size: 6, driftX: 84, driftY: -26, rot: 48, delay: 0.00, isSpark: true),
        SwitchSpark(xFrac: 0.56, yFrac: 0.16, size: 7, driftX: 98, driftY: -18, rot: -54, delay: 0.03, isSpark: false),
        SwitchSpark(xFrac: 0.48, yFrac: 0.22, size: 5, driftX: 76, driftY: -12, rot: 36, delay: 0.06, isSpark: true),
        SwitchSpark(xFrac: 0.36, yFrac: 0.28, size: 8, driftX: 112, driftY: -8, rot: -62, delay: 0.02, isSpark: false),
        SwitchSpark(xFrac: 0.62, yFrac: 0.30, size: 5, driftX: 92, driftY: 6, rot: 44, delay: 0.08, isSpark: true),
        SwitchSpark(xFrac: 0.45, yFrac: 0.38, size: 7, driftX: 108, driftY: 14, rot: 58, delay: 0.04, isSpark: false),
        SwitchSpark(xFrac: 0.54, yFrac: 0.42, size: 5, driftX: 88, driftY: -10, rot: -42, delay: 0.10, isSpark: true),
        SwitchSpark(xFrac: 0.38, yFrac: 0.48, size: 6, driftX: 118, driftY: 18, rot: 66, delay: 0.05, isSpark: false),
        SwitchSpark(xFrac: 0.60, yFrac: 0.52, size: 7, driftX: 102, driftY: -6, rot: -50, delay: 0.07, isSpark: false),
        SwitchSpark(xFrac: 0.49, yFrac: 0.56, size: 5, driftX: 82, driftY: 22, rot: 38, delay: 0.12, isSpark: true),
        SwitchSpark(xFrac: 0.34, yFrac: 0.62, size: 6, driftX: 106, driftY: 12, rot: -64, delay: 0.03, isSpark: true),
        SwitchSpark(xFrac: 0.65, yFrac: 0.64, size: 6, driftX: 96, driftY: 24, rot: 52, delay: 0.09, isSpark: false),
        SwitchSpark(xFrac: 0.44, yFrac: 0.70, size: 5, driftX: 86, driftY: 16, rot: -34, delay: 0.11, isSpark: true),
        SwitchSpark(xFrac: 0.56, yFrac: 0.74, size: 7, driftX: 100, driftY: -14, rot: 46, delay: 0.04, isSpark: false),
        SwitchSpark(xFrac: 0.30, yFrac: 0.84, size: 5, driftX: 124, driftY: 10, rot: -48, delay: 0.06, isSpark: true),
        SwitchSpark(xFrac: 0.50, yFrac: 0.86, size: 6, driftX: 94, driftY: 14, rot: 40, delay: 0.08, isSpark: false),
        SwitchSpark(xFrac: 0.70, yFrac: 0.85, size: 5, driftX: 118, driftY: 8, rot: 56, delay: 0.05, isSpark: true),
        SwitchSpark(xFrac: 0.51, yFrac: 0.25, size: 4, driftX: 74, driftY: -22, rot: 28, delay: 0.14, isSpark: true)
    ]

    var body: some View {
        let toUltra = (toServerId == "ultra")
        let dirSign: Double = toUltra ? -1.0 : 1.0
        let fromAccent = (fromServerId == "ultra") ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let toAccent = toUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let toCore = toUltra ? Color(red: 0.85, green: 1.0, blue: 0.74) : Color(red: 1.0, green: 0.94, blue: 0.76)

        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { ctx, size in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                guard elapsed >= 0, elapsed <= 0.92 else { return }

                // Soft central aura flash during swap midpoint
                if elapsed >= 0.14 && elapsed <= 0.62 {
                    let fp = (elapsed - 0.14) / 0.48
                    let peak = 0.42
                    let maxA = 0.26
                    let alpha = fp < peak ? (fp / peak) * maxA : (1.0 - (fp - peak) / (1.0 - peak)) * maxA
                    let cx = Double(size.width) * 0.5 + (-dirSign) * (1.0 - fp) * 28.0
                    let cy = Double(size.height) * 0.40
                    let r = 138.0 + fp * 44.0
                    let auraRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                    ctx.opacity = max(0, alpha)
                    ctx.fill(
                        Path(ellipseIn: auraRect),
                        with: .radialGradient(
                            Gradient(colors: [(fp < 0.36 ? fromAccent : toAccent).opacity(0.62), .clear]),
                            center: CGPoint(x: cx, y: cy),
                            startRadius: 6,
                            endRadius: r
                        )
                    )
                }

                // Directional sweeping embers (first half dissolves old server, second half ushers in new server)
                for sp in Self.sparks {
                    // Outgoing burst (0.00..0.42)
                    let tOut = elapsed - sp.delay * 0.5
                    if tOut > 0 && tOut < 0.38 {
                        let p = tOut / 0.38
                        let eased = 1.0 - pow(1.0 - p, 2.5)
                        let alpha = p < 0.22 ? (p / 0.22) * 0.88 : max(0.0, (1.0 - (p - 0.22) / 0.78) * 0.88)
                        let sc = 0.45 + 0.65 * (1.0 - p * 0.55)
                        let x = sp.xFrac * Double(size.width) + dirSign * sp.driftX * eased
                        let y = sp.yFrac * Double(size.height) + sp.driftY * eased
                        let w = sp.size * sc
                        var sCtx = ctx
                        sCtx.opacity = alpha
                        sCtx.translateBy(x: x, y: y)
                        sCtx.rotate(by: .degrees(sp.rot * eased))
                        let r = CGRect(x: -w * 0.5, y: -w * 0.5, width: w, height: w * (sp.isSpark ? 1.0 : 1.2))
                        sCtx.fill(sp.isSpark ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: 1.6), with: .color(fromAccent))
                    }

                    // Incoming sweep (0.28..0.88)
                    let tIn = elapsed - (0.28 + sp.delay * 0.65)
                    if tIn > 0 && tIn < 0.52 {
                        let p = tIn / 0.52
                        let eased = 1.0 - pow(1.0 - p, 2.8)
                        let inv = 1.0 - eased
                        let alpha = p < 0.24 ? (p / 0.24) * 0.92 : max(0.0, (1.0 - (p - 0.24) / 0.76) * 0.92)
                        let sc = p < 0.24 ? (0.35 + (p / 0.24) * 0.72) : max(0.2, 1.07 - (p - 0.24) * 0.85)
                        let x = sp.xFrac * Double(size.width) + (-dirSign) * sp.driftX * 0.95 * inv
                        let y = sp.yFrac * Double(size.height) + sp.driftY * 0.75 * inv
                        let w = sp.size * sc
                        var sCtx = ctx
                        sCtx.opacity = alpha
                        sCtx.translateBy(x: x, y: y)
                        sCtx.rotate(by: .degrees(sp.rot * inv))
                        let glow = CGRect(x: -w * 1.2, y: -w * 1.2, width: w * 2.4, height: w * 2.4)
                        sCtx.fill(Path(ellipseIn: glow), with: .color(toAccent.opacity(0.36)))
                        let body = CGRect(x: -w * 0.5, y: -w * 0.5, width: w, height: w * (sp.isSpark ? 1.0 : 1.2))
                        sCtx.fill(sp.isSpark ? Path(ellipseIn: body) : Path(roundedRect: body, cornerRadius: 1.6), with: .color(sp.isSpark ? toCore : toAccent))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
