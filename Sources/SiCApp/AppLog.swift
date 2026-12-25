import AppKit
import Foundation
import os

/// 診断用のログ（「勝手にウィンドウが出る」「固まる・落ちる」の原因調べ用）。
/// 個人情報は書かない（ウィンドウのタイトルや設定の値は出さない）。見るとき:
/// `log show --last 1h --predicate 'subsystem == "SUBSYSTEM"' --info --debug`（SUBSYSTEM は Bundle ID）。
enum AppLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "sic-monitor", category: "app")

    static func event(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }

    /// 常駐の状態（メモリ、スレッド数、ウィンドウ数）。時間とともに増えるものを見つけるため。
    @MainActor
    static func heartbeat(historyCount: Int) {
        let windows = NSApp.windows
        let visible = windows.filter(\.isVisible)
        let kinds = visible.map { String(describing: type(of: $0)) }.joined(separator: ",")
        event("heartbeat rss=\(residentMegabytes())MB threads=\(threadCount()) windows=\(windows.count) visible=\(visible.count)[\(kinds)] history=\(historyCount) active=\(NSApp.isActive)")
    }

    private static func residentMegabytes() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.resident_size / 1_048_576) : -1
    }

    private static func threadCount() -> Int {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return -1 }
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), vm_size_t(Int(count) * MemoryLayout<thread_t>.size))
        return Int(count)
    }
}
