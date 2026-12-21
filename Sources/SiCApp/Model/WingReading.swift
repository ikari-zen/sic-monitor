import Foundation
import SiCCore

/// メモリプレッシャーの段階（宝石の光り方に使う。メモリだけ）。
enum LoadLevel: Equatable, Sendable {
    case normal, elevated, high
}

/// 常駐ビューの 1 項目に出す内容（純関数で作る）。
struct WingReading: Equatable, Sendable {
    enum Gauge: Equatable, Sendable {
        /// 0.0〜1.0 の割合で描く。
        case value(Double)
        /// 割合はないが、稼働しているかは分かる（ANE の電力が取れず、電源状態だけあるとき）。
        case activity(isActive: Bool)
        /// 取れない（errors に理由がある、または未対応）。控えめに n/a と出す。
        case unavailable
        /// まだ最初のスナップショットが来ていない。
        case waiting
    }

    /// ANE のゲージの満量（W）。M4 の最大値は公表されておらず、実測もしていない（2026-12-21 ユーザー決定）。
    /// 公開情報の目安: M1 の持続は約 5.5 W、ピークは約 4.7〜5.8 W、M2 は上限約 6 W（ane-guide.readthedocs.io）、
    /// asitop は 8 W を固定値にしている。これらを超えて振り切れないよう 8 W とする。実機の Vision 実行時は約 1.6 W。
    static let aneFullScaleWatts = 8.0
    /// 速度のゲージは対数目盛り。この範囲を 0〜1 に写す（1 KB/s〜1 GB/s）。
    static let rateGaugeFloor = 1_000.0
    static let rateGaugeCeiling = 1_000_000_000.0
    var metric: WingMetric
    var gauge: Gauge
    /// 宝石の脇に出す短い数値（例: "42"、"1.6W"、"12M"）。なければ空。
    var valueText: String
    /// メモリプレッシャーの段階（メモリだけ。ほかは nil）。宝石を光らせるのはこちら。
    var level: LoadLevel?
    /// 読み上げ用。
    var accessibilityText: String

    static func make(_ metric: WingMetric, latest: SystemSnapshot?) -> WingReading {
        switch metric {
        case .cpu:
            return usage(metric, latest.map { ($0.cpu?.overall, $0.errors["cpu"]) })
        case .gpu:
            return usage(metric, latest.map { ($0.gpu?.deviceUtilization, $0.errors["gpu"]) })
        case .ane:
            return ane(latest)
        case .memory:
            return memory(latest)
        case .swap:
            return swap(latest)
        case .disk:
            return rate(metric, latest.map { s in (s.disk.map { $0.readBytesPerSec + $0.writeBytesPerSec }, s.errors["disk"]) })
        case .network:
            return rate(metric, latest.map { s in (s.network.map { $0.rxBytesPerSec + $0.txBytesPerSec }, s.errors["network"]) })
        }
    }

    /// ラベルに添える印。メモリプレッシャーが警告なら「!」、危険なら「!!」（宝石の色だけに頼らないため）。
    var pressureMarker: String {
        switch level {
        case .elevated: "!"
        case .high: "!!"
        case .normal, nil: ""
        }
    }

    // MARK: - 種類ごと

    /// 使用率（0〜1）。`reading` が nil ならスナップショットがまだない。
    private static func usage(_ metric: WingMetric, _ reading: (Double?, String?)?) -> WingReading {
        guard let reading else { return waiting(metric) }
        guard let v = reading.0, v.isFinite else { return unavailable(metric, reason: reading.1) }
        let f = clamp01(v)
        let text = MetricFormat.percent(f)
        return WingReading(metric: metric, gauge: .value(f), valueText: String(text.dropLast()),
                           level: nil, accessibilityText: "\(metric.shortLabel) \(text)")
    }

    private static func ane(_ latest: SystemSnapshot?) -> WingReading {
        guard let latest else { return waiting(.ane) }
        let display = ANEDisplay.make(latest)
        if let w = latest.ane?.powerWatts, w.isFinite {
            let f = clamp01(w / aneFullScaleWatts)
            return WingReading(metric: .ane, gauge: .value(f), valueText: MetricFormat.compactWatts(w),
                               level: nil, accessibilityText: "ANE \(MetricFormat.watts(w)) \(display.statusText)")
        }
        switch display.status {
        case .active, .idle:
            return WingReading(metric: .ane, gauge: .activity(isActive: display.status == .active), valueText: "",
                               level: nil, accessibilityText: "ANE \(display.statusText)、電力 n/a")
        case .unknown, .unavailable:
            return unavailable(.ane, reason: display.reason)
        }
    }

    /// メモリ。ゲージと数値は使用率。level はメモリプレッシャー（使用率が高いのは macOS では普通なので、宝石は使用率では光らせない）。
    private static func memory(_ latest: SystemSnapshot?) -> WingReading {
        guard let latest else { return waiting(.memory) }
        guard let m = latest.memory else { return unavailable(.memory, reason: latest.errors["memory"]) }
        let level: LoadLevel? = switch m.pressure {
        case .warning: .elevated
        case .critical: .high
        case .normal, .unknown: nil
        }
        let pressure = switch level {
        case .elevated: "、プレッシャー警告"
        case .high: "、プレッシャー危険"
        case .normal, nil: ""
        }
        let f = m.usedFraction
        return WingReading(metric: .memory, gauge: .value(f), valueText: String(MetricFormat.percent(f).dropLast()),
                           level: level,
                           accessibilityText: "メモリ \(MetricFormat.percent(f))、\(MetricFormat.bytes(m.usedBytes))\(pressure)")
    }

    /// スワップ。ゲージは確保済み領域に対する使用量（領域は動的に増減する）。
    private static func swap(_ latest: SystemSnapshot?) -> WingReading {
        guard let latest else { return waiting(.swap) }
        guard let m = latest.memory, let used = m.swapUsedBytes, let total = m.swapTotalBytes else {
            return unavailable(.swap, reason: latest.errors["memory"])
        }
        let f = total > 0 ? clamp01(Double(used) / Double(total)) : 0
        return WingReading(metric: .swap, gauge: .value(f), valueText: MetricFormat.compactBytes(used),
                           level: nil, accessibilityText: "スワップ \(MetricFormat.bytes(used))")
    }

    /// 速度（bytes/sec）。ゲージは対数目盛り。
    private static func rate(_ metric: WingMetric, _ reading: (Double?, String?)?) -> WingReading {
        guard let reading else { return waiting(metric) }
        guard let v = reading.0, v.isFinite else { return unavailable(metric, reason: reading.1) }
        return WingReading(metric: metric, gauge: .value(logFraction(v)), valueText: MetricFormat.compactRate(v),
                           level: nil, accessibilityText: "\(metric.shortLabel) \(MetricFormat.rate(v))")
    }

    private static func waiting(_ metric: WingMetric) -> WingReading {
        WingReading(metric: metric, gauge: .waiting, valueText: "", level: nil,
                    accessibilityText: "\(metric.shortLabel) 取得中")
    }

    private static func unavailable(_ metric: WingMetric, reason: String?) -> WingReading {
        WingReading(metric: metric, gauge: .unavailable, valueText: "n/a", level: nil,
                    accessibilityText: "\(metric.shortLabel) n/a" + (reason.map { "（\($0)）" } ?? ""))
    }

    // MARK: - 計算

    /// 1 KB/s → 0、1 GB/s → 1 の対数目盛り。範囲外は丸める。
    static func logFraction(_ bytesPerSec: Double) -> Double {
        guard bytesPerSec.isFinite, bytesPerSec > rateGaugeFloor else { return 0 }
        return clamp01(log10(bytesPerSec / rateGaugeFloor) / log10(rateGaugeCeiling / rateGaugeFloor))
    }

    private static func clamp01(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
}
