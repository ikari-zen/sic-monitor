import SiCCore
import SwiftUI

/// 1 つのリソースを使っているプロセスの一覧。左上に「戻る」ボタン（⌘[ と Esc でも戻る）。
struct ProcessDetailView: View {
    let resource: ProcessResource
    let model: ProcessModel
    let metrics: MetricsModel

    private static let aneNotice = "ANE の使用率ではありません。ANE 用に確保されたメモリ量と、ANE を開いているプロセスの一覧です。"
    private static let unavailableNotice = "取得できません（OS の更新で変わった可能性）"
    private static let networkNotice = "このプロセス別の通信量の取得は CPU を多く使います。"
    private static let emptyNotice = "該当なし"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if resource == .ane { aneSummary }
            if resource == .network {
                Text(Self.networkNotice).font(.caption).foregroundStyle(Palette.label)
            }
            content
        }
        .padding(16)
        .foregroundStyle(.primary)
        .background(Palette.contentBackground)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: model.goBack) {
                Label("戻る", systemImage: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: .command)
            .help("概要に戻る（⌘[ / Esc）")
            .background(escapeShortcut)
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
    }

    private var title: String {
        resource == .ane ? "ANE に関係するプロセス" : "\(resource.title) を使っているプロセス"
    }

    /// Esc でも戻る。見えない 2 つ目のボタンに割り当てる。
    private var escapeShortcut: some View {
        Button("", action: model.goBack)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    /// ANE: 使用率ではないことの明記と、今の ANE 電力（全体）。
    private var aneSummary: some View {
        let ane = metrics.ane
        return VStack(alignment: .leading, spacing: 4) {
            Text(Self.aneNotice)
                .font(.caption)
                .foregroundStyle(Palette.label)
            Text("ANE 電力（全体）: \(ane.powerText ?? "n/a")　状態: \(ane.statusText)")
                .font(.callout.monospacedDigit())
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.data {
        case nil:
            measuring
        case .unavailable(let reason):
            VStack(spacing: 6) {
                Text(Self.unavailableNotice).font(.title3.weight(.semibold))
                Text(reason).font(.caption).foregroundStyle(Palette.label)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .processes(let s):
            if s.isBaseline { measuring } else {
                list(resource.top(s.processes)) { ProcessTable(resource: resource, rows: $0) }
                unreadable(s.unreadableCount)
            }
        case .gpu(let s):
            if s.isBaseline { measuring } else {
                list(ProcessRanking.top(s.processes, using: ProcessRanking.gpuDescending)) { GPUTable(rows: $0) }
            }
        case .network(let s):
            if s.isBaseline { measuring } else {
                list(ProcessRanking.top(s.processes, using: ProcessRanking.networkDescending)) { NetworkTable(rows: $0) }
            }
        case .ane(let s):
            list(ProcessRanking.top(s.processes, using: ProcessRanking.aneDescending)) { ANETable(rows: $0) }
            unreadable(s.unreadableCount)
        }
    }

    /// 表。行がなければ「該当なし」。
    @ViewBuilder
    private func list<Row, Table: View>(_ rows: [Row], @ViewBuilder table: ([Row]) -> Table) -> some View {
        if rows.isEmpty {
            Text(Self.emptyNotice)
                .foregroundStyle(Palette.label)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            table(rows)
        }
    }

    private var measuring: some View {
        Text("計測中…")
            .foregroundStyle(Palette.label)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func unreadable(_ n: Int) -> some View {
        Text("読めないプロセス \(n) 件")
            .font(.caption)
            .foregroundStyle(Palette.label)
    }
}

private func numeric(_ s: String) -> some View {
    Text(s).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
}

private func pidText(_ pid: Int32) -> some View {
    Text(String(pid)).monospacedDigit().foregroundStyle(Palette.label)
}

/// CPU・メモリ・Disk の表。並びは呼び出し側（そのリソースの値の降順で固定）。
private struct ProcessTable: View {
    let resource: ProcessResource
    let rows: [ProcessUsage]

    var body: some View {
        Table(rows) {
            TableColumn("名前") { p in Text(p.name).lineLimit(1) }
            TableColumn("PID") { p in pidText(p.pid) }
                .width(min: 50, ideal: 60, max: 80)
            switch resource {
            case .memory:
                TableColumn("メモリ") { p in numeric(MetricFormat.processBytes(p.footprintBytes)) }
                    .width(min: 70, ideal: 90, max: 120)
            case .disk:
                TableColumn("読み込み") { p in numeric(MetricFormat.rate(p.diskReadBytesPerSec)) }
                    .width(min: 80, ideal: 100, max: 130)
                TableColumn("書き込み") { p in numeric(MetricFormat.rate(p.diskWriteBytesPerSec)) }
                    .width(min: 80, ideal: 100, max: 130)
            default:
                TableColumn("CPU") { p in numeric(MetricFormat.processCPU(p.cpuPercent)) }
                    .width(min: 60, ideal: 70, max: 90)
                TableColumn("エネルギー") { p in numeric(MetricFormat.watts(p.energyWatts)) }
                    .width(min: 70, ideal: 80, max: 100)
            }
        }
    }
}

private struct GPUTable: View {
    let rows: [GPUProcessUsage]

    var body: some View {
        Table(rows) {
            TableColumn("名前") { p in Text(p.name).lineLimit(1) }
            TableColumn("PID") { p in pidText(p.pid) }
                .width(min: 50, ideal: 60, max: 80)
            TableColumn("GPU") { p in numeric(MetricFormat.processCPU(p.gpuPercent)) }
                .width(min: 60, ideal: 70, max: 90)
        }
    }
}

private struct NetworkTable: View {
    let rows: [NetworkProcessUsage]

    var body: some View {
        Table(rows) {
            TableColumn("名前") { p in Text(p.name).lineLimit(1) }
            TableColumn("PID") { p in pidText(p.pid) }
                .width(min: 50, ideal: 60, max: 80)
            TableColumn("受信") { p in numeric(MetricFormat.rate(p.rxBytesPerSec)) }
                .width(min: 80, ideal: 100, max: 130)
            TableColumn("送信") { p in numeric(MetricFormat.rate(p.txBytesPerSec)) }
                .width(min: 80, ideal: 100, max: 130)
        }
    }
}

/// ANE: 名前・PID・ANE メモリ・ANE を開いているか。開いているかは色に頼らず文字でも出す。
private struct ANETable: View {
    let rows: [ANEProcessUsage]

    /// 色に頼らず文字でも区別する。nil は ANE のロードバランサーが見つからず、分からないとき。
    private static func openText(_ open: Bool?) -> String {
        switch open {
        case true?: "● 開いている"
        case false?: "—"
        case nil: "不明"
        }
    }

    private static func openLabel(_ open: Bool?) -> String {
        switch open {
        case true?: "ANE を開いている"
        case false?: "ANE を開いていない"
        case nil: "ANE を開いているか不明"
        }
    }

    var body: some View {
        Table(rows) {
            TableColumn("名前") { p in Text(p.name).lineLimit(1) }
            TableColumn("PID") { p in pidText(p.pid) }
                .width(min: 50, ideal: 60, max: 80)
            TableColumn("ANE メモリ") { p in
                numeric(p.neuralFootprintBytes.map(MetricFormat.processBytes) ?? "—")
            }
            .width(min: 80, ideal: 100, max: 130)
            TableColumn("ANE を開いている") { p in
                Text(Self.openText(p.hasClientOpen))
                    .accessibilityLabel(Self.openLabel(p.hasClientOpen))
            }
            .width(min: 100, ideal: 120, max: 150)
        }
    }
}
