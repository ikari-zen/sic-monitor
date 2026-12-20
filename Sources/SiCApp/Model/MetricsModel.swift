import Foundation
import Observation
import SiCCore

/// 履歴の 1 点。取れなかった値は nil（グラフでは描かない）。
struct HistorySample: Sendable, Identifiable, Equatable {
    var time: Date
    var cpu: Double?
    var gpu: Double?
    var aneWatts: Double?
    var diskReadBytesPerSec: Double?
    var diskWriteBytesPerSec: Double?
    var netRxBytesPerSec: Double?
    var netTxBytesPerSec: Double?
    var memoryUsed: Double?        // 0〜1
    var swapUsedBytes: Double?

    var id: Date { time }

    init(time: Date, cpu: Double? = nil, gpu: Double? = nil, aneWatts: Double? = nil,
         diskReadBytesPerSec: Double? = nil, diskWriteBytesPerSec: Double? = nil,
         netRxBytesPerSec: Double? = nil, netTxBytesPerSec: Double? = nil,
         memoryUsed: Double? = nil, swapUsedBytes: Double? = nil) {
        self.time = time; self.cpu = cpu; self.gpu = gpu; self.aneWatts = aneWatts
        self.diskReadBytesPerSec = diskReadBytesPerSec; self.diskWriteBytesPerSec = diskWriteBytesPerSec
        self.netRxBytesPerSec = netRxBytesPerSec; self.netTxBytesPerSec = netTxBytesPerSec
        self.memoryUsed = memoryUsed; self.swapUsedBytes = swapUsedBytes
    }

    init(_ s: SystemSnapshot) {
        self.init(time: s.timestamp, cpu: s.cpu?.overall, gpu: s.gpu?.deviceUtilization, aneWatts: s.ane?.powerWatts,
                  diskReadBytesPerSec: s.disk?.readBytesPerSec, diskWriteBytesPerSec: s.disk?.writeBytesPerSec,
                  netRxBytesPerSec: s.network?.rxBytesPerSec, netTxBytesPerSec: s.network?.txBytesPerSec,
                  memoryUsed: s.memory?.usedFraction, swapUsedBytes: s.memory?.swapUsedBytes.map(Double.init))
    }
}

/// ANE の表示内容（純関数で作る）。
struct ANEDisplay: Equatable, Sendable {
    enum Status: Equatable, Sendable { case active, idle, unknown, unavailable }
    var status: Status
    var powerText: String?      // 電力が取れたときだけ
    var reason: String?         // 取れなかった理由（errors["ane"]）

    var statusText: String {
        switch status {
        case .active: "稼働"
        case .idle: "待機"
        case .unknown: "不明"
        case .unavailable: "n/a"
        }
    }

    static func make(_ s: SystemSnapshot?) -> ANEDisplay {
        guard let s else { return ANEDisplay(status: .unknown, powerText: nil, reason: nil) }
        let reason = s.errors["ane"]
        guard let ane = s.ane else { return ANEDisplay(status: .unavailable, powerText: nil, reason: reason ?? "unknown") }
        let status: Status = switch ane.activity {
        case .active: .active
        case .idle: .idle
        case .unknown: .unknown
        }
        return ANEDisplay(status: status, powerText: ane.powerWatts.map(MetricFormat.watts), reason: reason)
    }
}

/// 最新のスナップショットと直近の履歴。UI はこれだけを見る。
@MainActor
@Observable
final class MetricsModel {
    /// 直近 60 秒（1 秒間隔で 60 点）。
    static let historyCapacity = 60

    private(set) var latest: SystemSnapshot?
    private(set) var history = RingBuffer<HistorySample>(capacity: historyCapacity)

    func ingest(_ snapshot: SystemSnapshot) {
        latest = snapshot
        history.append(HistorySample(snapshot))
    }

    var samples: [HistorySample] { history.elements }
    var ane: ANEDisplay { ANEDisplay.make(latest) }
}
