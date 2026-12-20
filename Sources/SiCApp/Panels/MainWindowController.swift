import AppKit
import SiCCore
import SwiftUI

/// メインウィンドウ。詳細（全項目の数値とグラフ）を通常のウィンドウで見せる。閉じてもアプリは終了しない
/// （ノッチ常駐は続く）。Dock のアイコンのクリックで再表示する。
@MainActor
final class MainWindowController {
    private let model: MetricsModel
    private var window: NSWindow?

    init(model: MetricsModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible, window.frameAutosaveName.isEmpty { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = ScrollView {
            DetailContent(model: model)
                .padding(16)
        }
        .frame(width: Metrics.detailWidth + 32)
        .background(Palette.contentBackground)
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = AppIdentity.appName
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("MainWindow")
        return window
    }
}
