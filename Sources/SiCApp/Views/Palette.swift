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

    // 宝石（scripts/make-icon.swift のアイコンと同じ色）。16 進は 0xRRGGBB。
    /// ファイア（分光）: 氷白 → シアン → 青 → 紫 → ピンク（→ 氷白へ戻る環）。
    static let gemFire: [UInt32] = [0xF5FBFF, 0x9FE6FF, 0x6FA6FF, 0xB59BFF, 0xFFC4EA]
    /// くすんだ宝石（ファイア 0）の、クラウン・パビリオン・テーブルの 明 → 暗。
    static let gemDullCrown: (UInt32, UInt32) = (0xE3ECF6, 0xA9BACD)
    static let gemDullPavilion: (UInt32, UInt32) = (0x93A5BD, 0x3F4B63)
    static let gemDullTable: (UInt32, UInt32) = (0xFFFFFF, 0xDDE7F2)
    /// パビリオンの暗い側（ファイアの色にこの割合だけ混ぜて暗くする）。
    static let gemShade: UInt32 = 0x1E2760
    /// メモリプレッシャーの赤み: 警告は琥珀、危険は赤。ファイアの色にこれを混ぜる。
    static let gemWarning: UInt32 = 0xFFB347
    static let gemCritical: UInt32 = 0xFF4D4D
    static let gemEdge = Color.white

    /// 宝石の線（輪郭と稜線）の色。リソースの色（cpu=青 …）を、黒地で見えるよう明るくしたもの（0xRRGGBB）。
    /// 黒地でのコントラスト 4.5:1 以上。青・紫・オレンジ・ミントは、色相だけでなく明るさにも差を付けてある
    /// （青が最も暗く、ミントが最も明るい。色覚の違いでも見分けが付くように）。
    static func gemLine(for metric: WingMetric) -> UInt32 {
        switch metric {
        case .cpu: 0x4A8DFF
        case .gpu: 0xB88CFF
        case .ane: 0xFF9A2E
        case .memory: 0x5BF2C8
        case .swap: 0xFF7DB8
        case .disk: 0x3CCFD6
        case .network: 0x7BE36B
        }
    }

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
    /// 宝石の絵の枠（グリントがはみ出せる余白を含む）と、宝石本体の大きさ。
    static let wingGemCanvas = CGSize(width: 26, height: 19)
    static let wingItemInnerSpacing: CGFloat = 0
    static let wingLabelSize: CGFloat = 7
    /// ラベルの行の高さ。宝石の枠と合わせて、項目の高さ（32pt 以内、上下 2pt 以上の余白）を決める。
    static let wingLabelHeight: CGFloat = 9
    /// 常駐ビューの外側の角丸。
    static let wingCornerRadius: CGFloat = 8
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
