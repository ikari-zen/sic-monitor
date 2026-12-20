import Foundation

/// GPU のプロセス別の使用量の純関数。
enum GPUProcessMath {
    /// AppUsage（配列）の accumulatedGPUTime（ns）の合計。形が違う要素は読み飛ばす。
    static func accumulatedTime(appUsage: [[String: Any]]) -> UInt64 {
        appUsage.reduce(into: UInt64(0)) { sum, entry in
            if let n = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value { sum &+= n }
        }
    }

    /// 同じ pid の複数クライアントを 1 つにまとめる（時間は合算、名前は最初の空でないもの）。
    static func aggregate(_ clients: [(pid: Int32, name: String, time: UInt64)]) -> [Int32: (name: String, time: UInt64)] {
        var result: [Int32: (name: String, time: UInt64)] = [:]
        for c in clients {
            if var existing = result[c.pid] {
                existing.time &+= c.time
                if existing.name.isEmpty { existing.name = c.name }
                result[c.pid] = existing
            } else {
                result[c.pid] = (c.name, c.time)
            }
        }
        return result
    }

    /// GPU 使用率（%）。累積 ns の差分 ÷ 経過 ns。差分が取れない・経過が不正なら 0。
    static func percent(previousNanoseconds: UInt64, currentNanoseconds: UInt64, elapsedSeconds: Double) -> Double {
        100 * CounterMath.rate(previous: previousNanoseconds, current: currentNanoseconds, seconds: elapsedSeconds) / 1e9
    }
}

/// GPU のプロセス別の使用量。AGXAccelerator の子（AGXDeviceUserClient）の IOUserClientCreator と AppUsage を読む（非公開のプロパティ）。
/// 最初の sample() は基準のみ（使用率 0）。取れないとき・形が違うときは throw。
public actor GPUProcessCollector {
    private static let acceleratorClass = "AGXAccelerator"
    private static let appUsageKey = "AppUsage"

    private var previous: [Int32: UInt64] = [:]
    private var previousAt: ContinuousClock.Instant?
    private let clock = ContinuousClock()

    public init() {}

    public func sample() throws -> GPUProcessSnapshot {
        let clients = try Self.readClients()
        let now = clock.now
        let totals = GPUProcessMath.aggregate(clients)
        let elapsed = previousAt.map { CounterMath.seconds(now - $0) } ?? 0
        let isBaseline = previousAt == nil

        var rows: [GPUProcessUsage] = []
        for (pid, entry) in totals {
            let name = ProcessCollector.resolveName(pid: pid, fallback: entry.name)
            let percent = previous[pid].map {
                GPUProcessMath.percent(previousNanoseconds: $0, currentNanoseconds: entry.time, elapsedSeconds: elapsed)
            } ?? 0
            rows.append(GPUProcessUsage(pid: pid, name: name, gpuPercent: percent))
        }
        previous = totals.mapValues(\.time)
        previousAt = now
        return GPUProcessSnapshot(timestamp: Date(), processes: rows, isBaseline: isBaseline)
    }

    static func readClients() throws -> [(pid: Int32, name: String, time: UInt64)] {
        var found = false
        var clients: [(pid: Int32, name: String, time: UInt64)] = []
        IOKitHelper.forEachService(matching: acceleratorClass) { accelerator in
            found = true
            IOKitHelper.forEachChild(of: accelerator) { child in
                guard let creator = RegistryCreator.creator(of: child),
                      let usage = IOKitHelper.property(child, appUsageKey) as? [[String: Any]] else { return }
                clients.append((creator.pid, creator.name, GPUProcessMath.accumulatedTime(appUsage: usage)))
            }
        }
        guard found else { throw CollectorError.unavailable("AGXAccelerator が見つかりません") }
        guard !clients.isEmpty else { throw CollectorError.unavailable("GPU のクライアント情報（AppUsage）を解釈できません") }
        return clients
    }
}
