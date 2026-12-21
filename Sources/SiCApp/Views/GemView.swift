import SwiftUI

/// ブリリアントカットの宝石（側面）を Canvas で描く。アイコン（scripts/make-icon.swift）と同じ形と色。
/// `style.isAnimated` のときだけ TimelineView で瞬かせ、色相をゆっくり回す。それ以外はタイマーを持たない。
struct GemView: View {
    let style: GemStyle
    /// 項目ごとに色相をずらす（0〜1）。隣り合う宝石が同じ色にならないように。
    var seed: Double = 0
    /// 線（輪郭と稜線）の色。
    var line = GemRGB(0xFFFFFF)
    /// 指定すると、その時刻で止めて描く（確認用の描画）。
    var pinnedTime: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 動き始めた時刻。経過秒を 0 から数えるため（絶対時刻だと桁が大きく、動き始めの色相も定まらない）。
    @State private var animationStart: Date?

    /// 瞬きのコマ間隔（12 fps）。
    static let frameInterval: TimeInterval = 1.0 / 12

    var body: some View {
        content
            .frame(width: Metrics.wingGemCanvas.width, height: Metrics.wingGemCanvas.height)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let pinnedTime {
            canvas(time: pinnedTime)
        } else if style.isAnimated && !reduceMotion {
            TimelineView(.animation(minimumInterval: Self.frameInterval)) { context in
                canvas(time: animationStart.map { max(0, context.date.timeIntervalSince($0)) } ?? 0)
            }
            .onAppear { animationStart = Date() }
            .onDisappear { animationStart = nil }
        } else {
            canvas(time: nil)
        }
    }

    /// time が nil なら静止（グリントは固定の強さ、色相は回さない）。
    private func canvas(time: Double?) -> some View {
        let style = style, seed = seed, line = line
        return Canvas { context, size in
            GemPainter.draw(in: &context, size: size, style: style, seed: seed, line: line, time: time)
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

/// 宝石の絵。座標は、アイコンの宝石を 0〜1 に正規化したもの（x は幅、y は高さ）。
enum GemPainter {
    /// アイコンの座標（基準 1024）を正規化する。幅 640（192〜832）、高さ 552（248〜800）。
    private static func n(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: (x - 192) / 640, y: (y - 248) / 552)
    }
    private static let g0 = n(192, 420), ga = n(332, 420), gb = n(432, 420), gc = n(592, 420), gd = n(692, 420), g4 = n(832, 420)
    private static let t0 = n(352, 270), t1 = n(512, 270), t2 = n(672, 270)
    private static let b0 = n(372, 248), b1 = n(652, 248)
    private static let cu = n(512, 800)

    private enum Part { case table, crown, pavilion }
    /// a・b はファイアの環の上の位置（0〜5 で一周）。パビリオンの b 側は暗くする。
    private struct Facet {
        var points: [CGPoint]
        var part: Part
        var a: Double
        var b: Double
    }
    // 色の割り当てはアイコンと同じ（氷白=0、シアン=1、青=2、紫=3、ピンク=4）。
    private static let facets: [Facet] = [
        Facet(points: [b0, b1, t2, t0], part: .table, a: 0, b: 0),
        Facet(points: [g0, t0, ga], part: .crown, a: 1, b: 0),
        Facet(points: [t0, ga, gb], part: .crown, a: 2, b: 1),
        Facet(points: [t0, t1, gb], part: .crown, a: 0, b: 1),
        Facet(points: [t1, gb, gc], part: .crown, a: 3, b: 2),
        Facet(points: [t1, t2, gc], part: .crown, a: 0, b: 4),
        Facet(points: [t2, gc, gd], part: .crown, a: 3, b: 4),
        Facet(points: [t2, gd, g4], part: .crown, a: 0, b: 4),
        Facet(points: [g0, ga, cu], part: .pavilion, a: 2, b: 2),
        Facet(points: [ga, gb, cu], part: .pavilion, a: 1, b: 1),
        Facet(points: [gb, gc, cu], part: .pavilion, a: 3, b: 3),
        Facet(points: [gc, gd, cu], part: .pavilion, a: 4, b: 4),
        Facet(points: [gd, g4, cu], part: .pavilion, a: 3, b: 3),
    ]
    private static let edges: [(CGPoint, CGPoint)] = [
        (b0, t0), (b1, t2), (t0, t2), (g0, t0), (t2, g4), (g0, g4), (t0, ga), (t0, gb), (t1, gb), (t1, gc), (t2, gc), (t2, gd),
        (ga, gb), (gb, gc), (gc, gd), (g0, cu), (ga, cu), (gb, cu), (gc, cu), (gd, cu), (g4, cu),
    ]
    private static let outline = [g0, t0, b0, b1, t2, g4, cu]

    /// きらめきの位置（正規化）、大きさ（pt）、瞬きの位相。先頭から順に、グリントの数だけ使う。
    private static let glints: [(at: CGPoint, radius: Double, phase: Double)] = [
        (n(430, 335), 5.5, 0), (n(690, 468), 5, 0.37), (n(400, 600), 4.5, 0.71), (n(610, 560), 4, 0.13),
    ]
    /// グリントの大きさ（pt）を決めた時の宝石の幅。宝石の幅に比例して縮める。
    private static let referenceBodyWidth = 26.0
    /// グリントを線の色へ寄せる割合。
    private static let glintTint = 0.3
    /// 瞬きなし（静止）のときのグリントの強さ。
    private static let staticGlint = 0.85
    /// 色相が一周する秒数（回転するとき）。
    private static let hueCycleSeconds = 24.0

    private static let fireStops = Palette.gemFire.map(GemRGB.init)
    /// 赤みを混ぜる強さの上限。
    private static let warmthStrength = 0.8

    /// ファイアの色に赤み（0〜1。0.5 で琥珀、1 で赤）を混ぜる。
    static func warmed(_ color: GemRGB, warmth: Double, strength: Double = warmthStrength) -> GemRGB {
        guard warmth > 0 else { return color }
        let w = min(max(warmth, 0), 1)
        let target = GemRGB(Palette.gemWarning).mixed(with: GemRGB(Palette.gemCritical), min(max((w - 0.5) / 0.5, 0), 1))
        return color.mixed(with: target, strength)
    }

    /// ファイアの環の位置 p（0〜5 で一周）の色。
    static func fireColor(_ p: Double) -> GemRGB {
        let count = Double(fireStops.count)
        let q = p.truncatingRemainder(dividingBy: count)
        let pos = q < 0 ? q + count : q
        let i = Int(pos.rounded(.down)) % fireStops.count
        return fireStops[i].mixed(with: fireStops[(i + 1) % fireStops.count], pos - pos.rounded(.down))
    }

    static func draw(in context: inout GraphicsContext, size: CGSize, style: GemStyle, seed: Double, line: GemRGB, time: Double?) {
        let body = Metrics.wingGemBody
        let origin = CGPoint(x: (size.width - body.width) / 2, y: (size.height - body.height) / 2 + 0.5)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * body.width, y: origin.y + p.y * body.height) }

        // 色相の回転（動くときだけ）。seed で項目ごとにずらす。
        let shift = seed * Double(fireStops.count) + (time.map { $0 / hueCycleSeconds * Double(fireStops.count) } ?? 0)
        let bright = style.brightness
        let fire = style.fire

        // 後ろの光（ファイアが濃いほど強い）。
        if fire > 0.05 {
            let glow = warmed(fireColor(1.5 + shift), warmth: style.warmth).color
            let center = CGPoint(x: size.width / 2, y: size.height * 0.55)
            let r = body.width * 0.62
            context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [glow.opacity(0.42 * fire), glow.opacity(0)]),
                                               center: center, startRadius: 0, endRadius: r))
        }

        for facet in facets {
            let (dullA, dullB) = switch facet.part {
            case .table: Palette.gemDullTable
            case .crown: Palette.gemDullCrown
            case .pavilion: Palette.gemDullPavilion
            }
            let fireA = warmed(fireColor(facet.a + shift), warmth: style.warmth)
            var fireB = warmed(fireColor(facet.b + shift), warmth: style.warmth)
            if facet.part == .pavilion { fireB = fireB.mixed(with: GemRGB(Palette.gemShade), 0.65) }
            let colorA = GemRGB(dullA).mixed(with: fireA, fire).scaled(bright)
            let colorB = GemRGB(dullB).mixed(with: fireB, fire).scaled(bright)

            var path = Path()
            path.addLines(facet.points.map(pt))
            path.closeSubpath()
            // 先頭の頂点から、残りの頂点の重心へ。
            let rest = facet.points.dropFirst().map(pt)
            let start = pt(facet.points[0])
            let end = CGPoint(x: rest.map(\.x).reduce(0, +) / Double(rest.count), y: rest.map(\.y).reduce(0, +) / Double(rest.count))
            context.fill(path, with: .linearGradient(Gradient(colors: [colorA.color, colorB.color]),
                                                     startPoint: start, endPoint: end))
        }

        // 稜線と外形。
        let edgeAlpha = 0.35 + 0.5 * bright
        var lines = Path()
        for (a, b) in edges { lines.move(to: pt(a)); lines.addLine(to: pt(b)) }
        context.stroke(lines, with: .color(line.color.opacity(edgeAlpha)), lineWidth: 0.6)
        var outer = Path()
        outer.addLines(outline.map(pt))
        outer.closeSubpath()
        context.stroke(outer, with: .color(line.color.opacity(0.5 + 0.5 * bright)),
                       style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))

        // きらめき。
        for glint in glints.prefix(style.glintCount) {
            let strength = time.map { twinkle(time: $0, hz: style.twinkleHz, phase: glint.phase) } ?? staticGlint
            drawGlint(in: &context, at: pt(glint.at), radius: glint.radius * body.width / referenceBodyWidth * (0.55 + 0.45 * strength), alpha: strength, tint: line)
        }
    }

    /// 瞬きの強さ（0.2〜1）。time は動き始めからの経過秒。hz が固定なら、割合が動いても連続。
    static func twinkle(time: Double, hz: Double, phase: Double) -> Double {
        let wave = 0.5 + 0.5 * sin(2 * .pi * (hz * time + phase))
        return 0.2 + 0.8 * wave * wave
    }

    /// 4 方向の星。
    private static func drawGlint(in context: inout GraphicsContext, at p: CGPoint, radius r: Double, alpha: Double, tint: GemRGB) {
        let waist = r * 0.16
        var s = Path()
        s.move(to: CGPoint(x: p.x, y: p.y - r))
        s.addQuadCurve(to: CGPoint(x: p.x + waist, y: p.y - waist), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x + r, y: p.y), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x + waist, y: p.y + waist), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x, y: p.y + r), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x - waist, y: p.y + waist), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x - r, y: p.y), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x - waist, y: p.y - waist), control: p)
        s.addQuadCurve(to: CGPoint(x: p.x, y: p.y - r), control: p)
        s.closeSubpath()
        // 白〜線の色（白寄り）。
        context.fill(s, with: .color(GemRGB(0xFFFFFF).mixed(with: tint, glintTint).color.opacity(alpha)))
    }
}
