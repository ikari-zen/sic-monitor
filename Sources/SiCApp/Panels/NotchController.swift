import AppKit
import Observation
import SwiftUI

/// ノッチ常駐の表示状態。
@MainActor
@Observable
final class NotchPresentation {
    var geometry: NotchGeometry
    /// 左右に出す項目（設定と画面の幅から決まる）。
    var layout: WingLayout
    var panelFrame: CGRect
    var isExpanded = false
    var isPinned = false

    init(geometry: NotchGeometry, layout: WingLayout) {
        self.geometry = geometry
        self.layout = layout
        self.panelFrame = geometry.collapsedPanelFrame
    }
}

/// ノッチの両脇の常駐ビューと、ホバー/クリックで開く詳細パネルを受け持つ。
@MainActor
final class NotchController: NSObject {
    /// ホバーしてから開くまで（通りすがりで開かないように）。
    private static let hoverOpenDelay: Duration = .milliseconds(150)
    /// 離れてから閉じるまで（パネルの縁を行き来しても閉じないように）。
    private static let hoverCloseDelay: Duration = .milliseconds(350)

    private let model: MetricsModel
    private let openSettings: () -> Void
    private let showProcesses: (ProcessResource) -> Void
    private let presentation: NotchPresentation
    private let panel: OverlayPanel
    private let hostingView: NSHostingView<NotchRootView>
    private var hoverTask: Task<Void, Never>?
    private var localMonitor: Any?
    private var globalMonitor: Any?

    init(model: MetricsModel, geometry: NotchGeometry, layout: WingLayout, openSettings: @escaping () -> Void,
         showProcesses: @escaping (ProcessResource) -> Void) {
        self.model = model
        self.openSettings = openSettings
        self.showProcesses = showProcesses
        let presentation = NotchPresentation(geometry: geometry, layout: layout)
        self.presentation = presentation
        self.panel = OverlayPanel(contentRect: geometry.collapsedPanelFrame)
        self.hostingView = NSHostingView(rootView: NotchRootView(model: model, presentation: presentation,
                                                                actions: DetailActions(togglePin: nil, quit: {})))
        super.init()
        hostingView.rootView = NotchRootView(model: model, presentation: presentation, actions: makeActions())
        // ウィンドウの大きさはこちらで決める。SwiftUI の理想の大きさに合わせて動かさない。
        hostingView.sizingOptions = []
        let container = HoverTrackingView(content: hostingView)
        container.onHoverChange = { [weak self] inside in self?.hoverChanged(inside) }
        panel.contentView = container
        installEventMonitors()
    }

    func show() {
        applyFrame()
        panel.orderFrontRegardless()
    }

    func close() {
        hoverTask?.cancel()
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        panel.orderOut(nil)
    }

    /// 画面の構成か、表示する項目が変わったとき。
    func update(geometry: NotchGeometry, layout: WingLayout) {
        presentation.geometry = geometry
        presentation.layout = layout
        applyFrame()
    }

    // MARK: - 開閉

    private func setExpanded(_ expanded: Bool) {
        guard presentation.isExpanded != expanded else { return }
        presentation.isExpanded = expanded
        if !expanded { presentation.isPinned = false }
        applyFrame()
    }

    private func togglePinned() {
        if presentation.isPinned {
            presentation.isPinned = false
            setExpanded(false)
        } else {
            presentation.isPinned = true
            setExpanded(true)
        }
    }

    private func applyFrame() {
        let g = presentation.geometry
        let frame: CGRect
        if presentation.isExpanded {
            let size = DetailView(model: model, isPinned: presentation.isPinned, actions: makeActions())
                .measuredSize(maxHeight: g.screenFrame.height)
            frame = g.expandedPanelFrame(contentSize: CGSize(width: size.width, height: size.height + Metrics.detailTopGap))
        } else {
            frame = g.collapsedPanelFrame
        }
        presentation.panelFrame = frame
        panel.setFrame(frame, display: true)
    }

    private func hoverChanged(_ inside: Bool) {
        hoverTask?.cancel()
        if inside {
            guard !presentation.isExpanded else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: Self.hoverOpenDelay)
                guard !Task.isCancelled else { return }
                self?.setExpanded(true)
            }
        } else {
            guard presentation.isExpanded, !presentation.isPinned else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: Self.hoverCloseDelay)
                guard !Task.isCancelled, let self, !self.presentation.isPinned else { return }
                self.setExpanded(false)
            }
        }
    }

    // MARK: - クリック

    private func installEventMonitors() {
        // パネルは key にならないが、イベントはアプリに届くので、ローカルのモニターで拾う。
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            // 戻り値の NSEvent は Sendable でないので、消費したかどうか（Bool）だけを返す。
            let consumed = MainActor.assumeIsolated { self?.consume(event) ?? false }
            return consumed ? nil : event
        }
        // 固定中にパネルの外（他のアプリ）をクリックしたら閉じる。
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.presentation.isExpanded else { return }
                self.setExpanded(false)
            }
        }
    }

    /// 自分のパネルへのクリックを処理する。処理したら true（イベントは捨てる）。
    private func consume(_ event: NSEvent) -> Bool {
        guard event.window === panel else { return false }
        switch event.type {
        case .rightMouseDown:
            NSMenu.popUpContextMenu(makeContextMenu(), with: event, for: hostingView)
            return true
        case .leftMouseDown where presentation.geometry.collapsedPanelFrame.contains(NSEvent.mouseLocation):
            // 常駐ビュー（ノッチの脇）のクリックで、詳細の固定を切り替える。
            togglePinned()
            return true
        default:
            return false
        }
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        let pin = NSMenuItem(title: presentation.isPinned ? "詳細を閉じる" : "詳細を開いたままにする",
                             action: #selector(menuTogglePinned), keyEquivalent: "")
        pin.target = self
        menu.addItem(pin)
        let settings = NSMenuItem(title: "設定…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    @objc private func menuTogglePinned() { togglePinned() }

    @objc private func menuOpenSettings() {
        setExpanded(false)
        openSettings()
    }

    private func makeActions() -> DetailActions {
        DetailActions(togglePin: { [weak self] in self?.togglePinned() },
                      quit: { NSApp.terminate(nil) },
                      showProcesses: { [weak self] resource in
                          // 詳細パネルは閉じて、メインウィンドウでプロセスの一覧を見せる。
                          self?.setExpanded(false)
                          self?.showProcesses(resource)
                      })
    }
}

/// パネルの中身。上端に常駐ビュー、展開中はその下に詳細。
struct NotchRootView: View {
    let model: MetricsModel
    let presentation: NotchPresentation
    let actions: DetailActions

    var body: some View {
        let g = presentation.geometry
        VStack(spacing: Metrics.detailTopGap) {
            WingsView(model: model, layout: presentation.layout, leftWidth: g.leftWing.width, notchWidth: g.notch.width,
                      rightWidth: g.rightWing.width, height: g.notch.height)
                // 展開時はパネルが画面端でずれることがあるので、ノッチの位置に合わせる。
                .offset(x: g.collapsedPanelFrame.midX - presentation.panelFrame.midX)
            if presentation.isExpanded {
                DetailView(model: model, isPinned: presentation.isPinned, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
