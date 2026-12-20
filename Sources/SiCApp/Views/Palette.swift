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
    /// 常駐ビューのラベルと n/a。黒地で約 10:1（白 70%）。
    static let wingSecondaryText = Color.white.opacity(0.7)
    /// リングの溝と波形の基線（文字ではない飾り）。
    static let wingTrack = Color.white.opacity(0.2)
    /// 負荷が上がったときのゲージの色（常駐ビューはダークの外観で解決する）。
    static let loadElevated = Color.yellow
    static let loadHigh = Color.red

    static let cpu = Color.blue
    static let gpu = Color.purple
    static let ane = Color.orange
    static let memory = Color.mint
    static let swap = Color.pink
    static let read = Color.teal
    static let write = Color.pink
    static let rx = Color.green
    static let tx = Color.indigo

    static let efficiencyCore = Color.teal
    static let performanceCore = Color.blue

    /// 常駐ビューでの項目の色。Disk と Network は合計の速度なので、詳細パネルの読み込み・受信の色を使う。
    static func color(for metric: WingMetric) -> Color {
        switch metric {
        case .cpu: cpu
        case .gpu: gpu
        case .ane: ane
        case .memory: memory
        case .swap: swap
        case .disk: read
        case .network: rx
        }
    }
}

enum Metrics {
    /// 常駐ビューの 1 項目の中身（幅と余白は WingLayout）。高さ 32pt に上下 4pt の余白を残す。
    static let wingRingDiameter: CGFloat = 24
    static let wingRingLineWidth: CGFloat = 3
    static let wingSparklineHeight: CGFloat = 11
    static let wingItemInnerSpacing: CGFloat = 4
    /// 常駐ビューの外側の角丸。
    static let wingCornerRadius: CGFloat = 10
    /// 設定ウィンドウの幅。
    static let settingsWidth: CGFloat = 360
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
