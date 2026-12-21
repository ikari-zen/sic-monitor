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
        WingReading(metric: m, gauge: gauge, level: level, accessibilityText: "")
    }
    let rows: [(String, [WingReading])] = [0.0, 0.15, 0.4, 0.7, 0.95, 1.0].map { f in
        ("\(f)", metrics.map { reading($0, .value(f), "") })
    } + [
        ("n/a", metrics.map { reading($0, .unavailable, "") }),
        ("waiting", metrics.map { reading($0, .waiting, "") }),
        ("MEM 50% 通常", [reading(.memory, .value(0.5), "")]),
        ("MEM warning", [reading(.memory, .value(0.5), "", level: .elevated)]),
        ("MEM critical", [reading(.memory, .value(0.5), "", level: .high)]),
        ("ANE 1.6W", [reading(.ane, .value(0.2), "")]),
        ("activity", [reading(.ane, .activity(isActive: true), ""), reading(.ane, .activity(isActive: false), "")]),
    ]
    func strip(itemWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    Text(row.0).font(.system(size: 9)).foregroundStyle(.gray).frame(width: 70, alignment: .trailing)
                    HStack(spacing: WingLayout.itemSpacing) {
                        ForEach(Array(row.1.enumerated()), id: \.offset) { i, r in
                            WingItemView(reading: r, pinned: GemPose(turns: GemGeometry.restTurns + Double(i) * 0.11, time: 0.31 + Double(i) * 0.2))
                                .frame(width: itemWidth)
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
    }
    func write<V: View>(_ view: V, name: String, scales: [Double]) throws {
        for scale in scales {
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            let image = try #require(renderer.nsImage)
            let tiff = try #require(image.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: tiff))
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("gem-spin-\(name)-\(Int(scale))x.png"))
        }
    }
    try write(strip(itemWidth: WingLayout.itemWidth), name: "strip", scales: [1, 2, 4])

    // ノッチ脇の黒い帯に 4 項目が並んだ全体（ノッチの幅は 185pt 程度の例）。
    func wing(_ readings: [WingReading], edge: HorizontalEdge) -> some View {
        let r = Metrics.wingCornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: edge == .leading ? r : 0,
                                           bottomTrailingRadius: edge == .trailing ? r : 0, topTrailingRadius: 0)
        return HStack(spacing: WingLayout.itemSpacing) {
            ForEach(Array(readings.enumerated()), id: \.offset) { i, r in
                WingItemView(reading: r, pinned: GemPose(turns: GemGeometry.restTurns + Double(i) * 0.11, time: 0.31 + Double(i) * 0.2)).frame(width: WingLayout.itemWidth)
            }
        }
        .padding(.leading, edge == .leading ? WingLayout.outerPadding : WingLayout.innerPadding)
        .padding(.trailing, edge == .trailing ? WingLayout.outerPadding : WingLayout.innerPadding)
        .frame(height: 32)
        .background(Palette.wingBackground, in: shape)
    }
    let notchWidth: CGFloat = 185
    let cases: [(String, Double, LoadLevel?)] = [("idle", 0.1, nil), ("busy", 0.95, nil), ("warn", 0.95, .elevated), ("crit", 0.95, .high)]
    for (name, level, mem) in cases {
        let rs = metrics.map { reading($0, .value(level), "", level: $0 == .memory ? mem : nil) }
        let band = HStack(spacing: 0) {
            wing(Array(rs.prefix(2)), edge: .leading)
            Color(white: 0.3).frame(width: notchWidth, height: 32)
            wing(Array(rs.suffix(2)), edge: .trailing)
        }
        .padding(6).background(Color(white: 0.5)).environment(\.colorScheme, .dark)
        try write(band, name: "wings-\(name)", scales: [1, 2, 4])
    }

    // 1 つの宝石を、一定の角度で 8 コマ（回転すると面が入れ替わり、閃く様子）。負荷ごとに行を分ける。
    let spinRows: [(String, Double, LoadLevel?)] = [("0.0", 0, nil), ("0.35", 0.35, nil), ("0.7", 0.7, nil), ("1.0", 1.0, nil), ("MEM warn", 0.5, .elevated), ("MEM crit", 0.95, .high)]
    let spin = VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(spinRows.enumerated()), id: \.offset) { _, row in
            HStack(spacing: 2) {
                Text(row.0).font(.system(size: 9)).foregroundStyle(.gray).frame(width: 60, alignment: .trailing)
                ForEach(0..<8, id: \.self) { k in
                    let metric: WingMetric = row.2 == nil ? .cpu : .memory
                    let r = reading(metric, .value(row.1), "", level: row.2)
                    WingItemView(reading: r, pinned: GemPose(turns: GemGeometry.restTurns + Double(k) / 64, time: 0.4 + Double(k) * 0.13))
                        .frame(width: WingLayout.itemWidth, height: 32)
                        .background(Palette.wingBackground)
                }
            }
        }
    }
    .padding(8).background(Color(white: 0.12)).environment(\.colorScheme, .dark)
    try write(spin, name: "frames", scales: [1, 2, 4])
}
