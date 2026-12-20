import Foundation
import UserNotifications

/// GUI アプリ（.app の中）から、1 行で監視・判定・通知を始める。
///
///     let notifier = AlertNotifier(); notifier.start(monitor: monitor)
///
/// 素の CLI やテスト（bundle ID が無い、または `.app` でない）では何もしない。
/// （この環境で `UNUserNotificationCenter.current()` が例外で落ちるため。）
@MainActor
public final class AlertNotifier {
    /// 設定ファイルの更新確認の間隔。
    public static let configCheckInterval: TimeInterval = 3

    private let store: AlertConfigStore
    private var engine: AlertEngine
    private var lastModified: Date?
    private var lastCheck = Date.distantPast
    private var task: Task<Void, Never>?
    private var prepared = false
    /// アプリが前面のときもバナーを出す。
    private static let presenter = ForegroundPresenter()

    public init(store: AlertConfigStore = AlertConfigStore()) {
        self.store = store
        self.engine = AlertEngine()
    }

    /// 通知を出せる環境か（.app の中か）。xctest のホストも bundle ID を持つので、`.app` 拡張子も要る。
    public nonisolated static var canNotify: Bool {
        canNotify(bundleIdentifier: Bundle.main.bundleIdentifier, bundleURL: Bundle.main.bundleURL)
    }

    nonisolated static func canNotify(bundleIdentifier: String?, bundleURL: URL) -> Bool {
        bundleIdentifier != nil && bundleURL.pathExtension == "app"
    }

    /// 呼び出し側（GUI）の 1 本のストリームから `ingest(_:)` でスナップショットを渡す形。
    /// `Monitor.stream()` を別に購読すると、差分コレクターが二重に呼ばれて値がずれるため、通知側では購読しない。
    public func prepare() {
        guard Self.canNotify, !prepared else { return }
        prepared = true
        reloadConfig(force: true)
        UNUserNotificationCenter.current().delegate = Self.presenter
        Task { await Self.requestAuthorization() }
    }

    public func ingest(_ snapshot: SystemSnapshot) {
        guard Self.canNotify, prepared else { return }
        handle(snapshot, now: Date())
    }

    /// 自前でストリームを購読する版（GUI 以外で、ほかに購読者がいないときだけ使う）。
    public func start(monitor: Monitor) {
        guard Self.canNotify, task == nil else { return }
        prepare()
        task = Task { [weak self] in
            for await snapshot in monitor.stream() {
                guard let self else { return }
                self.ingest(snapshot)
            }
        }
    }

    public func stop() { task?.cancel(); task = nil }

    func handle(_ snapshot: SystemSnapshot, now: Date) {
        if now.timeIntervalSince(lastCheck) >= Self.configCheckInterval {
            lastCheck = now
            reloadConfig(force: false)
        }
        for event in engine.evaluate(snapshot, now: now) {
            Task { await Self.post(event) }
        }
    }

    /// 設定を読み直す。壊れていれば前の設定を保つ。ファイルが消えたら既定（全部オフ）。
    private func reloadConfig(force: Bool) {
        let modified = store.modificationDate
        guard force || modified != lastModified else { return }
        lastModified = modified
        do {
            engine.update(rules: try store.load().rules)
        } catch {
            FileHandle.standardError.write(Data("SiC Monitor: アラート設定を読めません: \(error)\n".utf8))
        }
    }

    private static func requestAuthorization() async {
        do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        catch { FileHandle.standardError.write(Data("SiC Monitor: 通知の権限リクエストに失敗: \(error)\n".utf8)) }
    }

    private static func post(_ event: AlertEvent) async {
        let content = UNMutableNotificationContent()
        content.title = "SiC Monitor"
        content.body = event.message
        content.sound = .default
        let request = UNNotificationRequest(identifier: "alert.\(event.ruleID).\(event.timestamp.timeIntervalSince1970)",
                                            content: content, trigger: nil)
        do { try await UNUserNotificationCenter.current().add(request) }
        catch { FileHandle.standardError.write(Data("SiC Monitor: 通知を出せません: \(error)\n".utf8)) }
    }
}

/// アプリが前面でも通知のバナーと音を出す（既定では前面だと出ない）。
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
