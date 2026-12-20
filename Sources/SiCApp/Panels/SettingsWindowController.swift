import AppKit
import SiCCore
import SwiftUI

/// 設定ウィンドウ。1 つだけ作って使い回す（閉じても解放しない）。
@MainActor
final class SettingsWindowController {
    private let settings: SettingsModel
    private var window: NSWindow?

    init(settings: SettingsModel) {
        self.settings = settings
    }

    /// 開いて前面に出す。LSUIElement のアプリは前面のアプリにならないと、ウィンドウが他のアプリの後ろに出る。
    /// `activate()` は協調的で、OS が断ることがある（ユーザーの操作なしにプログラムから開いたときは key にならなかった）。
    /// そのときも後ろに隠れないよう、`orderFrontRegardless` で前に出す。
    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(settings: settings))
        // 中身の大きさに合わせる（項目の数は固定）。
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "\(AppIdentity.appName) 設定"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        return window
    }
}
