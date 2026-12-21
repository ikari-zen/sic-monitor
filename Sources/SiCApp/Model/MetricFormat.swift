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
