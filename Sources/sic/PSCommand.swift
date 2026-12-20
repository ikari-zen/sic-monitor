import Foundation
import SiCCore

/// `sic ps`: プロセス別の使用量を、CPU 降順の上位 N 件で 1 回出す。基準を取ってから 1 秒測る。
enum PSCommand {
    private static let measureInterval: Duration = .seconds(1)

    static func run(json: Bool) async -> Int32 {
        let collector = ProcessCollector()
        _ = await collector.sample()
        try? await Task.sleep(for: measureInterval)
        var snapshot = await collector.sample()
        snapshot.processes = ProcessRanking.top(snapshot.processes, using: ProcessRanking.cpuDescending)
        if json {
            do {
                print(String(decoding: try SnapshotJSON.makeEncoder().encode(snapshot), as: UTF8.self))
            } catch {
                writeStderr("sic: JSON の出力に失敗: \(error)")
                return 1
            }
        } else {
            for line in render(snapshot) { print(line) }
        }
        return 0
    }

    static func render(_ s: ProcessSnapshot) -> [String] {
        var lines = ["     PID    CPU%        MEM         READ        WRITE   ENERGY  NAME"]
        for p in s.processes {
            let cols = [
                String(format: "%8d", p.pid),
                String(format: "%7.1f", p.cpuPercent),
                pad(Renderer.bytes(Int64(clamping: p.footprintBytes)), 10),
                pad(Renderer.rate(p.diskReadBytesPerSec), 12),
                pad(Renderer.rate(p.diskWriteBytesPerSec), 12),
                pad(String(format: "%.2f W", p.energyWatts), 8),
            ]
            lines.append(cols.joined(separator: " ") + "  " + p.name)
        }
        lines.append("読めないプロセス \(s.unreadableCount) 件")
        return lines
    }

    private static func pad(_ s: String, _ width: Int) -> String {
        String(repeating: " ", count: max(width - s.count, 0)) + s
    }
}
