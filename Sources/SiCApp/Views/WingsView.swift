import SwiftUI

/// ノッチの左右に出す常駐ビュー。左に CPU、右に GPU と ANE の稼働。ノッチ本体の領域には何も描かない。
struct WingsView: View {
    let model: MetricsModel
    let leftWidth: CGFloat
    let notchWidth: CGFloat
    let rightWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            wing(edge: .leading) {
                WingValue(label: "CPU", value: model.latest?.cpu.map { MetricFormat.percent($0.overall) })
            }
            .frame(width: leftWidth)
            Color.clear.frame(width: notchWidth)
            wing(edge: .trailing) {
                HStack(spacing: 4) {
                    WingValue(label: "GPU", value: model.latest?.gpu.map { MetricFormat.percent($0.deviceUtilization) })
                    Circle()
                        .fill(model.ane.status == .active ? Palette.ane : Palette.wingText.opacity(0.35))
                        .frame(width: 5, height: 5)
                        .accessibilityLabel("ANE \(model.ane.statusText)")
                }
            }
            .frame(width: rightWidth)
        }
        .frame(height: height)
    }

    /// 外側の下の角だけ丸めた黒い地。ノッチ側は角を付けず、ノッチとつながって見えるようにする。
    private func wing<Content: View>(edge: HorizontalEdge, @ViewBuilder content: () -> Content) -> some View {
        let r = Metrics.wingCornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0,
                                           bottomLeadingRadius: edge == .leading ? r : 0,
                                           bottomTrailingRadius: edge == .trailing ? r : 0,
                                           topTrailingRadius: 0)
        return content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.wingBackground, in: shape)
            .contentShape(shape)
    }
}

private struct WingValue: View {
    let label: String
    let value: String?

    var body: some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 9, weight: .semibold))
            Text(value ?? "--").font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(Palette.wingText)
        .lineLimit(1)
        .fixedSize()
    }
}
