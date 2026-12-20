import Foundation
import ServiceManagement

/// ログイン時の自動起動（`SMAppService.mainApp`）。登録するとシステム設定の「ログイン項目」に出る。
/// .app の外（`swift run` など）では登録できないので、何もしない。
@MainActor
enum LoginItem {
    /// 起動引数。`scripts/install.sh` が付けて、インストール直後に 1 回だけ登録する。
    static let enableArgument = "--enable-login-item"

    static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// 有効（登録済み）か。ユーザーが「ログイン項目」で外したあとは `.notRegistered`。
    static var isEnabled: Bool { isAvailable && status == .enabled }

    /// 承認待ち（システム設定の許可が要る）か。
    static var requiresApproval: Bool { isAvailable && status == .requiresApproval }

    /// 登録・解除。失敗したときは理由を返す（権限や署名の問題。標準エラーにも出す）。
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        guard isAvailable else { return "アプリ（.app）から起動したときだけ設定できます" }
        do {
            if enabled {
                if status != .enabled { try SMAppService.mainApp.register() }
            } else if status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            let message = "ログイン時の起動を\(enabled ? "登録" : "解除")できません: \(error.localizedDescription)"
            FileHandle.standardError.write(Data("SiC Monitor: \(message)\n".utf8))
            return message
        }
    }
}
