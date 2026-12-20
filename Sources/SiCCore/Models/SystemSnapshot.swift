import Foundation

// 契約（リードが管理）。レーンは型を変えない。足したいときはリードに返す。
// 単位: 使用率は 0.0〜1.0、電力は W、速度は bytes/sec、容量は bytes。

public enum CoreKind: String, Codable, Sendable { case efficiency, performance, unknown }

public struct CoreUsage: Codable, Sendable, Equatable {
    public var index: Int          // host_processor_info の並び順（論理 CPU 番号）
    public var kind: CoreKind      // IODeviceTree の cluster-type で判定
    public var usage: Double
    public init(index: Int, kind: CoreKind, usage: Double) { self.index = index; self.kind = kind; self.usage = usage }
}

public struct CPUMetrics: Codable, Sendable, Equatable {
    public var overall: Double
    public var efficiency: Double?   // E コアの平均
    public var performance: Double?  // P コアの平均
    public var cores: [CoreUsage]
    public init(overall: Double, efficiency: Double?, performance: Double?, cores: [CoreUsage]) {
        self.overall = overall; self.efficiency = efficiency; self.performance = performance; self.cores = cores
    }
}

public struct GPUMetrics: Codable, Sendable, Equatable {
    public var deviceUtilization: Double    // "Device Utilization %" / 100
    public var rendererUtilization: Double?
    public var tilerUtilization: Double?
    public init(deviceUtilization: Double, rendererUtilization: Double?, tilerUtilization: Double?) {
        self.deviceUtilization = deviceUtilization; self.rendererUtilization = rendererUtilization; self.tilerUtilization = tilerUtilization
    }
}

public enum ANEActivity: String, Codable, Sendable { case active, idle, unknown }
public enum ANESource: String, Codable, Sendable { case clpc, unavailable }

public struct ANEMetrics: Codable, Sendable, Equatable {
    public var activity: ANEActivity
    public var powerWatts: Double?    // 取れないときは nil（このとき activity は H11ANEIn の電源状態か unknown）
    public var source: ANESource
    public var unavailableReason: String?   // source == .unavailable のとき、電力が取れない理由。古い JSON には無い（nil）
    public init(activity: ANEActivity, powerWatts: Double?, source: ANESource, unavailableReason: String? = nil) {
        self.activity = activity; self.powerWatts = powerWatts; self.source = source
        self.unavailableReason = unavailableReason
    }
}

public struct DiskMetrics: Codable, Sendable, Equatable {
    public var availableBytes: Int64   // volumeAvailableCapacityKey（主表示。2026-12-21 ユーザー決定）
    public var totalBytes: Int64
    public var readBytesPerSec: Double
    public var writeBytesPerSec: Double
    public var isAccessing: Bool       // 読み書きが閾値を超えて発生中
    public init(availableBytes: Int64, totalBytes: Int64, readBytesPerSec: Double, writeBytesPerSec: Double, isAccessing: Bool) {
        self.availableBytes = availableBytes; self.totalBytes = totalBytes
        self.readBytesPerSec = readBytesPerSec; self.writeBytesPerSec = writeBytesPerSec; self.isAccessing = isAccessing
    }
}

public struct NetworkInterfaceMetrics: Codable, Sendable, Equatable {
    public var name: String
    public var rxBytesPerSec: Double
    public var txBytesPerSec: Double
    public init(name: String, rxBytesPerSec: Double, txBytesPerSec: Double) { self.name = name; self.rxBytesPerSec = rxBytesPerSec; self.txBytesPerSec = txBytesPerSec }
}

public struct NetworkMetrics: Codable, Sendable, Equatable {
    public var rxBytesPerSec: Double   // en<数字>（Ethernet 型）の合計。VPN・bridge 等は含めない
    public var txBytesPerSec: Double
    public var interfaces: [NetworkInterfaceMetrics]
    public init(rxBytesPerSec: Double, txBytesPerSec: Double, interfaces: [NetworkInterfaceMetrics]) {
        self.rxBytesPerSec = rxBytesPerSec; self.txBytesPerSec = txBytesPerSec; self.interfaces = interfaces
    }
}

public struct SystemSnapshot: Codable, Sendable {
    public var timestamp: Date
    public var cpu: CPUMetrics?
    public var gpu: GPUMetrics?
    public var ane: ANEMetrics?
    public var disk: DiskMetrics?
    public var network: NetworkMetrics?
    public var errors: [String: String]   // メトリクス名 → 取れなかった理由
    public init(timestamp: Date, cpu: CPUMetrics? = nil, gpu: GPUMetrics? = nil, ane: ANEMetrics? = nil,
                disk: DiskMetrics? = nil, network: NetworkMetrics? = nil, errors: [String: String] = [:]) {
        self.timestamp = timestamp; self.cpu = cpu; self.gpu = gpu; self.ane = ane
        self.disk = disk; self.network = network; self.errors = errors
    }
}

public enum CollectorError: Error, Sendable, CustomStringConvertible {
    case notImplemented
    case unavailable(String)
    public var description: String {
        switch self {
        case .notImplemented: "not implemented"
        case .unavailable(let why): why
        }
    }
}
