import Foundation

/// GPU のプロセス別の使用量の純関数。
enum GPUProcessMath {
    /// AppUsage（配列）の accumulatedGPUTime（ns）の合計。形が違う要素は読み飛ばす。
    static func accumulatedTime(appUsage: [[String: Any]]) -> UInt64 {
        appUsage.reduce(into: UInt64(0)) { sum, entry in
            if let n = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value { sum &+= n }
        }
    }

    /// 同じ pid の複数クライアントを 1 つにまとめる（時間は合算、名前は最初の空でないもの、クライアント数も持つ）。
    static func aggregate(_ clients: [(pid: Int32, name: String, time: UInt64)]) -> [Int32: (name: String, time: UInt64, count: Int)] {
        var result: [Int32: (name: String, time: UInt64, count: Int)] = [:]
        for c in clients {
            if var existing = result[c.pid] {
                existing.time &+= c.time
                existing.count += 1
                if existing.name.isEmpty { existing.name = c.name }
                result[c.pid] = existing
            } else {
                result[c.pid] = (c.name, c.time, 1)
            }
        }
        return result
    }

    /// GPU 使用率（%）。累積 ns の差分 ÷ 経過 ns。差分が取れない・経過が不正なら 0。
    /// 合算の跳ね（クライアントの増減）で 100% を超えないよう、0〜100 に収める。
    static func percent(previousNanoseconds: UInt64, currentNanoseconds: UInt64, elapsedSeconds: Double) -> Double {
        let p = 100 * CounterMath.rate(previous: previousNanoseconds, current: currentNanoseconds, seconds: elapsedSeconds) / 1e9
        return min(max(p, 0), maxPercent)
    }

    static let maxPercent = 100.0
}

/// GPU のプロセス別の使用量。AGXAccelerator の子（AGXDeviceUserClient）の IOUserClientCreator と AppUsage を読む（非公開のプロパティ）。
/// 最初の sample() は基準のみ（使用率 0）。取れないとき・形が違うときは throw。
public actor GPUProcessCollector {
    private static let acceleratorClass = "AGXAccelerator"
    private static let appUsageKey = "AppUsage"

    private var previous: [Int32: (time: UInt64, count: Int)] = [:]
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
            // クライアントの数が変わった回は、合算どうしを比べられないので 0。
            let percent = previous[pid].flatMap { prev -> Double? in
                prev.count == entry.count
                    ? GPUProcessMath.percent(previousNanoseconds: prev.time, currentNanoseconds: entry.time, elapsedSeconds: elapsed)
                    : nil
            } ?? 0
            rows.append(GPUProcessUsage(pid: pid, name: name, gpuPercent: percent))
        }
        previous = totals.mapValues { ($0.time, $0.count) }
        previousAt = now
        return GPUProcessSnapshot(timestamp: Date(), processes: rows, isBaseline: isBaseline)
    }

    static func readClients() throws -> [(pid: Int32, name: String, time: UInt64)] {
        var found = false
        var children = 0, withCreator = 0
        var clients: [(pid: Int32, name: String, time: UInt64)] = []
        IOKitHelper.forEachService(matching: acceleratorClass) { accelerator in
            found = true
            IOKitHelper.forEachChild(of: accelerator) { child in
                children += 1
                if RegistryCreator.creator(of: child) != nil { withCreator += 1 }
                guard let creator = RegistryCreator.creator(of: child),
                      let usage = IOKitHelper.property(child, appUsageKey) as? [[String: Any]] else { return }
                clients.append((creator.pid, creator.name, GPUProcessMath.accumulatedTime(appUsage: usage)))
            }
        }
        guard found else { throw CollectorError.unavailable("AGXAccelerator が見つかりません") }
        // 子はいるのに Creator が 1 つも読めないときだけ、形が違うとみなす。AppUsage を持つ子がいないのは「該当なし」（空）。
        guard children == 0 || withCreator > 0 else { throw CollectorError.unavailable("GPU のクライアント情報（IOUserClientCreator）を解釈できません") }
        return clients
    }
}
