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
    #expect(Double(Metrics.wingGemCanvas.height + Metrics.wingLabelHeight) <= 32 - 4)
    #expect(GemPainter.fit.height <= Metrics.wingGemCanvas.height)
    #expect(Metrics.wingGemCanvas.width <= WingLayout.itemWidth)
}

@Test func spinRateMapsLoadToRotation() {
    #expect(GemStyle.make(fraction: 0.24).spinRate == 0)
    #expect(GemStyle.make(fraction: 0.25).spinRate == GemStyle.slowestSpinRate)
    #expect(GemStyle.make(fraction: 0.3).spinRate == GemStyle.slowestSpinRate)   // 8 秒に 1 周
    #expect(GemStyle.make(fraction: 1).spinRate == GemStyle.fastestSpinRate)     // 3.5 秒に 1 周
    #expect(GemStyle.slowestSpinRate == 1.0 / 8 && GemStyle.fastestSpinRate == 1.0 / 3.5)
    let rates = stride(from: 0.3, through: 1.0, by: 0.05).map { GemStyle.spinRate(forFraction: $0) }
    #expect(zip(rates, rates.dropFirst()).allSatisfy { $0 < $1 })
    #expect(GemStyle.spinRate(forFraction: 5) == GemStyle.fastestSpinRate)
    // 最高速でも、10fps の 1 コマは約 10°。
    #expect(GemStyle.fastestSpinRate / 10 * 360 < 11)
    // 待機・取れないは回らない。メモリは警告・危険のときだけ回る。
    #expect(GemStyle.make(fraction: nil, state: .waiting).spinRate == 0)
    #expect(GemStyle.make(fraction: nil, state: .unavailable).spinRate == 0)
    #expect(GemStyle.memory(level: nil).spinRate == 0)
    #expect(GemStyle.memory(level: .elevated).spinRate > 0)
    #expect(GemStyle.memory(level: .high).spinRate > GemStyle.memory(level: .elevated).spinRate)
}

@Test func spinStartsAtThresholdAndStopsBelowTheLowerOne() {
    // 履歴: 始めるのは 0.30 以上、止めるのは 0.25 未満。
    #expect(!GemStyle.make(fraction: 0.299).startsSpin && GemStyle.make(fraction: 0.299).isAnimated)
    #expect(GemStyle.make(fraction: 0.30).startsSpin)
    #expect(!GemStyle.make(fraction: 0.249).isAnimated)
    let dt = 0.1
    func run(_ s: GemSpinState, _ f: Double, frames: Int) -> GemSpinState {
        let style = GemStyle.make(fraction: f)
        return (0..<frames).reduce(s) { acc, _ in
            acc.advanced(wantsSpin: style.isAnimated, mayStart: style.startsSpin, targetRate: style.spinRate, dt: dt)
        }
    }
    // 止まっていて 0.27 のままなら、回り始めない。
    #expect(run(GemSpinState(), 0.27, frames: 30) == GemSpinState())
    // 回り始めたら、0.27 に下がっても回り続ける。
    let spinning = run(GemSpinState(), 0.6, frames: 30)
    #expect(spinning.phase == .spinning)
    #expect(run(spinning, 0.27, frames: 30).phase == .spinning)
    // 0.25 未満で止まる。
    #expect(run(spinning, 0.2, frames: 40).isIdle)
    // 減速中に負荷が戻れば、また回る。
    let settling = run(spinning, 0.2, frames: 2)
    #expect(settling.phase == .settling)
    #expect(run(settling, 0.9, frames: 5).phase == .spinning)
}

@Test func spinRampsUpAndStopsOnARestPose() {
    // 回り始めは 0 から滑らかに加速する。
    var s = GemSpinState().advanced(wantsSpin: true, mayStart: true, targetRate: 0.3, dt: 0.1)
    #expect(s.rate > 0 && s.rate <= GemSpinState.acceleration * 0.1 + 1e-12)
    // どの速度・どの位相から止めても、約 1.5 秒以内に静止姿勢（8 回対称の次の位置）で止まる。
    for target in [GemStyle.slowestSpinRate, 0.2, GemStyle.fastestSpinRate] {
        for offset in stride(from: 0.0, to: 1.0 / 8, by: 1.0 / 64) {
            s = GemSpinState()
            for _ in 0..<40 { s = s.advanced(wantsSpin: true, mayStart: true, targetRate: target, dt: 0.1) }
            s.turns += offset   // 位相をずらす
            var frames = 0
            var previous = s
            while !s.isIdle && frames < 40 {
                previous = s
                s = s.advanced(wantsSpin: false, mayStart: false, targetRate: 0, dt: 0.1)
                frames += 1
                if !s.isIdle { #expect(s.turns >= previous.turns) }   // 戻らない
            }
            #expect(s.isIdle, "target \(target) offset \(offset)")
            #expect(Double(frames) * 0.1 <= GemSpinState.settleSeconds + 0.1, "target \(target) offset \(offset): \(frames) frames")
            #expect(s == GemSpinState() && s.drawTurns == GemGeometry.restTurns)
            // 止まる直前の姿勢から静止姿勢（1/8 周の整数倍）までは、1 コマで進む量以内。跳ばない。
            let phase = previous.turns.truncatingRemainder(dividingBy: GemSpinState.restSpacing)
            let gap = phase == 0 ? 0 : GemSpinState.restSpacing - phase
            #expect(gap <= previous.rate * 0.1 + 1e-9, "gap \(gap) rate \(previous.rate)")
        }
    }
}

@Test func spinAngleIsContinuousWhenLoadMovesBackAndForth() {
    // 閾値のまわりで負荷が行き来しても、1 コマの進みは（速度 × 長さ）を超えない。
    var s = GemSpinState()
    var generator = SystemRandomNumberGenerator()
    let dt = 0.1
    var previous = s
    for frame in 0..<2000 {
        let f = frame % 40 < 20 ? Double.random(in: 0.2...0.35, using: &generator) : Double.random(in: 0.2...1.0, using: &generator)
        let style = GemStyle.make(fraction: f)
        previous = s
        s = s.advanced(wantsSpin: style.isAnimated, mayStart: style.startsSpin, targetRate: style.spinRate, dt: dt)
        let step = s.isIdle && !previous.isIdle ? 0 : s.turns - previous.turns   // 止まった瞬間は静止姿勢へ（同じ姿勢）
        #expect(step >= -1e-12 && step <= GemStyle.fastestSpinRate * dt + 0.06 * dt + 1e-9)
        #expect(s.rate <= GemStyle.fastestSpinRate + 0.06 + 1e-9)
    }
}

@Test func spinIgnoresNonFiniteInputs() {
    let base = GemSpinState().advanced(wantsSpin: true, mayStart: true, targetRate: 0.3, dt: 0.1)
    for dt in [Double.nan, .infinity, -.infinity, -1] {
        #expect(base.advanced(wantsSpin: true, mayStart: true, targetRate: 0.3, dt: dt).turns == base.turns)
    }
    #expect(GemSpinState().advanced(wantsSpin: true, mayStart: true, targetRate: .nan, dt: 0.1) == GemSpinState())
    #expect(GemSpinState().advanced(wantsSpin: true, mayStart: true, targetRate: .infinity, dt: 0.1).rate <= GemSpinState.acceleration * 0.1 + 1e-12)
    #expect(GemSpinState().advanced(wantsSpin: true, mayStart: true, targetRate: 0.5, dt: 100).turns <= 0.5 * GemSpinState.maximumStep)
    let nanRate = base.advanced(wantsSpin: true, mayStart: true, targetRate: .nan, dt: 0.1)
    #expect(nanRate.rate.isFinite && nanRate.turns.isFinite)
}

@Test func flashIsWiderThanOneFrameAtTheFastestSpin() {
    // 鏡面反射が 0.5 を超える角度の幅が、最高速の 1 コマ（10fps）より広い。
    let frameTurns = GemStyle.fastestSpinRate * GemView.frameInterval
    let resolution = 4000
    var longest = 0.0
    var runStart: [Int: Int] = [:]
    for k in 0...resolution {
        let faces = GemGeometry.visibleFaces(turns: Double(k) / Double(resolution) / 4)
        let hot = Set(faces.filter { $0.specular > 0.5 }.map(\.index))
        for i in runStart.keys where !hot.contains(i) {
            longest = max(longest, Double(k - runStart[i]!) / Double(resolution) / 4)
            runStart[i] = nil
        }
        for i in hot where runStart[i] == nil { runStart[i] = k }
    }
    #expect(longest > frameTurns, "longest \(longest) frame \(frameTurns)")
}

@Test func particlesStayInsideTheCanvas() {
    let size = Metrics.wingGemCanvas
    let k = GemGeometry.scale(fitting: GemPainter.fit)
    for corner in [CGPoint(x: -5, y: -5), CGPoint(x: size.width + 5, y: size.height + 5), CGPoint(x: 0, y: 0)] {
        let c = GemPainter.particleCenter(corner, in: size)
        #expect(c.x >= 1 && c.y >= 1 && c.x <= size.width - 1 && c.y <= size.height - 1)
    }
    #expect(k > 0)
}

@Test func brightestFacesAreSortedWithoutSortingEverything() {
    let faces = GemGeometry.visibleFaces(turns: 0.31)
    let expected = faces.sorted { $0.specular > $1.specular }.prefix(3).map(\.index)
    #expect(GemPainter.brightest(faces, count: 3).map(\.index) == expected)
    #expect(GemPainter.brightest(faces, count: 0).isEmpty)
    #expect(GemPainter.brightest([], count: 4).isEmpty)
}

@Test func edgeNeighborsAreSymmetric() {
    for (fi, f) in GemGeometry.faces.enumerated() {
        #expect(GemGeometry.neighbors[fi].count == f.indices.count)
        for n in GemGeometry.neighbors[fi] { #expect(GemGeometry.neighbors[n].contains(fi)) }
    }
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
