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
    try await Task.sleep(for: .milliseconds(300))
    #expect(m.data != nil)
    m.goBack()
    #expect(m.route == .overview)
    m.setWindowVisible(false)
}

/// 自分の子プロセスの nettop の数（他の nettop には触れない）。
private func ownNettopCount() -> Int {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    p.arguments = ["-P", String(getpid()), "-x", "nettop"]
    let out = Pipe()
    p.standardOutput = out
    try? p.run()
    p.waitUntilExit()
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return text.split(whereSeparator: \.isNewline).count
}

@MainActor
@Test func networkDetailStartsNettopAndBackStopsIt() async throws {
    let m = ProcessModel()
    m.setWindowVisible(true)
    m.open(.network)
    try await Task.sleep(for: .milliseconds(800))
    #expect(ownNettopCount() == 1)
    m.goBack()
    try await Task.sleep(for: .milliseconds(500))
    #expect(ownNettopCount() == 0)

    // 隠したとき、アプリ終了（shutdown）のときも止まる。
    m.open(.network)
    try await Task.sleep(for: .milliseconds(800))
    #expect(ownNettopCount() == 1)
    m.setWindowVisible(false)
    try await Task.sleep(for: .milliseconds(500))
    #expect(ownNettopCount() == 0)
    m.setWindowVisible(true)
    try await Task.sleep(for: .milliseconds(800))
    #expect(ownNettopCount() == 1)
    m.shutdown()
    try await Task.sleep(for: .milliseconds(500))
    #expect(ownNettopCount() == 0)
}
