import Darwin
import Foundation

/// メモリとスワップ。`host_statistics64(HOST_VM_INFO64)`、`hw.memsize`、`vm.swapusage`、
/// `kern.memorystatus_vm_pressure_level` を読む。差分は不要。
/// 使用量は Activity Monitor の「使用メモリ」と同じ式: App（internal − purgeable）＋ Wired ＋ 圧縮。
public actor MemoryCollector {
    public init() {}

    public func sample() throws -> MemoryMetrics {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { throw CollectorError.unavailable("host_statistics64 failed (\(kr))") }
        guard let total: UInt64 = Self.sysctl("hw.memsize"), let page: Int32 = Self.sysctl("hw.pagesize"), page > 0 else {
            throw CollectorError.unavailable("sysctl hw.memsize / hw.pagesize failed")
        }
        let p = Int64(page)
        let internalPages = Int64(stats.internal_page_count)
        let purgeable = Int64(stats.purgeable_count)
        let app = max(internalPages - purgeable, 0) * p
        let wired = Int64(stats.wire_count) * p
        let compressed = Int64(stats.compressor_page_count) * p
        let totalBytes = Int64(clamping: total)

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let level: Int32? = Self.sysctl("kern.memorystatus_vm_pressure_level")

        return MemoryMetrics(
            totalBytes: totalBytes,
            usedBytes: min(app + wired + compressed, totalBytes),
            appBytes: app, wiredBytes: wired, compressedBytes: compressed,
            swapUsedBytes: swapOK ? Int64(clamping: swap.xsu_used) : nil,
            swapTotalBytes: swapOK ? Int64(clamping: swap.xsu_total) : nil,
            pressure: level.map(MemoryPressure.init(sysctlLevel:)) ?? .unknown)
    }

    private static func sysctl<T: BitwiseCopyable>(_ name: String) -> T? {
        var size = MemoryLayout<T>.size
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard sysctlbyname(name, value, &size, nil, 0) == 0, size == MemoryLayout<T>.size else { return nil }
        return value.pointee
    }
}
