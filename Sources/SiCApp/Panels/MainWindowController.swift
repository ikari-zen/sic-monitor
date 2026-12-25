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

    func show(reason: String) {
        AppLog.event("mainWindow.show reason=\(reason) wasVisible=\(window?.isVisible ?? false)")
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible, window.frameAutosaveName.isEmpty { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        updateVisibility()
    }

    /// そのリソースのプロセス一覧を、メインウィンドウで開く。
    func showProcesses(_ resource: ProcessResource) {
        processModel.jump(to: resource)
        show(reason: "showProcesses")
    }

    /// アプリ終了時。取得を止め、nettop の子プロセスを残さない。
    func shutdown() {
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        processModel.shutdown()
    }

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
        // 取得を止めるのは「閉じる・隠す・畳む」だけ。Space の切り替えや他のウィンドウの陰では止めない
        // （そのたびに nettop を起動し直さない）。
        let names: [(Notification.Name, AnyObject?)] = [
            (NSWindow.willCloseNotification, window), (NSWindow.didMiniaturizeNotification, window),
            (NSWindow.didDeminiaturizeNotification, window),
            (NSApplication.didHideNotification, NSApp), (NSApplication.didUnhideNotification, NSApp),
        ]
        for (name, object) in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                let closing = note.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated { closing ? self?.windowClosed() : self?.updateVisibility() }
            })
        }
        return window
    }

    private func windowClosed() {
        processModel.windowClosed(resetToOverview: Self.resetsToOverviewOnClose)
    }

    /// 見えている（閉じても畳まれてもアプリを隠してもいない）ときだけ取得する。
    private func updateVisibility() {
        guard let window else { return }
        let visible = window.isVisible && !window.isMiniaturized && !NSApp.isHidden
        processModel.setWindowVisible(visible)
    }
}
