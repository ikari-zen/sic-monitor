import AppKit
import SiCCore

/// アプリ全体のまとめ役。監視を回し、ノッチのある画面があればノッチ常駐、なければメニューバーに出す。
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    /// 起動引数でノッチがあってもメニューバー表示にする（確認用）。例: `open -a "SiC Monitor" --args --status-item`
    static let forceStatusItemArgument = "--status-item"

    private let model = MetricsModel()
    private let monitor = Monitor(interval: .seconds(1))
    private let notifier = AlertNotifier()
    private let forceStatusItem: Bool
    private var streamTask: Task<Void, Never>?
    private var notch: NotchController?
    private var statusItem: StatusItemController?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(arguments: [String]) {
        forceStatusItem = arguments.contains(Self.forceStatusItemArgument)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification)
        layout()
        notifier.prepare()
        startMonitoring()
    }

    func applicationWillTerminate(_ notification: Notification) {
        streamTask?.cancel()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        notch?.close()
        statusItem?.close()
    }

    private func startMonitoring() {
        streamTask = Task { [weak self, monitor] in
            for await snapshot in monitor.stream() {
                guard let self else { return }
                self.model.ingest(snapshot)
                self.notifier.ingest(snapshot)
                self.statusItem?.refresh()
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        observers.append((center, token))
    }

    /// 画面の構成からノッチ常駐かメニューバーかを決める。画面の抜き差し・解像度の変更・スリープ復帰で呼ぶ。
    private func layout() {
        let screens = NSScreen.screens
        let candidates = screens.map {
            NotchScreenSelector.Candidate(frame: $0.frame, auxiliaryTopLeft: $0.auxiliaryTopLeftArea,
                                          auxiliaryTopRight: $0.auxiliaryTopRightArea, safeAreaTop: $0.safeAreaInsets.top)
        }
        let selected = forceStatusItem ? nil : NotchScreenSelector.select(candidates, wingWidth: Metrics.wingWidth)

        if let selected {
            statusItem?.close()
            statusItem = nil
            if let notch {
                notch.update(geometry: selected.geometry)
            } else {
                let controller = NotchController(model: model, geometry: selected.geometry)
                controller.show()
                notch = controller
            }
        } else {
            notch?.close()
            notch = nil
            if statusItem == nil { statusItem = StatusItemController(model: model) }
        }
    }
}
