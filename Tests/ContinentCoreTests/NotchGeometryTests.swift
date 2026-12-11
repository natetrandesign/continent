import CoreGraphics
import Testing
@testable import ContinentCore

struct NotchGeometryTests {
    // 14-inch MacBook Pro: 1512x982 points, 32-point notch, 188 points wide.
    @Test func notchedDisplayUsesTheGapBetweenMenuBarAreas() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryLeftWidth: 662,
            auxiliaryRightWidth: 662
        )
        #expect(layout.hasNotch)
        #expect(layout.collapsedRect == CGRect(x: 662, y: 950, width: 188, height: 32))
        #expect(layout.topBarHeight == 32)
    }

    @Test func displayWithoutNotchGetsACenteredPillInTheMenuBar() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: nil
        )
        #expect(!layout.hasNotch)
        #expect(layout.collapsedRect == CGRect(x: 870, y: 1055, width: 180, height: 25))
    }

    @Test func autoHiddenMenuBarFallsBackToDefaultHeight() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            safeAreaTop: 0,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: nil
        )
        #expect(layout.collapsedRect.height == NotchGeometry.fallbackBarHeight)
        #expect(layout.collapsedRect.maxY == 1080)
    }

    @Test func secondaryDisplayIsPlacedInGlobalCoordinates() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 1512, y: -200, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: -200, width: 2560, height: 1415),
            safeAreaTop: 0,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: nil
        )
        #expect(layout.collapsedRect.midX == 2792) // 1512 + 2560 / 2
        #expect(layout.collapsedRect.maxY == 1240)
        #expect(layout.expandedRect.maxY == 1240)
    }

    @Test func openIslandIsCenteredOnTheNotchAndHangsFromTheTop() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryLeftWidth: 662,
            auxiliaryRightWidth: 662
        )
        #expect(layout.expandedRect.midX == layout.collapsedRect.midX)
        #expect(layout.expandedRect.maxY == 982)
        #expect(layout.expandedRect.width >= layout.collapsedRect.width + 2 * NotchGeometry.minimumSideWidth)
        #expect(layout.windowFrame.contains(layout.expandedRect))
        #expect(layout.windowFrame.maxY == 982)
    }

    @Test func openIslandFitsTheRailGrid() {
        let layout = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryLeftWidth: 662,
            auxiliaryRightWidth: 662
        )
        // 704 of body plus two 14-point flares; 32 + 16 + 168 + 16 tall.
        #expect(layout.expandedRect.size == CGSize(width: 732, height: 232))
    }
}
