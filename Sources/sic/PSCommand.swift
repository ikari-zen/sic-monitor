import Foundation
import SiCCore

/// `sic ps`: プロセス別の使用量を、上位 N 件で 1 回出す。基準を取ってから 1 秒測る。
enum PSCommand {
    private static let measureInterval: Duration = .seconds(1)
    /// nettop は毎秒のブロックを出すので、差分に必要な 2 ブロックが届くまで待つ。
    private static let networkWait: Duration = .seconds(4)

    static func run(kind: PSKind, json: Bool) async -> Int32 {
        do {
            switch kind {
            case .cpu: return try emit(await cpu(), json: json, render: render)
            case .gpu: return try emit(await gpu(), json: json, render: renderGPU)
            case .network: return try emit(await network(), json: json, render: renderNetwork)
            case .ane: return try emit(await ane(), json: json, render: renderANE)
            }
        } catch {
            writeStderr("sic: 取得できません: \(error)")
            return 1
        }
    }

    private static func emit<T: Encodable>(_ value: T, json: Bool, render: (T) -> [String]) throws -> Int32 {
        if json {
            print(String(decoding: try SnapshotJSON.makeEncoder().encode(value), as: UTF8.self))
        } else {
            for line in render(value) { print(line) }
        }
        return 0
    }

    private static func cpu() async -> ProcessSnapshot {
        let collector = ProcessCollector()
        _ = await collector.sample()
        try? await Task.sleep(for: measureInterval)
        var snapshot = await collector.sample()
        snapshot.processes = ProcessRanking.top(snapshot.processes, using: ProcessRanking.cpuDescending)
        return snapshot
    }

    private static func gpu() async throws -> GPUProcessSnapshot {
        let collector = GPUProcessCollector()
        _ = try await collector.sample()
        try? await Task.sleep(for: measureInterval)
        var snapshot = try await collector.sample()
        snapshot.processes = ProcessRanking.top(snapshot.processes, using: ProcessRanking.gpuDescending)
        return snapshot
    }

    private static func network() async throws -> NetworkProcessSnapshot {
        let collector = NetworkProcessCollector()
        try await collector.start()
        defer { collector.terminateNow() }
        try? await Task.sleep(for: networkWait)
        var snapshot = try await collector.sample()
        await collector.stop()
        snapshot.processes = ProcessRanking.top(snapshot.processes, using: ProcessRanking.networkDescending)
        return snapshot
    }

    private static func ane() async throws -> ANEProcessSnapshot {
        var snapshot = await ANEProcessCollector().sample()
        snapshot.processes = ProcessRanking.top(snapshot.processes, using: ProcessRanking.aneDescending)
        return snapshot
    }

    static func render(_ s: ProcessSnapshot) -> [String] {
        var lines = ["     PID    CPU%        MEM         READ        WRITE   ENERGY  NAME"]
        for p in s.processes {
            let cols = [
                String(format: "%8d", p.pid),
                String(format: "%7.1f", p.cpuPercent),
                pad(megabytes(p.footprintBytes), 10),
                pad(Renderer.rate(p.diskReadBytesPerSec), 12),
                pad(Renderer.rate(p.diskWriteBytesPerSec), 12),
                pad(String(format: "%.2f W", p.energyWatts), 8),
            ]
            lines.append(cols.joined(separator: " ") + "  " + p.name.sanitizedForTerminal)
        }
        lines.append("読めないプロセス \(s.unreadableCount) 件")
        return lines
    }

    static func renderGPU(_ s: GPUProcessSnapshot) -> [String] {
        ["     PID    GPU%  NAME"] + s.processes.map { String(format: "%8d %7.1f  ", $0.pid, $0.gpuPercent) + $0.name.sanitizedForTerminal }
    }

    static func renderNetwork(_ s: NetworkProcessSnapshot) -> [String] {
        ["     PID           IN          OUT  NAME"] + s.processes.map {
            String(format: "%8d", $0.pid) + " " + pad(Renderer.rate($0.rxBytesPerSec), 12) + " " + pad(Renderer.rate($0.txBytesPerSec), 12) + "  " + $0.name.sanitizedForTerminal
        }
    }

    static func renderANE(_ s: ANEProcessSnapshot) -> [String] {
        // 使用率ではない。ANE 用のメモリ量と、ANE を開いているか。
        var lines = ["ANE の使用率ではありません。ANE 用のメモリ量と、ANE を開いているプロセスです。",
                     "     PID  ANE-MEM  OPEN  NAME"]
        for p in s.processes {
            let mem = p.neuralFootprintBytes.map { megabytes($0) } ?? "—"
            lines.append(String(format: "%8d", p.pid) + " " + pad(mem, 8) + "  " + (p.hasClientOpen.map { $0 ? "yes" : "-" } ?? "?") + "   " + p.name.sanitizedForTerminal)
        }
        lines.append("読めないプロセス \(s.unreadableCount) 件")
        return lines
    }

    /// プロセスのメモリは MB 単位（Renderer.bytes は GB で、小さいプロセスが 0.0 GB になる）。
    private static func megabytes(_ n: UInt64) -> String {
        String(format: "%.0f MB", Double(n) / 1_000_000)
    }

    private static func pad(_ s: String, _ width: Int) -> String {
        String(repeating: " ", count: max(width - s.count, 0)) + s
    }
}
