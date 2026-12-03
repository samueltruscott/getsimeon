import SwiftUI
import AppKit

/// Somewhere to put files: a dashed box with a plus. Click it to choose, or drag files onto it from
/// Finder; it lights up while they're over it, and says so when what's dropped isn't what it takes.
/// Building and updating a plan use it for the course export, your own files and your notes.
struct DropZone: View {
    let title: String
    let hint: String
    var compact = false
    var refusal = tr("Simeon can't use that here.", "Det kan Simeon inte använda här.", "Dat kan Simeon hier niet gebruiken.")
    let accepts: (URL) -> Bool
    let choose: () -> Void
    let dropped: ([URL]) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var over = false
    @State private var refused = false

    var body: some View {
        Button(action: choose) {
            Group {
                if compact {
                    HStack(spacing: 12) { plus(26); words(.leading); Spacer(minLength: 0) }
                        .padding(.vertical, 10).padding(.horizontal, 12)
                } else {
                    VStack(spacing: 7) { plus(36); words(.center) }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18).padding(.horizontal, 14)
                }
            }
            .background(over ? Theme.accentSoft : Theme.inset, in: RoundedRectangle(cornerRadius: Look.glass ? 14 : 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Look.glass ? 14 : 10, style: .continuous)
                .stroke(refused ? Theme.bad : over ? Theme.accent : Theme.accent.opacity(0.45),
                        style: StrokeStyle(lineWidth: over ? 2 : 1.5, dash: over ? [] : [6, 4])))
            .scaleEffect(over ? 1.01 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.9), value: over)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .opacity(isEnabled ? 1 : 0.5)
        .dropDestination(for: URL.self) { urls, _ in take(urls) } isTargeted: { over = isEnabled && $0 }
        .help(tr("Click to choose, or drop here", "Klicka för att välja, eller släpp här", "Klik om te kiezen, of zet hier neer"))
    }

    private func plus(_ size: CGFloat) -> some View {
        Image(systemName: over ? "arrow.down" : "plus")
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .frame(width: size, height: size)
            .background(Theme.accentSoft, in: Circle())
    }

    private func words(_ align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text(refused ? refusal : title).font(Theme.font(13, .medium)).foregroundStyle(refused ? Theme.bad : Theme.text)
            Text(hint).font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
        }
        .multilineTextAlignment(align == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func take(_ urls: [URL]) -> Bool {
        guard isEnabled else { return false }
        let ok = urls.filter { $0.isFileURL && accepts($0) }
        if ok.isEmpty { flashRefused(); return false }
        dropped(ok)
        return true
    }

    private func flashRefused() {
        refused = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { refused = false }
    }
}

/// The same drop on something already chosen (the export's row, your notes' row): drop another to change it.
struct FileDrop: ViewModifier {
    let accepts: (URL) -> Bool
    let dropped: ([URL]) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var over = false

    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.accent, lineWidth: 2).opacity(over ? 1 : 0).allowsHitTesting(false))
            .dropDestination(for: URL.self) { urls, _ in
                let ok = urls.filter { $0.isFileURL && accepts($0) }
                guard isEnabled, !ok.isEmpty else { return false }
                dropped(ok); return true
            } isTargeted: { over = isEnabled && $0 }
    }
}

extension View {
    func fileDrop(accepts: @escaping (URL) -> Bool, dropped: @escaping ([URL]) -> Void) -> some View {
        modifier(FileDrop(accepts: accepts, dropped: dropped))
    }
}

/// What each drop takes.
enum Drops {
    /// A course export: Simeon's .zip, or its folder.
    static func export(_ u: URL) -> Bool { u.pathExtension.lowercased() == "zip" || OwnFiles.isFolder(u.path) }
    /// Your notes: one file, of any kind — the build reads what the engine can't.
    static func notes(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) && !OwnFiles.isFolder(u.path) }
    /// Your own files: anything, files or folders.
    static func any(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }
}
