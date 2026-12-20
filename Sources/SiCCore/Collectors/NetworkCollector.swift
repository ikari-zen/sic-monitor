import Foundation

// 契約のスタブ。レーンが中身を実装する（public なシグネチャは変えない）。
// 差分を取るコレクターは、前回の値を actor の中に持つ。最初の sample() は基準を取るだけで、
// 差分の値は 0 として返してよい（2 回目から実測）。
public actor NetworkCollector {
    public init() {}
    public func sample() throws -> NetworkMetrics { throw CollectorError.notImplemented }
}
