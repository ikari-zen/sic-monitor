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

/// 1 秒ごとに [from, to] を評価し、出たイベントをすべて返す（評価間隔の上限 1 秒を模す）。
private func tick(_ e: inout AlertEngine, _ s: SystemSnapshot, from: Int, to: Int) -> [AlertEvent] {
    (from...to).flatMap { e.evaluate(s, now: t0 + Double($0)) }
}

@Suite struct AlertEngineTests {
    @Test func firesAfterSustainedExceed() {
        var e = AlertEngine(rules: [cpuRule()])
        #expect(tick(&e, snap(cpu: 0.95), from: 0, to: 9).isEmpty)
        let ev = e.evaluate(snap(cpu: 0.95), now: t0 + 10)
        #expect(ev.count == 1)
        #expect(ev.first?.ruleID == "cpu")
        #expect(abs((ev.first?.value ?? 0) - 95) < 1e-9)
    }

    @Test func dropBelowResetsDuration() {
        var e = AlertEngine(rules: [cpuRule()])
        _ = tick(&e, snap(cpu: 0.95), from: 0, to: 7)
        _ = e.evaluate(snap(cpu: 0.5), now: t0 + 8)
        #expect(tick(&e, snap(cpu: 0.95), from: 9, to: 18).isEmpty)   // 継続は 9 秒
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 19).count == 1)
    }

    @Test func cooldownSuppressesThenReFires() {
        var e = AlertEngine(rules: [cpuRule(duration: 0, cooldown: 300)])
        #expect(e.evaluate(snap(cpu: 0.95), now: t0).count == 1)
        #expect(tick(&e, snap(cpu: 0.95), from: 1, to: 299).isEmpty)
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
        _ = tick(&e, snap(cpu: 0.95), from: 0, to: 4)
        _ = e.evaluate(SystemSnapshot(timestamp: t0, errors: ["cpu": "x"]), now: t0 + 5)
        #expect(tick(&e, snap(cpu: 0.95), from: 6, to: 14).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 16).count == 1)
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
        _ = tick(&e, snap(cpu: 0.95), from: 0, to: 4)
        e.update(rules: [cpuRule()])
        #expect(tick(&e, snap(cpu: 0.95), from: 5, to: 10).count == 1)
        e.update(rules: [cpuRule(duration: 20)])   // 変更でリセット
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 11).isEmpty)
    }

    @Test func sleepGapResetsDuration() {
        var e = AlertEngine(rules: [cpuRule(duration: 10)])
        _ = tick(&e, snap(cpu: 0.95), from: 0, to: 2)
        // 1 時間のスリープ。復帰直後は通知されず、そこから 10 秒数え直す。
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 3600).isEmpty)
        #expect(tick(&e, snap(cpu: 0.95), from: 3601, to: 3609).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 3610).count == 1)
    }

    @Test func gapAtLimitKeepsDurationButBeyondResets() {
        var e = AlertEngine(rules: [cpuRule(duration: 10)])
        _ = e.evaluate(snap(cpu: 0.95), now: t0)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + AlertEngine.maxEvaluationGapSeconds).isEmpty)
        // 上限ちょうどの空きは継続（t0 から 10 秒で発火）
        #expect(tick(&e, snap(cpu: 0.95), from: 4, to: 9).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 10).count == 1)
        var f = AlertEngine(rules: [cpuRule(duration: 10)])
        _ = f.evaluate(snap(cpu: 0.95), now: t0)
        _ = f.evaluate(snap(cpu: 0.95), now: t0 + AlertEngine.maxEvaluationGapSeconds + 0.5)   // 超過: リセット
        #expect(tick(&f, snap(cpu: 0.95), from: 4, to: 13).isEmpty)
    }

    @Test func clockRewindResetsDuration() {
        var e = AlertEngine(rules: [cpuRule(duration: 10)])
        _ = tick(&e, snap(cpu: 0.95), from: 100, to: 108)
        _ = e.evaluate(snap(cpu: 0.95), now: t0 + 50)   // 時計が戻った
        #expect(tick(&e, snap(cpu: 0.95), from: 51, to: 59).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 60).count == 1)
    }

    @Test func clockRewindClampsCooldownBaselineInsteadOfClearing() {
        var e = AlertEngine(rules: [cpuRule(duration: 0, cooldown: 300)])
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 + 1000).count == 1)
        // 時計が 1 時間戻った。クールダウンは解除されず、now を基準に 300 秒。
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 - 2600).isEmpty)
        #expect(tick(&e, snap(cpu: 0.95), from: -2599, to: -2301).isEmpty)
        #expect(e.evaluate(snap(cpu: 0.95), now: t0 - 2300).count == 1)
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

    @Test func concurrentUpdatesKeepBothChanges() throws {
        let s = tempStore()
        defer { try? FileManager.default.removeItem(at: s.url.deletingLastPathComponent()) }
        let count = 16
        let failures = LockedCounter()
        // 別々の open() を持つスレッドが同時に「読む→変更→書く」。ロックが無いと変更が消える。
        DispatchQueue.concurrentPerform(iterations: count) { i in
            do {
                try s.update { config in
                    config.rules.append(AlertRule(id: "r\(i)", metric: .aneWatts, comparison: .above, threshold: 1, enabled: false))
                }
            } catch { failures.increment() }
        }
        #expect(failures.value == 0)
        let ids = Set(try s.load().rules.map(\.id))
        for i in 0..<count { #expect(ids.contains("r\(i)")) }
        #expect(FileManager.default.fileExists(atPath: s.lockURL.path))
        #expect(s.lockURL.lastPathComponent == "alerts.json.lock")
    }

    @Test func abbreviatesHomeInPaths() {
        #expect(PathDisplay.abbreviatingHome("bad: /Users/someone/Library/x.json: oops", home: "/Users/someone") == "bad: ~/Library/x.json: oops")
        #expect(PathDisplay.abbreviatingHome("/tmp/x", home: "/Users/someone") == "/tmp/x")
        #expect(PathDisplay.abbreviatingHome("/a/b", home: "/") == "/a/b")
        #expect(PathDisplay.abbreviatingHome("/a/b", home: "") == "/a/b")
    }

    @Test func duplicateIDRejected() {
        var c = AlertConfig()
        c.rules.append(c.rules[0])
        #expect(throws: AlertConfigError.self) { try AlertConfigStore.validate(c) }
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@Suite struct CanNotifyTests {
    @Test func requiresBundleIDAndAppExtension() {
        let app = URL(fileURLWithPath: "/Applications/SiC Monitor.app")
        let xctest = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/xctest")
        let xctestBundle = URL(fileURLWithPath: "/tmp/Foo.xctest")
        #expect(AlertNotifier.canNotify(bundleIdentifier: "x.y", bundleURL: app))
        #expect(!AlertNotifier.canNotify(bundleIdentifier: nil, bundleURL: app))
        #expect(!AlertNotifier.canNotify(bundleIdentifier: "com.apple.dt.xctest.tool", bundleURL: xctest))
        #expect(!AlertNotifier.canNotify(bundleIdentifier: "x.y", bundleURL: xctestBundle))
    }
    @Test func notNotifiableUnderTestHost() { #expect(!AlertNotifier.canNotify) }
}
