import Foundation

public enum AlertConfigError: Error, Sendable, CustomStringConvertible {
    case corrupted(path: String, reason: String)
    case unsupportedVersion(Int)
    case invalidRule(id: String, reason: String)
    public var description: String {
        switch self {
        case .corrupted(let p, let r): "設定ファイルが壊れています（上書きしません）: \(p): \(r)"
        case .unsupportedVersion(let v): "未対応の設定バージョン: \(v)"
        case .invalidRule(let id, let r): "ルール \(id): \(r)"
        }
    }
}

/// `alerts.json` の読み書き。`sic alert` が書き、GUI が読む。
public struct AlertConfigStore: Sendable {
    public static let fileName = "alerts.json"
    public let url: URL

    public init(url: URL = AppIdentity.supportDirectory.appendingPathComponent(AlertConfigStore.fileName)) {
        self.url = url
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// 変更検知用。ファイルが無ければ nil。
    public var modificationDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    /// ファイルが無ければ既定を返す（書き込まない）。壊れていれば例外。
    public func load() throws -> AlertConfig {
        guard exists else { return AlertConfig() }
        let config: AlertConfig
        do {
            config = try JSONDecoder().decode(AlertConfig.self, from: Data(contentsOf: url))
        } catch {
            throw AlertConfigError.corrupted(path: url.path, reason: String(describing: error))
        }
        guard config.version == AlertConfig.currentVersion else { throw AlertConfigError.unsupportedVersion(config.version) }
        try Self.validate(config)
        return config
    }

    public func save(_ config: AlertConfig) throws {
        try Self.validate(config)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: url, options: .atomic)
    }

    static func validate(_ config: AlertConfig) throws {
        var seen = Set<String>()
        for rule in config.rules {
            if let why = rule.validationError { throw AlertConfigError.invalidRule(id: rule.id, reason: why) }
            if !seen.insert(rule.id).inserted { throw AlertConfigError.invalidRule(id: rule.id, reason: "id が重複しています") }
        }
    }
}
