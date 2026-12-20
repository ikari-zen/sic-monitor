import Foundation
import IOKit

enum CLPCSetupError: Error, Sendable, CustomStringConvertible {
    case serviceNotFound
    case unsupportedDriver(bundleID: String, osMajorVersion: Int)
    case subscriptionFailed
    case sampleFailed

    var description: String {
        switch self {
        case .serviceNotFound: "AppleCLPC service not found"
        case .unsupportedDriver(let bundleID, let os):
            "no CLPC channel table for \(bundleID) on macOS \(os) (only AppleT8132CLPC / macOS 27 is known)"
        case .subscriptionFailed: "IOReportCreateSubscription failed for CLPC Energy Counters"
        case .sampleFailed: "IOReportCreateSamples failed for CLPC Energy Counters"
        }
    }
}

/// 1 チャンネル分の差分。
struct EnergyDelta: Sendable, Equatable {
    let value: Int64
    let unitLabel: String?
}

/// 前回の sample からの差分（チャンネル名 → 差分）と経過時間。
struct CLPCEnergyDeltas: Sendable, Equatable {
    let elapsedSeconds: Double
    let byName: [String: EnergyDelta]
}

/// AppleCLPC の Energy Counters を ID 直指定で購読し、呼ぶたびに前回からの差分を返す。
/// CF のオブジェクトを持つので Sendable ではない。ANECollector（actor）の中だけで使う。
final class CLPCEnergySubscription {
    private let subscription: CFTypeRef
    private let subscribedChannels: CFMutableDictionary
    private var previous: (sample: CFDictionary, at: ContinuousClock.Instant)?

    /// IOReportChannelFormat の simple（1）、カテゴリ power（2）、要素数 1。IOReportTypes.h の符号化。
    private static let simplePowerChannelType: Int64 = 1 | (2 << 16) | (1 << 32)
    private static let driverName = "AppleCLPC"
    private static let groupName = "CLPC"
    private static let subGroupName = "Energy Counters"

    init(driverID: UInt64, channels: [CLPCEnergyChannel]) throws {
        let desired = NSMutableArray()
        for channel in channels {
            desired.add(Self.channelDescriptor(driverID: driverID, channel: channel))
        }
        let request = NSMutableDictionary(dictionary: [IOReportKey.channels: desired])

        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = IOReportCreateSubscription(nil, request as CFMutableDictionary, &subscribed, 0, nil)?
            .takeRetainedValue()
        else {
            // 失敗時に subscribed が埋まるかは不明（非公開 API）。解放せずに諦める（起動時の 1 回だけ）。
            throw CLPCSetupError.subscriptionFailed
        }
        guard let subscribed else { throw CLPCSetupError.subscriptionFailed }
        self.subscription = subscription
        self.subscribedChannels = subscribed.takeRetainedValue()
    }

    /// 最初の呼び出しは基準を取るだけで nil。2 回目からは前回との差分。
    func sampleDeltas() throws -> CLPCEnergyDeltas? {
        guard let current = IOReportCreateSamples(subscription, subscribedChannels, nil)?.takeRetainedValue() else {
            throw CLPCSetupError.sampleFailed
        }
        let now = ContinuousClock.now
        defer { previous = (current, now) }
        guard let previous else { return nil }

        guard let delta = IOReportCreateSamplesDelta(previous.sample, current, nil)?.takeRetainedValue() else {
            throw CLPCSetupError.sampleFailed
        }
        let elapsed = previous.at.duration(to: now)
        return CLPCEnergyDeltas(elapsedSeconds: Self.seconds(elapsed), byName: Self.readDeltas(delta))
    }

    private static func readDeltas(_ delta: CFDictionary) -> [String: EnergyDelta] {
        guard let items = (delta as NSDictionary)[IOReportKey.channels] as? [NSDictionary] else { return [:] }
        var result: [String: EnergyDelta] = [:]
        for item in items {
            let channel = item as CFDictionary
            guard let name = IOReportChannelGetChannelName(channel)?.takeUnretainedValue() as String? else { continue }
            let unit = IOReportChannelGetUnitLabel(channel)?.takeUnretainedValue() as String?
            result[name] = EnergyDelta(value: IOReportSimpleGetIntegerValue(channel, 0), unitLabel: unit)
        }
        return result
    }

    private static func channelDescriptor(driverID: UInt64, channel: CLPCEnergyChannel) -> NSMutableDictionary {
        NSMutableDictionary(dictionary: [
            IOReportKey.driverID: NSNumber(value: Int64(bitPattern: driverID)),
            IOReportKey.driverName: driverName,
            IOReportKey.groupName: groupName,
            IOReportKey.subGroupName: subGroupName,
            IOReportKey.channelInfo: [IOReportKey.channelUnit: NSNumber(value: channel.unit.ioReportUnitCode)],
            IOReportKey.legendChannel: [
                NSNumber(value: Int64(bitPattern: channel.reportID)),
                NSNumber(value: simplePowerChannelType),
                channel.name,
            ],
        ])
    }

    private static func seconds(_ duration: Duration) -> Double {
        let (s, attoseconds) = duration.components
        return Double(s) + Double(attoseconds) * 1e-18
    }
}

/// AppleCLPC サービス（IOKit）の情報。
struct CLPCService: Sendable {
    let registryEntryID: UInt64
    let bundleID: String

    static func find() throws -> CLPCService {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleCLPC"))
        guard service != IO_OBJECT_NULL else { throw CLPCSetupError.serviceNotFound }
        defer { IOObjectRelease(service) }

        var entryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS else {
            throw CLPCSetupError.serviceNotFound
        }
        let bundleID = IORegistryEntryCreateCFProperty(service, "CFBundleIdentifier" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
        return CLPCService(registryEntryID: entryID, bundleID: bundleID ?? "")
    }
}
