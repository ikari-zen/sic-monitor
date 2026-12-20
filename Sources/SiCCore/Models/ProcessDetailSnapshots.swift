import Foundation

// GPU・ネットワーク・ANE のプロセス別の使用量。`SystemSnapshot` とは別の契約（詳細画面が見えている間だけ取る）。

/// GPU を使っているプロセス。
public struct GPUProcessUsage: Codable, Sendable, Equatable, Identifiable, PIDIdentified {
    public var pid: Int32
    public var name: String
    /// GPU 使用率（%）。accumulatedGPUTime（ns）の差分 ÷ 経過 ns。全プロセスの合計がおよそ Device Utilization。
    public var gpuPercent: Double
    public var id: Int32 { pid }
    public init(pid: Int32, name: String, gpuPercent: Double) { self.pid = pid; self.name = name; self.gpuPercent = gpuPercent }
}

public struct GPUProcessSnapshot: Codable, Sendable, Equatable {
    public var timestamp: Date
    public var processes: [GPUProcessUsage]
    /// true なら基準だけの初回で、使用率はすべて 0。
    public var isBaseline: Bool
    public init(timestamp: Date, processes: [GPUProcessUsage], isBaseline: Bool) {
        self.timestamp = timestamp; self.processes = processes; self.isBaseline = isBaseline
    }
}

/// 通信しているプロセス。
public struct NetworkProcessUsage: Codable, Sendable, Equatable, Identifiable, PIDIdentified {
    public var pid: Int32
    public var name: String
    public var rxBytesPerSec: Double
    public var txBytesPerSec: Double
    public var id: Int32 { pid }
    public var totalBytesPerSec: Double { rxBytesPerSec + txBytesPerSec }
    public init(pid: Int32, name: String, rxBytesPerSec: Double, txBytesPerSec: Double) {
        self.pid = pid; self.name = name; self.rxBytesPerSec = rxBytesPerSec; self.txBytesPerSec = txBytesPerSec
    }
}

public struct NetworkProcessSnapshot: Codable, Sendable, Equatable {
    public var timestamp: Date
    public var processes: [NetworkProcessUsage]
    public var isBaseline: Bool
    public init(timestamp: Date, processes: [NetworkProcessUsage], isBaseline: Bool) {
        self.timestamp = timestamp; self.processes = processes; self.isBaseline = isBaseline
    }
}

/// ANE に関係するプロセス。使用時間・使用率ではない。
public struct ANEProcessUsage: Codable, Sendable, Equatable, Identifiable, PIDIdentified {
    public var pid: Int32
    public var name: String
    /// ri_neural_footprint。読めないプロセス（root・他ユーザー）は nil。
    public var neuralFootprintBytes: UInt64?
    /// ANE のクライアント（ロードバランサーのユーザークライアント）を開いている。ロードバランサーが見つからず分からないときは nil。
    public var hasClientOpen: Bool?
    public var id: Int32 { pid }
    /// 並べ替えの鍵（読めない・0 は同じ扱い）。
    public var neuralSortKey: UInt64 { neuralFootprintBytes ?? 0 }
    public var clientSortKey: Int { hasClientOpen == true ? 1 : 0 }
    public init(pid: Int32, name: String, neuralFootprintBytes: UInt64?, hasClientOpen: Bool?) {
        self.pid = pid; self.name = name; self.neuralFootprintBytes = neuralFootprintBytes; self.hasClientOpen = hasClientOpen
    }
}

public struct ANEProcessSnapshot: Codable, Sendable, Equatable {
    public var timestamp: Date
    public var processes: [ANEProcessUsage]
    /// ri_neural_footprint を読めなかったプロセスの数（proc_pid_rusage が失敗したもの）。
    public var unreadableCount: Int
    public init(timestamp: Date, processes: [ANEProcessUsage], unreadableCount: Int) {
        self.timestamp = timestamp; self.processes = processes; self.unreadableCount = unreadableCount
    }
}

extension ProcessRanking {
    public static var gpuDescending: [KeyPathComparator<GPUProcessUsage>] {
        [KeyPathComparator(\GPUProcessUsage.gpuPercent, order: .reverse)]
    }
    public static var networkDescending: [KeyPathComparator<NetworkProcessUsage>] {
        [KeyPathComparator(\NetworkProcessUsage.totalBytesPerSec, order: .reverse)]
    }
    /// ANE メモリの降順、次に ANE を開いているもの。
    public static var aneDescending: [KeyPathComparator<ANEProcessUsage>] {
        [KeyPathComparator(\ANEProcessUsage.neuralSortKey, order: .reverse),
         KeyPathComparator(\ANEProcessUsage.clientSortKey, order: .reverse)]
    }
}
