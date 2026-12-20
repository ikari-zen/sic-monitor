import AppKit
import SwiftUI

/// 色と寸法。コンテンツ層は不透明な背景に置き、文字のコントラスト比 4.5:1 以上を保つ。
enum Palette {
    /// 詳細パネルのコンテンツ背景（不透明。ライト/ダークで自動）。
    static let contentBackground = Color(nsColor: .windowBackgroundColor)
    /// 見出し・ラベル。`.secondary`（黒 50%、白地で約 3.9:1）は 4.5:1 を割るので、primary の 72% にする
    /// （白地で約 7.9:1、暗い地でも同程度）。
    static let label = Color.primary.opacity(0.72)
    /// ノッチ脇の常駐ビュー。ノッチと同じ黒の地に白文字（21:1）。外観に依らず同じ。
    static let wingBackground = Color.black
    static let wingText = Color.white

    static let cpu = Color.blue
    static let gpu = Color.purple
    static let ane = Color.orange
    static let read = Color.teal
    static let write = Color.pink
    static let rx = Color.green
    static let tx = Color.indigo

    static let efficiencyCore = Color.teal
    static let performanceCore = Color.blue
}

enum Metrics {
    /// 常駐ビュー片側の幅の希望値（pt）。auxiliary 領域より広くはならない。
    static let wingWidth: CGFloat = 72
    /// 常駐ビューの外側の角丸。
    static let wingCornerRadius: CGFloat = 10
    /// 詳細パネルの幅。
    static let detailWidth: CGFloat = 440
    static let outerCornerRadius: CGFloat = 24
    static let innerCornerRadius: CGFloat = 18
    /// ガラスの枠の太さ（外側と内側の角丸の差）。
    static let glassFrameInset: CGFloat = 6
    static let chartHeight: CGFloat = 54
    /// 常駐ビューと詳細パネルのすき間。
    static let detailTopGap: CGFloat = 6
}
