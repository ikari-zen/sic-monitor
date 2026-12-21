import SwiftUI

/// 宝石の姿勢（確認用の描画で固定する）。
struct GemPose: Equatable {
    /// 回転量（周、静止の姿勢からではなく絶対）。
    var turns: Double
    /// 粒子の瞬きの時刻（秒）。
    var time: Double
}

/// 回転の状態を持つ入れ物（描画のたびに積分する）。ビューの状態として持つ。
@MainActor
final class GemSpinner {
    private(set) var state = GemSpinState()
    private var last: Date?

    /// date までの経過で、回転量を進める。rate は今の角速度（周/秒）。
    func step(to date: Date, rate: Double) -> GemSpinState {
        let dt = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        state = state.advanced(rate: rate, dt: dt)
        return state
    }

    /// 止まった（静止に戻る）。次に動くときは、静止の姿勢から始める。
    func reset() {
        state = GemSpinState()
        last = nil
    }
}

/// ブリリアントカットの宝石を、傾いた軸のまわりで回転させる擬似 3D で Canvas に描く。
/// `style.isAnimated` のときだけ TimelineView で回す。それ以外は、傾いた静止の姿勢で、タイマーを持たない。
struct GemView: View {
    let style: GemStyle
    /// 項目ごとに色相をずらす（0〜1）。隣り合う宝石が同じ色にならないように。
    var seed: Double = 0
    /// 線（輪郭と稜線）の色。
    var line = GemRGB(0xFFFFFF)
    /// 指定すると、その姿勢で止めて描く（確認用の描画）。
    var pinned: GemPose?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinner = GemSpinner()

    /// コマ間隔（10 fps）。
    static let frameInterval: TimeInterval = 1.0 / 10

    var body: some View {
        content
            .frame(width: Metrics.wingGemCanvas.width, height: Metrics.wingGemCanvas.height)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let pinned {
            canvas(turns: pinned.turns, time: pinned.time)
        } else if style.isAnimated && !reduceMotion {
            TimelineView(.animation(minimumInterval: Self.frameInterval)) { context in
                let state = spinner.step(to: context.date, rate: style.spinRate)
                canvas(turns: state.drawTurns, time: state.elapsed)
            }
            .onDisappear { spinner.reset() }
        } else {
            canvas(turns: GemGeometry.restTurns, time: nil)
        }
    }

    /// time が nil なら静止（粒子は出さず、グリントは固定の強さ）。
    private func canvas(turns: Double, time: Double?) -> some View {
        let style = style, seed = seed, line = line
        return Canvas { context, size in
            GemPainter.draw(in: &context, size: size, style: style, seed: seed, line: line, turns: turns, time: time)
        }
    }
}

/// 色の混ぜ合わせ用（sRGB、0〜1）。
struct GemRGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 255) / 255
        g = Double((hex >> 8) & 255) / 255
        b = Double(hex & 255) / 255
    }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func mixed(with o: GemRGB, _ t: Double) -> GemRGB {
        GemRGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }
    /// 相対輝度（WCAG）。
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
    /// 黒地でのコントラスト比。
    var contrastOnBlack: Double { (luminance + 0.05) / 0.05 }
    /// 彩度を落とす（s=1 でそのまま、0 で同じ明るさの灰色）。
    func desaturated(_ s: Double) -> GemRGB {
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return GemRGB(r: gray, g: gray, b: gray).mixed(with: self, min(max(s, 0), 1))
    }
    func scaled(_ k: Double) -> GemRGB { GemRGB(r: r * k, g: g * k, b: b * k) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
}

/// 宝石の絵（擬似 3D）。面ごとに、拡散光・鏡面反射・ファイアの色を決めて塗り、稜線を線の色で引く。
enum GemPainter {
    private static let fireStops = Palette.gemFire.map(GemRGB.init)
    /// 赤みを混ぜる強さの上限。
    private static let warmthStrength = 0.8
    /// 宝石を収める大きさ（pt）。キャンバスの中で、グリントが外へはみ出せる余白を残す。
    static let fit = CGSize(width: 21, height: 16)
    /// 鏡面反射の白を面の色に混ぜる強さ（ファイアが濃いほど強い）。
    private static let sparkleBase = 0.35
    /// グリントを出す鏡面反射の下限（動いているとき）。
    private static let glintThreshold = 0.35
    /// バーストを出す鏡面反射の下限。
    private static let burstThreshold = 0.8
    /// グリントを線の色へ寄せる割合。
    private static let glintTint = 0.3
    /// 静止（回さない）ときのグリントの強さ。
    private static let staticGlint = 0.85
    /// 粒子の位置（半径 = 1 の宝石からの相対）と、瞬きの位相。
    private static let particles: [(at: SIMD2<Double>, phase: Double)] = [
        (SIMD2(-1.05, 0.85), 0), (SIMD2(1.05, 0.35), 0.37), (SIMD2(0.7, -0.95), 0.71), (SIMD2(-0.9, -0.5), 0.13),
    ]

    /// ファイアの環の位置 p（0〜5 で一周）の色。
    static func fireColor(_ p: Double) -> GemRGB {
        let count = Double(fireStops.count)
        let q = p.truncatingRemainder(dividingBy: count)
        let pos = q < 0 ? q + count : q
        let i = Int(pos.rounded(.down)) % fireStops.count
        return fireStops[i].mixed(with: fireStops[(i + 1) % fireStops.count], pos - pos.rounded(.down))
    }

    /// ファイアの色に赤み（0〜1。0.5 で琥珀、1 で赤）を混ぜる。
    static func warmed(_ color: GemRGB, warmth: Double, strength: Double = warmthStrength) -> GemRGB {
        guard warmth > 0 else { return color }
        let w = min(max(warmth, 0), 1)
        let target = GemRGB(Palette.gemWarning).mixed(with: GemRGB(Palette.gemCritical), min(max((w - 0.5) / 0.5, 0), 1))
        return color.mixed(with: target, strength)
    }

    /// 面の色（純関数）。ファイアは面の向きでも変わる（分光のように）。
    static func faceColor(_ face: GemGeometry.ProjectedFace, style: GemStyle, seed: Double) -> GemRGB {
        let (light, dark) = switch face.part {
        case .table: Palette.gemDullTable
        case .crown: Palette.gemDullCrown
        case .pavilion: Palette.gemDullPavilion
        }
        let shade = 0.25 + 0.75 * face.diffuse
        let dull = GemRGB(dark).mixed(with: GemRGB(light), shade)
        let pos = seed * Double(fireStops.count) + Double(face.tier) * 0.7 + 2.2 * face.normal.x + 1.2 * face.normal.y
        var fire = warmed(fireColor(pos), warmth: style.warmth)
        if face.part == .pavilion { fire = fire.mixed(with: GemRGB(Palette.gemShade), 0.55 * (1 - face.diffuse)) }
        let base = dull.mixed(with: fire, style.fire).scaled(style.brightness)
        let flash = min(1, face.specular * (sparkleBase + (1 - sparkleBase) * style.fire))
        return base.mixed(with: GemRGB(0xFFFFFF), flash)
    }

    static func draw(in context: inout GraphicsContext, size: CGSize, style: GemStyle, seed: Double, line: GemRGB,
                     turns: Double, time: Double?) {
        let k = GemGeometry.scale(fitting: fit)
        let c = GemGeometry.unionCenter
        let origin = CGPoint(x: size.width / 2, y: size.height / 2)
        func pt(_ p: SIMD2<Double>) -> CGPoint {
            CGPoint(x: origin.x + (p.x - c.x) * k, y: origin.y - (p.y - c.y) * k)
        }
        let faces = GemGeometry.visibleFaces(turns: turns)
        let fire = style.fire

        // 後ろの光（ファイアが濃いほど強い）。
        if fire > 0.05 {
            let glow = warmed(fireColor(1.5 + seed * Double(fireStops.count) + turns * 3), warmth: style.warmth).color
            let center = origin
            let r = fit.width * 0.62
            context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [glow.opacity(0.42 * fire), glow.opacity(0)]),
                                               center: center, startRadius: 0, endRadius: r))
        }

        // 面。
        var edgeCount: [Int: Int] = [:]
        for face in faces {
            var path = Path()
            path.addLines(face.points.map(pt))
            path.closeSubpath()
            context.fill(path, with: .color(faceColor(face, style: style, seed: seed).color))
            for (a, b) in zip(face.vertexIDs, face.vertexIDs.dropFirst() + [face.vertexIDs[0]]) {
                edgeCount[min(a, b) * 32 + max(a, b), default: 0] += 1
            }
        }

        // 稜線（面の境目）と外形（1 つの面にしか属さない辺）を、線の色で。
        let bright = style.brightness
        var inner = Path(), outer = Path()
        for face in faces {
            let ids = face.vertexIDs
            for (n, a) in ids.enumerated() {
                let b = ids[(n + 1) % ids.count]
                let key = min(a, b) * 32 + max(a, b)
                let p0 = pt(face.points[n]), p1 = pt(face.points[(n + 1) % ids.count])
                if edgeCount[key] == 1 { outer.move(to: p0); outer.addLine(to: p1) }
                else if a < b { inner.move(to: p0); inner.addLine(to: p1) }
            }
        }
        context.stroke(inner, with: .color(line.color.opacity(0.35 + 0.5 * bright)), lineWidth: 0.5)
        context.stroke(outer, with: .color(line.color.opacity(0.5 + 0.5 * bright)),
                       style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))

        // きらめき: 光を拾っている面（鏡面反射が強い順）に、星形のグリント。強いものはバースト（斜めの星）も重ねる。
        let glintColor = GemRGB(0xFFFFFF).mixed(with: line, glintTint).color
        let lit = faces.sorted { $0.specular > $1.specular }.prefix(style.glintCount)
        for face in lit {
            let strength: Double
            if time != nil {
                guard face.specular >= glintThreshold else { continue }
                strength = face.specular.squareRoot()
            } else {
                strength = staticGlint   // 静止: 光を拾う面に固定の強さで
            }
            let at = pt(face.center)
            let r = (3.5 + 4.5 * face.specular) * (0.6 + 0.4 * strength)
            drawStar(in: &context, at: at, radius: r, rotation: 0, alpha: strength, color: glintColor)
            if time != nil, face.specular >= burstThreshold {
                drawStar(in: &context, at: at, radius: r * 0.7, rotation: .pi / 4, alpha: strength * 0.8, color: glintColor)
            }
        }

        // ごく小さな粒子のきらめき（動いているときだけ、負荷が高いほど多く）。
        if let time {
            for p in particles.prefix(style.glintCount) {
                let s = twinkle(time: time, hz: style.twinkleHz, phase: p.phase)
                let at = pt(p.at)
                drawStar(in: &context, at: at, radius: 1.2 + 1.2 * s, rotation: 0, alpha: s * 0.9, color: glintColor)
            }
        }
    }

    /// 瞬きの強さ（0.2〜1）。time は動き始めからの経過秒。hz が固定なら、割合が動いても連続。
    static func twinkle(time: Double, hz: Double, phase: Double) -> Double {
        let wave = 0.5 + 0.5 * sin(2 * .pi * (hz * time + phase))
        return 0.2 + 0.8 * wave * wave
    }

    /// 4 方向の星（rotation だけ回す）。
    private static func drawStar(in context: inout GraphicsContext, at p: CGPoint, radius r: Double, rotation: Double,
                                 alpha: Double, color: Color) {
        let waist = r * 0.16
        let tips = [(0.0, -r), (waist, -waist), (r, 0.0), (waist, waist), (0.0, r), (-waist, waist), (-r, 0.0), (-waist, -waist)]
        let cs = cos(rotation), sn = sin(rotation)
        func q(_ t: (Double, Double)) -> CGPoint { CGPoint(x: p.x + t.0 * cs - t.1 * sn, y: p.y + t.0 * sn + t.1 * cs) }
        var s = Path()
        s.move(to: q(tips[0]))
        for i in 1...tips.count { s.addQuadCurve(to: q(tips[i % tips.count]), control: p) }
        s.closeSubpath()
        context.fill(s, with: .color(color.opacity(alpha)))
    }
}
