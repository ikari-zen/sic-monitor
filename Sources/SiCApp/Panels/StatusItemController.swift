import AppKit
import SiCCore
import SwiftUI

/// ノッチのある画面がないとき（外部ディスプレイだけ）のメニューバー表示。
/// クリックで詳細パネルを開く。開閉は macOS 27 の `expandedInterfaceDelegate` に任せる。
///
/// ただし `performClick` ではセッションが始まらず、ボタンの action だけが届いた（実機で確認）。
/// 実際のクリックでセッションが始まるかは未確認なので、action も受け、セッションがないときは自分で開閉する。
/// 右クリックは「設定…」と「終了」のメニュー。
@MainActor
final class StatusItemController: NSObject, @MainActor NSStatusItemExpandedInterfaceDelegate {
    /// ボタンと詳細パネルのすき間。
    private static let panelGap: CGFloat = 4

    private let model: MetricsModel
    private let openSettings: () -> Void
    private let showProcesses: (ProcessResource) -> Void
    private let statusItem: NSStatusItem
    private let panel: OverlayPanel
    private let hostingView: NSHostingView<DetailView>
    private var globalMonitor: Any?

    init(model: MetricsModel, openSettings: @escaping () -> Void, showProcesses: @escaping (ProcessResource) -> Void) {
        self.model = model
        self.openSettings = openSettings
        self.showProcesses = showProcesses
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        panel = OverlayPanel(contentRect: .zero, level: .popUpMenu)
        hostingView = NSHostingView(rootView: DetailView(model: model, isPinned: false,
                                                         actions: DetailActions(togglePin: nil, quit: { NSApp.terminate(nil) })))
        super.init()
        hostingView.rootView = DetailView(model: model, isPinned: false,
                                          actions: DetailActions(togglePin: nil, quit: { NSApp.terminate(nil) },
                                                                 showProcesses: { [weak self] resource in
                                                                     self?.dismiss()
                                                                     self?.showProcesses(resource)
                                                                 }))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        statusItem.expandedInterfaceDelegate = self
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(buttonClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        refresh()
    }

    func close() {
        dismiss()
        hidePanel()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    /// 新しいスナップショットが来たら呼ぶ。メニューバーの文字を更新する。
    func refresh() {
        guard let button = statusItem.button else { return }
        let cpu = model.latest?.cpu.map { MetricFormat.percent($0.overall) } ?? "--"
        let gpu = model.latest?.gpu.map { MetricFormat.percent($0.deviceUtilization) } ?? "--"
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        button.attributedTitle = NSAttributedString(string: "CPU \(cpu)  GPU \(gpu)", attributes: [.font: font])
        button.setAccessibilityLabel("\(AppIdentity.appName) CPU \(cpu) GPU \(gpu)")
    }

    // MARK: - クリック

    @objc private func buttonClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }
        // セッション中（delegate が開いた）なら、開閉はセッションに任せる。
        guard statusItem.expandedInterfaceSession == nil else { return }
        if panel.isVisible { hidePanel() } else { showPanel() }
    }

    private func showContextMenu() {
        dismiss()
        let menu = NSMenu()
        let settings = NSMenuItem(title: "設定…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "\(AppIdentity.appName) を終了", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        // メニューを付けている間は delegate が呼ばれない。出したらすぐ外す。
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenSettings() { openSettings() }

    /// 閉じる。セッションがあれば cancel（delegate 経由で hidePanel が呼ばれる）、なければ直接。
    private func dismiss() {
        if let session = statusItem.expandedInterfaceSession { session.cancel() } else { hidePanel() }
    }

    // MARK: - NSStatusItemExpandedInterfaceDelegate

    func statusItem(_ statusItem: NSStatusItem,
                    didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        showPanel()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        hidePanel()
    }

    // MARK: - 詳細パネル

    private func showPanel() {
        guard let buttonWindow = statusItem.button?.window, let screen = buttonWindow.screen else { return }
        let size = hostingView.rootView.measuredSize(maxHeight: screen.visibleFrame.height)
        let anchor = buttonWindow.frame
        let visible = screen.visibleFrame
        var x = anchor.midX - size.width / 2
        x = min(max(x, visible.minX), visible.maxX - size.width)
        let frame = CGRect(x: x, y: anchor.minY - Self.panelGap - size.height, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        // ほかのアプリをクリックしたら閉じる（ヘッダーの説明どおり、セッションは自分で cancel する）。
        if globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
        }
    }

    private func hidePanel() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        globalMonitor = nil
        panel.orderOut(nil)
    }
}
