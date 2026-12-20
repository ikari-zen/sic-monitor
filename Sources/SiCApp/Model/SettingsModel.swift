import Foundation
import Observation
import SiCCore

/// 設定の保存と復元（純関数）。UserDefaults を引数で受け、テストでは専用の suite を渡す。
enum NotchSettingsStore {
    /// ノッチに出す項目（rawValue の配列）。
    static let notchMetricsKey = "notchMetrics"

    /// 保存がない、読めない、知らない値だけ、空のときは既定に戻す（最低 1 つは出す）。
    static func loadNotchMetrics(from defaults: UserDefaults) -> [WingMetric] {
        guard let raw = defaults.array(forKey: notchMetricsKey) as? [String] else { return WingMetric.defaultSelection }
        let metrics = WingMetric.normalized(raw.compactMap(WingMetric.init(rawValue:)))
        return metrics.isEmpty ? WingMetric.defaultSelection : metrics
    }

    static func saveNotchMetrics(_ metrics: [WingMetric], to defaults: UserDefaults) {
        defaults.set(WingMetric.normalized(metrics).map(\.rawValue), forKey: notchMetricsKey)
    }

    /// アプリの設定の置き場所。.app から起動したときは標準（bundle ID の領域）。
    /// `swift run` などバンドルの外では標準の領域が実行ファイル名になるので、bundle ID の suite を使う
    /// （自分の bundle ID を suite 名に使うのは不可なので、.app のときは標準にする）。
    static func appDefaults(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> UserDefaults {
        if bundleIdentifier == AppIdentity.bundleIdentifier { return .standard }
        return UserDefaults(suiteName: AppIdentity.bundleIdentifier) ?? .standard
    }
}

/// アプリの設定。変更はすぐ保存し、観測している側（ノッチ）に反映される。
@MainActor
@Observable
final class SettingsModel {
    /// ノッチに出す項目（宣言の順、1 つ以上）。
    private(set) var notchMetrics: [WingMetric]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        notchMetrics = NotchSettingsStore.loadNotchMetrics(from: defaults)
    }

    func isShown(_ metric: WingMetric) -> Bool { notchMetrics.contains(metric) }

    /// 最後の 1 つは外せない（ノッチ付近に、ホバーとクリックを受ける見える領域を残すため）。
    func canHide(_ metric: WingMetric) -> Bool { !(notchMetrics == [metric]) }

    func setShown(_ metric: WingMetric, _ shown: Bool) {
        var next = Set(notchMetrics)
        if shown { next.insert(metric) } else { next.remove(metric) }
        let normalized = WingMetric.normalized(next)
        guard !normalized.isEmpty, normalized != notchMetrics else { return }
        notchMetrics = normalized
        NotchSettingsStore.saveNotchMetrics(normalized, to: defaults)
    }
}
