import Foundation

/// GPU 使用率。`AGXAccelerator` の `PerformanceStatistics`（各値は 0〜100）。差分は不要。
public actor GPUCollector {
    public init() {}

    public func sample() throws -> GPUMetrics {
        var found: GPUMetrics?
        // クラス名は世代で変わる（M4: AGXAcceleratorG16G）ため、前方一致ではなく親クラス AGXAccelerator で照合する。
        IOKitHelper.forEachService(matching: "AGXAccelerator") { entry in
            guard found == nil,
                  let stats = IOKitHelper.property(entry, "PerformanceStatistics") as? [String: Any],
                  let device = Self.percent(stats["Device Utilization %"]) else { return }
            found = GPUMetrics(deviceUtilization: device,
                               rendererUtilization: Self.percent(stats["Renderer Utilization %"]),
                               tilerUtilization: Self.percent(stats["Tiler Utilization %"]))
        }
        guard let found else { throw CollectorError.unavailable("AGXAccelerator PerformanceStatistics not found") }
        return found
    }

    /// 0〜100 の値を 0〜1 にする。範囲外は丸める。
    static func percent(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber else { return nil }
        return min(max(n.doubleValue / 100, 0), 1)
    }
}
