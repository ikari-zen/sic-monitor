import CoreGraphics
import Testing
@testable import SiCApp

/// 実機（14 インチ相当、内蔵画面が原点）で測った値。幅 185pt、高さ 32pt。
private let builtInFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
private let builtInLeft = CGRect(x: 0, y: 950, width: 663.5, height: 32)
private let builtInRight = CGRect(x: 848.5, y: 950, width: 663.5, height: 32)

@Test func notchSizeMatchesMeasuredValues() throws {
    let g = try #require(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, wingWidth: 72))
    #expect(g.notch == CGRect(x: 663.5, y: 950, width: 185, height: 32))
    #expect(g.leftWing == CGRect(x: 591.5, y: 950, width: 72, height: 32))
    #expect(g.rightWing == CGRect(x: 848.5, y: 950, width: 72, height: 32))
    #expect(g.collapsedPanelFrame == CGRect(x: 591.5, y: 950, width: 329, height: 32))
}

@Test func auxiliaryAreasAreRelativeToScreenOrigin() throws {
    // 内蔵画面が原点にないとき（ほかの画面が主画面）、画面の原点だけずらす。
    let frame = builtInFrame.offsetBy(dx: -1512, dy: 98)
    let g = try #require(NotchGeometry.make(screenFrame: frame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, wingWidth: 72))
    #expect(g.notch == CGRect(x: 663.5 - 1512, y: 950 + 98, width: 185, height: 32))
    #expect(g.notch.maxY == frame.maxY)
}

@Test func noNotchReturnsNil() {
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: nil, auxiliaryTopRight: nil,
                               safeAreaTop: 0, wingWidth: 72) == nil)
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: .zero, auxiliaryTopRight: .zero,
                               safeAreaTop: 32, wingWidth: 72) == nil)
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft, auxiliaryTopRight: builtInRight,
                               safeAreaTop: 0, wingWidth: 72) == nil)
    // 左右が重なる（幅が負）ものはノッチとみなさない。
    #expect(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInRight, auxiliaryTopRight: builtInLeft,
                               safeAreaTop: 32, wingWidth: 72) == nil)
}

@Test func wingWidthIsClampedToAuxiliaryArea() throws {
    let narrowLeft = CGRect(x: 0, y: 950, width: 40, height: 32)
    let narrowRight = CGRect(x: 225, y: 950, width: 40, height: 32)
    let g = try #require(NotchGeometry.make(screenFrame: CGRect(x: 0, y: 0, width: 265, height: 982),
                                            auxiliaryTopLeft: narrowLeft, auxiliaryTopRight: narrowRight,
                                            safeAreaTop: 32, wingWidth: 72))
    #expect(g.leftWing.width == 40)
    #expect(g.rightWing.width == 40)
    #expect(g.leftWing.minX == 0)
}

@Test func expandedFrameIsCenteredOnNotchAndAnchoredToTop() throws {
    let g = try #require(NotchGeometry.make(screenFrame: builtInFrame, auxiliaryTopLeft: builtInLeft,
                                            auxiliaryTopRight: builtInRight, safeAreaTop: 32, wingWidth: 72))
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
                                            safeAreaTop: 32, wingWidth: 72))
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
    let picked = try #require(NotchScreenSelector.select([external, builtIn], wingWidth: 72))
    #expect(picked.index == 1)
    #expect(picked.geometry.notch.width == 185)
    #expect(NotchScreenSelector.select([external, external], wingWidth: 72) == nil)
}
