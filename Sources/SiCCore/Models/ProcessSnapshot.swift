import Foundation

/// 1 プロセスの使用量。差分の項目（CPU・ディスク・エネルギー）は、初回の sample() では 0（基準のみ）。
public struct ProcessUsage: Codable, Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    /// CPU 使用率（%）。1 コアを使い切って 100。マルチスレッドなら 100 を超える。
    public var cpuPercent: Double
    /// ri_phys_footprint（Activity Monitor の「メモリ」と同じ種類の値）。bytes。
    public var footprintBytes: UInt64
    public var diskReadBytesPerSec: Double
    public var diskWriteBytesPerSec: Double
    /// ri_energy_nj の差分から求めた平均電力（W）。
    public var energyWatts: Double
    /// ri_neural_footprint: ANE 用の（neural タグ付きの）メモリ量。使用率ではない。モデルを読み込んだままなら ANE が待機でも残る。
    public var neuralFootprintBytes: UInt64

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, cpuPercent: Double, footprintBytes: UInt64,
                diskReadBytesPerSec: Double, diskWriteBytesPerSec: Double, energyWatts: Double,
                neuralFootprintBytes: UInt64 = 0) {
        self.pid = pid; self.name = name; self.cpuPercent = cpuPercent; self.footprintBytes = footprintBytes
        self.diskReadBytesPerSec = diskReadBytesPerSec; self.diskWriteBytesPerSec = diskWriteBytesPerSec
        self.energyWatts = energyWatts
        self.neuralFootprintBytes = neuralFootprintBytes
    }
}

/// プロセス別の使用量。`SystemSnapshot` とは別の契約（プロセスタブが見えている間だけ取る）。
public struct ProcessSnapshot: Codable, Sendable, Equatable {
    public var timestamp: Date
    /// 読めたプロセスすべて（上位の選択は `ProcessRanking`）。
    public var processes: [ProcessUsage]
    /// 読めなかったプロセスの数（他ユーザー・root など。proc_pid_rusage が失敗したもの）。
    public var unreadableCount: Int
    /// true なら基準だけの初回で、差分の項目はすべて 0。
    public var isBaseline: Bool

    public init(timestamp: Date, processes: [ProcessUsage], unreadableCount: Int, isBaseline: Bool) {
        self.timestamp = timestamp; self.processes = processes
        self.unreadableCount = unreadableCount; self.isBaseline = isBaseline
    }
}

/// 並べ替えと上位 N 件の選択（純関数）。
/// 並べ替えの同順位を PID で安定させるための、PID を持つ行。
public protocol PIDIdentified: Sendable { var pid: Int32 { get } }
extension ProcessUsage: PIDIdentified {}

public enum ProcessRanking {
    /// 表示する既定の件数。
    public static let defaultLimit = 30

    /// 比較子で並べて先頭 `limit` 件。同順位は PID の昇順で安定させる。
    public static func top<T: PIDIdentified>(_ processes: [T], using comparators: [KeyPathComparator<T>],
                           limit: Int = defaultLimit) -> [T] {
        guard limit > 0 else { return [] }
        let order = comparators + [KeyPathComparator(\T.pid)]
        return Array(processes.sorted(using: order).prefix(limit))
    }

    /// 既定の並び（CPU 降順）。
    public static var cpuDescending: [KeyPathComparator<ProcessUsage>] {
        [KeyPathComparator(\ProcessUsage.cpuPercent, order: .reverse)]
    }
}

extension ProcessUsage {
    /// ディスクの読み書きの合計（bytes/sec）。並べ替えの鍵。
    public var diskTotalBytesPerSec: Double { diskReadBytesPerSec + diskWriteBytesPerSec }
}
