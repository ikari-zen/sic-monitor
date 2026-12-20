import AppKit
import SiCCore
import SwiftUI

/// ノッチのある画面がないとき（外部ディスプレイだけ）のメニューバー表示。
/// クリックで詳細パネルを開く。開閉は macOS 27 の `expandedInterfaceDelegate` に任せる。
@MainActor
final class StatusItemController: NSObject, @MainActor NSStatusItemExpandedInterfaceDelegate {
    /// ボタンと詳細パネルのすき間。
    private static let panelGap: CGFloat = 4

    private let model: MetricsModel
    private let statusItem: NSStatusItem
    private let panel: OverlayPanel
    private let hostingView: NSHostingView<DetailView>
    private var globalMonitor: Any?

    init(model: MetricsModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        panel = OverlayPanel(contentRect: .zero, level: .popUpMenu)
        hostingView = NSHostingView(rootView: DetailView(model: model, isPinned: false,
                                                         actions: DetailActions(togglePin: nil, quit: { NSApp.terminate(nil) })))
        super.init()
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        statusItem.expandedInterfaceDelegate = self
        refresh()
    }

    func close() {
        statusItem.expandedInterfaceSession?.cancel()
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
        // ほかのアプリをクリックしたら閉じる（ヘッダーの説明どおり、自分で cancel する）。
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.statusItem.expandedInterfaceSession?.cancel() }
        }
    }

    private func hidePanel() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        globalMonitor = nil
        panel.orderOut(nil)
    }
}

