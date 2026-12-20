// アプリアイコン（モアサナイトのルース＝ブリリアントカットの側面）を CoreGraphics で描き、PNG を書く。
// 使い方: swift scripts/make-icon.swift <出力の PNG（1024x1024）>
// scripts/make-icon.sh が iconset と AppIcon.icns に変換する。
import AppKit
import CoreGraphics

let size = 1024
guard CommandLine.arguments.count == 2 else { FileHandle.standardError.write(Data("usage: make-icon.swift out.png\n".utf8)); exit(64) }
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func gradient(_ stops: [(CGFloat, UInt32, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { color($0.1, $0.2) } as CFArray, locations: stops.map { $0.0 })!
}

// 座標は左下原点。以下は「上が y 大」で書くので、描く前に反転して上原点にする。
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)

// 背景: macOS のアイコングリッド（余白 100、角丸）。
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
ctx.drawLinearGradient(gradient([(0, 0x05060F, 1), (0.55, 0x0E1430, 1), (1, 0x1D2750, 1)]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
// 宝石の後ろの光
ctx.drawRadialGradient(gradient([(0, 0x6FB4FF, 0.45), (0.5, 0x7B5CFF, 0.16), (1, 0x7B5CFF, 0)]),
                       startCenter: CGPoint(x: 512, y: 520), startRadius: 0, endCenter: CGPoint(x: 512, y: 520), endRadius: 430, options: [])
ctx.restoreGState()

// 宝石の座標（基準 1024）。ガードルの y、テーブルの y、キュレットの位置。
let k: CGFloat = 0.86, cx: CGFloat = 512, cy: CGFloat = 520
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + (x - 512) * k, y: cy + (y - 530) * k) }
let g0 = P(192, 420), ga = P(332, 420), gb = P(432, 420), gc = P(592, 420), gd = P(692, 420), g4 = P(832, 420)
let t0 = P(352, 270), t1 = P(512, 270), t2 = P(672, 270)
let b0 = P(372, 248), b1 = P(652, 248)   // テーブルの上面（薄い帯）
let c  = P(512, 800)

func facet(_ pts: [CGPoint], _ g: CGGradient, from a: CGPoint, to b: CGPoint) {
    ctx.saveGState()
    let path = CGMutablePath(); path.addLines(between: pts); path.closeSubpath()
    ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}
// 分光（ファイア）: 氷の白 → シアン → 青 → 紫 → ピンク。
let ice: UInt32 = 0xF5FBFF, cyan: UInt32 = 0x9FE6FF, blue: UInt32 = 0x6FA6FF, violet: UInt32 = 0xB59BFF
let pink: UInt32 = 0xFFC4EA, deep: UInt32 = 0x3A4FB0, indigo: UInt32 = 0x2A2F86

// テーブル（上面の帯）
facet([b0, b1, t2, t0], gradient([(0, 0xFFFFFF, 1), (1, ice, 1)]), from: b0, to: t0)
// クラウン（上向きと下向きの三角形を交互に）
facet([g0, t0, ga], gradient([(0, cyan, 1), (1, ice, 1)]), from: g0, to: t0)
facet([t0, ga, gb], gradient([(0, blue, 1), (1, cyan, 1)]), from: ga, to: t0)
facet([t0, t1, gb], gradient([(0, ice, 1), (1, cyan, 1)]), from: t0, to: gb)
facet([t1, gb, gc], gradient([(0, violet, 1), (1, blue, 1)]), from: t1, to: gb)
facet([t1, t2, gc], gradient([(0, ice, 1), (1, pink, 1)]), from: t2, to: gc)
facet([t2, gc, gd], gradient([(0, violet, 1), (1, pink, 1)]), from: gc, to: t2)
facet([t2, gd, g4], gradient([(0, ice, 1), (1, pink, 1)]), from: t2, to: g4)
// パビリオン
facet([g0, ga, c], gradient([(0, blue, 1), (1, indigo, 1)]), from: g0, to: c)
facet([ga, gb, c], gradient([(0, cyan, 1), (1, deep, 1)]), from: ga, to: c)
facet([gb, gc, c], gradient([(0, violet, 1), (1, indigo, 1)]), from: gb, to: c)
facet([gc, gd, c], gradient([(0, pink, 1), (1, deep, 1)]), from: gc, to: c)
facet([gd, g4, c], gradient([(0, violet, 1), (1, indigo, 1)]), from: g4, to: c)

// ファセットの稜線
ctx.setLineJoin(.round); ctx.setLineCap(.round)
ctx.setStrokeColor(color(0xFFFFFF, 0.6)); ctx.setLineWidth(3.2)
func line(_ a: CGPoint, _ b: CGPoint) { ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath() }
for (a, b) in [(b0, t0), (b1, t2), (t0, t2), (g0, t0), (t2, g4), (g0, g4), (t0, ga), (t0, gb), (t1, gb), (t1, gc), (t2, gc), (t2, gd),
               (ga, gb), (gb, gc), (gc, gd), (g0, c), (ga, c), (gb, c), (gc, c), (gd, c), (g4, c)] { line(a, b) }
// 外形
ctx.setStrokeColor(color(0xFFFFFF, 0.92)); ctx.setLineWidth(4.5)
let outline = CGMutablePath(); outline.addLines(between: [g0, t0, b0, b1, t2, g4, c]); outline.closeSubpath()
ctx.addPath(outline); ctx.strokePath()

// きらめき（4 方向の星）
func glint(_ p: CGPoint, _ r: CGFloat, _ a: CGFloat) {
    ctx.saveGState()
    ctx.setFillColor(color(0xFFFFFF, a))
    let s = CGMutablePath()
    s.move(to: CGPoint(x: p.x, y: p.y - r)); s.addQuadCurve(to: CGPoint(x: p.x + r * 0.16, y: p.y - r * 0.16), control: CGPoint(x: p.x, y: p.y))
    s.addQuadCurve(to: CGPoint(x: p.x + r, y: p.y), control: CGPoint(x: p.x, y: p.y)); s.addQuadCurve(to: CGPoint(x: p.x + r * 0.16, y: p.y + r * 0.16), control: CGPoint(x: p.x, y: p.y))
    s.addQuadCurve(to: CGPoint(x: p.x, y: p.y + r), control: CGPoint(x: p.x, y: p.y)); s.addQuadCurve(to: CGPoint(x: p.x - r * 0.16, y: p.y + r * 0.16), control: CGPoint(x: p.x, y: p.y))
    s.addQuadCurve(to: CGPoint(x: p.x - r, y: p.y), control: CGPoint(x: p.x, y: p.y)); s.addQuadCurve(to: CGPoint(x: p.x - r * 0.16, y: p.y - r * 0.16), control: CGPoint(x: p.x, y: p.y))
    s.addQuadCurve(to: CGPoint(x: p.x, y: p.y - r), control: CGPoint(x: p.x, y: p.y)); s.closeSubpath()
    ctx.addPath(s); ctx.fillPath(); ctx.restoreGState()
}
glint(P(430, 335), 62, 0.95)
glint(P(690, 468), 34, 0.8)

// 本体の縁（ごく薄いハイライト）
ctx.setStrokeColor(color(0xFFFFFF, 0.10)); ctx.setLineWidth(3)
ctx.addPath(squircle); ctx.strokePath()

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
