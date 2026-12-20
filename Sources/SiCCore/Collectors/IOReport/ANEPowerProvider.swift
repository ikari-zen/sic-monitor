import Foundation

/// ANE の電力の 1 回分の読み取り結果。
enum ANEPowerReading: Sendable, Equatable {
    /// 最初の読み取り。基準を取っただけで、電力はまだない。
    case baseline
    case watts(Double)
    case unavailable(reason: String)
}

/// ANE の電力の取り方。将来の差し替え（別の ID 表、特権ヘルパーなど）のために分けておく。
/// 実装は CF の状態を持ちうるので Sendable を求めない。ANECollector（actor）の中だけで呼ぶ。
protocol ANEPowerProvider: AnyObject {
    func read() -> ANEPowerReading
}

/// 取れない版。理由を返し続ける。
final class UnavailableANEPowerProvider: ANEPowerProvider {
    let reason: String
    init(reason: String) { self.reason = reason }
    func read() -> ANEPowerReading { .unavailable(reason: reason) }
}

/// AppleCLPC の Energy Counters（ID 直指定）から ANE の電力を取る版。sudo 不要。
final class CLPCANEPowerProvider: ANEPowerProvider {
    private let table: CLPCChannelTable
    private let subscription: CLPCEnergySubscription

    init(table: CLPCChannelTable, driverID: UInt64) throws {
        self.table = table
        self.subscription = try CLPCEnergySubscription(driverID: driverID, channels: table.channels)
    }

    /// この機種・OS で CLPC 版が作れれば CLPC 版を、作れなければ理由つきの取れない版を返す。
    static func makeForCurrentSystem() -> any ANEPowerProvider {
        do {
            let service = try CLPCService.find()
            let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            guard let table = CLPCChannelTable.lookup(driverBundleID: service.bundleID, osMajorVersion: osMajor) else {
                throw CLPCSetupError.unsupportedDriver(bundleID: service.bundleID, osMajorVersion: osMajor)
            }
            return try CLPCANEPowerProvider(table: table, driverID: service.registryEntryID)
        } catch {
            return UnavailableANEPowerProvider(reason: String(describing: error))
        }
    }

    func read() -> ANEPowerReading {
        do {
            guard let deltas = try subscription.sampleDeltas() else { return .baseline }
            return CLPCPowerMath.aneReading(from: deltas, table: table)
        } catch {
            return .unavailable(reason: String(describing: error))
        }
    }
}

/// 差分から電力を出す計算（実機なしでテストできる純関数）。
enum CLPCPowerMath {
    /// エネルギーの差分 ÷ 経過時間 = W。経過時間が 0 以下、または差分が負なら nil。
    static func watts(delta: Int64, unit: EnergyUnit, elapsedSeconds: Double) -> Double? {
        guard elapsedSeconds > 0, delta >= 0 else { return nil }
        return Double(delta) * unit.joulesPerUnit / elapsedSeconds
    }

    /// 1 回分の差分を ANE の読み取りにする。
    /// - ANE のチャンネルが無い: ID が合わず、購読から黙って落ちた（実機で確認した挙動）。
    /// - Package Energy の差分が 0 以下: カウンタが更新されていない。
    /// - 単位ラベルが読めない、未知: 換算できない。
    static func aneReading(from deltas: CLPCEnergyDeltas, table: CLPCChannelTable) -> ANEPowerReading {
        guard let package = deltas.byName[table.package.name] else {
            return .unavailable(reason: "CLPC channel '\(table.package.name)' missing (ID mismatch?)")
        }
        guard package.value > 0 else {
            return .unavailable(reason: "CLPC counters not updating ('\(table.package.name)' delta \(package.value))")
        }
        guard let ane = deltas.byName[table.ane.name] else {
            return .unavailable(reason: "CLPC channel '\(table.ane.name)' missing (ID mismatch?)")
        }
        guard let label = ane.unitLabel, let unit = EnergyUnit(label: label) else {
            return .unavailable(reason: "CLPC channel '\(table.ane.name)' has unknown unit '\(ane.unitLabel ?? "nil")'")
        }
        guard let watts = watts(delta: ane.value, unit: unit, elapsedSeconds: deltas.elapsedSeconds) else {
            return .unavailable(
                reason: "invalid ANE delta \(ane.value) over \(deltas.elapsedSeconds)s")
        }
        return .watts(watts)
    }
}
