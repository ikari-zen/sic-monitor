import Foundation

/// 確認用の起動引数 `--demo-load=<0〜1>`: ノッチ脇の宝石を、実測ではなく固定の割合で表示する（CPU 負荷の計測など）。
/// 既定は無効。割合の項目（CPU・GPU・ANE・メモリ）だけに効く。
enum DemoLoad {
    static let argumentPrefix = "--demo-load="

    /// 引数から割合を読む。数値でない・範囲外・NaN は無効（nil）。
    static func fraction(from arguments: [String]) -> Double? {
        guard let arg = arguments.first(where: { $0.hasPrefix(argumentPrefix) }),
              let value = Double(arg.dropFirst(argumentPrefix.count)),
              value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }

    static let current: Double? = fraction(from: CommandLine.arguments)
}

extension WingReading {
    /// 割合の項目（CPU・GPU・ANE・メモリ）を、固定の割合に置き換える。
    func demo(_ fraction: Double) -> WingReading {
        switch metric {
        case .cpu, .gpu, .ane, .memory:
            var r = self
            r.gauge = .value(fraction)
            r.valueText = String(Int((fraction * 100).rounded()))
            // メモリの宝石はプレッシャーで光るので、割合に応じて段階を付ける。
            if metric == .memory { r.level = fraction >= 0.9 ? .high : (fraction >= 0.5 ? .elevated : nil) }
            r.accessibilityText = "\(metric.shortLabel) \(r.valueText)%"
            return r
        case .swap, .disk, .network:
            return self
        }
    }
}
