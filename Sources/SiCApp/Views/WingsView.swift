import SiCCore
import SwiftUI

/// ノッチの左右に出す常駐ビュー。設定で選んだ項目を、小さな宝石と数値で並べる。
/// ノッチ本体の領域には何も描かない。地は常に黒なので、色はダークの外観で解決する。
struct WingsView: View {
    let model: MetricsModel
    let layout: WingLayout
    let leftWidth: CGFloat
    let notchWidth: CGFloat
    let rightWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let latest = model.latest
        HStack(spacing: 0) {
            if leftWidth > 0 {
                wing(edge: .leading, metrics: layout.left, latest: latest)
                    .frame(width: leftWidth)
            }
            Color.clear.frame(width: notchWidth)
            if rightWidth > 0 {
                wing(edge: .trailing, metrics: layout.right, latest: latest)
                    .frame(width: rightWidth)
            }
        }
        .frame(height: height)
        .environment(\.colorScheme, .dark)
    }

    private func reading(_ metric: WingMetric, latest: SystemSnapshot?) -> WingReading {
        let r = WingReading.make(metric, latest: latest)
        return DemoLoad.current.map(r.demo) ?? r
    }

    /// 外側の下の角だけ丸めた黒い地。ノッチ側は角を付けず、ノッチとつながって見えるようにする。
    private func wing(edge: HorizontalEdge, metrics: [WingMetric], latest: SystemSnapshot?) -> some View {
        let r = Metrics.wingCornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0,
                                           bottomLeadingRadius: edge == .leading ? r : 0,
                                           bottomTrailingRadius: edge == .trailing ? r : 0,
                                           topTrailingRadius: 0)
        return HStack(spacing: WingLayout.itemSpacing) {
            ForEach(metrics) { metric in
                WingItemView(reading: reading(metric, latest: latest))
                    .frame(width: WingLayout.itemWidth)
            }
        }
        .padding(.leading, edge == .leading ? WingLayout.outerPadding : WingLayout.innerPadding)
        .padding(.trailing, edge == .trailing ? WingLayout.outerPadding : WingLayout.innerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.wingBackground, in: shape)
        .contentShape(shape)
    }
}

/// 1 項目: 宝石の下にラベル（3 文字）。数値は出さない（読み上げと詳細パネルにある）。割合が高いほど宝石が強く光る。
/// 宝石は飾り（読み上げない）。取得できない・取得中は、宝石のくすみ・薄さで区別する。
struct WingItemView: View {
    let reading: WingReading
    /// 指定すると、その姿勢で止めて描く（確認用の描画）。
    var pinned: GemPose?

    var body: some View {
        VStack(spacing: Metrics.wingItemInnerSpacing) {
            gem
            label
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.accessibilityText)
        .help(reading.accessibilityText)
    }

    private var gem: some View {
        let style = GemStyle.make(reading: reading)
        return GemView(style: style, seed: seed, line: GemStyle.lineColor(for: reading.metric, style: style),
                       pinned: pinned)
    }

    private var label: some View {
        Text(reading.metric.shortLabel + reading.pressureMarker)
            .font(.system(size: Metrics.wingLabelSize, weight: .semibold))
            .foregroundStyle(Palette.wingSecondaryText)
            .lineLimit(1)
            .fixedSize()
            .frame(height: Metrics.wingLabelHeight)
    }

    /// 項目ごとに色相をずらす（隣り合う宝石が同じ色にならないように）。
    private var seed: Double {
        Double(WingMetric.allCases.firstIndex(of: reading.metric) ?? 0) / Double(WingMetric.allCases.count)
    }
}
