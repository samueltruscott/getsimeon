import SwiftUI
import AppKit

/// A color that resolves differently in light vs. dark appearance, and in Midnight (Settings →
/// Appearance: Dark on pitch black), its own when it has one.
private func dyn(_ light: UInt32, _ dark: UInt32, alpha: (Double, Double) = (1, 1),
                 midnight: UInt32? = nil, midnightAlpha: Double? = nil) -> Color {
    func ns(_ hex: UInt32, _ a: Double) -> NSColor {
        NSColor(srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255, alpha: a)
    }
    return Color(nsColor: NSColor(name: nil) { appearance in
        guard appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { return ns(light, alpha.0) }
        if Theme.midnight, let m = midnight { return ns(m, midnightAlpha ?? alpha.1) }
        return ns(dark, alpha.1)
    })
}

/// Simeon's palette — the same values as the study app's CSS (`src/build_app.py`: :root
/// for dark, body.light for light), so the two look like one product.
enum Theme {
    /// Settings → Appearance is Midnight (body.midnight on the study page).
    nonisolated static var midnight: Bool { UserDefaults.standard.string(forKey: "appearance") == "midnight" }

    static let bg         = dyn(0xFAF9F5, 0x262624, midnight: 0x000000)   // --bg
    static let card       = dyn(0xFFFFFF, 0x30302E, midnight: 0x0D0D0D)   // --panel
    static let cardStroke = dyn(0xE6E2D8, 0x3D3D3A, midnight: 0x1F1F1F)   // --line
    static let stroke2    = dyn(0xD6D1C4, 0x4D4D49, midnight: 0x2E2E2E)   // --line2
    static let text       = dyn(0x1F1E1D, 0xFAF9F5)   // --ink
    static let secondary  = dyn(0x6B675F, 0xB0ADA4)   // --mut
    /// The accent (Settings → Accent, the study page's acc-*): Simeon's orange, or one of five more,
    /// each in Light's and Dark's shade, as the page has them.
    nonisolated static let accents: [String: (light: UInt32, dark: UInt32, fillLight: UInt32, fillDark: UInt32)] = [
        "orange": (0xC96442, 0xD97757, 0xC3522C, 0xC3522C), "blue": (0x2F6BD6, 0x6B9CF0, 0x2F6BD6, 0x2F6BD6),
        "green": (0x2F8A52, 0x5FB57D, 0x2F8A52, 0x2F8A52), "purple": (0x6D4FD8, 0xA78BFA, 0x6D4FD8, 0x6D4FD8),
        "pink": (0xC93D7F, 0xEE6FA8, 0xC93D7F, 0xC93D7F), "graphite": (0x5C5A55, 0xC4C1B8, 0x4D4B47, 0x5C5A55)]
    private static var tone: (light: UInt32, dark: UInt32, fillLight: UInt32, fillDark: UInt32) {
        accents[UserDefaults.standard.string(forKey: "accent") ?? ""] ?? accents["orange"]!
    }
    static var accent: Color     { dyn(tone.light, tone.dark) }                       // --accent
    static var fill: Color       { dyn(tone.fillLight, tone.fillDark) }               // --fill: filled buttons
    static let onFill     = dyn(0xFFFFFF, 0xFFFFFF)   // --onfill: words on a fill
    static var accentSoft: Color { dyn(tone.light, tone.dark, alpha: (0.12, 0.15)) }  // --soft
    static let good       = dyn(0x3D7A52, 0x84B48F)   // --green
    static let warn       = dyn(0x8A6220, 0xD9A55E)   // --gold
    static let bad        = dyn(0xA8422F, 0xE0857A)   // --red: wrong, or heavy on the student's usage
    /// Corners, one set for everything: buttons and fields, cards, and the home screen's widgets.
    /// On glass they're rounder, as the Mac's own are now.
    static var radius: (button: CGFloat, card: CGFloat, widget: CGFloat) { Look.glass ? (12, 20, 26) : (9, 14, 20) }
    /// On glass: a faint lift (a quiet button, a row under the pointer) and a faint well (a field to type in).
    static let lift       = dyn(0x000000, 0xFFFFFF, alpha: (0.055, 0.09))
    static let well       = dyn(0x000000, 0x000000, alpha: (0.045, 0.22))
    /// Something set into a card (a drop zone, a picked file, a switch's track): the background showing through, or on glass a well.
    static var inset: Color      { Look.glass ? well : bg }
    /// What a hover lights up in: the accent.
    static var hover: Color      { accent }

    /// Simeon's type: Futura, which every Mac has, so it looks the same on all of them (Century
    /// Gothic, which Microsoft Office installs, is wider and lighter, and only the fallback);
    /// then the system font. Never Futura Bold, whatever the weight asked for. Settings → Font can make it the
    /// plain system font, Verdana (easy to read) or a serif, and Text size scales it.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let d = UserDefaults.standard
        let scale: CGFloat = ["s": 0.92, "l": 1.1, "xl": 1.2][d.string(forKey: "textSize") ?? ""] ?? 1
        let size = (size * scale).rounded()
        let bold = weight == .bold || weight == .heavy || weight == .black
        switch d.string(forKey: "font") ?? "" {
        case "system": return .system(size: size, weight: weight)
        case "serif": return .system(size: size, weight: weight, design: .serif)
        case "easy":
            let name = bold ? "Verdana-Bold" : "Verdana"
            if NSFont(name: name, size: size) != nil { return .custom(name, size: (size * 0.94).rounded()) }
            return .system(size: size, weight: weight)
        default: break
        }
        for name in bold ? ["Futura-Medium", "CenturyGothic-Bold"] : ["Futura-Medium", "CenturyGothic"]
            where NSFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight)
    }

    /// A line with **bold** in it. SwiftUI would turn that into Futura Bold, so in Simeon's own font the
    /// words stand out by colour instead; the other fonts have a real bold and keep it.
    static func md(_ s: String) -> Text {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var a = (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
        guard ["system", "serif", "easy"].contains(UserDefaults.standard.string(forKey: "font") ?? "") == false else { return Text(a) }
        for run in a.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            a[run.range].inlinePresentationIntent = nil
            a[run.range].swiftUI.foregroundColor = Theme.text
        }
        return Text(a)
    }
}

/// A card, as in Simeon: panel colour, hairline border, 12 pt corners, a soft shadow.
struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        if Look.glass {
            content.padding(padding).panel()
        } else {
        content
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius.card, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        }
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }
}


/// Simeon's filled button (`.ib.pri`): terracotta, white text, 8 pt corners.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        if Look.glass {
            // tinted glass, a capsule: it catches the light, and gives under the pointer
            configuration.label
                .font(Theme.font(14, .medium))
                .foregroundStyle(isEnabled ? Theme.onFill : Theme.secondary)
                .padding(.vertical, 9)
                .padding(.horizontal, 20)
                .glassOnly(Capsule(), tint: isEnabled ? Theme.fill : nil, interactive: isEnabled)
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
                .animation(.spring(response: configuration.isPressed ? 0.12 : 0.3, dampingFraction: 1), value: configuration.isPressed)
        } else {
        configuration.label
            .font(Theme.font(14))
            .padding(.vertical, 10)
            .padding(.horizontal, 20)
            // not ready yet: grey, so it never reads as the thing to press (the only foregroundStyle here: an earlier,
            // inner one would win, and white on pale grey can't be read)
            .foregroundStyle(isEnabled ? Theme.onFill : Theme.secondary)
            .background(
                isEnabled ? Theme.fill.opacity(configuration.isPressed ? 0.85 : 1) : Theme.stroke2.opacity(0.55),
                in: RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous)
            )
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .animation(.spring(response: configuration.isPressed ? 0.12 : 0.3, dampingFraction: 1), value: configuration.isPressed)
        }
    }
}

/// Simeon's plain button (`.ib`): hairline border, tinted while pressed.
struct SoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        if Look.glass {
            // clear glass on the backdrop; inside a glass card, a faint lift of it
            configuration.label
                .font(Theme.font(13))
                .foregroundStyle(isEnabled ? Theme.text : Theme.secondary)
                .padding(.vertical, 7)
                .padding(.horizontal, 14)
                .glassOnly(Capsule(), interactive: isEnabled)
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
                .animation(.spring(response: configuration.isPressed ? 0.12 : 0.3, dampingFraction: 1), value: configuration.isPressed)
        } else {
        configuration.label
            .font(Theme.font(13))
            .foregroundStyle(Theme.text)
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
            .background(configuration.isPressed ? Theme.accentSoft : Color.clear,
                        in: RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous).stroke(Theme.stroke2))
            .contentShape(Rectangle())
        }
    }
}

/// Pressed, it gives a little at once, and springs back on release (Apple's critically damped
/// spring): for the home screen's widgets, its quiet actions and its cards.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: configuration.isPressed ? 0.12 : 0.3, dampingFraction: 1), value: configuration.isPressed)
    }
}

/// A small text link that glows: quiet grey, and under the pointer the accent with a soft halo of it
/// (What's sent, Privacy and terms).
struct GlowLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { GlowLink(configuration: configuration) }
    private struct GlowLink: View {
        let configuration: ButtonStyle.Configuration
        @State private var hover = false
        var body: some View {
            let lit = hover && !ShotHook.active
            configuration.label
                .foregroundStyle(lit ? Theme.accent : Theme.secondary)
                .shadow(color: Theme.accent.opacity(lit ? 0.75 : 0), radius: lit ? 7 : 0)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .contentShape(Rectangle())
                .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover = h } }
        }
    }
}

/// Borderless quiet action (used for icon/text links).
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(13))
            .foregroundStyle(Theme.secondary)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Simeon's own text field, not the system's light box: dark like the page, rounded, the accent while
/// you type in it.
struct SimeonField: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($focused)
            .font(Theme.font(13))
            .padding(.vertical, 7).padding(.horizontal, 10)
            .background(Look.glass ? Theme.well : Theme.bg, in: RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous)
                .stroke(focused ? Theme.accent : Look.glass ? Theme.stroke2.opacity(0.55) : Theme.stroke2, lineWidth: focused ? 1.5 : 1))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

/// A box to write a few lines in (the build's focus, an update's Anything to know, flashcards' Anything else): three
/// lines tall to start, growing with what's written, Simeon's own like SimeonField.
struct SimeonBox: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($focused)
            .font(Theme.font(13))
            .lineLimit(3...10)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            .background(Look.glass ? Theme.well : Theme.bg, in: RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius.button, style: .continuous)
                .stroke(focused ? Theme.accent : Look.glass ? Theme.stroke2.opacity(0.55) : Theme.stroke2, lineWidth: focused ? 1.5 : 1))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

extension View {
    func simeonField() -> some View { modifier(SimeonField()) }
    func simeonBox() -> some View { modifier(SimeonBox()) }
}


/// The Mac's own light or dark (System Settings → Appearance, Auto included), kept up to date: what the
/// app's Auto follows. Given to the window explicitly, because left to SwiftUI (preferredColorScheme(nil))
/// a window doesn't always switch when the system does.
@MainActor final class SystemAppearance: ObservableObject {
    static let shared = SystemAppearance()
    @Published private(set) var dark = SystemAppearance.read()

    private init() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in
            // the app's own appearance catches up a moment after the notice
            for t in [0.05, 0.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { Task { @MainActor in SystemAppearance.shared.update() } }
            }
        }
    }

    private func update() { let d = Self.read(); if d != dark { dark = d } }

    static func read() -> Bool {
        if let app = NSApp { return app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}

/// A description, as long as the student wants it (Settings → Appearance → Descriptions, `descriptions`, shared
/// with the study page as `words`). Full shows all of it, as before; Short shows the short line, if there is one,
/// with an ⓘ that opens the whole of it. Errors, fixes and anything asking for consent never go through this.
struct Explain: View {
    let full: String
    var short: String? = nil
    var size: CGFloat = 11.5
    var markdown = false
    @AppStorage("descriptions") private var words = "short"
    @State private var open = false

    init(_ full: String, short: String? = nil, size: CGFloat = 11.5, markdown: Bool = false) {
        self.full = full; self.short = short; self.size = size; self.markdown = markdown
    }

    var body: some View {
        if words == "full" { line(full) } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let s = short { line(s).layoutPriority(1) }
                Button { open.toggle() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "info.circle")
                        if short == nil { Text(tr("More about this", "Mer om det här", "Meer hierover")) }
                    }
                    .font(Theme.font(size - 0.5)).foregroundStyle(Theme.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("More about this", "Mer om det här", "Meer hierover"))
                .popover(isPresented: $open, arrowEdge: .bottom) {
                    line(full).padding(14).frame(width: 320, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ s: String) -> some View {
        (markdown ? Theme.md(s) : Text(s))
            .font(Theme.font(size)).foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What Claude Code or Codex reported at the end of a job, laid out to read (Reports.lines): a gap
/// between paragraphs, headings and a line's opening label ("Still missing:") emphasised, points in
/// a list hung on their marker. Emphasis is the study page's: in Simeon's font, which never goes bold,
/// it's the accent colour; the other fonts have a real bold.
struct ReportText: View {
    let report: String
    var size: CGFloat = 12.5
    var limit: Int? = nil                 // the first few paragraphs only

    private var plainFont: Bool { ["system", "serif", "easy"].contains(UserDefaults.standard.string(forKey: "font") ?? "") }

    var body: some View {
        let all = Reports.lines(report)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array((limit.map { Array(all.prefix($0)) } ?? all).enumerated()), id: \.offset) { i, l in
                row(l).padding(.top, l.kind == .heading && i > 0 ? 5 : 0)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func row(_ l: Reports.Line) -> some View {
        switch l.kind {
        case .heading:
            emphasised(Text(l.text)).font(Theme.font(size + 1, .semibold))
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let mark):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(mark).font(Theme.font(size)).foregroundStyle(Theme.secondary)
                paragraph(l)
            }
            .padding(.leading, 4)
        case .text:
            paragraph(l)
        }
    }

    private func paragraph(_ l: Reports.Line) -> some View {
        var t = Text("")
        if let label = l.label { t = emphasised(Text(label + " ")) }
        return (t + inline(l.text))
            .font(Theme.font(size)).foregroundStyle(Theme.text)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func emphasised(_ t: Text) -> Text {
        plainFont ? t.fontWeight(.semibold).foregroundColor(Theme.text) : t.foregroundColor(Theme.accent)
    }

    /// The line's own Markdown: **bold**, *italic*, `code`, with **bold** emphasised as above.
    private func inline(_ s: String) -> Text {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var a = (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
        for run in a.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            if plainFont { continue }
            a[run.range].inlinePresentationIntent = nil
            a[run.range].swiftUI.foregroundColor = Theme.accent
        }
        return Text(a)
    }
}
