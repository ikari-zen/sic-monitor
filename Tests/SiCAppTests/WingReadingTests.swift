import CoreGraphics
import Foundation
import SiCCore
import Testing
@testable import SiCApp

private let t0 = Date(timeIntervalSince1970: 0)

@Test func cpuReadingUsesUsage() {
    let s = SystemSnapshot(timestamp: t0, cpu: CPUMetrics(overall: 0.9, efficiency: nil, performance: nil, cores: []))
    let r = WingReading.make(.cpu, latest: s)
    #expect(r.gauge == .value(0.9))
    #expect(r.valueText == "90")
    #expect(r.level == nil)   // level はメモリプレッシャー専用
    #expect(r.accessibilityText == "CPU 90%")
}

@Test func readingBeforeFirstSnapshotWaits() {
    for m in WingMetric.allCases {
        let r = WingReading.make(m, latest: nil)
        #expect(r.gauge == .waiting)
    }
}

@Test func missingMetricIsUnavailableWithReason() {
    let s = SystemSnapshot(timestamp: t0, errors: ["gpu": "no accelerator"])
    let r = WingReading.make(.gpu, latest: s)
    #expect(r.gauge == .unavailable)
    #expect(r.valueText == "n/a")
    #expect(r.level == nil)
    #expect(r.accessibilityText == "GPU n/a（no accelerator）")
}

@Test func aneReadingScalesPowerToGauge() {
    let s = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .active, powerWatts: 1.6, source: .clpc))
    let r = WingReading.make(.ane, latest: s)
    #expect(r.gauge == .value(1.6 / WingReading.aneFullScaleWatts))
    #expect(r.valueText == "1.6W")
    #expect(r.level == nil)
}

@Test func aneUnavailableIsQuietNA() {
    let s = SystemSnapshot(timestamp: t0, errors: ["ane": "CLPC unavailable"])
    let r = WingReading.make(.ane, latest: s)
    #expect(r.gauge == .unavailable)
    #expect(r.valueText == "n/a")
    #expect(r.accessibilityText.contains("CLPC unavailable"))
}

@Test func aneWithoutPowerShowsActivityOnly() {
    let s = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .active, powerWatts: nil, source: .unavailable),
                           errors: ["ane": "no counters"])
    #expect(WingReading.make(.ane, latest: s).gauge == .activity(isActive: true))
    let idle = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable))
    #expect(WingReading.make(.ane, latest: idle).gauge == .activity(isActive: false))
}

@Test func rateReadingSumsAndUsesLogGauge() {
    let s = SystemSnapshot(timestamp: t0, network: NetworkMetrics(rxBytesPerSec: 900_000, txBytesPerSec: 100_000, interfaces: []))
    let r = WingReading.make(.network, latest: s)
    #expect(r.gauge == .value(0.5))   // 1 MB/s は 1 KB/s〜1 GB/s の対数でちょうど中央
    #expect(r.valueText == "1.0M")
    #expect(r.level == nil)
}

@Test func logFractionBounds() {
    #expect(WingReading.logFraction(0) == 0)
    #expect(WingReading.logFraction(1_000) == 0)
    #expect(WingReading.logFraction(1_000_000_000) == 1)
    #expect(WingReading.logFraction(1e12) == 1)
    #expect(WingReading.logFraction(.nan) == 0)
}

@Test func compactFormatting() {
    #expect(MetricFormat.compactRate(0) == "0")
    #expect(MetricFormat.compactRate(850) == "850")
    #expect(MetricFormat.compactRate(12_300) == "12K")
    #expect(MetricFormat.compactRate(4_560_000) == "4.6M")
    #expect(MetricFormat.compactRate(9_960_000) == "10M")
    #expect(MetricFormat.compactRate(1_200_000_000) == "1.2G")
    #expect(MetricFormat.compactRate(-1) == "0")
    #expect(MetricFormat.compactRate(.infinity) == "--")
    #expect(MetricFormat.compactWatts(0) == "0W")
    #expect(MetricFormat.compactWatts(0.32) == "0.3W")
    #expect(MetricFormat.compactWatts(12.4) == "12W")
}

@Test func memoryAndSwapReadings() {
    let m = MemoryMetrics(totalBytes: 16_000_000_000, usedBytes: 8_000_000_000, appBytes: 4_000_000_000,
                          wiredBytes: 2_000_000_000, compressedBytes: 2_000_000_000,
                          swapUsedBytes: 1_000_000_000, swapTotalBytes: 4_000_000_000, pressure: .warning)
    let snap = SystemSnapshot(timestamp: Date(), memory: m)
    let mem = WingReading.make(.memory, latest: snap)
    #expect(mem.gauge == .value(0.5))
    #expect(mem.level == .elevated)   // 宝石はメモリプレッシャーで光る
    #expect(mem.pressureMarker == "!")
    #expect(mem.accessibilityText.hasSuffix("プレッシャー警告"))
    let swap = WingReading.make(.swap, latest: snap)
    #expect(swap.gauge == .value(0.25))
    #expect(swap.valueText == "1.0G")
    // スワップ領域が 0 のときは 0（0 除算しない）
    var none = m; none.swapUsedBytes = 0; none.swapTotalBytes = 0
    #expect(WingReading.make(.swap, latest: SystemSnapshot(timestamp: Date(), memory: none)).gauge == .value(0))
    // 取れないとき
    let missing = SystemSnapshot(timestamp: Date(), errors: ["memory": "x"])
    #expect(WingReading.make(.memory, latest: missing).gauge == .unavailable)
}

@Test func defaultSelectionIsCPUGPUANEMemorySplitTwoAndTwo() {
    #expect(WingMetric.defaultSelection == [.cpu, .gpu, .ane, .memory])
    let wide: CGFloat = 663.5
    #expect(WingLayout.make(selection: WingMetric.defaultSelection, availableLeft: wide, availableRight: wide)
            == WingLayout(left: [.cpu, .gpu], right: [.ane, .memory]))
}
