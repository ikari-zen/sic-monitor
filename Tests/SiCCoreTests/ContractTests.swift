import Testing
import Foundation
@testable import SiCCore

@Test func snapshotRoundTripsAsJSON() throws {
    let s = SystemSnapshot(timestamp: Date(timeIntervalSince1970: 0), errors: ["ane": "x"])
    let data = try JSONEncoder().encode(s)
    let back = try JSONDecoder().decode(SystemSnapshot.self, from: data)
    #expect(back.errors["ane"] == "x")
}
