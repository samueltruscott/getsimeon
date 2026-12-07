import SwiftUI

/// The card under Settings → Connection.
struct ChecksCard: View {
    let who: Assistant
    let customPath: String
    let python: String
    let simeonRoot: String
    var after: () -> Void = {}
    @State private var list: [Check] = []
    @State private var busy = false
    @State private var ran = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Check everything", "Kontrollera allt", "Alles controleren")).font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if ran {
                    Button(tr("Check again", "Kontrollera igen", "Opnieuw controleren")) { run() }.buttonStyle(SoftButtonStyle()).disabled(busy)
                } else {
                    Button(tr("Check everything", "Kontrollera allt", "Alles controleren")) { run() }.buttonStyle(PrimaryButtonStyle())
                }
            }
            Text(head).font(Theme.font(11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(list) { c in row(c) }
        }
        .padding(12)
        .panel()
        // for screenshots only: SIMEON_SHOT_CHECKS runs them as the card opens
        .onAppear { if ShotHook.active && ProcessInfo.processInfo.environment["SIMEON_SHOT_CHECKS"] != nil && !ran { run() } }
    }

    private var head: String {
        let bad = list.filter { $0.ok == false }.count
        if busy { return tr("Checking… it asks a real test question, so it can take a minute or two.", "Kontrollerar… det ställer en riktig testfråga, så det kan ta en minut eller två.", "Controleren… er wordt een echte testvraag gesteld, dus het kan een minuut of twee duren.") }
        if !ran { return tr("Something not working? This checks every part, one after another, and says how to fix what isn't.", "Fungerar något inte? Det här kontrollerar varje del, en i taget, och säger hur du fixar det som inte gör det.", "Werkt er iets niet? Dit controleert elk onderdeel, een voor een, en zegt hoe je oplost wat niet werkt.") }
        if bad > 0 { return tr("\(bad) thing\(bad > 1 ? "s" : "") to fix. Do them in order, then check again.", "\(bad) sak\(bad > 1 ? "er" : "") att fixa. Gör dem i ordning, och kontrollera sedan igen.", "\(bad) ding\(bad > 1 ? "en" : "") op te lossen. Doe ze op volgorde, en controleer dan opnieuw.") }
        return tr("Everything works.", "Allt fungerar.", "Alles werkt.")
    }

    private func row(_ c: Check) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Circle().fill(c.ok == true ? Theme.good : c.ok == false ? Theme.warn : Theme.stroke2).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(c.title).font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text)
                Text(c.ok == nil ? tr("Not checked: an earlier step needs fixing first.", "Inte kontrollerat: ett tidigare steg behöver fixas först.", "Niet gecontroleerd: een eerdere stap moet eerst opgelost worden.") : c.found)
                    .font(Theme.font(11)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let fix = c.fix {
                    Text(fix).font(Theme.font(11.5)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                if let a = c.action {
                    Button(label(a)) { act(a) }.buttonStyle(SoftButtonStyle()).padding(.top, 4)
                    if a == .install || a == .signIn { InstallProgress(who: who, size: 11.5) }
                }
            }
        }
        .padding(.top, 4)
    }

    private func label(_ a: Check.Fix) -> String { Checks.label(a, who) }

    private func act(_ a: Check.Fix) { Checks.act(a, who, customPath: customPath) }

    private func run() {
        busy = true; ran = true; list = []
        let w = who, cp = customPath, py = python, root = simeonRoot
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Checks.run(w, customPath: cp, python: py, simeonRoot: root)
            DispatchQueue.main.async { list = r; busy = false; after() }
        }
    }
}
