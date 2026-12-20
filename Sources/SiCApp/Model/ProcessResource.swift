import Foundation
import SiCCore

/// 「概要」で節をクリックして、使用しているプロセスを見られるリソース。
enum ProcessResource: String, CaseIterable, Sendable, Equatable {
    case cpu, gpu, ane, memory, disk, network

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .ane: "ANE"
        case .memory: "メモリ"
        case .disk: "Disk"
        case .network: "Network"
        }
    }

    /// CPU・メモリ・Disk の詳細画面の並び（そのリソースの値の降順で固定）。GPU・ANE・Network は別の型なので使わない。
    var comparators: [KeyPathComparator<ProcessUsage>] {
        switch self {
        case .memory: [KeyPathComparator(\ProcessUsage.footprintBytes, order: .reverse)]
        case .disk: [KeyPathComparator(\ProcessUsage.diskTotalBytesPerSec, order: .reverse)]
        case .cpu, .gpu, .ane, .network: ProcessRanking.cpuDescending
        }
    }

    func top(_ processes: [ProcessUsage], limit: Int = ProcessRanking.defaultLimit) -> [ProcessUsage] {
        ProcessRanking.top(processes, using: comparators, limit: limit)
    }
}

/// メインウィンドウの画面。概要か、1 つのリソースの詳細。
enum MainWindowRoute: Equatable, Sendable {
    case overview
    case detail(ProcessResource)

    /// 節のクリック。概要のときだけ詳細へ（詳細から別の詳細へは行かない）。
    func opening(_ resource: ProcessResource) -> MainWindowRoute {
        if case .overview = self { return .detail(resource) }
        return self
    }

    /// 戻るボタン・⌘[・Esc。
    var goingBack: MainWindowRoute { .overview }

    /// プロセスを取るべきか。いずれかのリソースの詳細が見えていて、ウィンドウが見えているときだけ。
    func shouldPoll(windowVisible: Bool) -> Bool {
        if case .detail = self { return windowVisible }
        return false
    }
}

extension ProcessResource {
    /// この詳細画面で 1 回のサンプリングに使う取得手段を作る。
    func makeSampler() -> DetailSampler {
        switch self {
        case .cpu, .memory, .disk:
            let c = ProcessCollector()
            return DetailSampler(sample: { .processes(await c.sample()) }, stop: {})
        case .gpu:
            let c = GPUProcessCollector()
            return DetailSampler(sample: { await DetailSampler.wrap { .gpu(try await c.sample()) } }, stop: {})
        case .ane:
            let c = ANEProcessCollector()
            return DetailSampler(sample: { await DetailSampler.wrap { .ane(try await c.sample()) } }, stop: {})
        case .network:
            let c = NetworkProcessCollector()
            return DetailSampler(
                sample: { await DetailSampler.wrap { try await c.start(); return .network(try await c.sample()) } },
                stop: { c.terminateNow() })   // nettop の子プロセスを必ず止める
        }
    }
}

/// 詳細画面に出すデータ。
enum ProcessDetailData: Equatable, Sendable {
    case processes(ProcessSnapshot)
    case gpu(GPUProcessSnapshot)
    case network(NetworkProcessSnapshot)
    case ane(ANEProcessSnapshot)
    /// 取れなかった（非公開の API・出力形式が OS の更新で変わった可能性）。理由つき。
    case unavailable(String)
}

/// 詳細画面の取得手段。`stop` は同期で、子プロセスを持つものはここで止める。
struct DetailSampler: Sendable {
    var sample: @Sendable () async -> ProcessDetailData
    var stop: @Sendable () -> Void

    static func wrap(_ body: () async throws -> ProcessDetailData) async -> ProcessDetailData {
        do { return try await body() } catch { return .unavailable(String(describing: error)) }
    }
}
