import Foundation

/// 表示用の文字列（純関数）。単位は 10 進（KB = 1000 bytes）。CLI の Renderer と揃える。
enum MetricFormat {
    private static let kilo = 1_000.0
    private static let mega = 1_000_000.0
    private static let giga = 1_000_000_000.0
    /// これ以上の GB は小数を出さない。
    private static let wholeGigabytesThreshold = 100.0

    /// 0.0〜1.0 を "12%" に。範囲外は丸める。NaN は "--%"。
    static func percent(_ ratio: Double) -> String {
        guard ratio.isFinite else { return "--%" }
        let r = min(max(ratio, 0), 1)
        return "\(Int((r * 100).rounded()))%"
    }

    static func watts(_ w: Double) -> String {
        guard w.isFinite else { return "-- W" }
        return w < 1 ? String(format: "%.0f mW", max(w, 0) * kilo) : String(format: "%.2f W", w)
    }

    /// bytes/sec を B/s・KB/s・MB/s・GB/s に。
    static func rate(_ bytesPerSec: Double) -> String {
        guard bytesPerSec.isFinite else { return "-- B/s" }
        let v = max(bytesPerSec, 0)
        switch v {
        case giga...: return String(format: "%.2f GB/s", v / giga)
        case mega...: return String(format: "%.1f MB/s", v / mega)
        case kilo...: return String(format: "%.0f KB/s", v / kilo)
        default: return String(format: "%.0f B/s", v)
        }
    }

    /// 狭い場所（ノッチ脇のリングの中）用の速度。単位の "B/s" を省き、4 文字以内（例: "0"、"850"、"12K"、"4.6M"、"1.2G"）。
    static func compactRate(_ bytesPerSec: Double) -> String {
        guard bytesPerSec.isFinite else { return "--" }
        let v = max(bytesPerSec, 0)
        switch v {
        case giga...: return compact(v / giga, suffix: "G")
        case mega...: return compact(v / mega, suffix: "M")
        case kilo...: return compact(v / kilo, suffix: "K")
        default: return String(format: "%.0f", v)
        }
    }

    /// 狭い場所用の電力（例: "0W"、"0.3W"、"1.6W"、"12W"）。
    static func compactWatts(_ w: Double) -> String {
        guard w.isFinite else { return "--" }
        let v = max(w, 0)
        if v < 0.05 { return "0W" }
        return compact(v, suffix: "W")
    }

    /// 10 未満は小数 1 桁、それ以上は整数。丸めで 10 になるときは整数にする（"10.0M" にしない）。
    private static func compact(_ v: Double, suffix: String) -> String {
        let oneDecimal = (v * 10).rounded() / 10
        return oneDecimal < 10 ? String(format: "%.1f%@", oneDecimal, suffix) : String(format: "%.0f%@", v, suffix)
    }

    /// 狭い場所用の容量（例: "0"、"850M"、"3.5G"、"12G"）。
    static func compactBytes(_ n: Int64) -> String {
        let v = Double(max(n, 0))
        switch v {
        case giga...: return compact(v / giga, suffix: "G")
        case mega...: return compact(v / mega, suffix: "M")
        case kilo...: return compact(v / kilo, suffix: "K")
        default: return "0"
        }
    }

    /// プロセスのメモリ用（MB 単位まで細かく）。例: "850 MB"、"1.2 GB"、"320 KB"。
    static func processBytes(_ n: UInt64) -> String {
        let v = Double(n)
        switch v {
        case giga...: return String(format: "%.1f GB", v / giga)
        case mega...: return String(format: "%.0f MB", v / mega)
        case kilo...: return String(format: "%.0f KB", v / kilo)
        default: return String(format: "%.0f B", v)
        }
    }

    /// プロセスの CPU 使用率（% 、1 コア 100）。例: "12.3%"。
    static func processCPU(_ percent: Double) -> String {
        guard percent.isFinite else { return "--%" }
        return String(format: "%.1f%%", max(percent, 0))
    }

    static func bytes(_ n: Int64) -> String {
        let gb = Double(max(n, 0)) / giga
        return gb >= wholeGigabytesThreshold ? String(format: "%.0f GB", gb) : String(format: "%.1f GB", gb)
    }
}
