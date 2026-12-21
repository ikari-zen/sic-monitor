import Foundation
import SiCCore
import Testing
@testable import SiCApp

@Test func gemIsDullAndStillAtZero() {
    let s = GemStyle.make(fraction: 0)
    #expect(s.brightness == GemStyle.minimumBrightness)
    #expect(s.fire == 0)
    #expect(s.glintCount == 0)
    #expect(s.twinkleHz == 0)
    #expect(!s.isAnimated)
}

@Test func lowLoadStaysStaticBelowThreshold() {
    let s = GemStyle.make(fraction: 0.15)
    #expect(s.glintCount == 0)
    #expect(!s.isAnimated)
    #expect(s.fire > 0 && s.fire < 0.2)
    #expect(GemStyle.make(fraction: 0.299).isAnimated == false)
    #expect(GemStyle.make(fraction: GemStyle.animationThreshold).isAnimated)
}

@Test func gemGetsStrongerWithLoad() {
    let fractions = [0.0, 0.15, 0.4, 0.7, 0.95, 1.0]
    let styles = fractions.map { GemStyle.make(fraction: $0) }
    for (a, b) in zip(styles, styles.dropFirst()) {
        #expect(a.brightness <= b.brightness)
        #expect(a.fire <= b.fire)
        #expect(a.glintCount <= b.glintCount)
        #expect(a.twinkleHz <= b.twinkleHz)
    }
    #expect(styles.map(\.glintCount) == [0, 0, 1, 3, 4, 4])
    let full = styles.last!
    #expect(full.brightness == 1)
    #expect(full.fire == 1)
    // 瞬きの速さは固定（割合で連続に変えると位相がとぶ）。
    #expect(styles.dropFirst(2).allSatisfy { $0.twinkleHz == GemStyle.animatedTwinkleHz })
}

@Test func gemClampsOutOfRangeAndNaN() {
    #expect(GemStyle.make(fraction: .nan) == GemStyle.make(fraction: 0))
    #expect(GemStyle.make(fraction: nil) == GemStyle.make(fraction: 0))
    #expect(GemStyle.make(fraction: -3) == GemStyle.make(fraction: 0))
    #expect(GemStyle.make(fraction: 7) == GemStyle.make(fraction: 1))
    #expect(GemStyle.make(fraction: .infinity) == GemStyle.make(fraction: 0))
}

@Test func waitingAndUnavailableAreQuietAndIgnoreFraction() {
    let waiting = GemStyle.make(fraction: 1, state: .waiting)
    let missing = GemStyle.make(fraction: 1, state: .unavailable)
    for s in [waiting, missing] {
        #expect(s.fire == 0)
        #expect(s.glintCount == 0)
        #expect(!s.isAnimated)
    }
    #expect(waiting.brightness < missing.brightness)
    #expect(missing.brightness < GemStyle.make(fraction: 0).brightness)
}

@Test func gemStyleFromGauge() {
    #expect(GemStyle.make(gauge: .value(0.7)) == GemStyle.make(fraction: 0.7))
    #expect(GemStyle.make(gauge: .activity(isActive: true)) == GemStyle.make(fraction: GemStyle.activeFraction))
    #expect(GemStyle.make(gauge: .activity(isActive: true)).isAnimated)
    #expect(GemStyle.make(gauge: .activity(isActive: false)) == GemStyle.make(fraction: 0))
    #expect(GemStyle.make(gauge: .unavailable) == GemStyle.make(fraction: nil, state: .unavailable))
    #expect(GemStyle.make(gauge: .waiting) == GemStyle.make(fraction: nil, state: .waiting))
}

@Test func gemStyleFollowsReadingsOfEveryMetric() {
    // どの項目でも、WingReading のゲージから同じ対応で宝石が決まる（ディスク・ネットワークは対数目盛りの割合）。
    let s = SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0),
                           network: NetworkMetrics(rxBytesPerSec: 1_000_000, txBytesPerSec: 0, interfaces: []))
    let r = WingReading.make(.network, latest: s)
    #expect(GemStyle.make(gauge: r.gauge) == GemStyle.make(fraction: 0.5))
    #expect(GemStyle.make(gauge: WingReading.make(.cpu, latest: nil).gauge).glintCount == 0)
}

@Test func gemFireWheelWrapsAround() {
    #expect(GemPainter.fireColor(0) == GemRGB(Palette.gemFire[0]))
    #expect(GemPainter.fireColor(Double(Palette.gemFire.count)) == GemPainter.fireColor(0))
    #expect(GemPainter.fireColor(-1) == GemPainter.fireColor(Double(Palette.gemFire.count) - 1))
    #expect(GemPainter.fireColor(2) == GemRGB(Palette.gemFire[2]))
}

@Test func sevenItemsFitInTheNotchWings() {
    // 実機の片側 663.5pt に 4 項目、7 項目全部でも左 4・右 3 が収まる。
    #expect(WingLayout.width(forItemCount: 4) < 663.5)
    #expect(WingLayout.capacity(forAvailableWidth: 663.5) >= 4)
    #expect(WingLayout.make(selection: WingMetric.allCases, availableLeft: 663.5, availableRight: 663.5)
            == WingLayout(left: [.cpu, .gpu, .ane, .memory], right: [.swap, .disk, .network]))
    // 宝石の枠は項目の幅と高さ 32pt に収まる。
    #expect(Metrics.wingGemCanvas.width < WingLayout.itemWidth)
    #expect(Metrics.wingGemCanvas.height <= 32)
}

@Test func demoLoadArgumentParsing() {
    #expect(DemoLoad.fraction(from: ["app"]) == nil)
    #expect(DemoLoad.fraction(from: ["app", "--demo-load=1.0"]) == 1.0)
    #expect(DemoLoad.fraction(from: ["--demo-load=0"]) == 0)
    #expect(DemoLoad.fraction(from: ["--demo-load=2"]) == nil)
    #expect(DemoLoad.fraction(from: ["--demo-load=abc"]) == nil)
    #expect(DemoLoad.fraction(from: ["--demo-load=nan"]) == nil)
    let r = WingReading.make(.cpu, latest: nil).demo(0.5)
    #expect(r.gauge == .value(0.5))
    #expect(r.accessibilityText == "CPU 50%")
    let disk = WingReading.make(.disk, latest: nil)
    #expect(disk.demo(0.5) == disk)
}

@Test func twinklePhaseDoesNotJumpWhenFractionMoves() {
    // 割合が少し動いても、同じ時刻の瞬きの強さは変わらない（速さが割合に依らない）。
    for t in stride(from: 0.0, through: 120.0, by: 7.3) {
        let a = GemStyle.make(fraction: 0.50), b = GemStyle.make(fraction: 0.51)
        #expect(a.twinkleHz == b.twinkleHz)
        #expect(GemPainter.twinkle(time: t, hz: a.twinkleHz, phase: 0.37) == GemPainter.twinkle(time: t, hz: b.twinkleHz, phase: 0.37))
    }
    // 1 コマ（1/12 秒）の間の変化は小さい（ちらつかない）。
    let hz = GemStyle.animatedTwinkleHz
    let step = abs(GemPainter.twinkle(time: 1.0 + 1.0 / 12, hz: hz, phase: 0) - GemPainter.twinkle(time: 1.0, hz: hz, phase: 0))
    #expect(step < 0.8)
    // 強さは 0.2〜1。
    #expect((0..<100).allSatisfy { (0.2...1.0).contains(GemPainter.twinkle(time: Double($0) * 0.13, hz: hz, phase: 0.71)) })
}

@Test func memoryGemFollowsPressureNotUsage() {
    #expect(GemStyle.memory(level: nil) == GemStyle.make(fraction: 0))
    #expect(GemStyle.memory(level: .normal) == GemStyle.make(fraction: 0))
    let warning = GemStyle.memory(level: .elevated)
    #expect(warning.glintCount == 2 && warning.isAnimated)
    #expect(warning.warmth == GemStyle.warningWarmth)
    let critical = GemStyle.memory(level: .high)
    #expect(critical.glintCount == 4 && critical.isAnimated)
    #expect(critical.warmth == 1)
    #expect(critical.warmth > warning.warmth && critical.fire > warning.fire && warning.fire == GemStyle.warningFire)
    #expect(GemStyle.make(fraction: 0.5).warmth == 0)
    // 使用率が 95% でも、プレッシャーが通常なら静止。
    let m = MemoryMetrics(totalBytes: 100, usedBytes: 95, appBytes: 0, wiredBytes: 0, compressedBytes: 0,
                          swapUsedBytes: nil, swapTotalBytes: nil, pressure: .normal)
    let calm = WingReading.make(.memory, latest: SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0), memory: m))
    #expect(calm.gauge == .value(0.95))
    #expect(GemStyle.make(reading: calm) == GemStyle.make(fraction: 0))
    #expect(calm.pressureMarker == "")
    var hot = m; hot.pressure = .critical
    let crit = WingReading.make(.memory, latest: SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0), memory: hot))
    #expect(crit.pressureMarker == "!!" && crit.accessibilityText.hasSuffix("プレッシャー危険"))
    #expect(GemStyle.make(reading: crit) == critical)
}

@Test func aneGemIsMoreSensitiveButGaugeIsUnchanged() {
    #expect(GemStyle.aneSensitivity(0) == 0)
    #expect(abs(GemStyle.aneSensitivity(1.6 / WingReading.aneFullScaleWatts) - 0.447) < 0.001)
    #expect(GemStyle.aneSensitivity(1) == 1)
    #expect(GemStyle.aneSensitivity(.nan) == 0)
    #expect(GemStyle.aneSensitivity(-1) == 0)
    #expect(GemStyle.aneSensitivity(5) == 1)
    let s = SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0), ane: ANEMetrics(activity: .active, powerWatts: 1.6, source: .clpc))
    let r = WingReading.make(.ane, latest: s)
    #expect(r.gauge == .value(0.2))   // ゲージは変えない
    let style = GemStyle.make(reading: r)
    #expect(style.isAnimated && (1...2).contains(style.glintCount))
    #expect(GemStyle.make(fraction: 0.2).glintCount == 0)
}

@Test func lineColorsAreReadableOnBlackAndDistinct() {
    for m in WingMetric.allCases {
        let c = GemRGB(Palette.gemLine(for: m))
        #expect(c.contrastOnBlack >= 4.5, "\(m)")
    }
    // 既定の 4 項目は、色相だけでなく明るさにも差がある（青が最も暗く、ミントが最も明るい）。
    let lum = [WingMetric.cpu, .gpu, .ane, .memory].map { GemRGB(Palette.gemLine(for: $0)).luminance }
    #expect(lum.min() == lum[0] && lum.max() == lum[3])
    for i in 0..<lum.count { for j in (i + 1)..<lum.count { #expect(abs(lum[i] - lum[j]) > 0.05) } }
    let all = WingMetric.allCases.map { Palette.gemLine(for: $0) }
    #expect(Set(all).count == all.count)
}

@Test func lineSaturationFollowsStateAndLoad() {
    let idle = GemStyle.make(fraction: 0), busy = GemStyle.make(fraction: 1)
    #expect(idle.lineSaturation == GemStyle.minimumLineSaturation)
    #expect(busy.lineSaturation == 1)
    #expect(GemStyle.make(fraction: 0.5).lineSaturation > idle.lineSaturation)
    #expect(GemStyle.make(fraction: .nan).lineSaturation == GemStyle.minimumLineSaturation)
    let waiting = GemStyle.make(fraction: nil, state: .waiting), missing = GemStyle.make(fraction: nil, state: .unavailable)
    #expect(missing.lineSaturation < waiting.lineSaturation && waiting.lineSaturation < idle.lineSaturation)
}

@Test func lineColorKeepsTheResourceHueAndDesaturates() {
    let full = GemStyle.lineColor(for: .cpu, style: GemStyle.make(fraction: 1))
    #expect(full == GemRGB(Palette.gemLine(for: .cpu)))
    let dull = GemStyle.lineColor(for: .cpu, style: GemStyle.make(fraction: 0))
    #expect(dull.b > dull.r)                      // 青みは残る
    #expect(dull.b - dull.r < full.b - full.r)    // 彩度は落ちる
    let gray = GemStyle.lineColor(for: .cpu, style: GemStyle.make(fraction: nil, state: .unavailable))
    #expect(abs(gray.b - gray.r) < (full.b - full.r) * 0.2)
    // 4 つの項目は、くすんだ状態でも線の色が互いに違う。
    let dulls = [WingMetric.cpu, .gpu, .ane, .memory].map { GemStyle.lineColor(for: $0, style: idleStyle) }
    for i in 0..<dulls.count { for j in (i + 1)..<dulls.count { #expect(dulls[i] != dulls[j]) } }
}

private let idleStyle = GemStyle.make(fraction: 0)

@Test func memoryPressureLineColorWinsOverMint() {
    let normal = GemStyle.lineColor(for: .memory, style: GemStyle.memory(level: nil))
    #expect(normal.g > normal.r)   // ミント
    let warning = GemStyle.lineColor(for: .memory, style: GemStyle.memory(level: .elevated))
    #expect(close(warning, GemRGB(Palette.gemWarning)))
    let critical = GemStyle.lineColor(for: .memory, style: GemStyle.memory(level: .high))
    #expect(close(critical, GemRGB(Palette.gemCritical)))
}

private func close(_ a: GemRGB, _ b: GemRGB) -> Bool { abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 1e-9 }
