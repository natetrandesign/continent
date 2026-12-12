import ContinentCore
import SwiftUI

/// Every tunable look-and-feel value for the island lives here.
///
/// Variant A, "Obsidian": SF Pro only, white on black, one accent for live state.
enum IslandStyle {
    // MARK: Motion
    /// Growing and shrinking share this spring, so closing plays the opening in reverse.
    /// Slightly bouncy, like the iPhone Dynamic Island.
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.76)
    /// Switching sections, and the tab strip following along.
    static let sectionSpring = Animation.spring(response: 0.34, dampingFraction: 0.88)
    /// Pressed controls: fast and nearly critically damped.
    static let pressSpring = Animation.spring(response: 0.20, dampingFraction: 0.82)
    /// Hover fills and small state changes: starts quickly, settles softly.
    static let hoverCurve = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.18)
    /// Values that move on their own (progress rings, level bars).
    static let valueCurve = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.35)
    /// A waiting dot's breathing.
    static let pulseCurve = Animation.timingCurve(0.45, 0, 0.55, 1, duration: 0.8).repeatForever(autoreverses: true)
    /// The one linear animation: a spinner turns at constant speed.
    static let spinner = Animation.linear(duration: 1).repeatForever(autoreverses: false)
    /// Wait after the pointer leaves before shrinking. Short, so closing doesn't feel late;
    /// the 12-point margin around the open island already absorbs a brushed edge.
    static let collapseDelay: Double = 0.12
    /// Resting the pointer on a tab this long selects it.
    static let tabDwell = Duration.milliseconds(120)
    static let pressScale: CGFloat = 0.96
    /// Open content grows from this scale, anchored at the top, out of this much blur.
    static let openScale: CGFloat = 0.92
    static let openBlur: CGFloat = 6
    /// Section changes and icon swaps: a small blur and a short vertical settle.
    static let swapBlur: CGFloat = 4
    static let settleOffset: CGFloat = 4

    // MARK: Shape. Top radius is the outward flare into the menu bar.
    static let collapsedTopRadius: CGFloat = 6
    static let collapsedBottomRadius: CGFloat = 10
    static let expandedTopRadius: CGFloat = 14
    static let expandedBottomRadius: CGFloat = 30

    // MARK: Layout, on a 4-point grid. Nested corners: inner radius = outer radius - padding.
    static let contentPadding: CGFloat = 18
    /// Cards sit 14 to 18 points off the body edge, so their corners run at 16.
    static let cardRadius: CGFloat = 16
    static let tileRadius: CGFloat = cardRadius
    static let tileSize = CGSize(width: 84, height: 96)
    static let shelfCardHeight: CGFloat = sectionHeight
    /// More across than down.
    static let cardPaddingH: CGFloat = 16
    static let cardPaddingV: CGFloat = 12

    /// The open island: tabs beside the camera, one full-width section under them.
    /// Content edge: the same 18 points in from the body as the card radius math assumes.
    static let islandInset: CGFloat = expandedTopRadius + contentPadding
    static let gutter: CGFloat = 8
    /// Space between the strip beside the camera and the section.
    static let sectionTopGap: CGFloat = 8
    /// Section height under the strip: column labels and three rows, or one shelf card.
    static let sectionHeight: CGFloat = 112
    /// Every row is 28 points.
    static let rowHeight: CGFloat = 28
    /// Column labels above each section's rows.
    static let headerHeight: CGFloat = 20
    static let rowRadius: CGFloat = 8
    static let rowPaddingH: CGFloat = 8

    // MARK: Type. One scale: hero 15 semibold, body 13 regular, label 11 medium. SF Pro only.
    static let hero = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let label = Font.system(size: 11, weight: .medium)
    /// Running text on a card, quieter than body.
    static let note = Font.system(size: 11)

    // MARK: Color. The island is black to match the camera housing; depth comes from
    // lighter surfaces, not shadows. Greys lean very slightly cool.
    static let primaryText = Color.white.opacity(0.92)
    /// About 11:1 on black.
    static let secondaryText = Color(red: 0.72, green: 0.74, blue: 0.79)
    static let surface = Color.white.opacity(0.07)
    static let surfaceHover = Color.white.opacity(0.12)
    static let rowFill = Color.white.opacity(0.08)
    /// The selected tab's capsule.
    static let tabFill = Color.white.opacity(0.12)
    /// Only where a lighter surface alone doesn't separate.
    static let hairline = Color.white.opacity(0.10)
    static let dropHighlight = Color.white.opacity(0.45)
    static let danger = Color(red: 1.0, green: 0.47, blue: 0.43)
    static let positive = Color(red: 0.45, green: 0.86, blue: 0.55)

    // Status first: green, yellow and red only when something changed or needs you.
    // Everything else is white or grey; the accent (Settings) marks live progress.
    static let statusGood = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    static let statusWarn = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    static let statusBad = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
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

    /// A plan window: the accent while there is plenty left, yellow and red as it runs out.
    static func meterColor(for level: UsageLevel, accent: Color) -> Color {
        switch level {
        case .plenty: accent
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
            // A dark tint keeps text readable when the wallpaper behind the island is bright.
            content.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
        } else {
            content.background(shape.fill(IslandStyle.surface))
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

// MARK: - Motion helpers

/// Opacity, blur, scale and a vertical settle in one modifier, so a transition can run them together.
struct IslandRevealEffect: ViewModifier {
    var hidden: Bool
    var scale: CGFloat = 1
    var blur: CGFloat = IslandStyle.swapBlur
    var offsetY: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? scale : 1, anchor: .top)
            .blur(radius: hidden ? blur : 0)
            .offset(y: hidden ? offsetY : 0)
    }
}

extension AnyTransition {
    /// The open island's content: grows from 92% out of a blur, anchored at the top.
    static let islandOpen = AnyTransition.modifier(
        active: IslandRevealEffect(hidden: true, scale: IslandStyle.openScale, blur: IslandStyle.openBlur),
        identity: IslandRevealEffect(hidden: false)
    )

    /// One section replacing another: a cross-fade through a small blur, settling 4 points down.
    static let islandSection = AnyTransition.asymmetric(
        insertion: .modifier(
            active: IslandRevealEffect(hidden: true, offsetY: IslandStyle.settleOffset),
            identity: IslandRevealEffect(hidden: false)
        ),
        removal: .modifier(
            active: IslandRevealEffect(hidden: true),
            identity: IslandRevealEffect(hidden: false)
        )
    )

    /// A symbol or label swapping for another: the outgoing one blurs as it fades.
    static let islandSwap = AnyTransition.modifier(
        active: IslandRevealEffect(hidden: true),
        identity: IslandRevealEffect(hidden: false)
    )
}

/// An SF Symbol that blurs out as it is replaced by another (play and pause, volume levels).
struct SwapSymbol: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .medium
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Image(systemName: name)
                .font(.system(size: size, weight: weight))
                .id(name)
                .transition(reduceMotion ? .opacity : .islandSwap)
        }
        .animation(reduceMotion ? IslandStyle.hoverCurve : IslandStyle.pressSpring, value: name)
    }
}

/// Pressed controls shrink to 96% on a fast spring. With Reduce Motion they dim instead.
struct IslandPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? IslandStyle.pressScale : 1)
                .opacity(configuration.isPressed && reduceMotion ? 0.6 : 1)
                .animation(IslandStyle.pressSpring, value: configuration.isPressed)
        }
    }
}

// MARK: - Buttons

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
                .font(IslandStyle.label)
                .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .animation(IslandStyle.hoverCurve, value: hovering)
                .onHover { hovering = $0 }
                .modifier(PressScale(isPressed: configuration.isPressed))
        }
    }
}

private struct PressScale: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? IslandStyle.pressScale : 1)
            .opacity(isPressed && reduceMotion ? 0.6 : 1)
            .animation(IslandStyle.pressSpring, value: isPressed)
    }
}

/// Filled pill button for the island's main call to action.
struct IslandPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IslandStyle.body)
            .foregroundStyle(IslandStyle.primaryText)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.20 : 0.12)))
            .animation(IslandStyle.hoverCurve, value: configuration.isPressed)
            .modifier(PressScale(isPressed: configuration.isPressed))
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
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovering ? IslandStyle.surfaceHover : .clear))
                .contentShape(Circle())
                .animation(IslandStyle.hoverCurve, value: hovering)
        }
        .buttonStyle(IslandPressStyle())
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
