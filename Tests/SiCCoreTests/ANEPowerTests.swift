import Testing
import Foundation
@testable import SiCCore

@Suite struct CLPCChannelTableTests {
    @Test func reportIDPacksIndexAndKey() {
        #expect(CLPCChannelTable.reportID(index: 24, key: 0x1FF4_A9EC) == 0x0000_0018_1FF4_A9EC)
        #expect(CLPCChannelTable.reportID(index: 9, key: 0x6AB9_90D0) == 0x0000_0009_6AB9_90D0)
    }

    @Test func lookupFindsOnlyM4OnMacOS27() {
        #expect(CLPCChannelTable.lookup(driverBundleID: "com.apple.driver.AppleT8132CLPC", osMajorVersion: 27) == .appleT8132)
        #expect(CLPCChannelTable.lookup(driverBundleID: "com.apple.driver.AppleT8132CLPC", osMajorVersion: 28) == nil)
        #expect(CLPCChannelTable.lookup(driverBundleID: "com.apple.driver.AppleT8142CLPC", osMajorVersion: 27) == nil)
        #expect(CLPCChannelTable.lookup(driverBundleID: "", osMajorVersion: 27) == nil)
    }
}

@Suite struct EnergyUnitTests {
    @Test func labelsMapToUnits() {
        #expect(EnergyUnit(label: "nJ") == .nanojoules)
        #expect(EnergyUnit(label: "mJ") == .millijoules)
        #expect(EnergyUnit(label: "W") == nil)
        #expect(EnergyUnit(label: "") == nil)
    }

    @Test func unitCodesMatchIOReportEncoding() {
        #expect(EnergyUnit.nanojoules.ioReportUnitCode == (3 << 56) | (118 << 32))
        #expect(EnergyUnit.millijoules.ioReportUnitCode == (3 << 56) | (124 << 32))
    }
}

@Suite struct CLPCPowerMathTests {
    private let table = CLPCChannelTable.appleT8132

    @Test(arguments: [
        (Int64(1_000_000_000), EnergyUnit.nanojoules, 1.0, 1.0),
        (Int64(1_000_000_000), EnergyUnit.nanojoules, 0.5, 2.0),
        (Int64(500), EnergyUnit.millijoules, 1.0, 0.5),
        (Int64(0), EnergyUnit.nanojoules, 1.0, 0.0),
    ])
    func wattsIsEnergyOverTime(delta: Int64, unit: EnergyUnit, seconds: Double, expected: Double) throws {
        let w = try #require(CLPCPowerMath.watts(delta: delta, unit: unit, elapsedSeconds: seconds))
        #expect(abs(w - expected) < 1e-12)
    }

    @Test func wattsRejectsBadInput() {
        #expect(CLPCPowerMath.watts(delta: 1, unit: .nanojoules, elapsedSeconds: 0) == nil)
        #expect(CLPCPowerMath.watts(delta: 1, unit: .nanojoules, elapsedSeconds: -1) == nil)
        #expect(CLPCPowerMath.watts(delta: -1, unit: .nanojoules, elapsedSeconds: 1) == nil)
    }

    private func deltas(ane: EnergyDelta?, package: EnergyDelta?, seconds: Double = 1.0) -> CLPCEnergyDeltas {
        var byName: [String: EnergyDelta] = [:]
        byName[table.ane.name] = ane
        byName[table.package.name] = package
        return CLPCEnergyDeltas(elapsedSeconds: seconds, byName: byName)
    }

    @Test func normalReadingGivesWatts() {
        let d = deltas(ane: .init(value: 1_600_000_000, unitLabel: "nJ"), package: .init(value: 5_000_000_000, unitLabel: "nJ"), seconds: 1.0)
        #expect(CLPCPowerMath.aneReading(from: d, table: table) == .watts(1.6))
    }

    @Test func idleANEIsZeroWatts() {
        let d = deltas(ane: .init(value: 0, unitLabel: "nJ"), package: .init(value: 5_000_000_000, unitLabel: "nJ"))
        #expect(CLPCPowerMath.aneReading(from: d, table: table) == .watts(0))
    }

    @Test func missingANEChannelIsUnavailable() {
        let d = deltas(ane: nil, package: .init(value: 5_000_000_000, unitLabel: "nJ"))
        guard case .unavailable = CLPCPowerMath.aneReading(from: d, table: table) else { Issue.record("expected unavailable"); return }
    }

    @Test func stalledPackageCounterIsUnavailable() {
        let d = deltas(ane: .init(value: 0, unitLabel: "nJ"), package: .init(value: 0, unitLabel: "nJ"))
        guard case .unavailable = CLPCPowerMath.aneReading(from: d, table: table) else { Issue.record("expected unavailable"); return }
    }

    @Test func missingPackageChannelIsUnavailable() {
        let d = deltas(ane: .init(value: 0, unitLabel: "nJ"), package: nil)
        guard case .unavailable = CLPCPowerMath.aneReading(from: d, table: table) else { Issue.record("expected unavailable"); return }
    }

    @Test func unknownUnitIsUnavailable() {
        let d = deltas(ane: .init(value: 10, unitLabel: "W"), package: .init(value: 5, unitLabel: "nJ"))
        guard case .unavailable = CLPCPowerMath.aneReading(from: d, table: table) else { Issue.record("expected unavailable"); return }
        let noLabel = deltas(ane: .init(value: 10, unitLabel: nil), package: .init(value: 5, unitLabel: "nJ"))
        guard case .unavailable = CLPCPowerMath.aneReading(from: noLabel, table: table) else { Issue.record("expected unavailable"); return }
    }

    @Test func negativeDeltaIsUnavailable() {
        let d = deltas(ane: .init(value: -5, unitLabel: "nJ"), package: .init(value: 5, unitLabel: "nJ"))
        guard case .unavailable = CLPCPowerMath.aneReading(from: d, table: table) else { Issue.record("expected unavailable"); return }
    }
}
