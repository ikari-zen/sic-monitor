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

    /// プロセス別の値が取れるか。false の詳細画面は「準備中」だけ出す。
    var isSupported: Bool {
        switch self {
        case .cpu, .memory, .disk: true
        case .gpu, .ane, .network: false
        }
    }

    /// 詳細画面の並び（そのリソースの値の降順で固定）。未対応のリソースは CPU 降順（使わない）。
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

    /// プロセスを取るべきか。対応するリソースの詳細が見えていて、ウィンドウが見えているときだけ。
    func shouldPoll(windowVisible: Bool) -> Bool {
        guard windowVisible, case .detail(let r) = self else { return false }
        return r.isSupported
    }
}
