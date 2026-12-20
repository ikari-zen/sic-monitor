import Foundation
import IOKit

/// ANE（NPU）の電力と稼働。
/// 電力は AppleCLPC の Energy Counters（ID 直指定、sudo 不要）。取れないときは H11ANEIn の電源状態で稼働/待機だけを返す。
/// 最初の sample() は基準を取るだけで、powerWatts は nil（2 回目から実測）。
public actor ANECollector {
    /// これを超えたら active。仮の値（実機の待機時は 0〜10mW、Vision 実行中は 0.8〜1.1W だった。docs/spikes/ane-clpc.md）。
    static let activePowerThresholdWatts = 0.05

    private let powerProvider: any ANEPowerProvider
    private let readPowerState: @Sendable () -> Int?

    public init() {
        self.powerProvider = CLPCANEPowerProvider.makeForCurrentSystem()
        self.readPowerState = H11ANEPowerState.current
    }

    init(powerProvider: sending any ANEPowerProvider, readPowerState: @escaping @Sendable () -> Int?) {
        self.powerProvider = powerProvider
        self.readPowerState = readPowerState
    }

    public func sample() throws -> ANEMetrics {
        ANEMetricsBuilder.metrics(
            for: powerProvider.read(),
            powerState: readPowerState,
            activeThresholdWatts: Self.activePowerThresholdWatts
        )
    }
}

/// 読み取り結果から ANEMetrics を組み立てる（純関数）。
enum ANEMetricsBuilder {
    static func metrics(
        for reading: ANEPowerReading,
        powerState: () -> Int?,
        activeThresholdWatts: Double
    ) -> ANEMetrics {
        switch reading {
        case .watts(let watts):
            ANEMetrics(activity: watts > activeThresholdWatts ? .active : .idle, powerWatts: watts, source: .clpc)
        case .baseline:
            ANEMetrics(activity: activity(forPowerState: powerState()), powerWatts: nil, source: .clpc)
        case .unavailable(let reason):
            ANEMetrics(activity: activity(forPowerState: powerState()), powerWatts: nil, source: .unavailable,
                       unavailableReason: reason)
        }
    }

    /// `errors["ane"]` に入れる文字列。`ane` 自体は残す。理由が無い、または取れているときは nil。
    static func errorMessage(for metrics: ANEMetrics?) -> String? {
        guard let metrics, metrics.source == .unavailable else { return nil }
        return metrics.unavailableReason
    }

    /// H11ANEIn の CurrentPowerState（MaxPowerState=1）: 0 = idle、1 以上 = active、読めない = unknown。
    static func activity(forPowerState state: Int?) -> ANEActivity {
        guard let state, state >= 0 else { return .unknown }
        return state == 0 ? .idle : .active
    }
}

/// H11ANEIn の IOPowerManagement.CurrentPowerState を読む（IOKit、sudo 不要）。
/// 注意: 使用後しばらく 1 のまま残ることがある（実機で、電力 10mW 程度のまま 1 を観測）。電力より粗い。
enum H11ANEPowerState {
    @Sendable static func current() -> Int? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("H11ANEIn"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let property = IORegistryEntryCreateCFProperty(service, "IOPowerManagement" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        guard let pm = property as? [String: Any] else { return nil }
        return (pm["CurrentPowerState"] as? NSNumber)?.intValue
    }
}
