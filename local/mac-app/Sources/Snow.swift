import SwiftUI

/// Christmas: from 1 December to Twelfth Night (6 January), snow falls behind Simeon's cards, over a warm red glow at
/// the top of the window. Settings → How Simeon looks → Snow turns it off (shown only in the season). Reduce Motion
/// keeps the flakes still; the snow stops while Simeon isn't the app in front, so it costs nothing in the background.
enum Season {
    /// The setting: on unless switched off.
    static let snowKey = "snow"

    /// 1 December to 6 January, by the Mac's own calendar.
    static func christmas(_ date: Date = Date()) -> Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return c.month == 12 || (c.month == 1 && (c.day ?? 99) <= 6)
    }

    static var snowing: Bool { christmas() && (UserDefaults.standard.object(forKey: snowKey) as? Bool ?? true) }
}

/// The warm glow the snow falls through: red at the top, gone by a third of the way down.
struct WinterGlow: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { g in
            let far = max(g.size.width, g.size.height)
            ZStack {
                RadialGradient(colors: [Color(red: 0.86, green: 0.27, blue: 0.16).opacity(dark ? 0.34 : 0.16), .clear],
                               center: UnitPoint(x: 0.35, y: -0.08), startRadius: 0, endRadius: far * 0.62)
                RadialGradient(colors: [Color(red: 0.95, green: 0.55, blue: 0.22).opacity(dark ? 0.20 : 0.10), .clear],
                               center: UnitPoint(x: 0.9, y: -0.04), startRadius: 0, endRadius: far * 0.42)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Snow: mostly small soft dots, a few six-armed flakes that turn as they fall, all drifting a little side to side.
struct Snowfall: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.controlActiveState) private var active

    private struct Flake {
        let x: Double, start: Double, speed: Double, size: Double
        let swayBy: Double, swayRate: Double, phase: Double, spin: Double, alpha: Double
        let crystal: Bool
    }

    /// The same flakes every time (a fixed seed), so the snow never jumps when the window redraws.
    private static let flakes: [Flake] = {
        var seed: UInt64 = 0x5EED_C0FFEE
        func r() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<160).map { _ in
            let crystal = r() < 0.13
            return Flake(x: r(), start: r(), speed: crystal ? 16 + r() * 12 : 10 + r() * 22,
                         size: crystal ? 7 + r() * 6 : 0.9 + r() * 2.2,
                         swayBy: 6 + r() * 18, swayRate: 0.15 + r() * 0.35, phase: r() * .pi * 2,
                         spin: (r() - 0.5) * 0.9, alpha: 0.45 + r() * 0.5, crystal: crystal)
        }
    }()

    var body: some View {
        // still (Reduce Motion, or Simeon not in front): one frame, where the snow is now. Not TimelineView's `paused`,
        // which draws nothing at all if the window opens behind another and never starts when it comes to the front.
        Group {
            if still || active == .inactive {
                let t = still ? 40 : Date().timeIntervalSinceReferenceDate
                Canvas { g, size in draw(&g, size, t: t) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    Canvas { g, size in draw(&g, size, t: ctx.date.timeIntervalSinceReferenceDate) }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, t: Double) {
        let dark = scheme == .dark
        let snow = dark ? Color.white : Color(red: 0.60, green: 0.69, blue: 0.80)
        // as many flakes as the window has room for: a sparse fall, like a few flakes past a window
        let count = min(Self.flakes.count, max(24, Int(size.width * size.height / 7_000)))
        let span = size.height + 40
        for f in Self.flakes.prefix(count) {
            let y = (f.start * span + t * f.speed).truncatingRemainder(dividingBy: span) - 20
            let x = (f.x * (size.width + 40) - 20) + sin(t * f.swayRate + f.phase) * f.swayBy
            if f.crystal {
                var c = g
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(t * f.spin + f.phase))
                c.stroke(Self.crystal(f.size), with: .color(snow.opacity(f.alpha * (dark ? 0.9 : 0.8))),
                         style: StrokeStyle(lineWidth: max(1, f.size / 9), lineCap: .round))
            } else {
                let r = f.size
                g.fill(Path(ellipseIn: CGRect(x: x - r * 2.2, y: y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                       with: .color(snow.opacity(f.alpha * 0.14)))
                g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                       with: .color(snow.opacity(f.alpha)))
            }
        }
    }

    /// Six arms, each with a small V two-thirds of the way out.
    private static func crystal(_ r: Double) -> Path {
        var p = Path()
        for i in 0..<6 {
            let a = Double(i) * .pi / 3
            func pt(_ d: Double) -> CGPoint { CGPoint(x: cos(a) * d, y: sin(a) * d) }
            p.move(to: .zero); p.addLine(to: pt(r))
            let b = r * 0.62, arm = r * 0.3
            let base = pt(b)
            for s in [-1.0, 1.0] {
                p.move(to: base)
                p.addLine(to: CGPoint(x: base.x + cos(a + s * .pi / 4) * arm, y: base.y + sin(a + s * .pi / 4) * arm))
            }
        }
        return p
    }
}
