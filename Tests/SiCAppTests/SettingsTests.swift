import Foundation
import SiCCore
import Testing
@testable import SiCApp

/// テストごとに使い捨ての suite を作り、終わったら消す。
private func withTemporaryDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
    let suite = "SiCAppTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
}

@Test func notchMetricsDefaultToCPUGPUANEMemory() {
    withTemporaryDefaults { d in
        #expect(NotchSettingsStore.loadNotchMetrics(from: d) == WingMetric.defaultSelection)
    }
}

@Test func notchMetricsRoundTripInDeclarationOrder() {
    withTemporaryDefaults { d in
        NotchSettingsStore.saveNotchMetrics([.network, .cpu, .disk, .cpu], to: d)
        #expect(d.array(forKey: NotchSettingsStore.notchMetricsKey) as? [String] == ["cpu", "disk", "network"])
        #expect(NotchSettingsStore.loadNotchMetrics(from: d) == [.cpu, .disk, .network])
    }
}

@Test func notchMetricsIgnoreUnknownAndFallBackWhenEmpty() {
    withTemporaryDefaults { d in
        d.set(["gpu", "bogus"], forKey: NotchSettingsStore.notchMetricsKey)
        #expect(NotchSettingsStore.loadNotchMetrics(from: d) == [.gpu])
        d.set([String](), forKey: NotchSettingsStore.notchMetricsKey)
        #expect(NotchSettingsStore.loadNotchMetrics(from: d) == WingMetric.defaultSelection)
        d.set("cpu", forKey: NotchSettingsStore.notchMetricsKey)   // 型が違う
        #expect(NotchSettingsStore.loadNotchMetrics(from: d) == WingMetric.defaultSelection)
    }
}

@MainActor
@Test func settingsModelPersistsAndKeepsAtLeastOne() {
    withTemporaryDefaults { d in
        let m = SettingsModel(defaults: d)
        m.setShown(.swap, true)
        #expect(m.notchMetrics == [.cpu, .gpu, .ane, .memory, .swap])
        for metric: WingMetric in [.cpu, .gpu, .memory, .swap] { m.setShown(metric, false) }
        #expect(m.notchMetrics == [.ane])
        #expect(!m.canHide(.ane))
        #expect(m.canHide(.cpu))
        m.setShown(.ane, false)   // 最後の 1 つは外れない
        #expect(m.notchMetrics == [.ane])
        // 次回起動（作り直し）でも残る。
        #expect(SettingsModel(defaults: d).notchMetrics == [.ane])
    }
}

@Test func appDefaultsUseStandardOnlyInsideTheApp() {
    #expect(NotchSettingsStore.appDefaults(bundleIdentifier: AppIdentity.bundleIdentifier) === UserDefaults.standard)
    #expect(NotchSettingsStore.appDefaults(bundleIdentifier: nil) !== UserDefaults.standard)
}
