import SiCCore
import SwiftUI

/// ノッチの左右に出す常駐ビュー。設定で選んだ項目を、リングゲージ・ラベル・直近の波形で並べる。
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
                WingItemView(reading: WingReading.make(metric, latest: latest, samples: samples))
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

/// 1 項目: 左にリングゲージ（中に小さな数値）、右にラベルと直近 30 秒の波形。
struct WingItemView: View, Equatable {
    let reading: WingReading

    var body: some View {
        HStack(spacing: Metrics.wingItemInnerSpacing) {
            RingGauge(gauge: reading.gauge, color: color, text: reading.valueText)
                .frame(width: Metrics.wingRingDiameter, height: Metrics.wingRingDiameter)
            VStack(alignment: .leading, spacing: 2) {
                Text(reading.metric.shortLabel)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.wingSecondaryText)
                    .lineLimit(1)
                Sparkline(values: reading.trend, color: isDimmed ? Palette.wingTrack : color)
                    .frame(height: Metrics.wingSparklineHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.accessibilityText)
        .help(reading.accessibilityText)
    }

    private var isDimmed: Bool {
        switch reading.gauge {
        case .unavailable, .waiting: true
        case .value, .activity: false
        }
    }

    /// 項目の色。CPU・GPU・ANE は負荷が上がると黄、さらに上がると赤に変える。
    private var color: Color {
        switch reading.level {
        case .high: Palette.loadHigh
        case .elevated: Palette.loadElevated
        case .normal, nil: Palette.color(for: reading.metric)
        }
    }
}

/// 上端から時計回りに満ちるリング。線は枠の内側に収める。
private struct RingGauge: View {
    let gauge: WingReading.Gauge
    let color: Color
    let text: String
    private let inset = Metrics.wingRingLineWidth / 2

    var body: some View {
        ZStack {
            Circle().inset(by: inset).stroke(Palette.wingTrack, lineWidth: Metrics.wingRingLineWidth)
            switch gauge {
            case .value(let f):
                Circle()
                    .inset(by: inset)
                    .trim(from: 0, to: f)
                    .stroke(color, style: StrokeStyle(lineWidth: Metrics.wingRingLineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                label(text, color: Palette.wingText)
            case .activity(let isActive):
                Circle()
                    .fill(isActive ? color : Palette.wingTrack)
                    .frame(width: 6, height: 6)
            case .unavailable:
                label(text, color: Palette.wingSecondaryText)
            case .waiting:
                EmptyView()
            }
        }
    }

    private func label(_ s: String, color: Color) -> some View {
        Text(s)
            .font(.system(size: 8, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Metrics.wingRingLineWidth + 0.5)
    }
}

/// 直近の値の小さな折れ線（0〜1、古い順）。欠けた点で線を切る。点が足りないときは右に寄せる。
struct Sparkline: View {
    let values: [Double?]
    let color: Color

    var body: some View {
        ZStack {
            SparklineShape(values: values, capacity: WingReading.trendLength, closed: true)
                .fill(color.opacity(0.25))
            SparklineShape(values: values, capacity: WingReading.trendLength, closed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            // 基線（値がずっと 0 でも、ここに波形が出ると分かるように）。
            Rectangle().fill(Palette.wingTrack).frame(height: 0.5).frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

struct SparklineShape: Shape {
    let values: [Double?]
    let capacity: Int
    /// true なら下端まで閉じた面（塗り用）。
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard capacity > 1, !values.isEmpty else { return path }
        let step = rect.width / CGFloat(capacity - 1)
        let offset = capacity - min(values.count, capacity)
        var run: [CGPoint] = []

        func flush() {
            defer { run.removeAll(keepingCapacity: true) }
            guard let first = run.first, let last = run.last else { return }
            if closed {
                guard run.count > 1 else { return }
                path.move(to: CGPoint(x: first.x, y: rect.maxY))
                run.forEach { path.addLine(to: $0) }
                path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
                path.closeSubpath()
            } else if run.count == 1 {
                // 1 点だけなら短い横線にする（点は見えないので）。
                path.move(to: CGPoint(x: first.x - step / 2, y: first.y))
                path.addLine(to: CGPoint(x: first.x + step / 2, y: first.y))
            } else {
                path.addLines(run)
            }
        }

        for (i, v) in values.suffix(capacity).enumerated() {
            guard let v, v.isFinite else { flush(); continue }
            let x = rect.minX + CGFloat(offset + i) * step
            let y = rect.maxY - CGFloat(min(max(v, 0), 1)) * rect.height
            run.append(CGPoint(x: x, y: y))
        }
        flush()
        return path
    }
}
