import Foundation

public enum AlertConfigError: Error, Sendable, CustomStringConvertible {
    case corrupted(path: String, reason: String)
    case unsupportedVersion(Int)
    case invalidRule(id: String, reason: String)
    case lockFailed(path: String, errno: Int32)
    public var description: String {
        switch self {
        case .corrupted(let p, let r): "設定ファイルが壊れています（上書きしません）: \(p): \(r)"
        case .unsupportedVersion(let v): "未対応の設定バージョン: \(v)"
        case .invalidRule(let id, let r): "ルール \(id): \(r)"
        case .lockFailed(let p, let e): "ロックを取れません: \(p) (errno \(e))"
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
            throw AlertConfigError.corrupted(path: PathDisplay.abbreviatingHome(url.path), reason: PathDisplay.abbreviatingHome(String(describing: error)))
        }
        guard config.version == AlertConfig.currentVersion else { throw AlertConfigError.unsupportedVersion(config.version) }
        try Self.validate(config)
        return config
    }

    /// 排他ロック用ファイル（`alerts.json.lock`）。`sic alert` どうしの同時書き込みを直列にする。GUI は読むだけなので使わない。
    public var lockURL: URL { url.appendingPathExtension("lock") }

    /// `flock(LOCK_EX)` を取ってから body を実行する。ロックファイルは消さない（消すと別プロセスと別 inode を掴む競合が起きる）。
    public func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            throw AlertConfigError.lockFailed(path: PathDisplay.abbreviatingHome(lockURL.path), errno: errno)
        }
        defer { close(fd) }   // close でロックも解放される
        while flock(fd, LOCK_EX) != 0 {
            if errno == EINTR { continue }
            throw AlertConfigError.lockFailed(path: PathDisplay.abbreviatingHome(lockURL.path), errno: errno)
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    /// ロックの中で「読む → 変更 → 書く」を行う。変更後の設定を返す。
    @discardableResult
    public func update(_ mutate: (inout AlertConfig) throws -> Void) throws -> AlertConfig {
        try withLock {
            var config = try load()
            try mutate(&config)
            try save(config)
            return config
        }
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

/// エラー文・表示用にホームの絶対パスを `~` にする（ユーザー名を出さない）。
public enum PathDisplay {
    public static func abbreviatingHome(_ text: String, home: String = NSHomeDirectory()) -> String {
        guard !home.isEmpty, home != "/" else { return text }
        return text.replacingOccurrences(of: home, with: "~")
    }
}
