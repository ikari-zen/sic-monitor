import CoreGraphics

/// ノッチまわりの幾何（純関数）。AppKit に依存せず、値だけで計算してテストする。
///
/// 入力の `auxiliaryTopLeft/RightArea` は画面のフレーム基準（画面左下が原点）の矩形とみなし、
/// 出力はグローバル座標（`NSScreen.frame` と同じ座標系。ウィンドウの frame にそのまま使える）。
struct NotchGeometry: Equatable, Sendable {
    /// ノッチ本体（グローバル座標）。ここには何も描かない。
    var notch: CGRect
    /// ノッチ左右の常駐ビューの領域（グローバル座標）。auxiliary 領域の内側に収まる。
    var leftWing: CGRect
    var rightWing: CGRect
    /// 画面のフレーム（グローバル座標）。展開時のはみ出し防止に使う。
    var screenFrame: CGRect

    /// 常駐ビュー用パネルの frame（左翼 + ノッチ + 右翼）。片側が幅 0 でも、ノッチの分は残る。
    var collapsedPanelFrame: CGRect { leftWing.union(notch).union(rightWing) }

    /// 詳細パネルを展開したときの frame。ノッチの中心に揃え、画面の上端に付け、
    /// 画面の左右からはみ出すときは内側へずらす。高さは画面の高さを超えない。
    func expandedPanelFrame(contentSize: CGSize) -> CGRect {
        let collapsed = collapsedPanelFrame
        let width = min(max(contentSize.width, collapsed.width), screenFrame.width)
        let height = min(notch.height + max(contentSize.height, 0), screenFrame.height)
        var x = notch.midX - width / 2
        x = min(max(x, screenFrame.minX), screenFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY - height, width: width, height: height)
    }

    /// ノッチがある画面の値から幾何を作る。ノッチがない（auxiliary が nil か空、高さ 0、幅が負）なら nil。
    /// - Parameters:
    ///   - leftWingWidth, rightWingWidth: 左右の常駐ビューの幅の希望値。auxiliary 領域の幅を超えない。0 ならその側に出さない。
    static func make(screenFrame: CGRect, auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?,
                     safeAreaTop: CGFloat, leftWingWidth: CGFloat, rightWingWidth: CGFloat) -> NotchGeometry? {
        guard let left = auxiliaryTopLeft, let right = auxiliaryTopRight,
              !left.isEmpty, !right.isEmpty, safeAreaTop > 0 else { return nil }
        let notchWidth = right.minX - left.maxX
        guard notchWidth > 0 else { return nil }

        let origin = screenFrame.origin
        let top = screenFrame.maxY
        let notch = CGRect(x: origin.x + left.maxX, y: top - safeAreaTop, width: notchWidth, height: safeAreaTop)
        let leftWidth = min(max(leftWingWidth, 0), left.width)
        let rightWidth = min(max(rightWingWidth, 0), right.width)
        let leftWing = CGRect(x: notch.minX - leftWidth, y: notch.minY, width: leftWidth, height: safeAreaTop)
        let rightWing = CGRect(x: notch.maxX, y: notch.minY, width: rightWidth, height: safeAreaTop)
        return NotchGeometry(notch: notch, leftWing: leftWing, rightWing: rightWing, screenFrame: screenFrame)
    }
}

/// 画面の候補からノッチのある画面を選ぶ（純関数）。`NSScreen.main` は内蔵とは限らないので使わない。
enum NotchScreenSelector {
    struct Candidate: Equatable, Sendable {
        var frame: CGRect
        var auxiliaryTopLeft: CGRect?
        var auxiliaryTopRight: CGRect?
        var safeAreaTop: CGFloat
    }

    /// 最初に見つかったノッチのある画面の添字と、その画面の auxiliary 領域に合わせた配置と幾何。なければ nil。
    static func select(_ candidates: [Candidate], selection: [WingMetric])
        -> (index: Int, geometry: NotchGeometry, layout: WingLayout)? {
        for (i, c) in candidates.enumerated() {
            let layout = WingLayout.make(selection: selection, availableLeft: c.auxiliaryTopLeft?.width ?? 0,
                                         availableRight: c.auxiliaryTopRight?.width ?? 0)
            if let g = NotchGeometry.make(screenFrame: c.frame, auxiliaryTopLeft: c.auxiliaryTopLeft,
                                          auxiliaryTopRight: c.auxiliaryTopRight, safeAreaTop: c.safeAreaTop,
                                          leftWingWidth: layout.leftWidth, rightWingWidth: layout.rightWidth) {
                return (i, g, layout)
            }
        }
        return nil
    }
}
