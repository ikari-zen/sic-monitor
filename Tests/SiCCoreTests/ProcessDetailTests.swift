import Foundation
import Testing
@testable import SiCCore

// MARK: Creator

@Test func creatorParsing() {
    #expect(RegistryCreator.parse("pid 609, WindowServer")?.pid == 609)
    #expect(RegistryCreator.parse("pid 609, WindowServer")?.name == "WindowServer")
    #expect(RegistryCreator.parse("pid 24472, TGOnDeviceInfere")?.name == "TGOnDeviceInfere")
    // 名前にカンマがあっても、最初のカンマで分ける。
    #expect(RegistryCreator.parse("pid 7, a, b")?.name == "a, b")
    #expect(RegistryCreator.parse("pid 7,")?.name == "")
    #expect(RegistryCreator.parse("proc 7, x") == nil)
    #expect(RegistryCreator.parse("pid x, y") == nil)
    #expect(RegistryCreator.parse("pid 0, kernel") == nil)
    #expect(RegistryCreator.parse("") == nil)
}

// MARK: GPU

@Test func gpuAppUsageSums() {
    let usage: [[String: Any]] = [
        ["API": "Metal", "lastSubmittedTime": NSNumber(value: 5), "accumulatedGPUTime": NSNumber(value: 1_000)],
        ["API": "Metal", "accumulatedGPUTime": NSNumber(value: 500)],
        ["API": "GL"],                                  // 時間なし → 読み飛ばす
        ["accumulatedGPUTime": "oops"],                 // 型が違う → 読み飛ばす
    ]
    #expect(GPUProcessMath.accumulatedTime(appUsage: usage) == 1_500)
    #expect(GPUProcessMath.accumulatedTime(appUsage: []) == 0)
}

@Test func gpuAggregatesByPID() {
    let r = GPUProcessMath.aggregate([(609, "WindowServer", 10), (609, "", 5), (7, "", 1), (7, "x", 2)])
    #expect(r[609]?.time == 15)
    #expect(r[609]?.name == "WindowServer")
    #expect(r[7]?.time == 3)
    #expect(r[7]?.name == "x")
    #expect(r.count == 2)
}

@Test func gpuPercent() {
    // 1 秒の間に 0.25 秒分（250,000,000 ns）→ 25%
    #expect(GPUProcessMath.percent(previousNanoseconds: 100, currentNanoseconds: 250_000_100, elapsedSeconds: 1) == 25)
    #expect(GPUProcessMath.percent(previousNanoseconds: 9, currentNanoseconds: 1, elapsedSeconds: 1) == 0)
    #expect(GPUProcessMath.percent(previousNanoseconds: 0, currentNanoseconds: 5, elapsedSeconds: 0) == 0)
}

// MARK: nettop

@Test func nettopHeaderAndRows() {
    #expect(NettopParser.isHeader(",bytes_in,bytes_out,"))
    #expect(NettopParser.isHeader(",bytes_in,bytes_out,\r"))
    #expect(!NettopParser.isHeader("launchd.1,0,0,"))
    #expect(NettopParser.parseRow("launchd.1,0,0,") == .init(pid: 1, name: "launchd", bytesIn: 0, bytesOut: 0))
    #expect(NettopParser.parseRow("apsd.580,816552,2450140,") == .init(pid: 580, name: "apsd", bytesIn: 816_552, bytesOut: 2_450_140))
    // 名前に "." やスペースを含む。pid は最後の "." の後ろ。
    #expect(NettopParser.parseRow("com.apple.Foo Helper.1234,5,6,") == .init(pid: 1234, name: "com.apple.Foo Helper", bytesIn: 5, bytesOut: 6))
    // 名前にカンマ。
    #expect(NettopParser.parseRow("a,b.9,1,2,") == .init(pid: 9, name: "a,b", bytesIn: 1, bytesOut: 2))
}

@Test func nettopRejectsMalformedRows() {
    #expect(NettopParser.parseRow("") == nil)
    #expect(NettopParser.parseRow("nopid,1,2,") == nil)
    #expect(NettopParser.parseRow("x.1,abc,2,") == nil)
    #expect(NettopParser.parseRow("x.1,1,") == nil)
    #expect(NettopParser.parseRow("x.-5,1,2,") == nil)
}

@Test func nettopRates() {
    typealias Row = NettopParser.Row
    let previous: [Int32: (bytesIn: UInt64, bytesOut: UInt64)] = [1: (100, 1_000), 2: (500, 500)]
    let rows = [Row(pid: 1, name: "a", bytesIn: 300, bytesOut: 1_500),
                Row(pid: 2, name: "b", bytesIn: 10, bytesOut: 600),     // 巻き戻り（pid の再利用）→ in は 0
                Row(pid: 3, name: "c", bytesIn: 99, bytesOut: 99)]       // 新しい pid → 0
    let r = NettopParser.rates(previous: previous, current: rows, elapsedSeconds: 2)
    #expect(r[0].rxBytesPerSec == 100 && r[0].txBytesPerSec == 250)
    #expect(r[1].rxBytesPerSec == 0 && r[1].txBytesPerSec == 50)
    #expect(r[2].rxBytesPerSec == 0 && r[2].txBytesPerSec == 0)
}

// MARK: ANE

private func proc(_ pid: Int32, _ name: String, neural: UInt64) -> ProcessUsage {
    ProcessUsage(pid: pid, name: name, cpuPercent: 0, footprintBytes: 0, diskReadBytesPerSec: 0,
                 diskWriteBytesPerSec: 0, energyWatts: 0, neuralFootprintBytes: neural)
}

@Test func aneMerge() {
    let usages = [proc(1, "model-app", neural: 4_000), proc(2, "plain", neural: 0), proc(3, "reader", neural: 0)]
    let clients: [(pid: Int32, name: String)] = [(3, "reader-cut"), (999, "aned"), (999, "aned")]
    let rows = ANEProcessMath.merge(usages: usages, clients: clients)
    let byPID = Dictionary(uniqueKeysWithValues: rows.map { ($0.pid, $0) })
    #expect(rows.count == 3)
    #expect(byPID[1]?.neuralFootprintBytes == 4_000 && byPID[1]?.hasClientOpen == false)
    #expect(byPID[3]?.name == "reader" && byPID[3]?.hasClientOpen == true)       // 読めるプロセスは proc の名前
    #expect(byPID[999]?.neuralFootprintBytes == nil && byPID[999]?.name == "aned") // 読めない → nil、Creator の名前
    #expect(byPID[2] == nil)                                                       // メモリ 0 で開いてもいない → 出さない
}

@Test func aneRankingMemoryThenOpen() {
    let rows = [ANEProcessUsage(pid: 1, name: "a", neuralFootprintBytes: nil, hasClientOpen: true),
                ANEProcessUsage(pid: 2, name: "b", neuralFootprintBytes: 10, hasClientOpen: false),
                ANEProcessUsage(pid: 3, name: "c", neuralFootprintBytes: 0, hasClientOpen: false),
                ANEProcessUsage(pid: 4, name: "d", neuralFootprintBytes: 10, hasClientOpen: true)]
    #expect(ProcessRanking.top(rows, using: ProcessRanking.aneDescending).map(\.pid) == [4, 2, 1, 3])
}

@Test func gpuAndNetworkRanking() {
    let g = [GPUProcessUsage(pid: 1, name: "a", gpuPercent: 1), GPUProcessUsage(pid: 2, name: "b", gpuPercent: 9)]
    #expect(ProcessRanking.top(g, using: ProcessRanking.gpuDescending).map(\.pid) == [2, 1])
    let n = [NetworkProcessUsage(pid: 1, name: "a", rxBytesPerSec: 5, txBytesPerSec: 5),
             NetworkProcessUsage(pid: 2, name: "b", rxBytesPerSec: 20, txBytesPerSec: 0)]
    #expect(ProcessRanking.top(n, using: ProcessRanking.networkDescending).map(\.pid) == [2, 1])
}

// MARK: 実機（緩い条件）

@Test func gpuCollectorReadsClientsOrReportsUnavailable() async {
    let c = GPUProcessCollector()
    do {
        let s = try await c.sample()
        #expect(s.isBaseline)
        #expect(s.processes.allSatisfy { $0.gpuPercent == 0 && !$0.name.isEmpty })
        let s2 = try await c.sample()
        #expect(!s2.isBaseline)
        #expect(s2.processes.allSatisfy { $0.gpuPercent >= 0 })
    } catch {
        #expect(error is CollectorError)
    }
}

@Test func networkCollectorStartsAndStopsChild() async throws {
    let c = NetworkProcessCollector()
    try await c.start()
    let s = try await c.sample()
    #expect(s.isBaseline || !s.processes.isEmpty)
    await c.stop()
    c.terminateNow()   // 2 回呼んでも安全
}
