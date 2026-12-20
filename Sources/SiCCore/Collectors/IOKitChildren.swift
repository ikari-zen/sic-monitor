import Foundation

extension IOKitHelper {
    /// IOService プレーンでの子を列挙する。子はクロージャの後で解放される。
    static func forEachChild(of entry: io_registry_entry_t, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let child = IOIteratorNext(iterator), child != 0 {
            body(child)
            IOObjectRelease(child)
        }
    }
}

/// IOUserClientCreator の文字列 "pid 609, WindowServer"（名前は 15 文字で切れることがある）。
enum RegistryCreator {
    static let key = "IOUserClientCreator"

    static func parse(_ s: String) -> (pid: Int32, name: String)? {
        guard s.hasPrefix("pid ") else { return nil }
        let rest = s.dropFirst("pid ".count)
        let parts = rest.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, let pid = Int32(first.trimmingCharacters(in: .whitespaces)), pid > 0 else { return nil }
        let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        return (pid, name)
    }

    static func creator(of entry: io_registry_entry_t) -> (pid: Int32, name: String)? {
        (IOKitHelper.property(entry, key) as? String).flatMap(parse)
    }
}
