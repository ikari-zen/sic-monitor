import CoreGraphics

/// ノッチの左右に何をいくつ置き、片側をどの幅にするか（純関数）。
///
/// 選ばれた項目を宣言の順に並べ、前半を左、後半を右に置く（奇数なら左が 1 つ多い）。
/// 片側の幅は項目数から決め、その側の auxiliary 領域の幅に収まらない項目は落とす。
struct WingLayout: Equatable, Sendable {
    /// 1 項目の幅（リングゲージ + ラベルと波形）。
    static let itemWidth: CGFloat = 60
    /// 項目どうしのすき間。
    static let itemSpacing: CGFloat = 8
    /// 外側（画面の端の側）の余白。外側の下の角丸に掛からないように広めにする。
    static let outerPadding: CGFloat = 10
    /// ノッチの側の余白。
    static let innerPadding: CGFloat = 6

    var left: [WingMetric]
    var right: [WingMetric]

    var leftWidth: CGFloat { Self.width(forItemCount: left.count) }
    var rightWidth: CGFloat { Self.width(forItemCount: right.count) }

    /// 片側に k 項目を置いたときの幅。0 項目なら 0（その側には何も出さない）。
    static func width(forItemCount count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let n = CGFloat(count)
        return outerPadding + innerPadding + n * itemWidth + (n - 1) * itemSpacing
    }

    /// 幅 available に置ける最大の項目数。
    static func capacity(forAvailableWidth available: CGFloat) -> Int {
        guard available.isFinite else { return 0 }
        let usable = available - outerPadding - innerPadding + itemSpacing
        guard usable >= itemWidth + itemSpacing else { return 0 }
        return Int((usable / (itemWidth + itemSpacing)).rounded(.down))
    }

    static func make(selection: [WingMetric], availableLeft: CGFloat, availableRight: CGFloat) -> WingLayout {
        let ordered = WingMetric.normalized(selection)
        let leftCount = (ordered.count + 1) / 2
        let left = ordered.prefix(leftCount).prefix(capacity(forAvailableWidth: availableLeft))
        let right = ordered.dropFirst(leftCount).prefix(capacity(forAvailableWidth: availableRight))
        return WingLayout(left: Array(left), right: Array(right))
    }
}
