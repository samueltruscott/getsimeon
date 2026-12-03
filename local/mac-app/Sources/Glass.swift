import SwiftUI
import AppKit

/// Liquid Glass, on a Mac that has it (macOS 26 and later): Simeon's cards, buttons and bars are glass, over a soft
/// backdrop in his own colours. Settings → How Simeon looks → Finish chooses: Glass, which he starts on, or Matte,
/// everything drawn flat as it always was. On an older Mac there's only Matte, and no choice to show.
enum Look {
    /// The setting: "glass" (or nothing saved yet), or "matte".
    static let key = "look"
    /// This Mac can draw glass at all.
    nonisolated static var available: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }
    nonisolated static var glass: Bool { available && UserDefaults.standard.string(forKey: key) != "matte" }
}

private struct OnGlassKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Inside a glass panel. What's drawn in here is a tint on that glass: never glass on glass, which the
    /// system can't see through twice.
    var onGlass: Bool {
        get { self[OnGlassKey.self] }
        set { self[OnGlassKey.self] = newValue }
    }
}

/// A panel, whatever its shape: glass where there's glass, Simeon's flat card (panel colour, hairline) where there isn't.
struct Panel<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var fill: Color = Theme.card
    var stroke: Color = Theme.cardStroke
    @Environment(\.onGlass) private var onGlass

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), Look.glass {
            if onGlass {
                content.background(tint ?? Theme.lift, in: shape)
            } else {
                content
                    .glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
                    .environment(\.onGlass, true)
            }
        } else {
            content.background(fill, in: shape).overlay(shape.stroke(stroke, lineWidth: 1))
        }
    }
}

/// Glass in the glass look, and nothing at all in the flat one: for what was bare before (the gear, the way back).
struct GlassOnly<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = true
    @Environment(\.onGlass) private var onGlass

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), Look.glass {
            if onGlass && tint == nil {
                content.background(Theme.lift, in: shape)
            } else {
                content.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
            }
        } else {
            content
        }
    }
}

extension View {
    func panel<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false,
                         fill: Color = Theme.card, stroke: Color = Theme.cardStroke) -> some View {
        modifier(Panel(shape: shape, tint: tint, interactive: interactive, fill: fill, stroke: stroke))
    }

    /// A rounded panel with the card's corners (or any others).
    func panel(radius: CGFloat = Theme.radius.card, tint: Color? = nil, fill: Color = Theme.card,
               stroke: Color = Theme.cardStroke) -> some View {
        panel(RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint, fill: fill, stroke: stroke)
    }

    func glassOnly<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(GlassOnly(shape: shape, tint: tint, interactive: interactive))
    }

    /// A filled pill (Continue, Update now): tinted glass, or the flat fill.
    @ViewBuilder func pill(_ colour: Color) -> some View {
        if Look.glass { glassOnly(Capsule(), tint: colour) } else { background(colour, in: Capsule()) }
    }
}

/// What the glass floats over: Simeon's background, with his accent glowing softly from one corner and gold from
/// the other, so there's something for the glass to bend. Still, never moving. Flat, it's the plain background.
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if Look.glass {
            let dark = scheme == .dark, night = Theme.midnight && dark
            let a = night ? 0.26 : dark ? 0.34 : 0.22, b = night ? 0.12 : dark ? 0.16 : 0.16
            GeometryReader { g in
                let far = max(g.size.width, g.size.height)
                ZStack {
                    Theme.bg
                    RadialGradient(colors: [Theme.accent.opacity(a), Theme.accent.opacity(a * 0.35), .clear],
                                   center: UnitPoint(x: 0.08, y: 0.02), startRadius: 0, endRadius: far * 0.85)
                    RadialGradient(colors: [Theme.warn.opacity(b), .clear],
                                   center: UnitPoint(x: 1.0, y: 0.95), startRadius: 0, endRadius: far * 0.7)
                    RadialGradient(colors: [Theme.accent.opacity(a * 0.3), .clear],
                                   center: UnitPoint(x: 0.25, y: 1.05), startRadius: 0, endRadius: far * 0.45)
                }
            }
            .ignoresSafeArea()
        } else {
            Theme.bg.ignoresSafeArea()
        }
    }
}
