import Foundation

/// 判定対象のメトリクス。しきい値の単位は `unit` を参照（CLI と設定ファイルで共通）。
public enum AlertMetric: String, Codable, Sendable, CaseIterable {
    case cpu                    // CPU 全体の使用率（%）
    case gpu                    // GPU Device Utilization（%）
    case aneWatts               // ANE の電力（W）
    case diskAvailableBytes     // ディスク空き（available。GB）
    case diskReadBytesPerSec    // ディスク読み込み（MB/s）
    case diskWriteBytesPerSec   // ディスク書き込み（MB/s）
    case networkRx              // ネットワーク受信（MB/s）
    case networkTx              // ネットワーク送信（MB/s）

    public var unit: String {
        switch self {
        case .cpu, .gpu: "%"
        case .aneWatts: "W"
        case .diskAvailableBytes: "GB"
        case .diskReadBytesPerSec, .diskWriteBytesPerSec, .networkRx, .networkTx: "MB/s"
        }
    }

    /// スナップショットから、`unit` の単位で値を取り出す。取れない（nil / errors）ときは nil。
    public func value(in s: SystemSnapshot) -> Double? {
        let raw: Double?
        switch self {
        case .cpu: raw = s.cpu.map { $0.overall * 100 }
        case .gpu: raw = s.gpu.map { $0.deviceUtilization * 100 }
        case .aneWatts: raw = s.ane?.powerWatts
        case .diskAvailableBytes: raw = s.disk.map { Double($0.availableBytes) / AlertDefaults.bytesPerGB }
        case .diskReadBytesPerSec: raw = s.disk.map { $0.readBytesPerSec / AlertDefaults.bytesPerMB }
        case .diskWriteBytesPerSec: raw = s.disk.map { $0.writeBytesPerSec / AlertDefaults.bytesPerMB }
        case .networkRx: raw = s.network.map { $0.rxBytesPerSec / AlertDefaults.bytesPerMB }
        case .networkTx: raw = s.network.map { $0.txBytesPerSec / AlertDefaults.bytesPerMB }
        }
        guard let raw, raw.isFinite else { return nil }
        return raw
    }
}

public enum AlertComparison: String, Codable, Sendable {
    case above, below

    func isViolated(value: Double, threshold: Double) -> Bool {
        switch self {
        case .above: value > threshold
        case .below: value < threshold
        }
    }
}

public struct AlertRule: Codable, Sendable, Equatable {
    public var id: String
    public var metric: AlertMetric
    public var comparison: AlertComparison
    public var threshold: Double          // metric.unit の単位
    public var durationSeconds: Double    // 連続で違反し続ける秒数
    public var cooldownSeconds: Double    // 通知後、再通知しない秒数
    public var enabled: Bool

    public init(id: String, metric: AlertMetric, comparison: AlertComparison, threshold: Double,
                durationSeconds: Double = AlertDefaults.durationSeconds,
                cooldownSeconds: Double = AlertDefaults.cooldownSeconds,
                enabled: Bool = false) {
        self.id = id; self.metric = metric; self.comparison = comparison; self.threshold = threshold
        self.durationSeconds = durationSeconds; self.cooldownSeconds = cooldownSeconds; self.enabled = enabled
    }

    /// 値の検証。問題があれば理由を返す。
    public var validationError: String? {
        if id.isEmpty { return "id が空です" }
        if !threshold.isFinite { return "threshold が数値ではありません" }
        if !durationSeconds.isFinite || durationSeconds < 0 { return "duration は 0 以上の秒数が必要です" }
        if !cooldownSeconds.isFinite || cooldownSeconds < 0 { return "cooldown は 0 以上の秒数が必要です" }
        return nil
    }
}

/// 仮の既定値（ユーザーが後で決める）。
public enum AlertDefaults {
    public static let durationSeconds: Double = 10
    public static let cooldownSeconds: Double = 300
    public static let cpuThresholdPercent: Double = 90
    public static let gpuThresholdPercent: Double = 90
    public static let diskAvailableThresholdGB: Double = 10
    public static let bytesPerGB: Double = 1_000_000_000
    public static let bytesPerMB: Double = 1_000_000

    /// 初期状態はすべてオフ。
    public static var rules: [AlertRule] {
        [
            AlertRule(id: "cpu", metric: .cpu, comparison: .above, threshold: cpuThresholdPercent),
            AlertRule(id: "gpu", metric: .gpu, comparison: .above, threshold: gpuThresholdPercent),
            AlertRule(id: "disk", metric: .diskAvailableBytes, comparison: .below, threshold: diskAvailableThresholdGB),
        ]
    }
}

public struct AlertConfig: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public var version: Int
    public var rules: [AlertRule]
    public init(version: Int = AlertConfig.currentVersion, rules: [AlertRule] = AlertDefaults.rules) {
        self.version = version; self.rules = rules
    }
}

public struct AlertEvent: Sendable, Equatable {
    public var ruleID: String
    public var metric: AlertMetric
    public var comparison: AlertComparison
    public var threshold: Double
    public var value: Double
    public var durationSeconds: Double
    public var timestamp: Date

    /// 通知の本文。
    public var message: String {
        let cmp = comparison == .above ? "超過" : "下回り"
        let v = String(format: "%.1f", value), t = String(format: "%g", threshold)
        return "\(metric.rawValue) が \(v)\(metric.unit)（しきい値 \(t)\(metric.unit) を\(cmp)、\(String(format: "%g", durationSeconds)) 秒継続）"
    }
}
