import Foundation

/// エネルギーの単位。IOReport のチャンネルの Unit（ラベルと符号化した値）と、J への換算を持つ。
enum EnergyUnit: String, Sendable, CaseIterable {
    case millijoules = "mJ"
    case nanojoules = "nJ"

    /// IOReport の単位ラベル（IOReportChannelGetUnitLabel の返り値）から作る。未知なら nil。
    init?(label: String) { self.init(rawValue: label) }

    var joulesPerUnit: Double {
        switch self {
        case .millijoules: 1e-3
        case .nanojoules: 1e-9
        }
    }

    /// IOReportChannelUnit に入れる値。IOReportTypes.h の符号化（上位 8bit = 量の種類 3、bit32〜 = 尺度）。
    /// nJ=118、mJ=124 は macmon の値。これを指定すると、IOReportChannelGetUnitLabel が同じラベルを返す（実機で確認）。
    var ioReportUnitCode: Int64 {
        let energyQuantity: Int64 = 3 << 56
        switch self {
        case .nanojoules: return energyQuantity | (118 << 32)
        case .millijoules: return energyQuantity | (124 << 32)
        }
    }
}

/// CLPC の Energy Counters の 1 チャンネル（ID 直指定で購読する）。
struct CLPCEnergyChannel: Sendable, Equatable {
    let name: String
    let reportID: UInt64
    let unit: EnergyUnit
}

/// AppleCLPC の Energy Counters のチャンネル ID 表。
/// `IOReportCopyChannelsInGroup("CLPC", …)` は macOS 27.3 で nil を返す（カタログがない）ため、
/// ID を直に指定して購読する。ID は macmon（vladkens/macmon, src/clpc.rs, macOS 27.2 から生成）の値を参考にし、
/// 作者の M4（AppleT8132CLPC）の分だけを持つ（2026-12-21 ユーザー決定）。
/// ID は解析で得た値で、OS やチップが変わると壊れやすい。合わないときは購読から黙って落ちる（docs/spikes/ane-clpc.md）。
struct CLPCChannelTable: Sendable, Equatable {
    /// AppleCLPC サービスの CFBundleIdentifier。
    let driverBundleID: String
    /// 確かめた macOS のメジャー番号。これ以外では使わない。
    let osMajorVersion: Int
    let ane: CLPCEnergyChannel
    /// 生存確認用。チップ全体の電力は常に 0 より大きいはずなので、差分が 0 ならカウンタが止まっていると見なす。
    let package: CLPCEnergyChannel

    var channels: [CLPCEnergyChannel] { [ane, package] }

    /// レポート ID = (表の番号 << 32) | キー。
    static func reportID(index: UInt32, key: UInt32) -> UInt64 {
        (UInt64(index) << 32) | UInt64(key)
    }

    /// M4（AppleT8132CLPC）、macOS 27。macOS 27.3 の実機で購読と値の変化を確認済み。
    static let appleT8132 = CLPCChannelTable(
        driverBundleID: "com.apple.driver.AppleT8132CLPC",
        osMajorVersion: 27,
        ane: CLPCEnergyChannel(name: "ANE", reportID: reportID(index: 24, key: 0x1FF4_A9EC), unit: .nanojoules),
        package: CLPCEnergyChannel(name: "Package Energy", reportID: reportID(index: 9, key: 0x6AB9_90D0), unit: .nanojoules)
    )

    static let known: [CLPCChannelTable] = [appleT8132]

    static func lookup(driverBundleID: String, osMajorVersion: Int) -> CLPCChannelTable? {
        known.first { $0.driverBundleID == driverBundleID && $0.osMajorVersion == osMajorVersion }
    }
}
