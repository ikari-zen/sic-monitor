import Foundation
import Testing
@testable import SiCCore

private let t0 = Date(timeIntervalSince1970: 1_000_000)

private func snap(cpu: Double? = nil, availableGB: Double? = nil) -> SystemSnapshot {
    SystemSnapshot(
        timestamp: t0,
        cpu: cpu.map { CPUMetrics(overall: $0, efficiency: nil, performance: nil, cores: []) },
        disk: availableGB.map {
            DiskMetrics(availableBytes: Int64($0 * 1_000_000_000), totalBytes: 500_000_000_000,
                        readBytesPerSec: 0, writeBytesPerSec: 0, isAccessing: false)
        })
}

private func cpuRule(duration: Double = 10, cooldown: Double = 300) -> AlertRule {
    AlertRule(id: "cpu", metric: .cpu, comparison: .above, threshold: 90,
              durationSeconds: duration, cooldownSeconds: cooldown, enabled: true)
}

@Suite struct AlertEngineTests {
    @Test func firesAfterSustainedExceed() {
        var e = AlertEngine(rules: [cpuRule()])
        #expect(e.evaluate(snap(cpu: 0.95), now: t0).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 9).isEmpty)
        let ev = e.evaluate(snap(cpu: 0.95), now: t0 + 10)
        #expect(ev.count == 1)
        #expect(ev.first?.ruleID == "cpu")
        #expect(abs((ev.first?.value ?? 0) - 95) < 1e-9)
    }

    @Test func dropBelowResetsDuration() {
        var e = AlertEngine(rules: [cpuRule()])
        _ = e.evaluate(snap(cpu: 0.95), now: t0)
        _ = e.evaluate(snap(cpu: 0.5), now: t0 + 8)
        _ = e.evaluate(snap(cpu: 0.95), now: t0 + 9)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 15).isEmpty)   // 継続は 6 秒
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 19).count == 1)
    }

    @Test func cooldownSuppressesThenReFires() {
        var e = AlertEngine(rules: [cpuRule(duration: 0, cooldown: 300)])
        #expect(e.evaluate(snap(cpu: 0.95), now: t0).count == 1)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 299).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 300).count == 1)
    }

    @Test func cooldownSurvivesDipBelow() {
        var e = AlertEngine(rules: [cpuRule(duration: 0, cooldown: 300)])
        _ = e.evaluate(snap(cpu: 0.95), now: t0)
        _ = e.evaluate(snap(cpu: 0.1), now: t0 + 5)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 10).isEmpty)
    }

    @Test func missingMetricResetsDuration() {
        var e = AlertEngine(rules: [cpuRule()])
        _ = e.evaluate(snap(cpu: 0.95), now: t0)
        _ = e.evaluate(SystemSnapshot(timestamp: t0, errors: ["cpu": "x"]), now: t0 + 5)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 10).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 20).count == 1)
    }

    @Test func belowComparison() {
        let rule = AlertRule(id: "disk", metric: .diskAvailableBytes, comparison: .below, threshold: 10,
                             durationSeconds: 0, enabled: true)
        var e = AlertEngine(rules: [rule])
        #expect(e.evaluate(snap(availableGB: 50), now: t0).isEmpty)
        #expect(e.evaluate(snap(availableGB: 9.9), now: t0 + 1).count == 1)
    }

    @Test func disabledRuleNeverFires() {
        var r = cpuRule(duration: 0); r.enabled = false
        var e = AlertEngine(rules: [r])
        #expect(e.evaluate(snap(cpu: 1.0), now: t0).isEmpty)
    }

    @Test func defaultsAreAllOff() {
        #expect(AlertDefaults.rules.allSatisfy { !$0.enabled })
        #expect(Set(AlertDefaults.rules.map(\.id)) == ["cpu", "gpu", "disk"])
    }

    @Test func updateKeepsStateOfUnchangedRules() {
        var e = AlertEngine(rules: [cpuRule()])
        _ = e.evaluate(snap(cpu: 0.95), now: t0)
        e.update(rules: [cpuRule()])
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 10).count == 1)
        e.update(rules: [cpuRule(duration: 20)])   // 変更でリセット
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 11).isEmpty)
    }
}

@Suite struct AlertConfigStoreTests {
    private func tempStore() -> AlertConfigStore {
        AlertConfigStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("sic-alert-test-\(UUID().uuidString)/alerts.json"))
    }

    @Test func missingFileReturnsDefaultsWithoutWriting() throws {
        let s = tempStore()
        #expect(try s.load() == AlertConfig())
        #expect(!s.exists)
    }

    @Test func roundTrip() throws {
        let s = tempStore()
        defer { try? FileManager.default.removeItem(at: s.url.deletingLastPathComponent()) }
        var c = AlertConfig()
        c.rules[0].enabled = true
        c.rules[0].threshold = 80
        c.rules.append(AlertRule(id: "w", metric: .aneWatts, comparison: .above, threshold: 2, enabled: true))
        try s.save(c)
        #expect(try s.load() == c)
    }

    @Test func corruptedFileThrowsAndIsNotOverwritten() throws {
        let s = tempStore()
        defer { try? FileManager.default.removeItem(at: s.url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: s.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: s.url)
        #expect(throws: AlertConfigError.self) { try s.load() }
        #expect(try String(contentsOf: s.url, encoding: .utf8) == "{ broken")
    }

    @Test func duplicateIDRejected() {
        var c = AlertConfig()
        c.rules.append(c.rules[0])
        #expect(throws: AlertConfigError.self) { try AlertConfigStore.validate(c) }
    }
}
