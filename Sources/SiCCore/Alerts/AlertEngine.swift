import Foundation

/// 閾値判定のステートマシン。時刻は引数で受ける（テストで進められる）。
public struct AlertEngine: Sendable {
    /// 直前の評価からこれ以上空いたら、違反の継続をリセットする（秒）。
    /// 評価間隔の上限 1 秒の 3 倍。スリープや停止をまたいだ空白を「継続」に数えないため。
    public static let maxEvaluationGapSeconds: TimeInterval = 3

    private struct State {
        var violatingSince: Date?
        var lastEvaluated: Date?
        var lastNotified: Date?
    }

    public private(set) var rules: [AlertRule]
    private var states: [String: State] = [:]

    public init(rules: [AlertRule] = AlertDefaults.rules) { self.rules = rules }

    /// ルールを差し替える。内容が変わらないルールの状態は引き継ぎ、変わったもの・消えたものは捨てる。
    public mutating func update(rules newRules: [AlertRule]) {
        var kept: [String: State] = [:]
        for rule in newRules {
            if let old = rules.first(where: { $0.id == rule.id }), old == rule, let s = states[rule.id] { kept[rule.id] = s }
        }
        rules = newRules
        states = kept
    }

    public mutating func evaluate(_ snapshot: SystemSnapshot, now: Date) -> [AlertEvent] {
        var events: [AlertEvent] = []
        for rule in rules {
            guard rule.enabled, rule.validationError == nil,
                  let value = rule.metric.value(in: snapshot),
                  rule.comparison.isViolated(value: value, threshold: rule.threshold)
            else {
                // 無効・欠落・基準内: 継続をリセット（クールダウンは保持）
                states[rule.id]?.violatingSince = nil
                continue
            }
            var state = states[rule.id] ?? State()
            // 時計が巻き戻った: クールダウンの基準を now に補正（解除はしない）。
            if let notified = state.lastNotified, now < notified { state.lastNotified = now }
            // 評価の間が空いた（スリープ等）か、時計が戻った: 継続をやり直す。
            if let last = state.lastEvaluated {
                let gap = now.timeIntervalSince(last)
                if gap < 0 || gap > Self.maxEvaluationGapSeconds { state.violatingSince = nil }
            }
            state.lastEvaluated = now
            let since = state.violatingSince ?? now
            state.violatingSince = since
            let held = now.timeIntervalSince(since)
            let cooledDown = state.lastNotified.map { now.timeIntervalSince($0) >= rule.cooldownSeconds } ?? true
            if held >= rule.durationSeconds, cooledDown {
                state.lastNotified = now
                events.append(AlertEvent(ruleID: rule.id, metric: rule.metric, comparison: rule.comparison,
                                         threshold: rule.threshold, value: value,
                                         durationSeconds: rule.durationSeconds, timestamp: now))
            }
            states[rule.id] = state
        }
        return events
    }
}
