import Testing
import Foundation
@testable import SiCCore

/// 決まった順に読み取り結果を返す偽の電力プロバイダー。
private final class ScriptedPowerProvider: ANEPowerProvider {
    private var readings: [ANEPowerReading]
    init(_ readings: [ANEPowerReading]) { self.readings = readings }
    func read() -> ANEPowerReading { readings.isEmpty ? .unavailable(reason: "script ended") : readings.removeFirst() }
}

@Suite struct ANEMetricsBuilderTests {
    private let threshold = ANECollector.activePowerThresholdWatts

    @Test func wattsAboveThresholdIsActive() {
        let m = ANEMetricsBuilder.metrics(for: .watts(1.0), powerState: { 0 }, activeThresholdWatts: threshold)
        #expect(m == ANEMetrics(activity: .active, powerWatts: 1.0, source: .clpc))
    }

    @Test func wattsAtOrBelowThresholdIsIdleEvenIfPowerStateIsOn() {
        // 電源状態は使用後しばらく 1 のまま残るので、電力が取れているときは電力で判定する。
        let m = ANEMetricsBuilder.metrics(for: .watts(0.01), powerState: { 1 }, activeThresholdWatts: threshold)
        #expect(m == ANEMetrics(activity: .idle, powerWatts: 0.01, source: .clpc))
        let edge = ANEMetricsBuilder.metrics(for: .watts(threshold), powerState: { 1 }, activeThresholdWatts: threshold)
        #expect(edge.activity == .idle)
    }

    @Test func baselineUsesPowerStateAndNoWatts() {
        let m = ANEMetricsBuilder.metrics(for: .baseline, powerState: { 1 }, activeThresholdWatts: threshold)
        #expect(m == ANEMetrics(activity: .active, powerWatts: nil, source: .clpc))
    }

    @Test(arguments: [(Int?.some(0), ANEActivity.idle), (1, .active), (nil, .unknown), (-1, .unknown)])
    func unavailableFallsBackToPowerState(state: Int?, expected: ANEActivity) {
        let m = ANEMetricsBuilder.metrics(for: .unavailable(reason: "x"), powerState: { state }, activeThresholdWatts: threshold)
        #expect(m == ANEMetrics(activity: expected, powerWatts: nil, source: .unavailable, unavailableReason: "x"))
    }

    @Test func errorMessagePropagatesOnlyWhenUnavailableWithReason() {
        let off = ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable, unavailableReason: "ID mismatch")
        #expect(ANEMetricsBuilder.errorMessage(for: off) == "ID mismatch")
        #expect(ANEMetricsBuilder.errorMessage(for: ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable)) == nil)
        #expect(ANEMetricsBuilder.errorMessage(for: ANEMetrics(activity: .idle, powerWatts: 0.1, source: .clpc, unavailableReason: "stale")) == nil)
        #expect(ANEMetricsBuilder.errorMessage(for: nil) == nil)
    }

    @Test func jsonRoundTripAndBackwardCompatibility() throws {
        let m = ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable, unavailableReason: "counters stalled")
        #expect(try JSONDecoder().decode(ANEMetrics.self, from: JSONEncoder().encode(m)) == m)
        let old = Data(#"{"activity":"idle","source":"unavailable"}"#.utf8)
        let decoded = try JSONDecoder().decode(ANEMetrics.self, from: old)
        #expect(decoded.unavailableReason == nil)
    }
}

@Suite struct ANECollectorTests {
    @Test func collectorMapsProviderReadings() async throws {
        let collector = ANECollector(
            powerProvider: ScriptedPowerProvider([.baseline, .watts(1.5), .unavailable(reason: "stalled")]),
            readPowerState: { 0 }
        )
        #expect(try await collector.sample() == ANEMetrics(activity: .idle, powerWatts: nil, source: .clpc))
        #expect(try await collector.sample() == ANEMetrics(activity: .active, powerWatts: 1.5, source: .clpc))
        #expect(try await collector.sample() == ANEMetrics(activity: .idle, powerWatts: nil, source: .unavailable, unavailableReason: "stalled"))
    }

    @Test func unavailableProviderAlwaysReportsUnavailable() async throws {
        let collector = ANECollector(powerProvider: UnavailableANEPowerProvider(reason: "no table"), readPowerState: { nil })
        #expect(try await collector.sample() == ANEMetrics(activity: .unknown, powerWatts: nil, source: .unavailable, unavailableReason: "no table"))
    }

    /// 実機（作者の M4 / macOS 27）でだけ動く。CLPC の購読が sudo なしで値を返すこと。
    @Test(.enabled(if: ANEHardware.hasKnownCLPCTable, "needs AppleT8132CLPC on macOS 27"))
    func liveCLPCReadsWatts() async throws {
        let collector = ANECollector()
        let first = try await collector.sample()
        #expect(first.source == .clpc)
        #expect(first.powerWatts == nil)
        try await Task.sleep(for: .milliseconds(500))
        let second = try await collector.sample()
        #expect(second.source == .clpc)
        let watts = try #require(second.powerWatts)
        #expect(watts >= 0 && watts < 50)
    }
}

private enum ANEHardware {
    static var hasKnownCLPCTable: Bool {
        guard let service = try? CLPCService.find() else { return false }
        let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return CLPCChannelTable.lookup(driverBundleID: service.bundleID, osMajorVersion: os) != nil
    }
}
