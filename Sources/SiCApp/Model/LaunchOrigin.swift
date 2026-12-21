import AppKit
import CoreServices

/// 起動のきっかけ。ログイン項目として起動されたときは、メインウィンドウを開かない（ノッチ常駐だけにする）。
enum LaunchOrigin {
    /// 確認用の起動引数。ログイン時の起動として扱う（例: `open -a "SiC Monitor" --args --launched-at-login`）。
    static let loginArgument = "--launched-at-login"

    /// 起動時の `kAEOpenApplication` イベントの `keyAEPropData` が `keyAELaunchedAsLogInItem` なら、ログイン項目としての起動。
    static func isLoginLaunch(event: NSAppleEventDescriptor?, arguments: [String]) -> Bool {
        if arguments.contains(loginArgument) { return true }
        guard let event, event.eventClass == AEEventClass(kCoreEventClass), event.eventID == AEEventID(kAEOpenApplication),
              let data = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData)) else { return false }
        return data.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    @MainActor
    static var current: Bool {
        isLoginLaunch(event: NSAppleEventManager.shared().currentAppleEvent, arguments: CommandLine.arguments)
    }
}
