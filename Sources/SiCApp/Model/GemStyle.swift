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
    /// 瞬きの速さ（周期/秒）。0 なら静止（タイマーを持たない）。
    var twinkleHz: Double

    var isAnimated: Bool { twinkleHz > 0 }

    /// この割合以上で、瞬きとファイアの回転を始める。未満は完全に静止。
    static let animationThreshold = 0.3
    /// グリントが 1・2・3・4 個になる割合の下限。
    static let glintThresholds = [0.3, 0.5, 0.7, 0.9]
    static let minimumBrightness = 0.4
    static let waitingBrightness = 0.2
    static let unavailableBrightness = 0.3
    /// 瞬きの速さ（周期/秒）: 閾値で minimumTwinkleHz、1.0 で maximumTwinkleHz。
    static let minimumTwinkleHz = 0.8
    static let maximumTwinkleHz = 2.6

    /// fraction は 0〜1（範囲外・NaN は丸める。nil は 0 とみなす）。state が live 以外のときは fraction を見ない。
    static func make(fraction: Double?, state: State = .live) -> GemStyle {
        switch state {
        case .waiting:
            return GemStyle(brightness: waitingBrightness, fire: 0, glintCount: 0, twinkleHz: 0)
        case .unavailable:
            return GemStyle(brightness: unavailableBrightness, fire: 0, glintCount: 0, twinkleHz: 0)
        case .live:
            break
        }
        let f = clamp01(fraction ?? 0)
        let glints = glintThresholds.filter { f >= $0 }.count
        let hz = f >= animationThreshold
            ? minimumTwinkleHz + (maximumTwinkleHz - minimumTwinkleHz) * (f - animationThreshold) / (1 - animationThreshold)
            : 0
        return GemStyle(brightness: minimumBrightness + (1 - minimumBrightness) * pow(f, 0.9),
                        fire: pow(f, 1.1), glintCount: glints, twinkleHz: hz)
    }

    /// 常駐ビューのゲージから。稼働だけ分かる（電力は取れない）ときは、稼働なら中程度、待機なら 0。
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

    private static func clamp01(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
}
