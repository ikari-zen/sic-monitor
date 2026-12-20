import Testing
import Foundation
@testable import SiCCore

@Suite struct CounterMathTests {
    @Test func deltaNormal() { #expect(CounterMath.delta(previous: 10, current: 25) == 15) }
    @Test func deltaDecreaseIsNil() { #expect(CounterMath.delta(previous: 25, current: 10) == nil) }
    @Test func rateDividesByElapsed() { #expect(CounterMath.rate(previous: 0, current: 3000, seconds: 2) == 1500) }
    @Test func rateZeroElapsedIsZero() { #expect(CounterMath.rate(previous: 0, current: 3000, seconds: 0) == 0) }
    @Test func rateNegativeOrNaNElapsedIsZero() {
        #expect(CounterMath.rate(previous: 0, current: 1, seconds: -1) == 0)
        #expect(CounterMath.rate(previous: 0, current: 1, seconds: .nan) == 0)
    }
    @Test func rateOnDecreaseIsZero() { #expect(CounterMath.rate(previous: 100, current: 1, seconds: 1) == 0) }
    @Test func rateBeyond32Bit() {
        // 32bit を超える値でも切り捨てられない（getifaddrs を使わない理由）。
        #expect(CounterMath.rate(previous: 5_000_000_000, current: 6_000_000_000, seconds: 1) == 1_000_000_000)
    }
    @Test func durationSeconds() { #expect(CounterMath.seconds(.milliseconds(1500)) == 1.5) }
}

@Suite struct CPUMathTests {
    @Test func usageFromTicks() {
        let p = CoreTicks(user: 0, system: 0, idle: 0, nice: 0)
        let c = CoreTicks(user: 30, system: 20, idle: 50, nice: 0)
        #expect(CoreTicks.ratio(previous: p, current: c) == 0.5)
    }
    @Test func zeroElapsedTicksIsZero() {
        let t = CoreTicks(user: 5, system: 5, idle: 5, nice: 5)
        #expect(CoreTicks.ratio(previous: t, current: t) == 0)
    }
    @Test func tickWraparound() {
        let p = CoreTicks(user: UInt32.max - 9, system: 0, idle: 0, nice: 0)
        let c = CoreTicks(user: 10, system: 0, idle: 20, nice: 0) // user +20, idle +20
        #expect(CoreTicks.ratio(previous: p, current: c) == 0.5)
    }
    @Test func kindFromClusterType() {
        #expect(CPUMath.kind(forClusterType: "E") == .efficiency)
        #expect(CPUMath.kind(forClusterType: "P") == .performance)
        #expect(CPUMath.kind(forClusterType: "S") == .unknown)
        #expect(CPUMath.kind(forClusterType: nil) == .unknown)
    }
    @Test func kindsAssignmentFollowsLogicalID() {
        // M4 の並び: E が先（0〜5）、P が後（6〜9）。判定できない 10 番は unknown。
        let map: [Int: String] = [0: "E", 1: "E", 2: "P", 3: "P"]
        #expect(CPUMath.kinds(coreCount: 5, clusterByLogicalID: map) == [.efficiency, .efficiency, .performance, .performance, .unknown])
    }
    @Test func metricsFirstSampleIsZero() {
        let cur = [CoreTicks(user: 10, system: 0, idle: 0, nice: 0)]
        let m = CPUMath.metrics(previous: nil, current: cur, kinds: [.efficiency])
        #expect(m.overall == 0)
        #expect(m.efficiency == 0)
        #expect(m.performance == nil)
    }
    @Test func metricsAggregates() {
        let p = [CoreTicks](repeating: CoreTicks(user: 0, system: 0, idle: 0, nice: 0), count: 3)
        let c = [CoreTicks(user: 0, system: 0, idle: 100, nice: 0),
                 CoreTicks(user: 100, system: 0, idle: 0, nice: 0),
                 CoreTicks(user: 50, system: 0, idle: 50, nice: 0)]
        let m = CPUMath.metrics(previous: p, current: c, kinds: [.efficiency, .performance, .performance])
        #expect(m.efficiency == 0)
        #expect(m.performance == 0.75)
        #expect(m.overall == 0.5)
        #expect(m.cores.map(\.index) == [0, 1, 2])
    }
    @Test func integerDecodesLittleEndianData() {
        #expect(CPUCollector.integer(Data([6, 0, 0, 0])) == 6)
        #expect(CPUCollector.string(Data("P".utf8) + Data([0])) == "P")
    }
}

@Suite struct DiskMathTests {
    private let ssdProto: [String: Any] = ["Physical Interconnect": "Apple Fabric", "Physical Interconnect Location": "Internal"]
    private let ssdDev: [String: Any] = ["Medium Type": "Solid State", "Product Name": "APPLE SSD"]
    @Test func internalSSD() {
        #expect(DiskMath.isInternalPhysicalDisk(protocolCharacteristics: ssdProto, deviceCharacteristics: ssdDev))
    }
    @Test func externalRejected() {
        let proto: [String: Any] = ["Physical Interconnect": "USB", "Physical Interconnect Location": "External"]
        #expect(!DiskMath.isInternalPhysicalDisk(protocolCharacteristics: proto, deviceCharacteristics: ssdDev))
    }
    @Test func sdReaderWithoutMediumTypeRejected() {
        let proto: [String: Any] = ["Physical Interconnect": "Secure Digital", "Physical Interconnect Location": "Internal"]
        let dev: [String: Any] = ["Product Name": "Built In SDXC Reader"]
        #expect(!DiskMath.isInternalPhysicalDisk(protocolCharacteristics: proto, deviceCharacteristics: dev))
    }
    @Test func diskImageRejected() {
        let proto: [String: Any] = ["Physical Interconnect": "Virtual Interface", "Physical Interconnect Location": "Internal"]
        #expect(!DiskMath.isInternalPhysicalDisk(protocolCharacteristics: proto, deviceCharacteristics: ssdDev))
    }
    @Test func missingAttributesRejected() {
        #expect(!DiskMath.isInternalPhysicalDisk(protocolCharacteristics: nil, deviceCharacteristics: nil))
    }
    @Test func accessingThreshold() {
        #expect(DiskMath.isAccessing(readRate: 60_000, writeRate: 60_000))
        #expect(!DiskMath.isAccessing(readRate: 50_000, writeRate: 50_000))
    }
}

private let ether = NetworkMath.etherType

@Suite struct NetworkMathTests {
    @Test(arguments: [
        ("en0", UInt8(IFT_ETHER), true), ("en9", UInt8(IFT_ETHER), true), ("en10", UInt8(IFT_ETHER), true),
        ("utun3", UInt8(IFT_OTHER), false), ("utun3", UInt8(IFT_ETHER), false),
        ("bridge0", UInt8(IFT_BRIDGE), false), ("awdl0", UInt8(IFT_ETHER), false),
        ("lo0", UInt8(IFT_LOOP), false), ("llw0", UInt8(IFT_ETHER), false),
        ("ap1", UInt8(IFT_ETHER), false), ("anpi0", UInt8(IFT_ETHER), false),
        ("en0", UInt8(IFT_OTHER), false), ("en", UInt8(IFT_ETHER), false), ("enx", UInt8(IFT_ETHER), false),
    ])
    func totalMembership(name: String, type: UInt8, expected: Bool) {
        #expect(NetworkMath.countsTowardTotal(name: name, type: type) == expected)
    }
    @Test func vpnAndBridgeNotDoubleCounted() {
        let prev = ["en0": InterfaceCounters(rx: 0, tx: 0, type: ether), "utun3": InterfaceCounters(rx: 0, tx: 0, type: UInt8(IFT_OTHER)),
                    "bridge0": InterfaceCounters(rx: 0, tx: 0, type: UInt8(IFT_BRIDGE))]
        let cur = ["en0": InterfaceCounters(rx: 1000, tx: 100, type: ether), "utun3": InterfaceCounters(rx: 900, tx: 90, type: UInt8(IFT_OTHER)),
                   "bridge0": InterfaceCounters(rx: 500, tx: 50, type: UInt8(IFT_BRIDGE))]
        let m = NetworkMath.metrics(previous: prev, current: cur, seconds: 1)
        #expect(m.rxBytesPerSec == 1000 && m.txBytesPerSec == 100)
        #expect(m.interfaces.count == 3)
    }
    @Test func ratesAndLoopbackExcluded() {
        let prev = ["lo0": InterfaceCounters(rx: 0, tx: 0), "en0": InterfaceCounters(rx: 1000, tx: 500, type: ether)]
        let cur = ["lo0": InterfaceCounters(rx: 9000, tx: 9000), "en0": InterfaceCounters(rx: 3000, tx: 1500, type: ether)]
        let m = NetworkMath.metrics(previous: prev, current: cur, seconds: 2)
        #expect(m.rxBytesPerSec == 1000)
        #expect(m.txBytesPerSec == 500)
        #expect(m.interfaces.map(\.name) == ["en0", "lo0"])
    }
    @Test func firstSampleIsZero() {
        let cur = ["en0": InterfaceCounters(rx: 3000, tx: 1500, type: ether)]
        let m = NetworkMath.metrics(previous: nil, current: cur, seconds: 0)
        #expect(m.rxBytesPerSec == 0 && m.txBytesPerSec == 0)
    }
    @Test func newInterfaceAndCounterResetAreZero() {
        let prev = ["en0": InterfaceCounters(rx: 5000, tx: 5000, type: ether)]
        let cur = ["en0": InterfaceCounters(rx: 100, tx: 100, type: ether), "en1": InterfaceCounters(rx: 100, tx: 100, type: ether)]
        let m = NetworkMath.metrics(previous: prev, current: cur, seconds: 1)
        #expect(m.rxBytesPerSec == 0)
    }
}

@Suite struct MonitorTests {
    @Test(arguments: [
        (1e17, Duration.seconds(1)), (Double.infinity, .seconds(1)), (Double.nan, .seconds(1)),
        (-Double.infinity, .milliseconds(500)), (0.0, .milliseconds(500)), (0.1, .milliseconds(500)),
        (0.75, .milliseconds(750)), (5, .seconds(1)), (Double.greatestFiniteMagnitude, .seconds(1)),
    ])
    func intervalFromSecondsNeverTraps(seconds: Double, expected: Duration) {
        #expect(Monitor.interval(seconds: seconds) == expected)
    }
    @Test func clampsInterval() {
        #expect(Monitor.clamp(.milliseconds(100)) == .milliseconds(500))
        #expect(Monitor.clamp(.seconds(5)) == .seconds(1))
        #expect(Monitor.clamp(.milliseconds(700)) == .milliseconds(700))
        #expect(Monitor(interval: .seconds(10)).interval == .seconds(1))
    }
    @Test func jsonHasSortedKeysAndISODate() throws {
        let s = SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0), errors: ["ane": "x"])
        let line = try SnapshotJSON.line(s)
        #expect(!line.contains("\n"))
        #expect(line == #"{"errors":{"ane":"x"},"timestamp":"1970-01-01T00:00:00Z"}"#)
    }
    @Test func snapshotContinuesPastFailingCollector() async {
        let s = await Monitor().snapshot()
        #expect(s.errors["ane"] != nil || s.ane != nil)
        #expect(s.timestamp.timeIntervalSinceNow < 5)
    }
}

// 実機が要るテスト。値の範囲だけ確かめる。
private let hasInternalDisk = (try? DiskCollector.readInternalCounters()) != nil
private let hasGPU = GPUCollectorProbe.available

private enum GPUCollectorProbe {
    static var available: Bool {
        var ok = false
        IOKitHelper.forEachService(matching: "AGXAccelerator") { _ in ok = true }
        return ok
    }
}

@Suite struct HardwareTests {
    @Test func cpuRange() async throws {
        let c = CPUCollector()
        _ = try await c.sample()
        try await Task.sleep(for: .milliseconds(200))
        let m = try await c.sample()
        #expect((0...1).contains(m.overall))
        #expect(m.cores.allSatisfy { (0...1).contains($0.usage) })
        #expect(!m.cores.isEmpty)
    }
    @Test(.enabled(if: hasGPU)) func gpuRange() async throws {
        let m = try await GPUCollector().sample()
        #expect((0...1).contains(m.deviceUtilization))
    }
    @Test(.enabled(if: hasInternalDisk)) func diskRange() async throws {
        let c = DiskCollector()
        let first = try await c.sample()
        #expect(first.readBytesPerSec == 0 && first.writeBytesPerSec == 0)
        try await Task.sleep(for: .milliseconds(200))
        let m = try await c.sample()
        #expect(m.readBytesPerSec >= 0 && m.writeBytesPerSec >= 0)
        #expect(m.availableBytes >= 0 && m.availableBytes <= m.totalBytes)
    }
    @Test func networkRange() async throws {
        let c = NetworkCollector()
        _ = try await c.sample()
        try await Task.sleep(for: .milliseconds(200))
        let m = try await c.sample()
        #expect(m.rxBytesPerSec >= 0 && m.txBytesPerSec >= 0)
        #expect(!m.interfaces.isEmpty)
    }
}
