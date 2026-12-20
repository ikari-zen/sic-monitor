import Foundation
import SiCCore
import Testing
@testable import SiCApp

@Test func ringBufferKeepsNewestInOrder() {
    var b = RingBuffer<Int>(capacity: 3)
    #expect(b.isEmpty)
    #expect(b.last == nil)
    for i in 1...5 { b.append(i) }
    #expect(b.elements == [3, 4, 5])
    #expect(b.count == 3)
    #expect(b.last == 5)
    b.append(6)
    #expect(b.elements == [4, 5, 6])
    b.removeAll()
    #expect(b.elements.isEmpty)
    b.append(7)
    #expect(b.elements == [7])
}

@Test func ringBufferCapacityIsAtLeastOne() {
    var b = RingBuffer<Int>(capacity: 0)
    b.append(1); b.append(2)
    #expect(b.elements == [2])
}

@MainActor
@Test func modelKeepsSixtySeconds() {
    let m = MetricsModel()
    for i in 0..<75 {
        m.ingest(SystemSnapshot(timestamp: Date(timeIntervalSince1970: Double(i)),
                                cpu: CPUMetrics(overall: 0.5, efficiency: nil, performance: nil, cores: [])))
    }
    #expect(m.samples.count == 60)
    #expect(m.samples.first?.time == Date(timeIntervalSince1970: 15))
    #expect(m.samples.last?.cpu == 0.5)
    #expect(m.samples.last?.gpu == nil)
}

@Test func aneDisplayShowsReasonWhenUnavailable() {
    let s = SystemSnapshot(timestamp: .now, errors: ["ane": "CLPC unavailable"])
    let d = ANEDisplay.make(s)
    #expect(d.status == .unavailable)
    #expect(d.statusText == "n/a")
    #expect(d.reason == "CLPC unavailable")
    #expect(d.powerText == nil)
}

@Test func aneDisplayShowsPowerAndActivity() {
    let s = SystemSnapshot(timestamp: .now, ane: ANEMetrics(activity: .active, powerWatts: 1.6, source: .clpc))
    let d = ANEDisplay.make(s)
    #expect(d.status == .active)
    #expect(d.powerText == "1.60 W")
    #expect(d.reason == nil)
}

@Test func aneDisplayWithoutPowerKeepsActivity() {
    let s = SystemSnapshot(timestamp: .now, ane: ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable),
                           errors: ["ane": "no counters"])
    let d = ANEDisplay.make(s)
    #expect(d.status == .idle)
    #expect(d.powerText == nil)
    #expect(d.reason == "no counters")
}

@Test func formatting() {
    #expect(MetricFormat.percent(0.123) == "12%")
    #expect(MetricFormat.percent(1.5) == "100%")
    #expect(MetricFormat.percent(-1) == "0%")
    #expect(MetricFormat.percent(.nan) == "--%")
    #expect(MetricFormat.watts(0) == "0 mW")
    #expect(MetricFormat.watts(0.25) == "250 mW")
    #expect(MetricFormat.watts(1.6) == "1.60 W")
    #expect(MetricFormat.rate(500) == "500 B/s")
    #expect(MetricFormat.rate(12_300) == "12 KB/s")
    #expect(MetricFormat.rate(4_560_000) == "4.6 MB/s")
    #expect(MetricFormat.rate(2_000_000_000) == "2.00 GB/s")
    #expect(MetricFormat.rate(-5) == "0 B/s")
    #expect(MetricFormat.bytes(58_000_000_000) == "58.0 GB")
    #expect(MetricFormat.bytes(494_000_000_000) == "494 GB")
}
