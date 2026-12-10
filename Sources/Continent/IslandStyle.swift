import ContinentCore
import SwiftUI

/// Every tunable look-and-feel value for the island lives here.
enum IslandStyle {
    // Motion
    static let spring = Animation.spring(response: 0.36, dampingFraction: 0.82)
    static let collapseDelay: Double = 0.3

    // Shape. Top radius is the outward flare into the menu bar.
    static let collapsedTopRadius: CGFloat = 6
    static let collapsedBottomRadius: CGFloat = 10
    static let expandedTopRadius: CGFloat = 14
    static let expandedBottomRadius: CGFloat = 30

    // Layout. Nested corners: inner radius = outer radius - padding.
    static let contentPadding: CGFloat = 18
    static let tileRadius: CGFloat = expandedBottomRadius - contentPadding
    /// Distance from the window frame to content: the island body starts after the top
    /// flare, then the content padding.
    static let sideInset: CGFloat = expandedTopRadius + contentPadding
    static let tileSize = CGSize(width: 84, height: 96)
    static let shelfCardHeight: CGFloat = 146

    // Color. The island is black to match the camera housing; depth comes from
    // lighter surfaces, not shadows. Greys lean slightly blue.
    static let primaryText = Color.white.opacity(0.92)
    static let secondaryText = Color(red: 0.60, green: 0.64, blue: 0.72)
    static let surface = Color.white.opacity(0.06)
    static let surfaceHover = Color.white.opacity(0.11)
    static let border = Color.white.opacity(0.10)
    static let dropHighlight = Color.white.opacity(0.45)
    static let danger = Color(red: 1.0, green: 0.47, blue: 0.43)
    static let positive = Color(red: 0.45, green: 0.86, blue: 0.55)

    /// Closed-island corner radii per presentation: (top flare, bottom).
    static func collapsedRadii(_ presentation: CollapsedPresentation) -> (top: CGFloat, bottom: CGFloat) {
        switch presentation {
        case .idle, .wings: (collapsedTopRadius, collapsedBottomRadius)
        case .peek: (10, 22)
        }
    }
}

/// The island outline: flared top corners that meet the screen edge, rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = min(topRadius, rect.width / 4)
        let bottom = min(bottomRadius, (rect.width - 2 * top) / 2, rect.height - top)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control: CGPoint(x: rect.minX + top, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - top, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

/// Small text button used inside the island ("Clear", "Dismiss").
struct IslandTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration)
    }

    private struct HoverLabel: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { hovering = $0 }
        }
    }
}

/// Filled pill button for the island's main call to action.
struct IslandPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(IslandStyle.primaryText)
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.2 : 0.13)))
    }
}

/// Round icon button for the island header.
struct IslandIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovering ? IslandStyle.surfaceHover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovering = $0 }
    }
}
