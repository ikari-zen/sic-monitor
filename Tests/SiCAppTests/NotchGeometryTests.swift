import CoreGraphics
import Testing
@testable import SiCApp

/// 実機（14 インチ相当、内蔵画面が原点）で測った値。幅 185pt、高さ 32pt。
private let builtInFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
private let builtInLeft = CGRect(x: 0, y: 950, width: 663.5, height: 32)
private let builtInRight = CGRect(x: 848.5, y: 950, width: 663.5, height: 32)

@Test func notchSizeMatchesMeasuredValues() throws {
    let g = try #require(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72))
    #expect(g.notch == CGRect(x: 663.5, y: 950, width: 185, height: 32))
    #expect(g.leftWing == CGRect(x: 591.5, y: 950, width: 72, height: 32))
    #expect(g.rightWing == CGRect(x: 848.5, y: 950, width: 72, height: 32))
    #expect(g.collapsedPanelFrame == CGRect(x: 591.5, y: 950, width: 329, height: 32))
}

@Test func auxiliaryAreasAreRelativeToScreenOrigin() throws {
    // 内蔵画面が原点にないとき（ほかの画面が主画面）、画面の原点だけずらす。
    let frame = builtInFrame.offsetBy(dx: -1512, dy: 98)
    let g = try #require(NotchGeometry.make(screenFrame: frame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72))
    #expect(g.notch == CGRect(x: 663.5 - 1512, y: 950 + 98, width: 185, height: 32))
    #expect(g.notch.maxY == frame.maxY)
}

@Test func noNotchReturnsNil() {
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: nil, auxiliaryTopRight: nil,
                               safeAreaTop: 0, leftWingWidth: 72, rightWingWidth: 72) == nil)
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: .zero, auxiliaryTopRight: .zero,
                               safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72) == nil)
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft, auxiliaryTopRight: builtInRight,
                               safeAreaTop: 0, leftWingWidth: 72, rightWingWidth: 72) == nil)
    // 左右が重なる（幅が負）ものはノッチとみなさない。
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInRight, auxiliaryTopRight: builtInLeft,
                               safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72) == nil)
}

@Test func wingWidthIsClampedToAuxiliaryArea() throws {
    let narrowLeft = CGRect(x: 0, y: 950, width: 40, height: 32)
    let narrowRight = CGRect(x: 225, y: 950, width: 40, height: 32)
    let g = try #require(NotchGeometry.make(screenFrame: CGRect(x: 0, y: 0, width: 265, height: 982),
                                            auxiliaryTopLeft: narrowLeft, auxiliaryTopRight: narrowRight,
                                            safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72))
    #expect(g.leftWing.width == 40)
    #expect(g.rightWing.width == 40)
    #expect(g.leftWing.minX == 0)
}

@Test func expandedFrameIsCenteredOnNotchAndAnchoredToTop() throws {
    let g = try #require(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72))
    let f = g.expandedPanelFrame(contentSize: CGSize(width: 440, height: 500))
    #expect(f.width == 440)
    #expect(f.height == 532)
    #expect(f.midX == g.notch.midX)
    #expect(f.maxY == builtInFrame.maxY)
}

@Test func expandedFrameStaysInsideScreen() throws {
    // ノッチが画面の端に寄っている（仮の値）とき、はみ出さない。
    let frame = CGRect(x: 0, y: 0, width: 600, height: 400)
    let g = try #require(NotchGeometry.make(screenFrame: frame, auxiliaryTopLeft: CGRect(x: 0, y: 368, width: 50, height: 32),
                                            auxiliaryTopRight: CGRect(x: 150, y: 368, width: 450, height: 32),
                                            safeAreaTop: 32, leftWingWidth: 72, rightWingWidth: 72))
    let f = g.expandedPanelFrame(contentSize: CGSize(width: 440, height: 1000))
    #expect(f.minX == 0)
    #expect(f.height == 400)
    #expect(f.minY == 0)
    // 狭いコンテンツでも常駐ビューより細くしない。
    let narrow = g.expandedPanelFrame(contentSize: CGSize(width: 10, height: 10))
    #expect(narrow.width == g.collapsedPanelFrame.width)
}

@Test func selectorPicksTheScreenWithNotchNotTheFirst() throws {
    let external = NotchScreenSelector.Candidate(frame: CGRect(x: 1512, y: -98, width: 1920, height: 1080),
                                                 auxiliaryTopLeft: nil, auxiliaryTopRight: nil, safeAreaTop: 0)
    let builtIn = NotchScreenSelector.Candidate(frame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                                auxiliaryTopRight: builtInRight, safeAreaTop: 32)
    let picked = try #require(NotchScreenSelector.select([external, builtIn], selection: [.cpu, .ane]))
    #expect(picked.index == 1)
    #expect(picked.geometry.notch.width == 185)
    #expect(picked.layout == WingLayout(left: [.cpu], right: [.ane]))
    #expect(picked.geometry.leftWing.width == WingLayout.width(forItemCount: 1))
    #expect(picked.geometry.rightWing.width == WingLayout.width(forItemCount: 1))
    #expect(NotchScreenSelector.select([external, external], selection: [.cpu]) == nil)
}

// MARK: - WingLayout

@Test func wingWidthGrowsWithItemCount() {
    #expect(WingLayout.width(forItemCount: 0) == 0)
    // 余白 10 + 6、項目 60、すき間 8。
    #expect(WingLayout.width(forItemCount: 1) == 76)
    #expect(WingLayout.width(forItemCount: 2) == 144)
    #expect(WingLayout.width(forItemCount: 3) == 212)
}

@Test func wingCapacityIsTheInverseOfWidth() {
    for k in 1...6 {
        let w = WingLayout.width(forItemCount: k)
        #expect(WingLayout.capacity(forAvailableWidth: w) == k)
        #expect(WingLayout.capacity(forAvailableWidth: w - 0.5) == k - 1)
    }
    #expect(WingLayout.capacity(forAvailableWidth: 0) == 0)
    #expect(WingLayout.capacity(forAvailableWidth: -10) == 0)
    #expect(WingLayout.capacity(forAvailableWidth: .nan) == 0)
}

@Test func wingLayoutSplitsInDeclarationOrderLeftHeavy() {
    let wide: CGFloat = 663.5   // 実機の auxiliary 領域の幅
    #expect(WingLayout.make(selection: [.ane, .cpu], availableLeft: wide, availableRight: wide)
            == WingLayout(left: [.cpu], right: [.ane]))
    #expect(WingLayout.make(selection: [.cpu], availableLeft: wide, availableRight: wide)
            == WingLayout(left: [.cpu], right: []))
    #expect(WingLayout.make(selection: WingMetric.allCases, availableLeft: wide, availableRight: wide)
            == WingLayout(left: [.cpu, .gpu, .ane, .memory], right: [.swap, .disk, .network]))
    #expect(WingLayout.make(selection: [.network, .gpu, .disk, .gpu], availableLeft: wide, availableRight: wide)
            == WingLayout(left: [.gpu, .disk], right: [.network]))
    #expect(WingLayout.make(selection: [], availableLeft: wide, availableRight: wide) == WingLayout(left: [], right: []))
}

@Test func allSevenFitOnTheMeasuredScreen() throws {
    let g = try #require(NotchScreenSelector.select(
        [.init(frame: builtInFrame, auxiliaryTopLeft: builtInLeft, auxiliaryTopRight: builtInRight, safeAreaTop: 32)],
        selection: WingMetric.allCases))
    #expect(g.layout.left.count + g.layout.right.count == 7)
    #expect(g.geometry.leftWing.width == 280)
    #expect(g.geometry.rightWing.width == 212)
    #expect(g.geometry.leftWing.maxX == g.geometry.notch.minX)
    #expect(g.geometry.rightWing.minX == g.geometry.notch.maxX)
}

@Test func wingLayoutDropsWhatDoesNotFit() {
    // 片側に 1 項目しか入らない狭い領域。
    let narrow = WingLayout.width(forItemCount: 1) + 10
    #expect(WingLayout.make(selection: WingMetric.allCases, availableLeft: narrow, availableRight: narrow)
            == WingLayout(left: [.cpu], right: [.swap]))
    #expect(WingLayout.make(selection: [.cpu, .ane], availableLeft: 20, availableRight: narrow)
            == WingLayout(left: [], right: [.ane]))
}

@Test func emptyWingKeepsTheNotchInThePanel() throws {
    let g = try #require(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32,
                                            leftWingWidth: 76, rightWingWidth: 0))
    #expect(g.rightWing.width == 0)
    #expect(g.collapsedPanelFrame == CGRect(x: 663.5 - 76, y: 950, width: 76 + 185, height: 32))
}
