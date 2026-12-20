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
    private let memory = MemoryCollector()

    /// 範囲外の interval は 0.5〜1.0 秒に丸める。
    public init(interval: Duration = .seconds(1)) {
        self.interval = Self.clamp(interval)
    }

    /// 秒数（ユーザー入力）を 0.5〜1.0 秒に丸めて Duration にする。
    /// 変換前に clamp するので、巨大値・inf でも整数変換が落ちない。NaN は上限（1 秒）に倒す。
    public static func interval(seconds: Double) -> Duration {
        let minSecs = 0.5, maxSecs = 1.0
        let clamped = seconds.isNaN ? maxSecs : min(max(seconds, minSecs), maxSecs)
        return clamp(.milliseconds(Int64((clamped * 1000).rounded())))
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
        if let why = ANEMetricsBuilder.errorMessage(for: aneValue) { errors["ane"] = why }
        let diskValue = record("disk", await Result { try await disk.sample() })
        let networkValue = record("network", await Result { try await network.sample() })
        let memoryValue = record("memory", await Result { try await memory.sample() })
        return SystemSnapshot(timestamp: Date(), cpu: cpuValue, gpu: gpuValue, ane: aneValue,
                              disk: diskValue, network: networkValue, memory: memoryValue, errors: errors)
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
