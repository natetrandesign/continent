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
    static let tileSize = CGSize(width: 84, height: 96)
    static let shelfCardHeight: CGFloat = sectionHeight

    // The open island: tabs beside the camera, one full-width section under them.
    /// Content edge: the same 18 points in from the body as the tile radius math assumes.
    static let islandInset: CGFloat = expandedTopRadius + contentPadding
    static let gutter: CGFloat = 8
    /// Section height under the strip: column labels and three rows, or one shelf card.
    static let sectionHeight: CGFloat = 112
    static let rowHeight: CGFloat = 28
    /// Column labels above each section's rows.
    static let headerHeight: CGFloat = 20
    static let rowRadius: CGFloat = 4
    static let rowFill = Color.white.opacity(0.08)
    static let focusRing = Color.white.opacity(0.28)
    static let mono = Font.system(size: 11, design: .monospaced)
    static let monoTracking: CGFloat = 0.66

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

    // Color rule, status first: green, yellow and red only when something changed or needs
    // you. Each section has its own hue, used on its rail icon and its peeks. Service names
    // keep their brand color.
    static let statusGood = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    static let statusWarn = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    static let statusBad = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
    static let trayHue = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    static let agentsHue = Color(red: 0x64 / 255, green: 0xD2 / 255, blue: 0xFF / 255)
    static let murmurHue = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)
    static let notesHue = Color(red: 0xBF / 255, green: 0x5A / 255, blue: 0xF2 / 255)
    static let shelfHue = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    static let musicHue = Color(red: 0xFF / 255, green: 0x37 / 255, blue: 0x5F / 255)
    /// Black at full strength to the bottom of the camera strip, then easing to this at the bottom edge.
    static let openBottomOpacity: Double = 0.78

    static func openFill(solidDepth: CGFloat, height: CGFloat) -> LinearGradient {
        let solid = min(max(solidDepth / max(height, 1), 0), 1)
        return LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: solid),
                .init(color: .black.opacity(openBottomOpacity), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let claudeCoral = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)

    static func color(for level: UsageLevel) -> Color {
        switch level {
        case .plenty: statusGood
        case .getting: statusWarn
        case .low: statusBad
        }
    }

    /// Closed-island corner radii per presentation: (top flare, bottom).
    static func collapsedRadii(_ presentation: CollapsedPresentation) -> (top: CGFloat, bottom: CGFloat) {
        switch presentation {
        case .idle, .wings, .statusWings, .dual: (collapsedTopRadius, collapsedBottomRadius)
        case .peek: (10, 22)
        }
    }
}

/// An inner card: Liquid Glass on macOS 26 and later, the flat surface before that.
private struct IslandCard: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // ImageRenderer can't draw glass, so preview renders keep the flat surface.
        if #available(macOS 26, *), !ShelfView.drawsWithoutScrolling {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(shape.fill(IslandStyle.surface))
                .overlay(shape.strokeBorder(IslandStyle.border, lineWidth: 1))
        }
    }
}

extension View {
    func islandCard(radius: CGFloat) -> some View { modifier(IslandCard(radius: radius)) }
}

private struct IslandAccentKey: EnvironmentKey {
    static let defaultValue = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
}

extension EnvironmentValues {
    /// The accent color from Settings, used for progress and charging.
    var islandAccent: Color {
        get { self[IslandAccentKey.self] }
        set { self[IslandAccentKey.self] = newValue }
    }
}

extension Color {
    init(accentHex: String) {
        let rgb = AccentColor.components(accentHex) ?? (0x0A / 255, 0x84 / 255, 1)
        self.init(red: rgb.0, green: rgb.1, blue: rgb.2)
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

/// Blurs whatever is behind the island's window, so its see-through bottom stays readable.
struct BehindWindowBlur: View {
    #if DEBUG
    /// Off for the preview renderer, which can't draw AppKit views.
    nonisolated(unsafe) static var isEnabled = true
    #else
    static let isEnabled = true
    #endif

    var body: some View {
        if Self.isEnabled { EffectView() }
    }
}

private struct EffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
