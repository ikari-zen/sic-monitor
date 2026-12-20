import AppKit
import SiCCore
import SwiftUI

/// メインウィンドウ。概要（全項目の数値とグラフ）と、リソース別のプロセス詳細を見せる。閉じてもアプリは終了しない
/// （ノッチ常駐は続く）。Dock のアイコンのクリックで再表示する。
/// プロセスの取得は詳細画面が見えている間だけ。ウィンドウを閉じる・隠す・隠れると止める。
@MainActor
final class MainWindowController {
    private static let defaultContentSize = NSSize(width: 560, height: 700)
    private static let minContentSize = NSSize(width: 520, height: 420)

    private let model: MetricsModel
    private let processModel = ProcessModel()
    private var window: NSWindow?
    private var observers: [NSObjectProtocol] = []

    /// 詳細画面のままウィンドウを閉じたとき、次に開くと概要から始めるか（ユーザーに確認中の既定。false なら詳細のまま再開）。
    static let resetsToOverviewOnClose = true

    init(model: MetricsModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible, window.frameAutosaveName.isEmpty { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        updateVisibility()
    }

    /// アプリ終了時。取得を止め、nettop の子プロセスを残さない。
    func shutdown() { processModel.shutdown() }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: MainWindowView(model: model, processModel: processModel))
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = AppIdentity.appName
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.minContentSize
        window.setContentSize(Self.defaultContentSize)
        window.setFrameAutosaveName("MainWindow")
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                let closing = note.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated { closing ? self?.windowClosed() : self?.updateVisibility() }
            })
        }
        return window
    }

    private func windowClosed() {
        processModel.windowClosed(resetToOverview: Self.resetsToOverviewOnClose)
    }

    /// 見えている（閉じても隠れても畳まれてもいない）ときだけ取得する。
    private func updateVisibility() {
        guard let window else { return }
        let visible = window.isVisible && !window.isMiniaturized
            && window.occlusionState.contains(.visible)
        processModel.setWindowVisible(visible)
    }
}
