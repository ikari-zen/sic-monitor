import SwiftUI

/// 設定画面。ノッチに出す項目を選ぶ（変更はすぐ保存され、ノッチに反映される）。
struct SettingsView: View {
    let settings: SettingsModel
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                ForEach(WingMetric.allCases) { metric in
                    Toggle(metric.title, isOn: binding(for: metric))
                        .disabled(!settings.canHide(metric))
                }
            } header: {
                Text("ノッチに表示する項目")
            } footer: {
                Text("前半を左、後半を右に表示します。最低 1 つは選んでください。詳細パネルには常にすべての項目が出ます。")
                    .font(.caption)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle("ログイン時に起動", isOn: Binding(
                    get: { loginEnabled },
                    set: { newValue in
                        loginError = LoginItem.setEnabled(newValue)
                        loginEnabled = LoginItem.isEnabled
                    }))
                    .disabled(!LoginItem.isAvailable)
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if LoginItem.requiresApproval {
                    Text("システム設定の「ログイン項目」で許可してください。").font(.caption).foregroundStyle(Palette.label)
                }
            } header: {
                Text("起動")
            }
        }
        .formStyle(.grouped)
        .frame(width: Metrics.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func binding(for metric: WingMetric) -> Binding<Bool> {
        Binding(get: { settings.isShown(metric) }, set: { settings.setShown(metric, $0) })
    }
}
