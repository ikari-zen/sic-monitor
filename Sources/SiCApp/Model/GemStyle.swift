import Foundation

/// 宝石の見た目（純関数）。割合 → 輝度・ファイアの量・グリントの数・瞬きの速さの対応は、ここだけに置く。
struct GemStyle: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// 値がある（割合は fraction）。
        case live
        /// まだ最初のスナップショットが来ていない。薄い宝石。
        case waiting
        /// 取れない。くすんだ宝石（色の付かない、動かない）。
        case unavailable
    }

    /// 明るさ（0〜1）。低いほど暗くくすむ。
    var brightness: Double
    /// 虹色のファイアの濃さ（0〜1）。0 は氷白〜灰青だけ。
    var fire: Double
    /// きらめき（4 方向の星）の数（0〜4）。
    var glintCount: Int
    /// 赤み（0〜1）。0 は虹色のまま。メモリプレッシャーのときだけ: 0.5 は琥珀（警告）、1 は赤（危険）。
    var warmth: Double = 0
    /// 回転の速さ（周/秒）。0 なら静止（タイマーを持たない）。
    var spinRate: Double
    /// 粒子の瞬きの速さ（周期/秒）。動くときは固定値。
    var twinkleHz: Double
    /// 線の色の鮮やかさ（0〜1）。くすんだ・薄い宝石では下げ、負荷が高いほど鮮やかにする。
    var lineSaturation: Double = 1

    /// この宝石の割合（0〜1。回り始める・止まる判定に使う）。値のない状態は 0。
    var loadFraction: Double = 0

    /// 回っていてよい（止まる閾値以上）。回り始めるかは `startsSpin`。
    var isAnimated: Bool { spinRate > 0 }
    /// 止まっている宝石が回り始める（履歴: 始めるのは 0.30 以上、止めるのは 0.25 未満）。
    var startsSpin: Bool { isAnimated && loadFraction >= Self.animationThreshold }

    /// この割合以上で、回り始める。
    static let animationThreshold = 0.3
    /// この割合未満で、止まる（0.25〜0.30 は、回っていれば回り続け、止まっていれば止まったまま）。
    static let stopThreshold = 0.25
    /// グリントが 1・2・3・4 個になる割合の下限（回っている間は常に 1 個以上）。
    static let glintThresholds = [0.25, 0.5, 0.7, 0.9]
    static let minimumBrightness = 0.4
    /// 線の鮮やかさ: 負荷 0 で minimumLineSaturation、1.0 で 1。取得中・取れないときはさらに落とす。
    static let minimumLineSaturation = 0.55
    static let waitingLineSaturation = 0.25
    static let unavailableLineSaturation = 0.15
    static let waitingBrightness = 0.2
    static let unavailableBrightness = 0.3
    /// 回転の速さ: 閾値で 8 秒に 1 周、1.0 で 3.5 秒に 1 周（割合に比例して滑らかに増える）。
    /// 最高速でも 10fps で 1 コマ約 10° に収める（閃きの幅より小さい）。
    static let slowestSpinRate = 1.0 / 8
    static let fastestSpinRate = 1.0 / 3.5
    /// 止まる閾値未満は 0。
    static func spinRate(forFraction f: Double) -> Double {
        guard f >= stopThreshold else { return 0 }
        let t = min(max((f - animationThreshold) / (1 - animationThreshold), 0), 1)
        return slowestSpinRate + (fastestSpinRate - slowestSpinRate) * t
    }
    /// 動くときの瞬きの速さ（周期/秒）。割合に依らず固定。強さと数だけが割合で変わる。
    static let animatedTwinkleHz = 1.6

    /// fraction は 0〜1（範囲外・NaN は丸める。nil は 0 とみなす）。state が live 以外のときは fraction を見ない。
    static func make(fraction: Double?, state: State = .live) -> GemStyle {
        switch state {
        case .waiting:
            return GemStyle(brightness: waitingBrightness, fire: 0, glintCount: 0, spinRate: 0, twinkleHz: 0, lineSaturation: waitingLineSaturation)
        case .unavailable:
            return GemStyle(brightness: unavailableBrightness, fire: 0, glintCount: 0, spinRate: 0, twinkleHz: 0, lineSaturation: unavailableLineSaturation)
        case .live:
            break
        }
        let f = clamp01(fraction ?? 0)
        let glints = glintThresholds.filter { f >= $0 }.count
        let animated = f >= stopThreshold
        return GemStyle(brightness: minimumBrightness + (1 - minimumBrightness) * pow(f, 0.9),
                        fire: pow(f, 1.1), glintCount: glints, spinRate: animated ? spinRate(forFraction: f) : 0,
                        twinkleHz: animated ? animatedTwinkleHz : 0,
                        lineSaturation: minimumLineSaturation + (1 - minimumLineSaturation) * f, loadFraction: f)
    }

    /// メモリ用の入口。宝石はプレッシャーで光らせ、使用率では光らせない（普段は静止）。
    /// 警告は中程度（グリント 2、琥珀）、危険は強く（グリント 4、赤）。
    static func memory(level: LoadLevel?) -> GemStyle {
        switch level {
        case .elevated:
            var s = make(fraction: warningFraction)
            s.warmth = warningWarmth
            s.fire = warningFire   // 色（琥珀）が見えるよう、ファイアを濃くする
            return s
        case .high:
            var s = make(fraction: criticalFraction)
            s.warmth = 1
            s.fire = 1
            return s
        case .normal, nil:
            return make(fraction: 0)
        }
    }

    static let warningFraction = 0.5
    static let criticalFraction = 0.95
    static let warningWarmth = 0.5
    static let warningFire = 0.8

    /// ANE の宝石だけの感度。平方根の曲線で割合を写す（8W 満量で実測 1.6W は 0.2 → 約 0.45）。
    /// 数値・ゲージ・詳細パネルには使わない。
    static func aneSensitivity(_ fraction: Double) -> Double {
        fraction.isFinite ? min(max(fraction, 0), 1).squareRoot() : 0
    }

    /// 常駐ビューの 1 項目から。項目ごとの光らせ方（メモリはプレッシャー、ANE は高感度、ほかはゲージの割合）。
    static func make(reading: WingReading) -> GemStyle {
        switch (reading.metric, reading.gauge) {
        case (.memory, .value): memory(level: reading.level)
        case (.ane, .value(let f)): make(fraction: aneSensitivity(f))
        default: make(gauge: reading.gauge)
        }
    }

    /// ゲージから。稼働だけ分かる（電力は取れない）ときは、稼働なら中程度、待機なら 0。
    static func make(gauge: WingReading.Gauge) -> GemStyle {
        switch gauge {
        case .value(let f): make(fraction: f)
        case .activity(let isActive): make(fraction: isActive ? activeFraction : 0)
        case .unavailable: make(fraction: nil, state: .unavailable)
        case .waiting: make(fraction: nil, state: .waiting)
        }
    }

    /// 電力が取れず稼働だけ分かるときの割合。
    static let activeFraction = 0.5

    /// 線の色（純関数）。リソースの色を基に、鮮やかさで彩度を落とす。メモリのプレッシャー（赤み）のときは琥珀・赤を優先する。
    static func lineColor(for metric: WingMetric, style: GemStyle) -> GemRGB {
        let base = GemRGB(Palette.gemLine(for: metric))
        if style.warmth > 0 { return GemPainter.warmed(base, warmth: style.warmth, strength: 1) }
        return base.desaturated(style.lineSaturation)
    }

    private static func clamp01(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
}
