import Combine
import SwiftUI

/// Simeon idling over the welcome screen's name, hopping the way he does on the study
/// app's own opening screen: whole sprite pixels, each held and then jumped, so he never
/// lands off the grid.
struct SimeonBob: View {
    var pixel: CGFloat = 5

    @State private var step = 0
    private static let hops: [CGFloat] = [0, -1, -2, -2, -1]    // in sprite pixels
    private let clock = Timer.publish(every: 1.15 / 5, on: .main, in: .common).autoconnect()

    var body: some View {
        SimeonSprite(pixel: pixel)
            .offset(y: Self.hops[step] * pixel)
            .onReceive(clock) { _ in step = (step + 1) % Self.hops.count }
            .accessibilityHidden(true)
    }
}

/// One of the ways on from the welcome screen: its name, and a small ↗ in the corner for
/// where it leads. What it does is its tooltip.
struct WelcomeCard: View {
    let title: String
    let action: String
    let enabled: Bool
    var primary = false          // filled orange: the ones to press first
    var small = false            // one of the three in a row: less to it
    let go: () -> Void

    @State private var hovering = false
    private var lit: Bool { hovering && enabled }

    var body: some View {
        Button(action: go) {
            Text(title)
                .font(Theme.font(small ? 14 : 17, .medium))
                .foregroundStyle(primary ? Theme.onFill : Theme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)                          // clear of the arrow
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, small ? 13 : 20)
                .background(primary ? (lit ? Theme.accent : Theme.fill) : Theme.card,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(primary ? Color.clear : lit ? Theme.hover : Theme.cardStroke))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.right")
                        .font(Theme.font(small ? 9.5 : 11, .bold))
                        .foregroundStyle(primary ? Theme.onFill.opacity(lit ? 1 : 0.8) : (lit ? Theme.hover : Theme.secondary))
                        .padding(small ? 8 : 10)
                        .offset(x: lit ? 1 : 0, y: lit ? -1 : 0)
                }
                .offset(y: lit ? -2 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(action)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: lit)
    }
}

/// A ring that pulses round a button: start here. Shown for a few seconds, then it fades.
struct StartHere: View {
    var on: Bool
    @State private var pulse = false
    @State private var shown = false
    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .stroke(Theme.accent, lineWidth: 3)
            .padding(-6)
            .scaleEffect(pulse ? 1.06 : 1)
            .opacity(shown ? (pulse ? 0.25 : 0.95) : 0)
            .allowsHitTesting(false)
            .onAppear { if on { start() } }
            .onChange(of: on) { _, now in if now { start() } else { withAnimation { shown = false } } }
    }
    private func start() {
        shown = true
        withAnimation(.easeInOut(duration: 0.7).repeatCount(6, autoreverses: true)) { pulse = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { withAnimation(.easeOut(duration: 0.5)) { shown = false; pulse = false } }
    }
}

