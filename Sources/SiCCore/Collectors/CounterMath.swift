import Foundation

/// 差分コレクターが使う純関数。実機がなくてもテストできるよう、IO から切り離している。
enum CounterMath {
    /// 64bit の累積カウンタの差分。減少（巻き戻り・リセット・デバイスの再接続）のときは nil。
    static func delta(previous: UInt64, current: UInt64) -> UInt64? {
        current >= previous ? current - previous : nil
    }

    /// 1 秒あたりの速度。経過時間が 0 以下・非有限、または差分が取れないときは 0。
    static func rate(previous: UInt64, current: UInt64, seconds: Double) -> Double {
        guard seconds.isFinite, seconds > 0, let d = delta(previous: previous, current: current) else { return 0 }
        return Double(d) / seconds
    }

    /// `Duration` を秒（Double）にする。
    static func seconds(_ d: Duration) -> Double {
        let c = d.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}

/// IOKit のレジストリを読む小さな補助。
enum IOKitHelper {
    /// 一致するサービスを列挙し、各エントリでクロージャを呼ぶ。エントリはクロージャの後で解放される。
    static func forEachService(matching className: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// 自分から親方向にたどって最初に見つかった値。
    static func inheritedProperty(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntrySearchCFProperty(
            entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        )
    }
}
