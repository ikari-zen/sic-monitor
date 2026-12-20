import Foundation

/// 1 コアの累積 tick（host_processor_info の PROCESSOR_CPU_LOAD_INFO）。32bit で巻き戻りうる。
struct CoreTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    /// 前回との差分から使用率（0〜1）。32bit の巻き戻りは wrapping 減算で吸収する。経過 tick が 0 なら 0。
    static func usage(previous: CoreTicks, current: CoreTicks) -> (busy: UInt64, total: UInt64) {
        let u = UInt64(current.user &- previous.user)
        let s = UInt64(current.system &- previous.system)
        let n = UInt64(current.nice &- previous.nice)
        let i = UInt64(current.idle &- previous.idle)
        let busy = u + s + n
        return (busy, busy + i)
    }

    static func ratio(previous: CoreTicks, current: CoreTicks) -> Double {
        let r = usage(previous: previous, current: current)
        return r.total == 0 ? 0 : Double(r.busy) / Double(r.total)
    }
}

/// CPU の P/E 判定と集計の純関数。
enum CPUMath {
    /// `cluster-type`（"E" / "P"）から種別へ。それ以外・不明は `.unknown`（P/E の 2 種に決め打ちしない）。
    static func kind(forClusterType type: String?) -> CoreKind {
        switch type {
        case "E": .efficiency
        case "P": .performance
        default: .unknown
        }
    }

    /// host_processor_info の並び順 index → 種別。logical-cpu-id が index と一致する前提（M4 実機で確認）。
    static func kinds(coreCount: Int, clusterByLogicalID: [Int: String]) -> [CoreKind] {
        (0..<coreCount).map { kind(forClusterType: clusterByLogicalID[$0]) }
    }

    static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// 前回・今回の tick から CPUMetrics を組み立てる。overall は tick 重み付け（全コアの busy 合計 / total 合計）。
    static func metrics(previous: [CoreTicks]?, current: [CoreTicks], kinds: [CoreKind]) -> CPUMetrics {
        var cores: [CoreUsage] = []
        var busySum: UInt64 = 0, totalSum: UInt64 = 0
        for (i, cur) in current.enumerated() {
            let kind = i < kinds.count ? kinds[i] : .unknown
            var usage = 0.0
            if let previous, i < previous.count {
                let r = CoreTicks.usage(previous: previous[i], current: cur)
                busySum += r.busy; totalSum += r.total
                usage = r.total == 0 ? 0 : Double(r.busy) / Double(r.total)
            }
            cores.append(CoreUsage(index: i, kind: kind, usage: usage))
        }
        let overall = totalSum == 0 ? 0 : Double(busySum) / Double(totalSum)
        let e = cores.filter { $0.kind == .efficiency }.map(\.usage)
        let p = cores.filter { $0.kind == .performance }.map(\.usage)
        return CPUMetrics(overall: overall, efficiency: average(e), performance: average(p), cores: cores)
    }
}

/// CPU 使用率。`host_processor_info` のコア別 tick の差分。最初の sample() は基準のみ（使用率 0）。
public actor CPUCollector {
    private var previous: [CoreTicks]?
    private var kinds: [CoreKind]?

    public init() {}

    public func sample() throws -> CPUMetrics {
        let current = try Self.readTicks()
        let kinds = self.kinds ?? CPUMath.kinds(coreCount: current.count, clusterByLogicalID: Self.readClusterTypes())
        self.kinds = kinds
        defer { previous = current }
        return CPUMath.metrics(previous: previous, current: current, kinds: kinds)
    }

    private static let statesPerCPU = Int(CPU_STATE_MAX)

    static func readTicks() throws -> [CoreTicks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard kr == KERN_SUCCESS, let info else {
            throw CollectorError.unavailable("host_processor_info failed (\(kr))")
        }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(cpuCount)).map { i in
            let base = i * statesPerCPU
            // integer_t は符号付き 32bit。tick の bit パターンをそのまま符号なしとして扱う。
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
            return CoreTicks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                             idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }

    /// IODeviceTree の `cpus` 配下の各 cpu ノードから logical-cpu-id → cluster-type を読む。
    static func readClusterTypes() -> [Int: String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var result: [Int: String] = [:]
        while case let node = IOIteratorNext(iterator), node != 0 {
            defer { IOObjectRelease(node) }
            guard let id = integer(IOKitHelper.property(node, "logical-cpu-id")),
                  let type = string(IOKitHelper.property(node, "cluster-type")) else { continue }
            result[id] = type
        }
        return result
    }

    /// デバイスツリーの数値は Data（リトルエンディアン）で返る。
    static func integer(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        guard let data = value as? Data, !data.isEmpty, data.count <= 8 else { return nil }
        return Int(data.enumerated().reduce(UInt64(0)) { $0 | UInt64($1.element) << (8 * UInt64($1.offset)) })
    }

    /// デバイスツリーの文字列は NUL 終端の Data で返る。
    static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        guard let data = value as? Data else { return nil }
        return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }
}
