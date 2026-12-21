import Foundation
import Testing
@testable import SiCApp

@Test func gemHasFewFacesAndConsistentTopology() {
    #expect(GemGeometry.faces.count == 25)   // 目安 30 面以下
    #expect(GemGeometry.faces.count <= 30)
    #expect(GemGeometry.vertices.count == 17)
    for f in GemGeometry.faces { #expect(f.indices.allSatisfy { GemGeometry.vertices.indices.contains($0) }) }
    // 凸な立体なので、どの辺も、ちょうど 2 つの面が共有する。
    var count: [Int: Int] = [:]
    for f in GemGeometry.faces {
        for (a, b) in zip(f.indices, f.indices.dropFirst() + [f.indices[0]]) { count[min(a, b) * 32 + max(a, b), default: 0] += 1 }
    }
    #expect(count.values.allSatisfy { $0 == 2 })
}

@Test func axisLeansRightByTheEarthsTilt() {
    // 軸（y）の上端は、画面で右へ 23.4° 倒れる（どの回転量でも同じ）。
    for turns in [0.0, 0.1, 0.37, 0.5, 0.9] {
        let bottom = GemGeometry.rotate(GemGeometry.Vec3(0, 0, 0), turns: turns)
        let top = GemGeometry.rotate(GemGeometry.Vec3(0, 1, 0), turns: turns)
        let angle = atan2(top.x - bottom.x, top.y - bottom.y) * 180 / .pi
        #expect(abs(angle - 23.4) < 1e-9)
    }
    #expect(GemGeometry.tiltDegrees == 23.4)
    // 回転は長さを変えない。
    let p = GemGeometry.Vec3(0.3, -0.4, 0.8)
    let r = GemGeometry.rotate(p, turns: 0.21)
    #expect(abs((r * r).sum() - (p * p).sum()) < 1e-12)
}

@Test func onlyFrontFacingFacesAreVisible() {
    for k in 0..<32 {
        let faces = GemGeometry.visibleFaces(turns: Double(k) / 32)
        #expect((8...18).contains(faces.count), "turns \(k)/32: \(faces.count)")
        #expect(faces.allSatisfy { $0.normal.z > GemGeometry.cullEpsilon })
        #expect(faces.allSatisfy { (0...1).contains($0.specular) && (0...1).contains($0.diffuse) })
    }
}

@Test func specularFlashesAsTheGemTurnsAndIsContinuous() {
    var peak = 0.0, trough = 1.0
    var previous: [Int: Double]?
    for k in 0...720 {
        let faces = GemGeometry.visibleFaces(turns: Double(k) / 720)
        let best = faces.map(\.specular).max() ?? 0
        peak = max(peak, best); trough = min(trough, best)
        // 0.5° ずつ回しても、同じ面の鏡面反射は大きくは跳ばない。
        let now = Dictionary(uniqueKeysWithValues: faces.map { ($0.index, $0.specular) })
        if let previous { for (i, s) in now { if let p = previous[i] { #expect(abs(s - p) < 0.35) } } }
        previous = now
    }
    #expect(peak > 0.8)     // 面が光を拾う瞬間がある
    #expect(trough < 1)
    // 全部の面が同時に光るわけではない（光る面と暗い面がある）。
    for k in 0..<16 {
        let specs = GemGeometry.visibleFaces(turns: Double(k) / 16).map(\.specular)
        #expect((specs.min() ?? 1) < 0.1)
    }
}

@Test func gemFitsTheCanvasAtEveryAngle() {
    let k = GemGeometry.scale(fitting: GemPainter.fit)
    #expect(GemGeometry.unionSize.x * k <= Double(GemPainter.fit.width) + 1e-9)
    #expect(GemGeometry.unionSize.y * k <= Double(GemPainter.fit.height) + 1e-9)
    // ラベル込みで高さ 32pt に、上下 2pt 以上の余白を残す。
    let labelHeight = 9.0
    #expect(Double(Metrics.wingGemCanvas.height) + labelHeight <= 32 - 4)
    #expect(GemPainter.fit.height <= Metrics.wingGemCanvas.height)
    #expect(Metrics.wingGemCanvas.width <= WingLayout.itemWidth)
}

@Test func spinRateMapsLoadToRotation() {
    #expect(GemStyle.make(fraction: 0.29).spinRate == 0)
    #expect(GemStyle.make(fraction: 0.3).spinRate == GemStyle.slowestSpinRate)   // 8 秒に 1 周
    #expect(GemStyle.make(fraction: 1).spinRate == GemStyle.fastestSpinRate)     // 2 秒に 1 周
    #expect(GemStyle.slowestSpinRate == 1.0 / 8 && GemStyle.fastestSpinRate == 1.0 / 2)
    let rates = stride(from: 0.3, through: 1.0, by: 0.05).map { GemStyle.spinRate(forFraction: $0) }
    #expect(zip(rates, rates.dropFirst()).allSatisfy { $0 < $1 })
    #expect(GemStyle.spinRate(forFraction: 5) == GemStyle.fastestSpinRate)
    // 待機・取れないは回らない。メモリは警告・危険のときだけ回る。
    #expect(GemStyle.make(fraction: nil, state: .waiting).spinRate == 0)
    #expect(GemStyle.make(fraction: nil, state: .unavailable).spinRate == 0)
    #expect(GemStyle.memory(level: nil).spinRate == 0)
    #expect(GemStyle.memory(level: .elevated).spinRate > 0)
    #expect(GemStyle.memory(level: .high).spinRate > GemStyle.memory(level: .elevated).spinRate)
}

@Test func spinAngleIsContinuousWhenTheRateChanges() {
    var s = GemSpinState()
    let dt = 0.1
    var rates = [0.125, 0.125, 0.5, 0.5, 0.2, 0.0, 0.0, 0.3]   // 割合が急に変わった場合
    var previous = s.turns
    while !rates.isEmpty {
        let rate = rates.removeFirst()
        s = s.advanced(rate: rate, dt: dt)
        var step = s.turns - previous
        if step < -0.5 { step += 1 }   // 1 周の巻き戻し
        #expect(abs(step - rate * dt) < 1e-12)   // 進みは rate × dt だけ（跳ばない）
        previous = s.turns
    }
    // 動き始めは静止の姿勢（turns 0）から。止まっている間は進まない。
    #expect(GemSpinState().drawTurns == GemGeometry.restTurns)
    #expect(GemSpinState().advanced(rate: 0, dt: 1).turns == 0)
    // 長い空白（画面が止まっていた後）でも、1 コマで大きくは進まない。
    #expect(GemSpinState().advanced(rate: 0.5, dt: 100).turns <= 0.5 * GemSpinState.maximumStep + 1e-12)
    #expect(GemSpinState().advanced(rate: .nan, dt: 1).turns == 0)
    #expect(GemSpinState().advanced(rate: 0.5, dt: -1).turns == 0)
    // 1 周で巻く。
    #expect((0..<100).reduce(GemSpinState()) { acc, _ in acc.advanced(rate: 0.5, dt: 0.2) }.turns < 1)
}

@Test func faceColorFlashesWhiteWhereLightIsCaught() {
    let style = GemStyle.make(fraction: 1)
    var flat = GemGeometry.ProjectedFace(index: 1, part: .crown, tier: 0, points: [], vertexIDs: [],
                                         normal: GemGeometry.Vec3(0, 0, 1), diffuse: 0.5, specular: 0, center: .zero)
    let dim = GemPainter.faceColor(flat, style: style, seed: 0)
    flat.specular = 1
    let lit = GemPainter.faceColor(flat, style: style, seed: 0)
    #expect(lit.luminance > dim.luminance)
    #expect(close(lit, GemRGB(0xFFFFFF)) || lit.luminance > 0.7)
    // ファイアは面の向きでも変わる。
    flat.specular = 0
    var turned = flat
    turned.normal = GemGeometry.Vec3(0.6, 0.2, 0.77)
    #expect(GemPainter.faceColor(turned, style: style, seed: 0) != GemPainter.faceColor(flat, style: style, seed: 0))
}

private func close(_ a: GemRGB, _ b: GemRGB) -> Bool { abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 0.05 }
