import Foundation

/// 宝石の擬似 3D（純関数）。簡略化した 8 回対称のブリリアントカットを、頂点と面で持つ。
/// 軸（y）のまわりに回し、カメラの仰角と、地球の自転軸の傾きだけ右に倒して、正射影で 2D に落とす。
/// 面は凸なので、裏向きの面を捨てるだけで奥行きの順は要らない。
enum GemGeometry {
    typealias Vec3 = SIMD3<Double>

    /// 軸の傾き（地球の自転軸）。上端が右へ倒れる。
    static let tiltDegrees = 23.4
    /// カメラの仰角（テーブルが少し見える）。
    static let elevationDegrees = 14.0
    /// 静止の姿勢（1 周を 1 とする回転量）。きれいに見える 3/4 の向き。
    static let restTurns = 0.0625

    // 形（宝石の半径 = 1）。
    static let tableRadius = 0.55
    static let crownHeight = 0.5
    static let pavilionDepth = 1.0
    static let sides = 8

    enum Part: Equatable, Sendable { case table, crown, pavilion }

    struct Face: Sendable {
        var indices: [Int]
        var part: Part
        /// 周方向の番号（0〜7）。ファイアの色の割り当てに使う。
        var tier: Int
    }

    /// 0〜7 がテーブルの頂点、8〜15 がガードルの頂点（テーブルから 22.5° ずれる）、16 がキューレット。
    static let vertices: [Vec3] = {
        var v: [Vec3] = []
        for i in 0..<sides {
            let a = Double(i) * 2 * .pi / Double(sides)
            v.append(Vec3(tableRadius * sin(a), crownHeight, tableRadius * cos(a)))
        }
        for i in 0..<sides {
            let a = (Double(i) + 0.5) * 2 * .pi / Double(sides)
            v.append(Vec3(sin(a), 0, cos(a)))
        }
        v.append(Vec3(0, -pavilionDepth, 0))
        return v
    }()

    /// 面: テーブル 1 + 冠の三角形 16（上向きと下向きが交互）+ パビリオン 8 = 25。
    static let faces: [Face] = {
        let n = sides
        func t(_ i: Int) -> Int { ((i % n) + n) % n }
        func g(_ i: Int) -> Int { n + ((i % n) + n) % n }
        var f = [Face(indices: Array(0..<n), part: .table, tier: 0)]
        for i in 0..<n {
            f.append(Face(indices: [t(i), t(i + 1), g(i)], part: .crown, tier: i))
            f.append(Face(indices: [g(i - 1), g(i), t(i)], part: .crown, tier: i))
        }
        for i in 0..<n {
            f.append(Face(indices: [g(i - 1), g(i), 2 * n], part: .pavilion, tier: i))
        }
        return f
    }()

    /// 面ごとの外向きの法線（回転前）。
    private static let restNormals: [Vec3] = {
        let inside = Vec3(0, -0.1, 0)
        return faces.map { face in
            let p = face.indices.map { vertices[$0] }
            var nrm = cross(p[1] - p[0], p[2] - p[0])
            let c = p.reduce(Vec3.zero, +) / Double(p.count)
            if dot(nrm, c - inside) < 0 { nrm = -nrm }
            return normalize(nrm)
        }
    }()

    // MARK: - 回転と投影

    // 仰角と傾きの sin / cos（定数として 1 回だけ計算する）。
    private static let sinElevation = sin(elevationDegrees * .pi / 180)
    private static let cosElevation = cos(elevationDegrees * .pi / 180)
    private static let sinTilt = sin(tiltDegrees * .pi / 180)
    private static let cosTilt = cos(tiltDegrees * .pi / 180)

    /// 回転行列（行）。軸(y)のまわりに turns 周 → 仰角（x 軸）→ 傾き（z 軸、時計回り）を 1 つにまとめたもの。
    /// turns ごとに 1 回だけ作り、頂点と法線に使う。
    struct Rotation {
        var rx: Vec3, ry: Vec3, rz: Vec3

        init(turns: Double) {
            let a = turns * 2 * .pi
            let c = cos(a), s = sin(a)
            let se = GemGeometry.sinElevation, ce = GemGeometry.cosElevation
            let st = GemGeometry.sinTilt, ct = GemGeometry.cosTilt
            rx = Vec3(ct * c + st * se * s, st * ce, ct * s - st * se * c)
            ry = Vec3(-st * c + ct * se * s, ct * ce, -st * s - ct * se * c)
            rz = Vec3(-ce * s, se, ce * c)
        }

        func apply(_ p: Vec3) -> Vec3 {
            Vec3((rx * p).sum(), (ry * p).sum(), (rz * p).sum())
        }
    }

    static func rotate(_ p: Vec3, turns: Double) -> Vec3 { Rotation(turns: turns).apply(p) }

    /// 面ごと・辺ごとの、その辺を共有する隣の面（凸なので必ず 1 つ）。外形（隣が見えない辺）の判定に使う。
    /// 辺 n は、indices[n] から indices[n + 1]（最後は先頭へ）。
    static let neighbors: [[Int]] = {
        var owner: [Int: [Int]] = [:]
        func key(_ a: Int, _ b: Int) -> Int { min(a, b) * 32 + max(a, b) }
        for (fi, f) in faces.enumerated() {
            for (n, a) in f.indices.enumerated() { owner[key(a, f.indices[(n + 1) % f.indices.count]), default: []].append(fi) }
        }
        return faces.enumerated().map { fi, f in
            f.indices.enumerated().map { n, a in
                owner[key(a, f.indices[(n + 1) % f.indices.count])]!.first { $0 != fi }!
            }
        }
    }()

    struct ProjectedFace: Sendable {
        var index: Int
        var part: Part
        var tier: Int
        /// 画面上の頂点（宝石の半径 = 1、y は上が正）。
        var points: [SIMD2<Double>]
        var vertexIDs: [Int]
        /// 回転後の法線（z がカメラ向き）。
        var normal: Vec3
        /// 拡散光（0〜1）。
        var diffuse: Double
        /// 鏡面反射（0〜1）。面が光を拾った瞬間に 1 に近づく。
        var specular: Double
        var center: SIMD2<Double>
    }

    // 光。拡散は左上手前から。鏡面は、回転する面の法線が通る円錐の上に反射の方向を置く
    // （そうすると、面が回ってくるたびに必ず閃く）。冠の面用と、パビリオンの面用の 2 つ。
    static let lightKey = normalize(Vec3(-0.45, 0.55, 0.7))
    static let specularExponent = 40.0
    /// これより正面を向いていない面は描かない。
    static let cullEpsilon = 0.02

    /// 傾いた軸の向き（画面の座標）。
    static let restAxis = rotate(Vec3(0, 1, 0), turns: 0)

    /// 軸から polar だけ離れ、カメラ側へ向かう方向。
    private static func reflection(polar: Double) -> Vec3 {
        let view = Vec3(0, 0, 1)
        let u = normalize(view - restAxis * dot(view, restAxis))
        return restAxis * cos(polar) + u * sin(polar)
    }
    private static func polarAngle(ofFace i: Int) -> Double { acos(restNormals[i].y) }

    private static let halfCrown = reflection(polar: polarAngle(ofFace: 1))
    private static let halfPavilion = reflection(polar: polarAngle(ofFace: 17))

    /// カメラに見える面（回転量 turns のとき）。
    static func visibleFaces(turns: Double) -> [ProjectedFace] {
        let rotation = Rotation(turns: turns)
        let rotated = vertices.map(rotation.apply)
        var out: [ProjectedFace] = []
        out.reserveCapacity(16)
        for (i, face) in faces.enumerated() {
            let nrm = rotation.apply(restNormals[i])
            guard nrm.z > cullEpsilon else { continue }
            let pts = face.indices.map { SIMD2(rotated[$0].x, rotated[$0].y) }
            let c = pts.reduce(SIMD2<Double>.zero, +) / Double(pts.count)
            let spec = max(pow(max(0, dot(nrm, halfCrown)), specularExponent),
                           pow(max(0, dot(nrm, halfPavilion)), specularExponent))
            let diffuse = max(0, dot(nrm, lightKey))
            out.append(ProjectedFace(index: i, part: face.part, tier: face.tier, points: pts, vertexIDs: face.indices,
                                     normal: nrm, diffuse: min(diffuse, 1), specular: min(spec, 1), center: c))
        }
        return out
    }

    // MARK: - 収まる大きさ

    /// 全部の回転角で、頂点が入る範囲（半径 = 1 のときの、x と y の最小・最大）。
    static let unionBounds: (min: SIMD2<Double>, max: SIMD2<Double>) = {
        var lo = SIMD2<Double>(.infinity, .infinity), hi = SIMD2<Double>(-.infinity, -.infinity)
        for k in 0..<72 {
            let rotation = Rotation(turns: Double(k) / 72)
            for v in vertices {
                let r = rotation.apply(v)
                lo = SIMD2(min(lo.x, r.x), min(lo.y, r.y))
                hi = SIMD2(max(hi.x, r.x), max(hi.y, r.y))
            }
        }
        return (lo, hi)
    }()

    /// 範囲の中心（画面の中心に置く）。
    static var unionCenter: SIMD2<Double> { (unionBounds.min + unionBounds.max) / 2 }
    static var unionSize: SIMD2<Double> { unionBounds.max - unionBounds.min }

    /// 半径 1 を何 pt にするか。どの回転角でも、宝石が fit（pt）に収まる。
    static func scale(fitting fit: CGSize) -> Double {
        min(Double(fit.width) / unionSize.x, Double(fit.height) / unionSize.y)
    }

    // MARK: - ベクトル

    private static func dot(_ a: Vec3, _ b: Vec3) -> Double { (a * b).sum() }
    private static func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    private static func normalize(_ v: Vec3) -> Vec3 { v / dot(v, v).squareRoot() }
}

/// 回転の状態機械（純関数）。止まっている → 回る → 静止姿勢まで減速して止まる、を連続に行き来する。
/// 回り始めは滑らかに加速し、止まるときは次の静止姿勢（restTurns + k/8 周。8 回対称）で止まる。角度は跳ばない。
struct GemSpinState: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case idle, spinning, settling }

    /// 静止姿勢からの回転量（周、巻かない。止まったら 0 に戻る）。
    var turns = 0.0
    /// 動き始めからの経過秒（きらめきの粒子用）。
    var elapsed = 0.0
    /// 今の角速度（周/秒）。
    var rate = 0.0
    var phase: Phase = .idle
    /// 減速中: 止まる位置（turns）、始めの距離、減速の係数。
    private var settleTarget = 0.0
    private var settleDistance = 1.0
    private var settleCoefficient = 1.0

    /// 1 コマの長さの上限。画面が止まっていた後などに、角度が大きく進まないように。
    static let maximumStep = 0.25
    /// 加速の上限（周/秒²）。回り始めは 0 から滑らかに上がる。
    static let acceleration = 0.5
    /// 減速の最後の最低速度（周/秒）。これがあるので、有限の時間で静止姿勢に着く。
    static let settleCreepRate = 0.06
    /// 静止姿勢の間隔（8 回対称）。
    static let restSpacing = 1.0 / Double(GemGeometry.sides)
    /// 止まるまでの目安の上限（秒）。
    static let settleSeconds = 1.5

    /// 描くときの回転量。
    var drawTurns: Double { GemGeometry.restTurns + turns }
    var isIdle: Bool { phase == .idle }
    /// 減速中の、残りの割合（1 → 0）。グリントを連続に減らすのに使う。spinning は 1、idle は 0。
    var intensity: Double {
        switch phase {
        case .idle: 0
        case .spinning: 1
        case .settling: min(max((settleTarget - turns) / settleDistance, 0), 1)
        }
    }

    /// wantsSpin: 回っていてよい（止まる閾値以上）。mayStart: 止まっているときに回り始めてよい（開始の閾値以上）。
    /// targetRate: 目標の角速度。
    func advanced(wantsSpin: Bool, mayStart: Bool, targetRate: Double, dt: Double) -> GemSpinState {
        var s = self
        let step = dt.isFinite ? min(max(dt, 0), Self.maximumStep) : 0
        let target = targetRate.isFinite ? max(targetRate, 0) : 0
        if s.phase == .idle {
            guard wantsSpin, mayStart, target > 0 else { return s }
            s.phase = .spinning
        }
        if s.phase == .settling, wantsSpin, mayStart, target > 0 { s.phase = .spinning }   // 戻った: 今の速度から再加速
        switch s.phase {
        case .idle:
            break
        case .spinning:
            if !wantsSpin || target == 0 {
                s.beginSettling()
                s.settle(step)
            } else {
                let delta = target - s.rate
                s.rate += min(max(delta, -Self.acceleration * step), Self.acceleration * step)
                s.turns += s.rate * step
                s.elapsed += step
            }
        case .settling:
            s.settle(step)
        }
        return s
    }

    private mutating func beginSettling() {
        var next = (turns / Self.restSpacing - 1e-9).rounded(.up) * Self.restSpacing
        if next - turns < 1e-3 { next += Self.restSpacing }
        settleTarget = next
        settleDistance = next - turns
        // 速度 = 係数 × 残り + 最低速度。始めの速度が今の速度に合うようにする。
        settleCoefficient = max(rate - Self.settleCreepRate, 0.05) / settleDistance
        phase = .settling
    }

    /// 残りの距離は、指数で縮む（閉じた式なので、コマの長さに依らない）。着いたら静止（turns 0）に戻る。
    private mutating func settle(_ step: Double) {
        let c = Self.settleCreepRate / settleCoefficient
        let remaining = settleTarget - turns
        let next = (remaining + c) * exp(-settleCoefficient * step) - c
        elapsed += step
        if next <= 0 {
            self = GemSpinState()
        } else {
            turns = settleTarget - next
            rate = settleCoefficient * next + Self.settleCreepRate
        }
    }
}
