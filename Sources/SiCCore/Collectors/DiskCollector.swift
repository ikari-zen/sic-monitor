import Foundation

/// ディスクの純関数。
enum DiskMath {
    /// 読み+書きがこの速度（bytes/sec）を超えたら「アクセス中」。仮の値（100 KB/s）。要調整。
    static let accessingThresholdBytesPerSec: Double = 100_000

    static func isAccessing(readRate: Double, writeRate: Double) -> Bool {
        readRate + writeRate > accessingThresholdBytesPerSec
    }

    /// 内蔵の物理ストレージか。名前ではなく親の属性で判定する。
    /// - Physical Interconnect Location が "Internal"
    /// - Medium Type がある（SD カードリーダーは Internal だが Medium Type を持たない）
    /// - ディスクイメージ（仮想インターフェース / Disk Image）ではない
    static func isInternalPhysicalDisk(protocolCharacteristics: [String: Any]?, deviceCharacteristics: [String: Any]?) -> Bool {
        guard protocolCharacteristics?["Physical Interconnect Location"] as? String == "Internal",
              deviceCharacteristics?["Medium Type"] is String else { return false }
        let interconnect = protocolCharacteristics?["Physical Interconnect"] as? String ?? ""
        let product = deviceCharacteristics?["Product Name"] as? String ?? ""
        let isImage = interconnect.localizedCaseInsensitiveContains("Virtual")
            || interconnect.localizedCaseInsensitiveContains("Disk Image")
            || product.localizedCaseInsensitiveContains("Disk Image")
        return !isImage
    }
}

struct DiskCounters: Equatable, Sendable {
    var read: UInt64
    var write: UInt64
}

/// ディスク空き容量とアクセス速度。最初の sample() は基準のみ（速度 0）。
public actor DiskCollector {
    private var previous: (counters: DiskCounters, at: ContinuousClock.Instant)?
    private let clock = ContinuousClock()

    public init() {}

    public func sample() throws -> DiskMetrics {
        let (available, total) = try Self.readCapacity()
        let counters = try Self.readInternalCounters()
        let now = clock.now
        defer { previous = (counters, now) }

        var readRate = 0.0, writeRate = 0.0
        if let previous {
            let secs = CounterMath.seconds(now - previous.at)
            readRate = CounterMath.rate(previous: previous.counters.read, current: counters.read, seconds: secs)
            writeRate = CounterMath.rate(previous: previous.counters.write, current: counters.write, seconds: secs)
        }
        return DiskMetrics(availableBytes: available, totalBytes: total,
                           readBytesPerSec: readRate, writeBytesPerSec: writeRate,
                           isAccessing: DiskMath.isAccessing(readRate: readRate, writeRate: writeRate))
    }

    /// 主表示は volumeAvailableCapacityKey（ユーザー決定）。important / opportunistic は使わない。
    static func readCapacity() throws -> (available: Int64, total: Int64) {
        let values = try URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        guard let available = values.volumeAvailableCapacity, let total = values.volumeTotalCapacity else {
            throw CollectorError.unavailable("volume capacity not available")
        }
        return (Int64(available), Int64(total))
    }

    /// 内蔵の物理ストレージの IOBlockStorageDriver の累積バイト数（複数あれば合計）。見つからなければ unavailable。
    static func readInternalCounters() throws -> DiskCounters {
        var sum = DiskCounters(read: 0, write: 0)
        var count = 0
        IOKitHelper.forEachService(matching: "IOBlockStorageDriver") { entry in
            let proto = IOKitHelper.inheritedProperty(entry, "Protocol Characteristics") as? [String: Any]
            let device = IOKitHelper.inheritedProperty(entry, "Device Characteristics") as? [String: Any]
            guard DiskMath.isInternalPhysicalDisk(protocolCharacteristics: proto, deviceCharacteristics: device),
                  let stats = IOKitHelper.property(entry, "Statistics") as? [String: Any],
                  let r = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value,
                  let w = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value else { return }
            sum.read &+= r; sum.write &+= w
            count += 1
        }
        guard count > 0 else { throw CollectorError.unavailable("internal IOBlockStorageDriver not found") }
        return sum
    }
}
