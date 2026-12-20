import SiCCore
import SwiftUI

/// 1 つのリソースを使っているプロセスの一覧。左上に「戻る」ボタン（⌘[ と Esc でも戻る）。
struct ProcessDetailView: View {
    let resource: ProcessResource
    let model: ProcessModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if resource.isSupported {
                supportedContent
            } else {
                placeholder
            }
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
            Text("\(resource.title) を使っているプロセス")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
    }

    /// Esc でも戻る。見えない 2 つ目のボタンに割り当てる。
    private var escapeShortcut: some View {
        Button("", action: model.goBack)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var supportedContent: some View {
        if let snapshot = model.snapshot, !snapshot.isBaseline {
            ProcessTable(resource: resource, rows: resource.top(snapshot.processes))
            Text("読めないプロセス \(snapshot.unreadableCount) 件")
                .font(.caption)
                .foregroundStyle(Palette.label)
        } else {
            Text("計測中…")
                .foregroundStyle(Palette.label)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Text("準備中").font(.title3.weight(.semibold))
            Text("\(resource.title) のプロセス別の使用量は、まだ表示できません。")
                .font(.callout)
                .foregroundStyle(Palette.label)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 上位 N 件の表。並びは呼び出し側（そのリソースの値の降順で固定）。
private struct ProcessTable: View {
    let resource: ProcessResource
    let rows: [ProcessUsage]

    var body: some View {
        Table(rows) {
            TableColumn("名前") { p in Text(p.name).lineLimit(1) }
            TableColumn("PID") { p in
                Text(String(p.pid)).monospacedDigit().foregroundStyle(Palette.label)
            }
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

    private func numeric(_ s: String) -> some View {
        Text(s).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
    }
}
