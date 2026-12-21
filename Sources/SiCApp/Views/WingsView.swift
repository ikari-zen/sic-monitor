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
        let samples = model.samples
        HStack(spacing: 0) {
            if leftWidth > 0 {
                wing(edge: .leading, metrics: layout.left, latest: latest, samples: samples)
                    .frame(width: leftWidth)
            }
            Color.clear.frame(width: notchWidth)
            if rightWidth > 0 {
                wing(edge: .trailing, metrics: layout.right, latest: latest, samples: samples)
                    .frame(width: rightWidth)
            }
        }
        .frame(height: height)
        .environment(\.colorScheme, .dark)
    }

    private func reading(_ metric: WingMetric, latest: SystemSnapshot?, samples: [HistorySample]) -> WingReading {
        let r = WingReading.make(metric, latest: latest, samples: samples)
        return DemoLoad.current.map(r.demo) ?? r
    }

    /// 外側の下の角だけ丸めた黒い地。ノッチ側は角を付けず、ノッチとつながって見えるようにする。
    private func wing(edge: HorizontalEdge, metrics: [WingMetric], latest: SystemSnapshot?,
                      samples: [HistorySample]) -> some View {
        let r = Metrics.wingCornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0,
                                           bottomLeadingRadius: edge == .leading ? r : 0,
                                           bottomTrailingRadius: edge == .trailing ? r : 0,
                                           topTrailingRadius: 0)
        return HStack(spacing: WingLayout.itemSpacing) {
            ForEach(metrics) { metric in
                WingItemView(reading: reading(metric, latest: latest, samples: samples))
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

/// 1 項目: 左に宝石、右にラベル（3 文字）と数値（2 行）。割合が高いほど宝石が強く光る。
/// 宝石は飾り（読み上げない）。色だけに頼らず、数値の文字を常に添える。
struct WingItemView: View, Equatable {
    let reading: WingReading
    /// 指定すると、その時刻で止めて描く（確認用の描画）。
    var pinnedTime: Double?

    var body: some View {
        HStack(spacing: Metrics.wingItemInnerSpacing) {
            GemView(style: GemStyle.make(gauge: reading.gauge), seed: seed, pinnedTime: pinnedTime)
            VStack(alignment: .leading, spacing: 1) {
                Text(reading.metric.shortLabel)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.wingSecondaryText)
                    .lineLimit(1)
                Text(displayText)
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isMuted ? Palette.wingSecondaryText : Palette.wingText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.accessibilityText)
        .help(reading.accessibilityText)
    }

    /// 項目ごとに色相をずらす（隣り合う宝石が同じ色にならないように）。
    private var seed: Double {
        Double(WingMetric.allCases.firstIndex(of: reading.metric) ?? 0) / Double(WingMetric.allCases.count)
    }

    /// 数値の文字。電力が取れず稼働だけ分かる ANE は、稼働・待機の文字にする。
    private var displayText: String {
        switch reading.gauge {
        case .activity(let isActive): isActive ? "稼働" : "待機"
        case .value, .unavailable, .waiting: reading.valueText
        }
    }

    private var isMuted: Bool {
        switch reading.gauge {
        case .unavailable, .waiting: true
        case .value, .activity: false
        }
    }
}
