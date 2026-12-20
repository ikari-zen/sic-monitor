import Foundation
import SiCCore

enum AlertAction: Equatable {
    case list
    case enable(String)
    case disable(String)
    case set(String, threshold: Double?, duration: Double?, cooldown: Double?)
    case add(AlertRule)
    case remove(String)
    case test

    /// `alert` の後ろの引数を解釈する。戻り値の Bool は --json。
    static func parse(_ args: [String]) throws -> (AlertAction, Bool) {
        var positional: [String] = []
        var json = false
        var threshold: Double?, duration: Double?, cooldown: Double?
        var metric: AlertMetric?, comparison: AlertComparison?
        var i = 0
        func number(_ flag: String) throws -> Double {
            i += 1
            guard i < args.count, let v = Double(args[i]), v.isFinite else { throw ArgumentError(description: "\(flag) には数値が必要です") }
            return v
        }
        while i < args.count {
            switch args[i] {
            case "--json": json = true
            case "--threshold": threshold = try number("--threshold")
            case "--duration": duration = try number("--duration")
            case "--cooldown": cooldown = try number("--cooldown")
            case "--above": comparison = .above
            case "--below": comparison = .below
            case "--metric":
                i += 1
                guard i < args.count, let m = AlertMetric(rawValue: args[i]) else {
                    throw ArgumentError(description: "--metric は次のいずれか: " + AlertMetric.allCases.map(\.rawValue).joined(separator: ", "))
                }
                metric = m
            case let a where a.hasPrefix("-"): throw ArgumentError(description: "不明な引数: \(a)")
            default: positional.append(args[i])
            }
            i += 1
        }
        guard let verb = positional.first else { throw ArgumentError(description: "sic alert にはサブコマンドが必要です（list / enable / disable / set / add / remove / test）") }
        func id() throws -> String {
            guard positional.count == 2 else { throw ArgumentError(description: "\(verb) には <id> を 1 つ指定してください") }
            return positional[1]
        }
        switch verb {
        case "list":
            guard positional.count == 1 else { throw ArgumentError(description: "list に引数はありません") }
            return (.list, json)
        case "test":
            return (.test, json)
        case "enable": return (.enable(try id()), json)
        case "disable": return (.disable(try id()), json)
        case "remove": return (.remove(try id()), json)
        case "set":
            guard threshold != nil || duration != nil || cooldown != nil else {
                throw ArgumentError(description: "set には --threshold / --duration / --cooldown のいずれかが必要です")
            }
            return (.set(try id(), threshold: threshold, duration: duration, cooldown: cooldown), json)
        case "add":
            guard let metric, let comparison, let threshold else {
                throw ArgumentError(description: "add には --metric、--above か --below、--threshold が必要です")
            }
            let rule = AlertRule(id: try id(), metric: metric, comparison: comparison, threshold: threshold,
                                 durationSeconds: duration ?? AlertDefaults.durationSeconds,
                                 cooldownSeconds: cooldown ?? AlertDefaults.cooldownSeconds, enabled: false)
            return (.add(rule), json)
        default:
            throw ArgumentError(description: "不明な alert サブコマンド: \(verb)")
        }
    }
}

enum AlertCommand {
    static let testExplanation = """
    通知のテストは GUI アプリ側の役割です。SiC Monitor.app が動いていて、ルールが有効なら、
    条件を満たし続けたとき（継続時間の後）の次回の判定で通知されます。
    """

    static func run(_ action: AlertAction, json: Bool, store: AlertConfigStore = AlertConfigStore()) -> Int32 {
        do {
            switch action {
            case .test:
                print(testExplanation)
            case .list:
                try output(try store.load(), json: json, store: store)
            default:
                // 読む → 変更 → 書くをロックで直列にする（同時に走る sic alert の変更を失わない）。
                let config = try store.update { try apply(action, to: &$0) }
                try output(config, json: json, store: store)
            }
            return 0
        } catch {
            writeStderr("sic: " + PathDisplay.abbreviatingHome("\(error)"))
            return 1
        }
    }

    static func apply(_ action: AlertAction, to config: inout AlertConfig) throws {
        func index(_ id: String) throws -> Int {
            guard let i = config.rules.firstIndex(where: { $0.id == id }) else {
                throw ArgumentError(description: "ルール \(id) がありません（sic alert list で確認）")
            }
            return i
        }
        switch action {
        case .enable(let id): config.rules[try index(id)].enabled = true
        case .disable(let id): config.rules[try index(id)].enabled = false
        case .remove(let id): config.rules.remove(at: try index(id))
        case .set(let id, let threshold, let duration, let cooldown):
            let i = try index(id)
            if let threshold { config.rules[i].threshold = threshold }
            if let duration { config.rules[i].durationSeconds = duration }
            if let cooldown { config.rules[i].cooldownSeconds = cooldown }
        case .add(let rule):
            guard !config.rules.contains(where: { $0.id == rule.id }) else {
                throw ArgumentError(description: "ルール \(rule.id) は既にあります")
            }
            config.rules.append(rule)
        case .list, .test: break
        }
    }

    private static func output(_ config: AlertConfig, json: Bool, store: AlertConfigStore) throws {
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            print(String(decoding: try encoder.encode(config), as: UTF8.self))
            return
        }
        for r in config.rules {
            let cmp = r.comparison == .above ? ">" : "<"
            print("\(r.enabled ? "on " : "off") \(r.id)\t\(r.metric.rawValue) \(cmp) \(String(format: "%g", r.threshold))\(r.metric.unit)"
                  + "\t継続 \(String(format: "%g", r.durationSeconds)) 秒\tクールダウン \(String(format: "%g", r.cooldownSeconds)) 秒")
        }
        if !store.exists { print("（設定ファイルはまだありません。既定値を表示しています）") }
    }
}
