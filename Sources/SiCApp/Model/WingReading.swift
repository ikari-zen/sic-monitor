import Foundation
import SiCCore

/// 負荷の段階（ゲージの色に使う）。CPU・GPU・ANE だけに使い、速度（Disk・Network）には使わない
/// （速度は多くても「負荷が高い」とは限らないため）。
enum LoadLevel: Equatable, Sendable {
    case normal, elevated, high

    /// この割合以上で elevated。
    static let elevatedThreshold = 0.6
    /// この割合以上で high。
    static let highThreshold = 0.85

    static func make(_ fraction: Double) -> LoadLevel {
        guard fraction.isFinite else { return .normal }
        if fraction >= highThreshold { return .high }
        if fraction >= elevatedThreshold { return .elevated }
        return .normal
    }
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

    /// 波形に使う直近の点の数（1 秒間隔なので秒数）。
    static let trendLength = 30
    /// ANE のゲージの満量（W）。M4 の最大値は公表されておらず、実測もしていない（2026-12-21 ユーザー決定）。
    /// 公開情報の目安: M1 の持続は約 5.5 W、ピークは約 4.7〜5.8 W、M2 は上限約 6 W（ane-guide.readthedocs.io）、
    /// asitop は 8 W を固定値にしている。これらを超えて振り切れないよう 8 W とする。実機の Vision 実行時は約 1.6 W。
    static let aneFullScaleWatts = 8.0
    /// 速度のゲージは対数目盛り。この範囲を 0〜1 に写す（1 KB/s〜1 GB/s）。
    static let rateGaugeFloor = 1_000.0
    static let rateGaugeCeiling = 1_000_000_000.0
    /// 速度の波形の縦の上限の最小値。ほぼ 0 のとき、ノイズで波形が振り切れないように。
    static let rateTrendMinimumScale = 100_000.0
    /// スワップの波形の縦の上限の最小値（100 MB）。
    static let swapTrendMinimumScale = 100_000_000.0

    var metric: WingMetric
    var gauge: Gauge
    /// リングの中に出す短い数値（例: "42"、"1.6W"、"12M"）。なければ空。
    var valueText: String
    /// 古い順、0.0〜1.0。nil は取れなかった点（線を切る）。
    var trend: [Double?]
    /// ゲージの色の段階。nil なら項目の色のまま（速度など）。
    var level: LoadLevel?
    /// 読み上げ用。
    var accessibilityText: String

    static func make(_ metric: WingMetric, latest: SystemSnapshot?, samples: [HistorySample]) -> WingReading {
        let recent = Array(samples.suffix(trendLength))
        switch metric {
        case .cpu:
            return usage(metric, latest.map { ($0.cpu?.overall, $0.errors["cpu"]) }, trend: recent.map(\.cpu))
        case .gpu:
            return usage(metric, latest.map { ($0.gpu?.deviceUtilization, $0.errors["gpu"]) }, trend: recent.map(\.gpu))
        case .ane:
            return ane(latest, trend: recent.map(\.aneWatts))
        case .memory:
            return memory(latest, trend: recent.map(\.memoryUsed))
        case .swap:
            return swap(latest, samples: recent)
        case .disk:
            return rate(metric, latest.map { s in (s.disk.map { $0.readBytesPerSec + $0.writeBytesPerSec }, s.errors["disk"]) },
                        trend: recent.map { sum($0.diskReadBytesPerSec, $0.diskWriteBytesPerSec) })
        case .network:
            return rate(metric, latest.map { s in (s.network.map { $0.rxBytesPerSec + $0.txBytesPerSec }, s.errors["network"]) },
                        trend: recent.map { sum($0.netRxBytesPerSec, $0.netTxBytesPerSec) })
        }
    }

    // MARK: - 種類ごと

    /// 使用率（0〜1）。`reading` が nil ならスナップショットがまだない。
    private static func usage(_ metric: WingMetric, _ reading: (Double?, String?)?, trend: [Double?]) -> WingReading {
        let normalizedTrend = trend.map { $0.map(clamp01) }
        guard let reading else { return waiting(metric) }
        guard let v = reading.0, v.isFinite else { return unavailable(metric, reason: reading.1, trend: normalizedTrend) }
        let f = clamp01(v)
        let text = MetricFormat.percent(f)
        return WingReading(metric: metric, gauge: .value(f), valueText: String(text.dropLast()), trend: normalizedTrend,
                           level: LoadLevel.make(f), accessibilityText: "\(metric.shortLabel) \(text)")
    }

    private static func ane(_ latest: SystemSnapshot?, trend: [Double?]) -> WingReading {
        let normalizedTrend = trend.map { $0.map { clamp01($0 / aneFullScaleWatts) } }
        guard let latest else { return waiting(.ane) }
        let display = ANEDisplay.make(latest)
        if let w = latest.ane?.powerWatts, w.isFinite {
            let f = clamp01(w / aneFullScaleWatts)
            return WingReading(metric: .ane, gauge: .value(f), valueText: MetricFormat.compactWatts(w),
                               trend: normalizedTrend, level: LoadLevel.make(f),
                               accessibilityText: "ANE \(MetricFormat.watts(w)) \(display.statusText)")
        }
        switch display.status {
        case .active, .idle:
            return WingReading(metric: .ane, gauge: .activity(isActive: display.status == .active), valueText: "",
                               trend: normalizedTrend, level: nil,
                               accessibilityText: "ANE \(display.statusText)、電力 n/a")
        case .unknown, .unavailable:
            return unavailable(.ane, reason: display.reason, trend: normalizedTrend)
        }
    }

    /// メモリ。ゲージは使用率。色はメモリプレッシャー（使用率が高いのは macOS では普通なので、使用率では変えない）。
    private static func memory(_ latest: SystemSnapshot?, trend: [Double?]) -> WingReading {
        let normalizedTrend = trend.map { $0.map(clamp01) }
        guard let latest else { return waiting(.memory) }
        guard let m = latest.memory else { return unavailable(.memory, reason: latest.errors["memory"], trend: normalizedTrend) }
        let level: LoadLevel? = switch m.pressure {
        case .warning: .elevated
        case .critical: .high
        case .normal, .unknown: nil
        }
        let f = m.usedFraction
        return WingReading(metric: .memory, gauge: .value(f), valueText: String(MetricFormat.percent(f).dropLast()),
                           trend: normalizedTrend, level: level,
                           accessibilityText: "メモリ \(MetricFormat.percent(f))、\(MetricFormat.bytes(m.usedBytes))")
    }

    /// スワップ。ゲージは確保済み領域に対する使用量（領域は動的に増減する）。波形は直近の最大に合わせる。
    private static func swap(_ latest: SystemSnapshot?, samples: [HistorySample]) -> WingReading {
        let raw = samples.map(\.swapUsedBytes)
        let peak = raw.compactMap { $0 }.filter(\.isFinite).max() ?? 0
        let scale = max(peak, swapTrendMinimumScale)
        let normalizedTrend = raw.map { $0.map { clamp01($0 / scale) } }
        guard let latest else { return waiting(.swap) }
        guard let m = latest.memory, let used = m.swapUsedBytes, let total = m.swapTotalBytes else {
            return unavailable(.swap, reason: latest.errors["memory"], trend: normalizedTrend)
        }
        let f = total > 0 ? clamp01(Double(used) / Double(total)) : 0
        return WingReading(metric: .swap, gauge: .value(f), valueText: MetricFormat.compactBytes(used),
                           trend: normalizedTrend, level: nil,
                           accessibilityText: "スワップ \(MetricFormat.bytes(used))")
    }

    /// 速度（bytes/sec）。ゲージは対数目盛り、波形は直近の最大に合わせる。
    private static func rate(_ metric: WingMetric, _ reading: (Double?, String?)?, trend: [Double?]) -> WingReading {
        let peak = trend.compactMap { $0 }.filter(\.isFinite).max() ?? 0
        let scale = max(peak, rateTrendMinimumScale)
        let normalizedTrend = trend.map { $0.map { clamp01($0 / scale) } }
        guard let reading else { return waiting(metric) }
        guard let v = reading.0, v.isFinite else { return unavailable(metric, reason: reading.1, trend: normalizedTrend) }
        return WingReading(metric: metric, gauge: .value(logFraction(v)), valueText: MetricFormat.compactRate(v),
                           trend: normalizedTrend, level: nil,
                           accessibilityText: "\(metric.shortLabel) \(MetricFormat.rate(v))")
    }

    private static func waiting(_ metric: WingMetric) -> WingReading {
        WingReading(metric: metric, gauge: .waiting, valueText: "", trend: [], level: nil,
                    accessibilityText: "\(metric.shortLabel) 取得中")
    }

    private static func unavailable(_ metric: WingMetric, reason: String?, trend: [Double?]) -> WingReading {
        WingReading(metric: metric, gauge: .unavailable, valueText: "n/a", trend: trend, level: nil,
                    accessibilityText: "\(metric.shortLabel) n/a" + (reason.map { "（\($0)）" } ?? ""))
    }

    // MARK: - 計算

    /// 1 KB/s → 0、1 GB/s → 1 の対数目盛り。範囲外は丸める。
    static func logFraction(_ bytesPerSec: Double) -> Double {
        guard bytesPerSec.isFinite, bytesPerSec > rateGaugeFloor else { return 0 }
        return clamp01(log10(bytesPerSec / rateGaugeFloor) / log10(rateGaugeCeiling / rateGaugeFloor))
    }

    private static func clamp01(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }

    /// 両方あるときだけ合計（片方が欠けた点は欠けとして扱う）。
    private static func sum(_ a: Double?, _ b: Double?) -> Double? {
        guard let a, let b else { return nil }
        return a + b
    }
}
