import SwiftUI
import AppKit

/// Liquid Glass, on a Mac that has it (macOS 26 and later): Simeon's cards, buttons and bars are glass, over a soft
/// backdrop in his own colours. Settings → How Simeon looks → Finish chooses: Glass, which he starts on; Grey glass, the
/// same glass over a backdrop with no colour in it, smoky and neutral, only the buttons that matter keeping the accent;
/// Solid, the cards solid on a plain background and glass only on what floats over them (the buttons, the way back,
/// the gear, the work bar); or Matte, everything drawn flat as it always was. On an older Mac there's only Matte, and no choice to show.
enum Look {
    /// The setting: "glass" (or nothing saved yet), "grey", "solid" or "matte".
    static let key = "look"
    /// This Mac can draw glass at all.
    nonisolated static var available: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }
    nonisolated static var glass: Bool { available && UserDefaults.standard.string(forKey: key) != "matte" }
    /// Glass with the colour taken out: grey glows behind it, a grey tint on it.
    nonisolated static var grey: Bool { glass && UserDefaults.standard.string(forKey: key) == "grey" }
    /// Content solid, chrome glass: a panel is Simeon's card colour, flat, unless it floats (`.panel(floating: true)`).
    nonisolated static var solid: Bool { glass && UserDefaults.standard.string(forKey: key) == "solid" }
    /// What a panel with no tint of its own is tinted with: nothing on Glass, a smoky grey on Grey glass.
    static func tint(_ own: Color?) -> Color? { own ?? (grey ? Color.gray.opacity(0.16) : nil) }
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
/// On Solid only a floating panel is glass; the rest are the card colour with no rim, and what's in them draws as it
/// does inside glass (a lift, never more glass), so buttons in a card are tints of it and only the filled ones glass.
struct Panel<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var floating = false
    var fill: Color = Theme.card
    var stroke: Color = Theme.cardStroke
    @Environment(\.onGlass) private var onGlass

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), Look.glass {
            if onGlass {
                content.background(tint ?? Theme.lift, in: shape)
            } else if Look.solid && !floating {
                content
                    .background(tint ?? Theme.card, in: shape)
                    .overlay(shape.stroke(Theme.cardStroke.opacity(0.55), lineWidth: 1))
                    .environment(\.onGlass, true)
            } else {
                content
                    .glassEffect(Glass.regular.tint(Look.tint(tint)).interactive(interactive), in: shape)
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
                content.glassEffect(Glass.regular.tint(Look.tint(tint)).interactive(interactive), in: shape)
            }
        } else {
            content
        }
    }
}

extension View {
    func panel<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, floating: Bool = false,
                         fill: Color = Theme.card, stroke: Color = Theme.cardStroke) -> some View {
        modifier(Panel(shape: shape, tint: tint, interactive: interactive, floating: floating, fill: fill, stroke: stroke))
    }

    /// A rounded panel with the card's corners (or any others).
    func panel(radius: CGFloat = Theme.radius.card, tint: Color? = nil, floating: Bool = false, fill: Color = Theme.card,
               stroke: Color = Theme.cardStroke) -> some View {
        panel(RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint, floating: floating, fill: fill, stroke: stroke)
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
/// the other, so there's something for the glass to bend. Still, never moving. On Grey glass the glows are light and
/// shade, no colour: still uneven, so the glass still has something to bend. Flat, it's the plain background.
/// At Christmas, snow falls over it, whatever the finish (Snow.swift).
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Season.snowKey) private var snowOn = true

    var body: some View {
        ZStack {
            base
            // Christmas (Snow.swift): a warm glow, except on Grey glass, which has no colour; and snow, behind the cards
            if snowOn && Season.christmas() {
                if !Look.grey { WinterGlow() }
                Snowfall()
            }
        }
    }

    @ViewBuilder private var base: some View {
        if Look.solid {
            Theme.bg.ignoresSafeArea()      // Solid: nothing behind the glass but the plain background
        } else if Look.grey {
            let dark = scheme == .dark, night = Theme.midnight && dark
            let light = Color.white.opacity(night ? 0.07 : dark ? 0.10 : 0.55), shade = Color.black.opacity(night ? 0.35 : dark ? 0.28 : 0.10)
            GeometryReader { g in
                let far = max(g.size.width, g.size.height)
                ZStack {
                    Theme.bg
                    RadialGradient(colors: [light, light.opacity(0.35), .clear],
                                   center: UnitPoint(x: 0.08, y: 0.02), startRadius: 0, endRadius: far * 0.85)
                    RadialGradient(colors: [shade, .clear],
                                   center: UnitPoint(x: 1.0, y: 0.95), startRadius: 0, endRadius: far * 0.7)
                    RadialGradient(colors: [Color.gray.opacity(dark ? 0.10 : 0.12), .clear],
                                   center: UnitPoint(x: 0.25, y: 1.05), startRadius: 0, endRadius: far * 0.45)
                }
            }
            .ignoresSafeArea()
        } else if Look.glass {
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
