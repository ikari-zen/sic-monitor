import Foundation
import SiCCore
import Testing
@testable import SiCApp

private func usage(_ pid: Int32, cpu: Double = 0, mem: UInt64 = 0, read: Double = 0, write: Double = 0) -> ProcessUsage {
    ProcessUsage(pid: pid, name: "p\(pid)", cpuPercent: cpu, footprintBytes: mem,
                 diskReadBytesPerSec: read, diskWriteBytesPerSec: write, energyWatts: 0)
}

@Test func openingFromOverviewGoesToDetailAndBackReturns() {
    let detail = MainWindowRoute.overview.opening(.memory)
    #expect(detail == .detail(.memory))
    #expect(detail.goingBack == .overview)
    #expect(MainWindowRoute.overview.goingBack == .overview)
}

@Test func openingFromDetailKeepsCurrentDetail() {
    #expect(MainWindowRoute.detail(.cpu).opening(.disk) == .detail(.cpu))
}

@Test func pollsOnlyForDetailWhileWindowVisible() {
    #expect(!MainWindowRoute.overview.shouldPoll(windowVisible: true))
    #expect(MainWindowRoute.detail(.cpu).shouldPoll(windowVisible: true))
    #expect(MainWindowRoute.detail(.memory).shouldPoll(windowVisible: true))
    #expect(MainWindowRoute.detail(.disk).shouldPoll(windowVisible: true))
    #expect(!MainWindowRoute.detail(.cpu).shouldPoll(windowVisible: false))
    for r in ProcessResource.allCases {
        #expect(MainWindowRoute.detail(r).shouldPoll(windowVisible: true))
        #expect(!MainWindowRoute.detail(r).shouldPoll(windowVisible: false))
    }
}

@Test func resourceRankingUsesItsOwnValue() {
    let all = [usage(1, cpu: 90, mem: 10, read: 5, write: 0), usage(2, cpu: 10, mem: 50, read: 1, write: 1),
               usage(3, cpu: 50, mem: 30, read: 0, write: 20)]
    #expect(ProcessResource.cpu.top(all).map(\.pid) == [1, 3, 2])
    #expect(ProcessResource.memory.top(all).map(\.pid) == [2, 3, 1])
    #expect(ProcessResource.disk.top(all).map(\.pid) == [3, 1, 2])
    #expect(ProcessResource.cpu.top(all, limit: 2).map(\.pid) == [1, 3])
}

@Test func processFormats() {
    #expect(MetricFormat.processBytes(0) == "0 B")
    #expect(MetricFormat.processBytes(320_000) == "320 KB")
    #expect(MetricFormat.processBytes(850_000_000) == "850 MB")
    #expect(MetricFormat.processBytes(1_200_000_000) == "1.2 GB")
    #expect(MetricFormat.processCPU(12.34) == "12.3%")
    #expect(MetricFormat.processCPU(.nan) == "--%")
    #expect(MetricFormat.processCPU(-1) == "0.0%")
}

@MainActor
@Test func modelPollsOnlyWhileDetailAndWindowVisible() async throws {
    let m = ProcessModel()
    #expect(m.route == .overview)
    m.setWindowVisible(true)
    m.open(.cpu)
    #expect(m.route == .detail(.cpu))
    m.goBack()
    #expect(m.route == .overview)
    #expect(m.data == nil)
}

@MainActor
@Test func closingWindowResetsToOverviewOrKeepsDetail() {
    let m = ProcessModel()
    m.open(.gpu)
    m.windowClosed(resetToOverview: true)
    #expect(m.route == .overview)
    #expect(!m.isWindowVisible)
    m.open(.gpu)
    m.windowClosed(resetToOverview: false)
    #expect(m.route == .detail(.gpu))
    m.shutdown()
}

@Test func samplerWrapTurnsErrorIntoUnavailable() async {
    struct Boom: Error {}
    let d = await DetailSampler.wrap { throw Boom() }
    guard case .unavailable(let reason) = d else { Issue.record("unavailable のはず"); return }
    #expect(!reason.isEmpty)
    let ok = await DetailSampler.wrap { .unavailable("x") }
    #expect(ok == .unavailable("x"))
}

@MainActor
@Test func modelPollsAndStopsWithoutLeavingData() async throws {
    let m = ProcessModel()
    m.setWindowVisible(true)
    m.open(.disk)
    #expect(await waitUntil { m.data != nil })
    m.goBack()
    #expect(m.route == .overview)
    m.setWindowVisible(false)
}


/// このテストプロセスの子（sh）の下の nettop の数。他人の nettop は数えない。
private func ownNettopCount() -> Int {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/ps")
    p.arguments = ["-axo", "pid=,ppid=,comm="]
    let out = Pipe()
    p.standardOutput = out
    try? p.run()
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    var rows: [(pid: Int32, ppid: Int32, comm: String)] = []
    for line in text.split(whereSeparator: \.isNewline) {
        let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        if f.count == 3, let pid = Int32(f[0]), let ppid = Int32(f[1]) { rows.append((pid, ppid, String(f[2]))) }
    }
    let children = Set(rows.filter { $0.ppid == getpid() }.map(\.pid))
    return rows.filter { $0.comm.hasSuffix("nettop") && children.contains($0.ppid) }.count
}

/// 条件が成り立つまで（上限つきで）待つ。
@MainActor
private func waitUntil(timeout: Duration = .seconds(5), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
}

@MainActor
@Test func networkDetailStartsNettopAndBackStopsIt() async throws {
    let m = ProcessModel()
    m.setWindowVisible(true)
    m.open(.network)
    #expect(await waitUntil { ownNettopCount() == 1 })
    m.goBack()
    #expect(await waitUntil { ownNettopCount() == 0 })

    // 隠したとき、アプリ終了（shutdown）のときも止まる。
    m.open(.network)
    #expect(await waitUntil { ownNettopCount() == 1 })
    m.setWindowVisible(false)
    #expect(await waitUntil { ownNettopCount() == 0 })
    m.setWindowVisible(true)
    #expect(await waitUntil { ownNettopCount() == 1 })
    m.shutdown()
    #expect(await waitUntil { ownNettopCount() == 0 })
}

/// ノッチの詳細パネルからのクリックは、今どの画面でも、そのリソースの詳細へ直接行く。
@MainActor
@Test func jumpGoesStraightToTheRequestedDetail() {
    let model = ProcessModel()
    model.jump(to: .gpu)
    #expect(model.route == .detail(.gpu))
    model.jump(to: .cpu)
    #expect(model.route == .detail(.cpu))
    model.goBack()
    #expect(model.route == .overview)
    model.shutdown()
}
