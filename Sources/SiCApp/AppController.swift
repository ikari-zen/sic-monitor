import AppKit
import SiCCore

/// アプリ全体のまとめ役。監視を回し、ノッチのある画面があればノッチ常駐、なければメニューバーに出す。
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    /// 起動引数でノッチがあってもメニューバー表示にする（確認用）。例: `open -a "SiC Monitor" --args --status-item`
    static let forceStatusItemArgument = "--status-item"

    private let model = MetricsModel()
    private let settings = SettingsModel(defaults: NotchSettingsStore.appDefaults())
    private lazy var settingsWindow = SettingsWindowController(settings: settings)
    private lazy var mainWindow = MainWindowController(model: model)
    private let monitor = Monitor(interval: .seconds(1))
    private let notifier = AlertNotifier()
    private let forceStatusItem: Bool
    private var streamTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?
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
        if CommandLine.arguments.contains(LoginItem.enableArgument) { LoginItem.setEnabled(true) }
        installMainMenu()
        layout()
        notifier.prepare()
        startMonitoring()
        observeSettings()
        // ログイン時の自動起動では、ウィンドウを開かない（ノッチ常駐だけ）。Dock のアイコンのクリックで開ける。
        if !LaunchOrigin.current { mainWindow.show() }
    }

    /// ウィンドウを閉じても、ノッチ常駐を続けるために終了しない。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Dock のアイコンのクリックで、閉じていたメインウィンドウを開く。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { mainWindow.show() }
        return true
    }

    @objc private func showMainWindow(_ sender: Any?) { mainWindow.show() }
    @objc private func showSettings(_ sender: Any?) { openSettings() }

    /// 最低限のメニュー（アプリ名・ウィンドウ）。⌘Q で終了、⌘W でウィンドウを閉じる、⌘, で設定。
    private func installMainMenu() {
        let name = AppIdentity.appName
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: name)
        appMenu.addItem(withTitle: "\(name) について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(withTitle: "設定…", action: #selector(showSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(name) を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(name) を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "ウインドウ")
        let show = windowMenu.addItem(withTitle: "\(name)", action: #selector(showMainWindow(_:)), keyEquivalent: "0")
        show.target = self
        windowMenu.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainWindow.shutdown()
        streamTask?.cancel()
        settingsTask?.cancel()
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

    /// 表示する項目が変わったら、すぐノッチの配置をやり直す（再起動不要）。
    private func observeSettings() {
        let changes = Observations { [settings] in settings.notchMetrics }
        settingsTask = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                self.layout()
            }
        }
    }

    private func openSettings() {
        settingsWindow.show()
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
        let selected = forceStatusItem ? nil : NotchScreenSelector.select(candidates, selection: settings.notchMetrics)

        if let selected {
            statusItem?.close()
            statusItem = nil
            if let notch {
                notch.update(geometry: selected.geometry, layout: selected.layout)
            } else {
                let controller = NotchController(model: model, geometry: selected.geometry, layout: selected.layout,
                                                 openSettings: { [weak self] in self?.openSettings() },
                                                 showProcesses: { [weak self] in self?.mainWindow.showProcesses($0) })
                controller.show()
                notch = controller
            }
        } else {
            notch?.close()
            notch = nil
            if statusItem == nil {
                statusItem = StatusItemController(model: model, openSettings: { [weak self] in self?.openSettings() },
                                                  showProcesses: { [weak self] in self?.mainWindow.showProcesses($0) })
            }
        }
    }
}
