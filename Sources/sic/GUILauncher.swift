import AppKit
import SiCCore

/// `sic gui` / `sic open`。bundle ID で SiC Monitor.app を探して起動する（起動中なら前面に）。
/// Homebrew の binary はシンボリックリンクなので Bundle.main からは探さない。
enum GUILauncher {
    static let notFoundExitCode: Int32 = 1

    static func launch() async -> Int32 {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppIdentity.bundleIdentifier) else {
            writeStderr("sic: \(AppIdentity.appName).app が見つかりません。scripts/bundle.sh で作り、/Applications か ~/Applications に置いてください。")
            return notFoundExitCode
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            return 0
        } catch {
            writeStderr("sic: \(AppIdentity.appName).app を起動できません: \(error)")
            return 1
        }
    }
}
