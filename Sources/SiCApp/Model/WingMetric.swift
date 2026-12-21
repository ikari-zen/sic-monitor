/// ノッチの両脇に出せる項目。宣言の順が表示の順（前半を左、後半を右）。
enum WingMetric: String, CaseIterable, Codable, Sendable, Identifiable {
    case cpu, gpu, ane, memory, swap, disk, network

    /// 既定は CPU・GPU・ANE・メモリ（左に CPU・GPU、右に ANE・メモリ）。
    static let defaultSelection: [WingMetric] = [.cpu, .gpu, .ane, .memory]

    var id: String { rawValue }

    /// 設定画面での名前。
    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .ane: "ANE（NPU）"
        case .memory: "メモリ"
        case .swap: "スワップ"
        case .disk: "Disk"
        case .network: "Network"
        }
    }

    /// 常駐ビューの小さなラベル（3 文字まで）。
    var shortLabel: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .ane: "ANE"
        case .memory: "MEM"
        case .swap: "SWP"
        case .disk: "DSK"
        case .network: "NET"
        }
    }

    /// 重複を除き、宣言の順に並べ直す。
    static func normalized(_ metrics: some Sequence<WingMetric>) -> [WingMetric] {
        let set = Set(metrics)
        return allCases.filter(set.contains)
    }
}
