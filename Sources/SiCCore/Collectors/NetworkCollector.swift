import Foundation

struct InterfaceCounters: Equatable, Sendable {
    var rx: UInt64
    var tx: UInt64
}

enum NetworkMath {
    /// 合計から除外するインターフェース。
    static let loopbackName = "lo0"

    /// 前回・今回のカウンタから速度を計算する。
    /// 前回に無かったインターフェース、カウンタが減ったものは 0。名前順で返す。合計は lo0 を除く。
    static func metrics(previous: [String: InterfaceCounters]?, current: [String: InterfaceCounters], seconds: Double) -> NetworkMetrics {
        var list: [NetworkInterfaceMetrics] = []
        for name in current.keys.sorted() {
            let cur = current[name]!
            var rx = 0.0, tx = 0.0
            if let prev = previous?[name] {
                rx = CounterMath.rate(previous: prev.rx, current: cur.rx, seconds: seconds)
                tx = CounterMath.rate(previous: prev.tx, current: cur.tx, seconds: seconds)
            }
            list.append(NetworkInterfaceMetrics(name: name, rxBytesPerSec: rx, txBytesPerSec: tx))
        }
        let physical = list.filter { $0.name != loopbackName }
        return NetworkMetrics(rxBytesPerSec: physical.reduce(0) { $0 + $1.rxBytesPerSec },
                              txBytesPerSec: physical.reduce(0) { $0 + $1.txBytesPerSec },
                              interfaces: list)
    }
}

/// ネットワーク速度。`getifaddrs` の ifi_ibytes は 32bit で巻き戻るため使わず、
/// sysctl の `IFMIB_IFDATA`（`ifmibdata`、64bit）を読む。最初の sample() は基準のみ（速度 0）。
public actor NetworkCollector {
    private var previous: (counters: [String: InterfaceCounters], at: ContinuousClock.Instant)?
    private let clock = ContinuousClock()

    public init() {}

    public func sample() throws -> NetworkMetrics {
        let counters = try Self.readCounters()
        let now = clock.now
        defer { previous = (counters, now) }
        let secs = previous.map { CounterMath.seconds(now - $0.at) } ?? 0
        return NetworkMath.metrics(previous: previous?.counters, current: counters, seconds: secs)
    }

    static func readCounters() throws -> [String: InterfaceCounters] {
        let count = try interfaceCount()
        guard count > 0 else { throw CollectorError.unavailable("ifcount is 0") }
        var result: [String: InterfaceCounters] = [:]
        for index in 1...count {
            var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
            var data = ifmibdata()
            var size = MemoryLayout<ifmibdata>.size
            // 途中で消えたインターフェースは失敗する。無視して続行。
            guard sysctl(&mib, UInt32(mib.count), &data, &size, nil, 0) == 0 else { continue }
            let name = withUnsafePointer(to: &data.ifmd_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(IFNAMSIZ)) { String(cString: $0) }
            }
            result[name] = InterfaceCounters(rx: data.ifmd_data.ifi_ibytes, tx: data.ifmd_data.ifi_obytes)
        }
        guard !result.isEmpty else { throw CollectorError.unavailable("no network interfaces readable via sysctl IFMIB_IFDATA") }
        return result
    }

    static func interfaceCount() throws -> Int {
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_SYSTEM, IFMIB_IFCOUNT]
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctl(&mib, UInt32(mib.count), &count, &size, nil, 0) == 0 else {
            throw CollectorError.unavailable("sysctl net.link.generic.system.ifcount failed (errno \(errno))")
        }
        return Int(count)
    }
}
