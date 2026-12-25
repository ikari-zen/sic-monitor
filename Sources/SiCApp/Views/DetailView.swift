import Charts
import SiCCore
import SwiftUI

/// 詳細パネルの操作（ヘッダーのボタン）。
struct DetailActions {
    var togglePin: (() -> Void)?
    var quit: () -> Void
    /// 節のクリック（そのリソースを使っているプロセスを見る）。nil なら節はクリックできない。
    var showProcesses: ((ProcessResource) -> Void)?
}

/// 詳細パネル。外枠と操作ボタンだけ Liquid Glass、数値とグラフは不透明な地の上に置く。
struct DetailView: View {
    let model: MetricsModel
    let isPinned: Bool
    let actions: DetailActions

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: Metrics.glassFrameInset) {
                header
                content
                    .padding(14)
                    .background(Palette.contentBackground,
                                in: RoundedRectangle(cornerRadius: Metrics.innerCornerRadius, style: .continuous))
            }
            .padding(Metrics.glassFrameInset)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.outerCornerRadius, style: .continuous))
        }
        .frame(width: Metrics.detailWidth)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(AppIdentity.appName)
                .font(.headline)
                .foregroundStyle(.primary)
                .padding(.leading, 10)
            Spacer()
            if let togglePin = actions.togglePin {
                Button(action: togglePin) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.glass)
                .help(isPinned ? "固定を解除" : "開いたままにする")
            }
            Button(action: actions.quit) {
                Image(systemName: "power")
            }
            .buttonStyle(.glass)
            .help("\(AppIdentity.appName) を終了")
        }
        .padding(.top, 4)
        .padding(.horizontal, 4)
    }

    private var content: some View { DetailContent(model: model, onSelect: actions.showProcesses) }
}

/// 詳細の中身（各項目の数値とグラフ）。ノッチの詳細パネルとメインウィンドウで共有する。
struct DetailContent: View {
    let model: MetricsModel
    /// 節のクリック。nil（ノッチの詳細パネル）なら節はクリックできない。
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        let s = model.latest
        let samples = model.samples
        return VStack(alignment: .leading, spacing: 12) {
            CPUSection(cpu: s?.cpu, error: s?.errors["cpu"], gpu: s?.gpu, gpuError: s?.errors["gpu"], samples: samples, onSelect: onSelect)
            Divider()
            ANESection(display: model.ane, samples: samples, onSelect: onSelect)
            Divider()
            MemorySection(memory: s?.memory, error: s?.errors["memory"], samples: samples, onSelect: onSelect)
            Divider()
            DiskSection(disk: s?.disk, error: s?.errors["disk"], samples: samples, onSelect: onSelect)
            Divider()
            NetworkSection(network: s?.network, error: s?.errors["network"], samples: samples, onSelect: onSelect)
        }
        .foregroundStyle(.primary)
    }
}

extension DetailView {
    /// 幅を固定したときの高さ。パネルの frame を決めるのに使う。
    func measuredSize(maxHeight: CGFloat) -> CGSize {
        NSHostingController(rootView: self).sizeThatFits(in: CGSize(width: Metrics.detailWidth, height: maxHeight))
    }
}

// MARK: - Sections

private struct SectionTitle: View {
    let title: String
    let trailing: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline.monospacedDigit().weight(.semibold))
            }
        }
    }
}

private struct LabeledValue: View {
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(Palette.label)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }
}

private struct Unavailable: View {
    let reason: String?
    var body: some View {
        Text("n/a" + (reason.map { "（\($0)）" } ?? ""))
            .font(.caption)
            .foregroundStyle(Palette.label)
            .lineLimit(2)
    }
}

private struct CPUSection: View {
    let cpu: CPUMetrics?
    let error: String?
    let gpu: GPUMetrics?
    let gpuError: String?
    let samples: [HistorySample]
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "CPU", trailing: cpu.map { MetricFormat.percent($0.overall) })
                if let cpu {
                    HStack(spacing: 12) {
                        if let p = cpu.performance { LabeledValue(label: "P", value: MetricFormat.percent(p)) }
                        if let e = cpu.efficiency { LabeledValue(label: "E", value: MetricFormat.percent(e)) }
                    }
                    CoreBars(cores: cpu.cores)
                } else {
                    Unavailable(reason: error)
                }
                UsageChart(samples: samples, kind: .cpu)
            }
            .selectable(.cpu, onSelect)
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "GPU", trailing: gpu.map { MetricFormat.percent($0.deviceUtilization) })
                if gpu == nil { Unavailable(reason: gpuError) }
                UsageChart(samples: samples, kind: .gpu)
            }
            .selectable(.gpu, onSelect)
        }
    }
}

/// コア別の使用率。P/E で色を分ける（凡例は文字で添える）。
private struct CoreBars: View {
    let cores: [CoreUsage]
    private let barHeight: CGFloat = 22

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(cores, id: \.index) { core in
                VStack(spacing: 2) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.1))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color(core.kind))
                            .frame(height: barHeight * min(max(core.usage, 0), 1))
                    }
                    .frame(height: barHeight)
                    Text(letter(core.kind)).font(.system(size: 8)).foregroundStyle(Palette.label)
                }
                .help("コア \(core.index) \(MetricFormat.percent(core.usage))")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("コア別の使用率")
    }

    private func color(_ k: CoreKind) -> Color {
        switch k {
        case .performance: Palette.performanceCore
        case .efficiency: Palette.efficiencyCore
        case .unknown: Color.gray
        }
    }

    private func letter(_ k: CoreKind) -> String {
        switch k {
        case .performance: "P"
        case .efficiency: "E"
        case .unknown: "?"
        }
    }
}

private struct ANESection: View {
    let display: ANEDisplay
    let samples: [HistorySample]
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "ANE", trailing: display.powerText ?? display.statusText)
            HStack(spacing: 12) {
                LabeledValue(label: "状態", value: display.statusText)
                if display.powerText == nil, display.status != .unavailable {
                    LabeledValue(label: "電力", value: "n/a")
                }
            }
            if let reason = display.reason { Unavailable(reason: reason) }
            if display.powerText != nil {
                RateChart(samples: samples, unit: .watts, series: [("電力", Palette.ane, \.aneWatts)])
            }
        }
        .selectable(.ane, onSelect)
    }
}

private struct MemorySection: View {
    let memory: MemoryMetrics?
    let error: String?
    let samples: [HistorySample]
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "メモリ", trailing: memory.map { "\(MetricFormat.bytes($0.usedBytes)) / \(MetricFormat.bytes($0.totalBytes))" })
            if let memory {
                HStack(spacing: 12) {
                    LabeledValue(label: "App", value: MetricFormat.bytes(memory.appBytes))
                    LabeledValue(label: "Wired", value: MetricFormat.bytes(memory.wiredBytes))
                    LabeledValue(label: "圧縮", value: MetricFormat.bytes(memory.compressedBytes))
                    LabeledValue(label: "圧力", value: pressureText(memory.pressure))
                }
                MemoryChart(samples: samples)
                if let used = memory.swapUsedBytes, let total = memory.swapTotalBytes {
                    SectionTitle(title: "スワップ", trailing: "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))")
                    RateChart(samples: samples, unit: .bytes, series: [("スワップ", Palette.swap, \.swapUsedBytes)])
                }
            } else {
                Unavailable(reason: error)
            }
        }
        .selectable(.memory, onSelect)
    }

    private func pressureText(_ p: MemoryPressure) -> String {
        switch p {
        case .normal: "通常"
        case .warning: "警告"
        case .critical: "危険"
        case .unknown: "不明"
        }
    }
}

private struct DiskSection: View {
    let disk: DiskMetrics?
    let error: String?
    let samples: [HistorySample]
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Disk", trailing: disk.map { "空き \(MetricFormat.bytes($0.availableBytes))" })
            if let disk {
                HStack(spacing: 12) {
                    LabeledValue(label: "全体", value: MetricFormat.bytes(disk.totalBytes))
                    LabeledValue(label: "R", value: MetricFormat.rate(disk.readBytesPerSec))
                    LabeledValue(label: "W", value: MetricFormat.rate(disk.writeBytesPerSec))
                }
                RateChart(samples: samples, unit: .bytesPerSecond,
                          series: [("R", Palette.read, \.diskReadBytesPerSec), ("W", Palette.write, \.diskWriteBytesPerSec)])
            } else {
                Unavailable(reason: error)
            }
        }
        .selectable(.disk, onSelect)
    }
}

private struct NetworkSection: View {
    let network: NetworkMetrics?
    let error: String?
    let samples: [HistorySample]
    var onSelect: ((ProcessResource) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Network", trailing: nil)
            if let network {
                HStack(spacing: 12) {
                    LabeledValue(label: "↓", value: MetricFormat.rate(network.rxBytesPerSec))
                    LabeledValue(label: "↑", value: MetricFormat.rate(network.txBytesPerSec))
                }
                RateChart(samples: samples, unit: .bytesPerSecond,
                          series: [("↓", Palette.rx, \.netRxBytesPerSec), ("↑", Palette.tx, \.netTxBytesPerSec)])
            } else {
                Unavailable(reason: error)
            }
        }
        .selectable(.network, onSelect)
    }
}

// MARK: - Charts

/// グラフの 1 点。値が nil のサンプルは、描く前に取り除く。
/// `ForEach` の中で `if let` を使うと、Swift Charts（macOS 27）が項目の入れ替わりのたびに内部のノードを解放せず、
/// 毎秒数十 KB ずつ増えて約 20 時間で落ちる（実測）。ここで配列にしてから渡す。
struct ChartPoint: Identifiable, Equatable {
    let time: Date
    let value: Double
    var id: Date { time }

    static func points(_ samples: [HistorySample], _ keyPath: KeyPath<HistorySample, Double?>) -> [ChartPoint] {
        samples.compactMap { sample in
            guard let value = sample[keyPath: keyPath], value.isFinite else { return nil }
            return ChartPoint(time: sample.time, value: value)
        }
    }
}

/// CPU または GPU の使用率（0〜100%）の直近 60 秒。節ごとに 1 つ（クリック先を取り違えないため、重ねない）。
private struct UsageChart: View {
    enum Kind {
        case cpu, gpu
        var name: String { self == .cpu ? "CPU" : "GPU" }
        var color: Color { self == .cpu ? Palette.cpu : Palette.gpu }
        var value: KeyPath<HistorySample, Double?> { self == .cpu ? \.cpu : \.gpu }
    }

    let samples: [HistorySample]
    let kind: Kind

    var body: some View { chart }

    private var chart: some View {
        Chart {
            ForEach(ChartPoint.points(samples, kind.value)) { p in
                LineMark(x: .value("時刻", p.time), y: .value("使用率", p.value), series: .value("系列", kind.name))
                    .foregroundStyle(kind.color)
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 1]) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(MetricFormat.percent(d)) } }
                    .foregroundStyle(Palette.label)
            }
        }
        .chartXAxis(.hidden)
        .frame(height: Metrics.chartHeight)
    }
}

/// メモリの使用率（0〜100%）の直近 60 秒。
private struct MemoryChart: View {
    let samples: [HistorySample]

    var body: some View {
        Chart {
            ForEach(ChartPoint.points(samples, \.memoryUsed)) { p in
                LineMark(x: .value("時刻", p.time), y: .value("使用率", p.value), series: .value("系列", "メモリ"))
                    .foregroundStyle(Palette.memory)
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 1]) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(MetricFormat.percent(d)) } }
                    .foregroundStyle(Palette.label)
            }
        }
        .chartXAxis(.hidden)
        .frame(height: Metrics.chartHeight)
    }
}

private struct RateChart: View {
    enum Unit {
        case bytesPerSecond, watts, bytes

        /// 縦軸の上限の最小値。値がほぼ 0 でも線が中ほどに浮かないように、0 から始めてこの高さを取る。
        var minimumScale: Double {
            switch self {
            case .bytesPerSecond: 100_000   // 100 KB/s
            case .watts: 0.5
            case .bytes: 100_000_000   // 100 MB
            }
        }
    }

    let samples: [HistorySample]
    let unit: Unit
    let series: [(name: String, color: Color, value: KeyPath<HistorySample, Double?>)]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if series.count > 1 { Legend(items: series.map { ($0.name, $0.color) }) }
            chart
        }
    }

    private var peak: Double {
        series.flatMap { item in samples.compactMap { $0[keyPath: item.value] } }.filter(\.isFinite).max() ?? 0
    }

    private var chart: some View {
        Chart {
            ForEach(series, id: \.name) { item in
                ForEach(ChartPoint.points(samples, item.value)) { p in
                    LineMark(x: .value("時刻", p.time), y: .value("値", p.value), series: .value("系列", item.name))
                        .foregroundStyle(item.color)
                }
            }
        }
        .chartYScale(domain: 0...max(peak, unit.minimumScale))
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 2)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(format(d)) } }
                    .foregroundStyle(Palette.label)
            }
        }
        .chartXAxis(.hidden)
        .frame(height: Metrics.chartHeight)
    }

    private func format(_ v: Double) -> String {
        switch unit {
        case .bytesPerSecond: MetricFormat.rate(v)
        case .watts: MetricFormat.watts(v)
        case .bytes: MetricFormat.bytes(Int64(max(min(v, 1e15), 0)))
        }
    }
}

private struct Legend: View {
    let items: [(String, Color)]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 3) {
                    Circle().fill(item.1).frame(width: 6, height: 6)
                    Text(item.0).font(.system(size: 9)).foregroundStyle(Palette.label)
                }
            }
        }
    }
}

// MARK: - クリックできる節

/// 節をクリックしてプロセスの一覧へ進めるようにする。`onSelect` が nil なら何もしない（ノッチの詳細パネル）。
private struct SelectableSection: ViewModifier {
    let resource: ProcessResource
    let onSelect: ((ProcessResource) -> Void)?
    @State private var isHovering = false

    private static let hoverFillOpacity = 0.07
    private static let cornerRadius: CGFloat = 8
    private static let inset: CGFloat = 6

    func body(content: Content) -> some View {
        if let onSelect {
            Button { onSelect(resource) } label: {
                content
                    .padding(Self.inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(isHovering ? Self.hoverFillOpacity : 0))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help("クリックでプロセスを表示")
            .accessibilityHint("\(resource.title) を使っているプロセスを表示")
            .accessibilityAddTraits(.isButton)
        } else {
            content
        }
    }
}

private extension View {
    func selectable(_ resource: ProcessResource, _ onSelect: ((ProcessResource) -> Void)?) -> some View {
        modifier(SelectableSection(resource: resource, onSelect: onSelect))
    }
}
