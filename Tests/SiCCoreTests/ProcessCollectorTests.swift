import Foundation
import Testing
@testable import SiCCore

private func usage(_ pid: Int32, _ name: String = "p", cpu: Double = 0, mem: UInt64 = 0, w: Double = 0) -> ProcessUsage {
    ProcessUsage(pid: pid, name: name, cpuPercent: cpu, footprintBytes: mem,
                 diskReadBytesPerSec: 0, diskWriteBytesPerSec: 0, energyWatts: w)
}

// Apple Silicon の timebase は 125/3（1 tick = 41.67 ns）。
@Test func cpuPercentFromMachTicks() {
    // 1 秒の間に 24,000,000 tick（= 1 秒分）進んだ → 100%
    #expect(ProcessMath.cpuPercent(previousTicks: 100, currentTicks: 24_000_100, numer: 125, denom: 3, elapsedSeconds: 1) == 100)
    // 2 秒の間に 1 秒分 → 50%
    #expect(ProcessMath.cpuPercent(previousTicks: 0, currentTicks: 24_000_000, numer: 125, denom: 3, elapsedSeconds: 2) == 50)
    // マルチスレッドは 100 を超える
    #expect(ProcessMath.cpuPercent(previousTicks: 0, currentTicks: 72_000_000, numer: 125, denom: 3, elapsedSeconds: 1) == 300)
}

@Test func cpuPercentGuards() {
    #expect(ProcessMath.cpuPercent(previousTicks: 10, currentTicks: 5, numer: 1, denom: 1, elapsedSeconds: 1) == 0)   // 巻き戻り
    #expect(ProcessMath.cpuPercent(previousTicks: 0, currentTicks: 5, numer: 1, denom: 1, elapsedSeconds: 0) == 0)
    #expect(ProcessMath.cpuPercent(previousTicks: 0, currentTicks: 5, numer: 1, denom: 1, elapsedSeconds: .nan) == 0)
    #expect(ProcessMath.cpuPercent(previousTicks: 0, currentTicks: 5, numer: 1, denom: 0, elapsedSeconds: 1) == 0)
}

@Test func wattsFromNanojoules() {
    #expect(ProcessMath.watts(previousNanojoules: 0, currentNanojoules: 4_000_000_000, elapsedSeconds: 2) == 2)
    #expect(ProcessMath.watts(previousNanojoules: 9, currentNanojoules: 1, elapsedSeconds: 2) == 0)
}

@Test func displayNameFallbacks() {
    #expect(ProcessMath.displayName(procName: "Safari", path: "/x/y", pid: 1) == "Safari")
    #expect(ProcessMath.displayName(procName: "", path: "/usr/libexec/daemon", pid: 1) == "daemon")
    #expect(ProcessMath.displayName(procName: nil, path: "/usr/libexec/daemon", pid: 1) == "daemon")
    #expect(ProcessMath.displayName(procName: "  ", path: nil, pid: 42) == "(42)")
    #expect(ProcessMath.displayName(procName: nil, path: "/", pid: 7) == "(7)")
}

@Test func rankingPicksTopByCPUWithPIDTieBreak() {
    let all = [usage(5, cpu: 10), usage(3, cpu: 50), usage(9, cpu: 10), usage(1, cpu: 99), usage(2, cpu: 10)]
    let top = ProcessRanking.top(all, using: ProcessRanking.cpuDescending, limit: 3)
    #expect(top.map(\.pid) == [1, 3, 2])
}

@Test func rankingOtherKeysAndLimits() {
    let all = [usage(1, "b", mem: 10), usage(2, "a", mem: 30), usage(3, "c", mem: 20)]
    #expect(ProcessRanking.top(all, using: [KeyPathComparator(\ProcessUsage.footprintBytes, order: .reverse)]).map(\.pid) == [2, 3, 1])
    #expect(ProcessRanking.top(all, using: [KeyPathComparator(\ProcessUsage.footprintBytes)], limit: 1).map(\.pid) == [1])
    #expect(ProcessRanking.top(all, using: ProcessRanking.cpuDescending, limit: 0).isEmpty)
    #expect(ProcessRanking.top([], using: ProcessRanking.cpuDescending).isEmpty)
    #expect(ProcessRanking.top(all, using: ProcessRanking.cpuDescending, limit: 100).count == 3)
}

@Test func processSnapshotRoundTripsJSON() throws {
    let s = ProcessSnapshot(timestamp: Date(timeIntervalSince1970: 0), processes: [usage(1, cpu: 1.5)], unreadableCount: 3, isBaseline: false)
    let data = try JSONEncoder().encode(s)
    #expect(try JSONDecoder().decode(ProcessSnapshot.self, from: data) == s)
}

// 実機の値に依存するので緩い条件だけ。
@Test func processCollectorReadsOwnProcess() async throws {
    let collector = ProcessCollector()
    let first = await collector.sample()
    #expect(first.isBaseline)
    #expect(!first.processes.isEmpty)
    #expect(first.processes.allSatisfy { $0.cpuPercent == 0 && $0.energyWatts == 0 })
    // 自分の CPU を少し使ってから、もう一度取る。
    var x = 0.0
    let end = ContinuousClock.now + .milliseconds(200)
    while ContinuousClock.now < end { x += 1 }
    #expect(x > 0)
    let second = await collector.sample()
    #expect(!second.isBaseline)
    let me = second.processes.first { $0.pid == getpid() }
    #expect(me != nil)
    #expect((me?.footprintBytes ?? 0) > 0)
    #expect((me?.cpuPercent ?? 0) > 0)
    #expect(second.processes.allSatisfy { $0.cpuPercent >= 0 && $0.energyWatts >= 0 && !$0.name.isEmpty })
}
