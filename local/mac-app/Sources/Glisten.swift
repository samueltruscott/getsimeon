import SwiftUI

/// A light that sweeps across a button now and then, and a soft glow that breathes with it:
/// enough to be noticed (Update available), not enough to nag. Still for Reduce Motion.
struct Glisten: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sweep = false
    @State private var glow = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if !still {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.45)
                            .rotationEffect(.degrees(18))
                            .offset(x: sweep ? g.size.width * 1.3 : -g.size.width * 0.75)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
            }
            .shadow(color: Theme.accent.opacity(still ? 0.35 : (glow ? 0.75 : 0.25)), radius: glow ? 10 : 4)
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 1.1).delay(2.4).repeatForever(autoreverses: false)) { sweep = true }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true }
            }
    }
}
