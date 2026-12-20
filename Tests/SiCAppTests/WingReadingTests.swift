import CoreGraphics
import Foundation
import SiCCore
import Testing
@testable import SiCApp

private func samples(_ n: Int, _ make: (Int) -> HistorySample) -> [HistorySample] { (0..<n).map(make) }
private let t0 = Date(timeIntervalSince1970: 0)

@Test func loadLevelThresholds() {
    #expect(LoadLevel.make(0) == .normal)
    #expect(LoadLevel.make(0.59) == .normal)
    #expect(LoadLevel.make(0.6) == .elevated)
    #expect(LoadLevel.make(0.84) == .elevated)
    #expect(LoadLevel.make(0.85) == .high)
    #expect(LoadLevel.make(.nan) == .normal)
}

@Test func cpuReadingUsesUsageAndLastThirtySeconds() {
    let s = SystemSnapshot(timestamp: t0, cpu: CPUMetrics(overall: 0.9, efficiency: nil, performance: nil, cores: []))
    let history = samples(45) { i in HistorySample(time: t0 + Double(i), cpu: i == 44 ? 1.5 : (i == 40 ? nil : 0.1)) }
    let r = WingReading.make(.cpu, latest: s, samples: history)
    #expect(r.gauge == .value(0.9))
    #expect(r.valueText == "90")
    #expect(r.level == .high)
    #expect(r.trend.count == WingReading.trendLength)
    #expect(r.trend.last == 1.0)          // 範囲外は丸める
    #expect(r.trend[r.trend.count - 5] == nil)  // 欠けた点は欠けのまま
    #expect(r.accessibilityText == "CPU 90%")
}

@Test func readingBeforeFirstSnapshotWaits() {
    for m in WingMetric.allCases {
        let r = WingReading.make(m, latest: nil, samples: [])
        #expect(r.gauge == .waiting)
        #expect(r.trend.isEmpty)
    }
}

@Test func missingMetricIsUnavailableWithReason() {
    let s = SystemSnapshot(timestamp: t0, errors: ["gpu": "no accelerator"])
    let r = WingReading.make(.gpu, latest: s, samples: [])
    #expect(r.gauge == .unavailable)
    #expect(r.valueText == "n/a")
    #expect(r.level == nil)
    #expect(r.accessibilityText == "GPU n/a（no accelerator）")
}

@Test func aneReadingScalesPowerToGauge() {
    let s = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .active, powerWatts: 1.6, source: .clpc))
    let r = WingReading.make(.ane, latest: s, samples: [HistorySample(time: t0, aneWatts: WingReading.aneFullScaleWatts * 2)])
    #expect(r.gauge == .value(1.6 / WingReading.aneFullScaleWatts))
    #expect(r.valueText == "1.6W")
    #expect(r.trend == [1.0])
    #expect(r.level == LoadLevel.make(1.6 / WingReading.aneFullScaleWatts))
}

@Test func aneUnavailableIsQuietNA() {
    let s = SystemSnapshot(timestamp: t0, errors: ["ane": "CLPC unavailable"])
    let r = WingReading.make(.ane, latest: s, samples: [])
    #expect(r.gauge == .unavailable)
    #expect(r.valueText == "n/a")
    #expect(r.accessibilityText.contains("CLPC unavailable"))
}

@Test func aneWithoutPowerShowsActivityOnly() {
    let s = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .active, powerWatts: nil, source: .unavailable),
                           errors: ["ane": "no counters"])
    #expect(WingReading.make(.ane, latest: s, samples: []).gauge == .activity(isActive: true))
    let idle = SystemSnapshot(timestamp: t0, ane: ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable))
    #expect(WingReading.make(.ane, latest: idle, samples: []).gauge == .activity(isActive: false))
}

@Test func rateReadingSumsAndUsesLogGauge() {
    let s = SystemSnapshot(timestamp: t0, network: NetworkMetrics(rxBytesPerSec: 900_000, txBytesPerSec: 100_000, interfaces: []))
    let history = [HistorySample(time: t0, netRxBytesPerSec: 150_000, netTxBytesPerSec: 50_000),
                   HistorySample(time: t0 + 1, netRxBytesPerSec: 50_000, netTxBytesPerSec: nil),
                   HistorySample(time: t0 + 2, netRxBytesPerSec: 50_000, netTxBytesPerSec: 50_000)]
    let r = WingReading.make(.network, latest: s, samples: history)
    #expect(r.gauge == .value(0.5))   // 1 MB/s は 1 KB/s〜1 GB/s の対数でちょうど中央
    #expect(r.valueText == "1.0M")
    #expect(r.level == nil)
    #expect(r.trend == [1.0, nil, 0.5])
}

@Test func rateTrendHasAMinimumScale() {
    let history = [HistorySample(time: t0, diskReadBytesPerSec: 10_000, diskWriteBytesPerSec: 0)]
    let s = SystemSnapshot(timestamp: t0, disk: DiskMetrics(availableBytes: 1, totalBytes: 2, readBytesPerSec: 10_000,
                                                            writeBytesPerSec: 0, isAccessing: false))
    #expect(WingReading.make(.disk, latest: s, samples: history).trend == [0.1])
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

@Test func sparklineBreaksAtGapsAndRightAligns() {
    let rect = CGRect(x: 0, y: 0, width: 29, height: 10)
    // 30 点の枠に 3 点だけ: 右端の 3 点（x = 27, 28, 29）に置く。真ん中が欠けると 2 本の短い線になる。
    let path = SparklineShape(values: [0, nil, 1], capacity: 30, closed: false).path(in: rect)
    #expect(path.boundingRect.minX == 26.5)
    #expect(path.boundingRect.maxX == 29.5)
    #expect(SparklineShape(values: [], capacity: 30, closed: false).path(in: rect).isEmpty)
    // 塗りは 2 点以上の連なりだけ。
    #expect(SparklineShape(values: [0.5], capacity: 30, closed: true).path(in: rect).isEmpty)
}

@Test func memoryAndSwapReadings() {
    let m = MemoryMetrics(totalBytes: 16_000_000_000, usedBytes: 8_000_000_000, appBytes: 4_000_000_000,
                          wiredBytes: 2_000_000_000, compressedBytes: 2_000_000_000,
                          swapUsedBytes: 1_000_000_000, swapTotalBytes: 4_000_000_000, pressure: .warning)
    let snap = SystemSnapshot(timestamp: Date(), memory: m)
    let mem = WingReading.make(.memory, latest: snap, samples: [HistorySample(snap)])
    #expect(mem.gauge == .value(0.5))
    #expect(mem.level == .elevated)   // 色はメモリプレッシャーで決まる
    let swap = WingReading.make(.swap, latest: snap, samples: [HistorySample(snap)])
    #expect(swap.gauge == .value(0.25))
    #expect(swap.valueText == "1.0G")
    // スワップ領域が 0 のときは 0（0 除算しない）
    var none = m; none.swapUsedBytes = 0; none.swapTotalBytes = 0
    #expect(WingReading.make(.swap, latest: SystemSnapshot(timestamp: Date(), memory: none), samples: []).gauge == .value(0))
    // 取れないとき
    let missing = SystemSnapshot(timestamp: Date(), errors: ["memory": "x"])
    #expect(WingReading.make(.memory, latest: missing, samples: []).gauge == .unavailable)
}
