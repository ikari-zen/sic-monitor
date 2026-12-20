import Foundation

/// 各コレクターをまとめて SystemSnapshot を作る。閾値判定は持たない（別途）。
public actor Monitor {
    /// 仕様の更新間隔の範囲（0.5〜1.0 秒）。
    public static let minimumInterval: Duration = .milliseconds(500)
    public static let maximumInterval: Duration = .seconds(1)

    public nonisolated let interval: Duration

    private let cpu = CPUCollector()
    private let gpu = GPUCollector()
    private let ane = ANECollector()
    private let disk = DiskCollector()
    private let network = NetworkCollector()

    /// 範囲外の interval は 0.5〜1.0 秒に丸める。
    public init(interval: Duration = .seconds(1)) {
        self.interval = Self.clamp(interval)
    }

    public static func clamp(_ d: Duration) -> Duration {
        min(max(d, minimumInterval), maximumInterval)
    }

    /// 全コレクターを呼ぶ。投げた例外は errors[名前] に入れ、他は続行する。
    /// 差分系は初回が基準（速度 0）。実測値は 2 回目の呼び出しから。
    public func snapshot() async -> SystemSnapshot {
        var errors: [String: String] = [:]
        func record<T>(_ name: String, _ result: Result<T, any Error>) -> T? {
            switch result {
            case .success(let v): return v
            case .failure(let e): errors[name] = String(describing: e); return nil
            }
        }
        let cpuValue = record("cpu", await Result { try await cpu.sample() })
        let gpuValue = record("gpu", await Result { try await gpu.sample() })
        let aneValue = record("ane", await Result { try await ane.sample() })
        let diskValue = record("disk", await Result { try await disk.sample() })
        let networkValue = record("network", await Result { try await network.sample() })
        return SystemSnapshot(timestamp: Date(), cpu: cpuValue, gpu: gpuValue, ane: aneValue,
                              disk: diskValue, network: networkValue, errors: errors)
    }

    /// interval ごとの SystemSnapshot。開始時に基準を取り（捨てる）、interval 後の最初の要素から実測値。
    /// 消費側のキャンセル（for-await の中断・Task のキャンセル）で止まる。
    public nonisolated func stream() -> AsyncStream<SystemSnapshot> {
        let interval = self.interval
        return AsyncStream { continuation in
            let task = Task {
                let clock = ContinuousClock()
                _ = await self.snapshot()
                var deadline = clock.now + interval
                while !Task.isCancelled {
                    do { try await clock.sleep(until: deadline) } catch { break }
                    continuation.yield(await self.snapshot())
                    deadline += interval
                    // 処理が遅れて期限を過ぎたら、取り戻さず次の interval 先へ。
                    if deadline < clock.now { deadline = clock.now + interval }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
