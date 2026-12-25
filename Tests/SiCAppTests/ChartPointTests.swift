import Foundation
import Testing
@testable import SiCApp

@Test func chartPointsDropNilAndNonFiniteSamples() {
    let t = Date(timeIntervalSince1970: 1_000)
    let samples = [
        HistorySample(time: t, cpu: 0.2),
        HistorySample(time: t + 1, cpu: nil),
        HistorySample(time: t + 2, cpu: .infinity),
        HistorySample(time: t + 3, cpu: 0.4),
    ]
    let points = ChartPoint.points(samples, \.cpu)
    #expect(points.map(\.value) == [0.2, 0.4])
    #expect(points.map(\.time) == [t, t + 3])
}

@Test func chartPointsKeepOrderAndHaveUniqueIDs() {
    let t = Date(timeIntervalSince1970: 5_000)
    let samples = (0..<60).map { HistorySample(time: t + Double($0), memoryUsed: Double($0) / 60) }
    let points = ChartPoint.points(samples, \.memoryUsed)
    #expect(points.count == 60)
    #expect(Set(points.map(\.id)).count == 60)
    #expect(points.map(\.time) == points.map(\.time).sorted())
}
