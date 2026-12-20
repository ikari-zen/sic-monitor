import Foundation
import SiCCore

/// SystemSnapshot をターミナル用の文字列にする。
enum Renderer {
    private static let barWidth = 20

    static func bar(_ ratio: Double) -> String {
        let r = min(max(ratio, 0), 1)
        let filled = Int((r * Double(barWidth)).rounded())
        return String(repeating: "█", count: filled) + String(repeating: "░", count: barWidth - filled)
    }

    static func percent(_ ratio: Double) -> String { String(format: "%5.1f%%", ratio * 100) }

    static func bytes(_ n: Int64) -> String {
        let gb = Double(n) / 1_000_000_000
        return gb >= 100 ? String(format: "%.0f GB", gb) : String(format: "%.1f GB", gb)
    }

    /// bytes/sec を KB/s か MB/s（10 進）で。
    static func rate(_ bytesPerSec: Double) -> String {
        bytesPerSec >= 1_000_000
            ? String(format: "%7.2f MB/s", bytesPerSec / 1_000_000)
            : String(format: "%7.1f KB/s", bytesPerSec / 1_000)
    }

    static func render(_ s: SystemSnapshot) -> [String] {
        var lines = ["SiC Monitor", ""]
        if let c = s.cpu {
            lines.append("CPU  \(bar(c.overall)) \(percent(c.overall))")
            var detail: [String] = []
            if let e = c.efficiency { detail.append("E \(percent(e))") }
            if let p = c.performance { detail.append("P \(percent(p))") }
            if !detail.isEmpty { lines.append("     " + detail.joined(separator: "   ")) }
        } else { lines.append("CPU  n/a (\(s.errors["cpu"] ?? "unknown"))") }

        if let g = s.gpu {
            lines.append("GPU  \(bar(g.deviceUtilization)) \(percent(g.deviceUtilization))")
        } else { lines.append("GPU  n/a (\(s.errors["gpu"] ?? "unknown"))") }

        if let m = s.memory {
            lines.append("Mem  \(bar(m.usedFraction)) \(percent(m.usedFraction))  \(bytes(m.usedBytes)) / \(bytes(m.totalBytes))")
            lines.append("     App \(bytes(m.appBytes))  Wired \(bytes(m.wiredBytes))  圧縮 \(bytes(m.compressedBytes))  圧力 \(m.pressure.rawValue)")
            if let used = m.swapUsedBytes, let total = m.swapTotalBytes {
                lines.append("Swap \(bytes(used)) / \(bytes(total))")
            }
        } else { lines.append("Mem  n/a (\(s.errors["memory"] ?? "unknown"))") }

        if let a = s.ane {
            let power = a.powerWatts.map { String(format: "%.2f W", $0) } ?? "- W"
            let reason = a.unavailableReason.map { "  [\($0)]" } ?? ""
            lines.append("ANE  \(a.activity.rawValue)  \(power)  (\(a.source.rawValue))\(reason)")
        } else { lines.append("ANE  n/a (\(s.errors["ane"] ?? "unknown"))") }

        if let d = s.disk {
            lines.append("Disk 空き \(bytes(d.availableBytes)) / \(bytes(d.totalBytes))" + (d.isAccessing ? "  ● access" : ""))
            lines.append("     R \(rate(d.readBytesPerSec))   W \(rate(d.writeBytesPerSec))")
        } else { lines.append("Disk n/a (\(s.errors["disk"] ?? "unknown"))") }

        if let n = s.network {
            lines.append("Net  ↓ \(rate(n.rxBytesPerSec))   ↑ \(rate(n.txBytesPerSec))")
        } else { lines.append("Net  n/a (\(s.errors["network"] ?? "unknown"))") }
        lines += ["", "Ctrl-C で終了"]
        return lines
    }
}
