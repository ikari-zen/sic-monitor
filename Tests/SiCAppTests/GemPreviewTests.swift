import AppKit
import SiCCore
import SwiftUI
import Testing
@testable import SiCApp

/// 見た目の確認用: 環境変数 SIC_GEM_PREVIEW_DIR があるときだけ、宝石の帯を PNG に描く（画面には出さない）。
/// 例: SIC_GEM_PREVIEW_DIR=<dir> swift test --filter renderGemStrips
private let previewDirectory = ProcessInfo.processInfo.environment["SIC_GEM_PREVIEW_DIR"]

@MainActor
@Test(.enabled(if: previewDirectory != nil))
func renderGemStrips() throws {
    let dir = try #require(previewDirectory)
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let metrics: [WingMetric] = [.cpu, .gpu, .ane, .memory]
    func reading(_ m: WingMetric, _ gauge: WingReading.Gauge, _ text: String, level: LoadLevel? = nil) -> WingReading {
        WingReading(metric: m, gauge: gauge, valueText: text, level: level, accessibilityText: "")
    }
    let rows: [(String, [WingReading])] = [0.0, 0.15, 0.4, 0.7, 0.95, 1.0].map { f in
        ("\(f)", metrics.map { reading($0, .value(f), "\(Int(f * 100))") })
    } + [
        ("n/a", metrics.map { reading($0, .unavailable, "n/a") }),
        ("waiting", metrics.map { reading($0, .waiting, "") }),
        ("MEM 50% 通常", [reading(.memory, .value(0.5), "50")]),
        ("MEM warning", [reading(.memory, .value(0.5), "50", level: .elevated)]),
        ("MEM critical", [reading(.memory, .value(0.5), "50", level: .high)]),
        ("ANE 1.6W", [reading(.ane, .value(0.2), "1.6W")]),
        ("activity", [reading(.ane, .activity(isActive: true), ""), reading(.ane, .activity(isActive: false), "")]),
    ]
    let strip = VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            HStack(spacing: 8) {
                Text(row.0).font(.system(size: 9)).foregroundStyle(.gray).frame(width: 46, alignment: .trailing)
                HStack(spacing: WingLayout.itemSpacing) {
                    ForEach(Array(row.1.enumerated()), id: \.offset) { i, r in
                        WingItemView(reading: r, pinnedTime: 0.31 + Double(i) * 0.2).frame(width: WingLayout.itemWidth)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(Palette.wingBackground)
            }
        }
    }
    .padding(10)
    .background(Color(white: 0.12))
    .environment(\.colorScheme, .dark)
    for scale in [2.0, 4.0] {
        let renderer = ImageRenderer(content: strip)
        renderer.scale = scale
        let image = try #require(renderer.nsImage)
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("gem-strip-v2-\(Int(scale))x.png"))
    }
}
