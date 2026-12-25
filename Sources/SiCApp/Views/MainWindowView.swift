import SiCCore
import SwiftUI

/// メインウィンドウの中身。概要と、リソース別のプロセス詳細を切り替える（タブではなく画面遷移）。
struct MainWindowView: View {
    let model: MetricsModel
    let processModel: ProcessModel

    var body: some View {
        Group {
            switch processModel.route {
            case .overview where !processModel.isWindowVisible:
                // 見えていない間は中身を作らない（毎秒グラフを作り直さない）。
                Color.clear
            case .overview:
                ScrollView {
                    DetailContent(model: model, onSelect: processModel.open)
                        .frame(maxWidth: Metrics.detailWidth)
                        .padding(16)
                        .frame(maxWidth: .infinity)
                }
            case .detail(let resource):
                ProcessDetailView(resource: resource, model: processModel, metrics: model)
            }
        }
        .background(Palette.contentBackground)
    }
}
