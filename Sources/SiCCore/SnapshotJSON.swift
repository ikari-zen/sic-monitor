import Foundation

/// SystemSnapshot の JSON 出力設定（日付は iso8601、キーはソート）。
public enum SnapshotJSON {
    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    /// 1 行の JSON（JSON Lines 用）。
    public static func line(_ snapshot: SystemSnapshot) throws -> String {
        String(decoding: try makeEncoder().encode(snapshot), as: UTF8.self)
    }
}
