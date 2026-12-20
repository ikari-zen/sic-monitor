import Foundation
import Testing
@testable import SiCCore

@Test func memoryCollectorReturnsConsistentValues() async throws {
    let m = try await MemoryCollector().sample()
    #expect(m.totalBytes > 0)
    #expect(m.usedBytes > 0 && m.usedBytes <= m.totalBytes)
    #expect(m.appBytes + m.wiredBytes + m.compressedBytes >= m.usedBytes || m.usedBytes == m.totalBytes)
    #expect((0...1).contains(m.usedFraction))
    if let used = m.swapUsedBytes, let total = m.swapTotalBytes { #expect(used <= total) }
}

@Test func snapshotWithoutMemoryKeyStillDecodes() throws {
    let json = #"{"timestamp":0,"errors":{}}"#.data(using: .utf8)!
    let s = try JSONDecoder().decode(SystemSnapshot.self, from: json)
    #expect(s.memory == nil)
}

@Test func pressureLevelMapping() {
    #expect(MemoryPressure(sysctlLevel: 1) == .normal)
    #expect(MemoryPressure(sysctlLevel: 2) == .warning)
    #expect(MemoryPressure(sysctlLevel: 4) == .critical)
    #expect(MemoryPressure(sysctlLevel: 3) == .unknown)
}
