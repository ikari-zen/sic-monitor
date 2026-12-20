import Foundation

struct InterfaceCounters: Equatable, Sendable {
    var rx: UInt64
    var tx: UInt64
    /// `ifmibdata.ifmd_data.ifi_type`（IFT_ETHER など）。
    var type: UInt8 = 0
}

enum NetworkMath {
    /// 物理（Ethernet 系）の `ifi_type`。net/if_types.h の IFT_ETHER。
    static let etherType: UInt8 = UInt8(IFT_ETHER)
    /// 実インターフェースの名前の接頭辞（en0, en1, ...）。
    static let physicalNamePrefix = "en"

    /// 合計に入れるか。名前が `en<数字>` かつ `ifi_type == IFT_ETHER` のものだけ。
    /// utun*（VPN）は en0 と同じ通信を二重に数え、bridge0 はメンバー（en*）と、awdl0/llw0/ap1/anpi0 は
    /// 内部用なので除く。type だけだと awdl0 等（ETHER）が入り、名前だけだと型の変化に気付けないため両方で絞る。
    static func countsTowardTotal(name: String, type: UInt8) -> Bool {
        guard type == etherType, name.hasPrefix(physicalNamePrefix) else { return false }
        let suffix = name.dropFirst(physicalNamePrefix.count)
        return !suffix.isEmpty && suffix.allSatisfy(\.isASCIIDigit)
    }

    /// 前回・今回のカウンタから速度を計算する。
    /// 前回に無かったインターフェース、カウンタが減ったものは 0。名前順で返す。合計は `countsTowardTotal` を満たすものだけ。
    static func metrics(previous: [String: InterfaceCounters]?, current: [String: InterfaceCounters], seconds: Double) -> NetworkMetrics {
        var list: [NetworkInterfaceMetrics] = []
        var total: (rx: Double, tx: Double) = (0, 0)
        for name in current.keys.sorted() {
            let cur = current[name]!
            var rx = 0.0, tx = 0.0
            if let prev = previous?[name] {
                rx = CounterMath.rate(previous: prev.rx, current: cur.rx, seconds: seconds)
                tx = CounterMath.rate(previous: prev.tx, current: cur.tx, seconds: seconds)
            }
            list.append(NetworkInterfaceMetrics(name: name, rxBytesPerSec: rx, txBytesPerSec: tx))
            if countsTowardTotal(name: name, type: cur.type) { total.rx += rx; total.tx += tx }
        }
        return NetworkMetrics(rxBytesPerSec: total.rx, txBytesPerSec: total.tx, interfaces: list)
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
            result[name] = InterfaceCounters(rx: data.ifmd_data.ifi_ibytes, tx: data.ifmd_data.ifi_obytes,
                                              type: data.ifmd_data.ifi_type)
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

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
