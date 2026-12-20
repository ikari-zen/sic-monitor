import Foundation

/// アプリと CLI が共有する識別子（契約。リードが管理）。
public enum AppIdentity {
    /// `SiC Monitor.app` の bundle ID。Info.plist と `sic gui` / 通知が同じ値を使う。
    public static let bundleIdentifier = "dev.ikari-zen.sic-monitor"
    public static let appName = "SiC Monitor"
    /// アラート設定（JSON）の置き場所。`sic alert` が書き、GUI アプリが読む。
    public static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(appName, isDirectory: true)
    }
}
