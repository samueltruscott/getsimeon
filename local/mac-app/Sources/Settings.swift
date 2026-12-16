import SwiftUI
import AppKit
import ServiceManagement

/// The sidebar down the left, as in System Settings. ⌥-click on any section brings in Advanced and opens it.
struct SettingsSidebar: View {
    @Binding var selection: String
    @Binding var advanced: Bool
    var open: (SettingFind) -> Void = { _ in }
    @State private var query = ""
    @State private var at = -1                    // the find the arrow keys are on
    @State private var clickWatch: Any?
    @FocusState private var searching: Bool
    @State private var asked = false              // pressed or typed in: a sheet's first field gets the focus by itself, and that shouldn't open the list
    @AppStorage("settingsRecent") private var recentIDs = ""
    private static let dropWidth: CGFloat = 256
    /// How far in from the sheet's edge the sidebar floats, on glass.
    static var inset: CGFloat { Look.glass ? 10 : 0 }

    private var allFinds: [SettingFind] { SettingsSearch.all(advanced: advanced || selection == SettingsTab.advanced.rawValue) }

    /// The drop-down's groups: what matches, or before anything's typed Suggestions and Recents.
    private var finds: [(title: String?, items: [SettingFind])] {
        let all = allFinds
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            return [(nil, Array(SettingsSearch.find(query, in: all).prefix(12)))]
        }
        func byID(_ id: String) -> SettingFind? { all.first { $0.id == id } }
        let recent = recentIDs.split(separator: "\n").compactMap { byID(String($0)) }
        let suggested = SettingsSearch.suggested.compactMap(byID).filter { !recent.contains($0) }
        return [(tr("Suggestions", "Förslag", "Suggesties"), suggested), (tr("Recents", "Senaste", "Recent"), recent)].filter { !$0.1.isEmpty }
    }

    private func choose(_ f: SettingFind) {
        recentIDs = SettingsSearch.remember(f.id, in: recentIDs)
        query = ""; at = -1; searching = false
        open(f)
    }

    private var findField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            TextField("", text: $query, prompt: Text(tr("Search", "Sök", "Zoeken")))
                .textFieldStyle(.plain).font(Theme.font(12.5))
                .focused($searching)
                .accessibilityLabel(tr("Search Settings", "Sök i Inställningar", "Zoeken in Instellingen"))
                .onChange(of: query) { _, q in
                    at = q.trimmingCharacters(in: .whitespaces).isEmpty ? -1 : 0
                    if !q.isEmpty { asked = true }
                }
                .onChange(of: searching) { _, on in if !on { asked = false } }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.return) {
                    let items = finds.flatMap(\.items)
                    if items.indices.contains(at) { choose(items[at]) }
                    return .handled
                }
                .onKeyPress(.escape) {
                    if query.isEmpty { searching = false } else { query = "" }
                    return .handled
                }
            if !query.isEmpty {
                Button { query = ""; searching = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Clear", "Rensa", "Wissen"))
            }
        }
        .padding(.horizontal, 8).frame(height: 28)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: Look.glass ? 10 : 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.glass ? 10 : 7, style: .continuous)
            .stroke(searching && asked ? Theme.accent : Theme.stroke2, lineWidth: searching && asked ? 1.5 : 1))
    }

    private func move(_ by: Int) {
        let n = finds.flatMap(\.items).count
        if n > 0 { at = at < 0 && by < 0 ? n - 1 : (at + by + n) % n }
    }

    /// What the line finds, in a list that drops from it, as in System Settings.
    @ViewBuilder private var findDrop: some View {
        let groups = finds, total = groups.reduce(0) { $0 + $1.items.count }
        VStack(alignment: .leading, spacing: 0) {
            if total == 0 {
                Text(tr("Nothing found for “\(query)”.", "Inget hittades för ”\(query)”.", "Niets gevonden voor “\(query)”."))
                    .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(9)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(groups, id: \.title) { g in
                                if let t = g.title {
                                    Text(t).font(Theme.font(11, .medium)).foregroundStyle(Theme.secondary)
                                        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 2)
                                }
                                ForEach(g.items) { f in findRow(f, groups: groups).id(f.id) }
                            }
                        }
                        .padding(5)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: at) { _, i in
                        let items = groups.flatMap(\.items)
                        if items.indices.contains(i) { proxy.scrollTo(items[i].id) }
                    }
                }
                .frame(height: min(CGFloat(total) * 40 + CGFloat(groups.filter { $0.title != nil }.count) * 26 + 12, 400))
            }
        }
        .frame(width: Self.dropWidth, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Look.glass ? 14 : 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.glass ? 14 : 10, style: .continuous).stroke(Theme.stroke2, lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }

    private func findRow(_ f: SettingFind, groups: [(title: String?, items: [SettingFind])]) -> some View {
        let on = groups.flatMap(\.items).firstIndex(of: f) == at
        return Button { choose(f) } label: {
            HStack(spacing: 9) {
                Image(systemName: f.icon).font(.system(size: 13)).foregroundStyle(on ? Theme.accent : Theme.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(f.label).font(Theme.font(12.5)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    if !f.place.isEmpty { Text(f.place).font(Theme.font(10.5)).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 38)
            .background(on ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Look.glass ? 10 : 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            findField.padding(.bottom, 6)
            ForEach(SettingsTab.shown(advanced: advanced || selection == SettingsTab.advanced.rawValue), id: \.self) { t in
                let on = selection == t.rawValue
                Button {
                    searching = false
                    if NSEvent.modifierFlags.contains(.option) {
                        withAnimation(.easeOut(duration: 0.2)) { advanced = true }
                        selection = SettingsTab.advanced.rawValue
                    } else {
                        selection = t.rawValue
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: t.icon).font(.system(size: 13, weight: .regular))
                            .foregroundStyle(on ? Theme.accent : Theme.secondary)
                            .frame(width: 18)
                        Text(t.label).font(Theme.font(12.5, on ? .medium : .regular))
                            .foregroundStyle(on ? Theme.text : Theme.text.opacity(0.85))
                            .lineLimit(1).minimumScaleFactor(0.8)   // Swedish and Dutch run longer
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .background(on ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Look.glass ? 10 : 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: 196)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topLeading) {
            if searching, asked, !finds.isEmpty {
                findDrop.padding(.leading, 8).padding(.top, 40).transition(.opacity)
            }
        }
        .background {
            Button("") { asked = true; searching = true }.keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true)   // ⌘F, as in System Settings
        }
        .onAppear {
            // a click on the line opens the list, even with the focus there already; a click on the settings beside it puts it away
            clickWatch = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
                let x = e.locationInWindow.x - Self.inset, fromTop = (e.window?.contentView?.bounds.height ?? 0) - e.locationInWindow.y - Self.inset
                if x >= 8, x <= 188, fromTop >= 8, fromTop <= 36 { asked = true }
                else if searching, x > 8 + Self.dropWidth { searching = false }
                return e
            }
        }
        .onDisappear { if let clickWatch { NSEvent.removeMonitor(clickWatch) }; clickWatch = nil }
    }
}

/// Where Settings' search landed: the row it names lights up for a moment (`.settingSpot`), and the pane scrolls to it.
private struct SettingsHitKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var settingsHit: String? {
        get { self[SettingsHitKey.self] }
        set { self[SettingsHitKey.self] = newValue }
    }
}
private struct SettingSpot: ViewModifier {
    let id: String
    @Environment(\.settingsHit) private var hit
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Look.glass ? 10 : 7, style: .continuous)
                .fill(hit == id ? Theme.accentSoft : Color.clear).padding(-5)
                .animation(.easeOut(duration: hit == id ? 0.12 : 0.6), value: hit))
            .id(id)
    }
}
extension View {
    /// A row Settings' search can land on: `id` is its SettingFind's.
    func settingSpot(_ id: String) -> some View { modifier(SettingSpot(id: id)) }
}

/// A small heading over a group of settings.
struct SettingsCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
    }
}

/// Settings → General: Simeon opening when you log in to your Mac (a login item, SMAppService).
struct LoginItemSetting: View {
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingLine(tr("Open Simeon when you log in", "Öppna Simeon när du loggar in", "Simeon openen als je inlogt"),
                    info: tr("Simeon opens when you log in to your Mac, with miniSimeon on the side of your screen if it's on.",
                             "Simeon öppnas när du loggar in på din Mac, med miniSimeon vid kanten av skärmen om den är på.",
                             "Simeon opent als je inlogt op je Mac, met miniSimeon aan de rand van je scherm als die aanstaat."),
                    status: loginError, tone: Theme.warn) {
            SettingSwitch(on: Binding(get: { atLogin }, set: { setLogin($0) }))
        }
    }

    private func setLogin(_ want: Bool) {
        do {
            if want { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = tr("Your Mac didn't allow it. Try in System Settings → General → Login Items.",
                            "Din Mac tillät det inte. Prova i Systeminställningar → Allmänt → Inloggningsobjekt.",
                            "Je Mac stond het niet toe. Probeer het in Systeeminstellingen → Algemeen → Inloggen.")
        }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}

/// A group of settings in one rounded card, as System Settings has them: rows with a hairline between.
struct SettingsCard<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { SettingsCaption(title).padding(.leading, 4) }
            _VariadicView.Tree(DividedRows()) { content }   // each row its own, a hairline between (macOS 14 has no Group(subviews:))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card.opacity(Look.glass ? 0.35 : 1)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cardStroke, lineWidth: 0.5))
        }
    }
}

/// One setting: its name (with an ⓘ when there's more to say about it), and its control at the right. `status` is one short
/// line under it, only for something that's happening (a backup made, a problem), never a description.
struct SettingLine<Control: View>: View {
    let title: String
    var info: String? = nil
    var status: String? = nil
    var tone: Color = Theme.secondary
    @ViewBuilder var control: Control
    @State private var open = false

    init(_ title: String, info: String? = nil, status: String? = nil, tone: Color = Theme.secondary, @ViewBuilder control: () -> Control) {
        self.title = title; self.info = info; self.status = status; self.tone = tone; self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Text(title).font(Theme.font(12.5)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    if let info {
                        Button { open.toggle() } label: {
                            Image(systemName: "info.circle").font(Theme.font(11.5)).foregroundStyle(Theme.secondary).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("More about this", "Mer om det här", "Meer hierover"))
                        .popover(isPresented: $open, arrowEdge: .bottom) {
                            Text(info).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true).padding(14).frame(width: 300, alignment: .leading)
                        }
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                control.fixedSize()
            }
            if let status, !status.isEmpty {
                Text(status).font(Theme.font(11)).foregroundStyle(tone).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension SettingLine where Control == EmptyView {
    init(_ title: String, info: String? = nil, status: String? = nil, tone: Color = Theme.secondary) {
        self.init(title, info: info, status: status, tone: tone) { EmptyView() }
    }
}

/// A setting's switch, at the right of its row.
struct SettingSwitch: View {
    @Binding var on: Bool
    var body: some View { Toggle("", isOn: $on).toggleStyle(.switch).controlSize(.small).labelsHidden() }
}

private struct DividedRows: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(children) { row in
                if row.id != children.first?.id { Divider().overlay(Theme.cardStroke.opacity(0.7)) }
                row.padding(.vertical, 9)
            }
        }
    }
}
