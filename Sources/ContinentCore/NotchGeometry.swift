import CoreGraphics

/// Where the island sits on one display, in global screen coordinates
/// (AppKit convention: origin at the bottom-left of the primary display).
public struct IslandLayout: Equatable, Sendable {
    /// True when the display has a camera notch. False means Continent draws its own island.
    public let hasNotch: Bool
    /// The island at rest: the hardware notch, or a small pill in the menu bar.
    public let collapsedRect: CGRect
    /// The island when open.
    public let expandedRect: CGRect
    /// The window that hosts the island. Larger than `expandedRect` so shadows have room.
    public let windowFrame: CGRect

    /// Height of the strip beside the camera (notch height or menu bar height).
    public var topBarHeight: CGFloat { collapsedRect.height }
}

public enum NotchGeometry {
    /// 600 points of island body plus the two 14-point flares at the top corners.
    public static let defaultExpandedSize = CGSize(width: 628, height: 166)
    /// Room below the strip beside the camera: 16 above the content, 168 of content, 16 below.
    public static let contentDepth: CGFloat = 134
    /// Island width on displays without a notch.
    public static let fallbackCollapsedWidth: CGFloat = 180
    /// Used when the menu bar height can't be read (for example, menu bar set to auto-hide).
    public static let fallbackBarHeight: CGFloat = 24
    /// Room around the open island for its shadow.
    public static let shadowMargin: CGFloat = 32
    /// Minimum usable width on each side of the notch when open.
    public static let minimumSideWidth: CGFloat = 140

    /// Computes the island layout for one display.
    ///
    /// - Parameters:
    ///   - screenFrame: `NSScreen.frame`
    ///   - visibleFrame: `NSScreen.visibleFrame` (used to read the menu bar height)
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top` (non-zero only on notched displays)
    ///   - auxiliaryLeftWidth: width of `NSScreen.auxiliaryTopLeftArea`, if any
    ///   - auxiliaryRightWidth: width of `NSScreen.auxiliaryTopRightArea`, if any
    public static func layout(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryLeftWidth: CGFloat?,
        auxiliaryRightWidth: CGFloat?,
        expandedSize: CGSize = defaultExpandedSize
    ) -> IslandLayout {
        let collapsed: CGRect
        let hasNotch: Bool

        if safeAreaTop > 0,
           let left = auxiliaryLeftWidth,
           let right = auxiliaryRightWidth,
           screenFrame.width - left - right > 0 {
            // The notch is the gap between the two usable menu bar areas.
            collapsed = CGRect(
                x: screenFrame.minX + left,
                y: screenFrame.maxY - safeAreaTop,
                width: screenFrame.width - left - right,
                height: safeAreaTop
            )
            hasNotch = true
        } else {
            let menuBarHeight = screenFrame.maxY - visibleFrame.maxY
            let height = menuBarHeight > 0 ? menuBarHeight : fallbackBarHeight
            collapsed = CGRect(
                x: screenFrame.midX - fallbackCollapsedWidth / 2,
                y: screenFrame.maxY - height,
                width: fallbackCollapsedWidth,
                height: height
            )
            hasNotch = false
        }

        let width = max(expandedSize.width, collapsed.width + 2 * minimumSideWidth)
        let height = max(expandedSize.height, collapsed.height + contentDepth)
        let expanded = CGRect(
            x: collapsed.midX - width / 2,
            y: screenFrame.maxY - height,
            width: width,
            height: height
        )
        let margin = shadowMargin
        let window = CGRect(
            x: expanded.minX - margin,
            y: expanded.minY - margin,
            width: expanded.width + 2 * margin,
            height: expanded.height + margin
        )
        return IslandLayout(
            hasNotch: hasNotch,
            collapsedRect: collapsed,
            expandedRect: expanded,
            windowFrame: window
        )
    }
}
