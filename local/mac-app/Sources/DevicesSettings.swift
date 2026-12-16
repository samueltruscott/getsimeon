import SwiftUI

/// Settings → iPad & phone. `devices` is nil while no study page is open (or has said nothing for a while): the link and the
/// code are kept in the page, so then it says so and opens one. `act` asks the page to do something (AskServer.devicesNext).
struct DevicesSettings: View {
    let devices: PageDevices?
    let busy: Bool
    let act: (String) -> Void
    let openPage: () -> Void
    @State private var showLink = false
    @State private var showCode = false
    @State private var asked: String?            // pressed here, not yet done there: the button waits
    @State private var confirm: String?          // "linkStop" or "recStop", asked first

    private func tone(_ t: String) -> Color { t == "good" ? Theme.good : t == "bad" ? Theme.warn : Theme.secondary }
    private func ask(_ what: String) { asked = what; act(what) }

    private var linkInfo: String {
        tr("Your plans and progress on your iPad and phone, with nothing to install: scan a code and add it to the home screen. It works offline, and what you mark on any of them syncs to the rest. Everything is encrypted on this Mac first: getsimeon.com only keeps what it can't read, and the key is in the code.",
           "Dina planer och framsteg på din iPad och i mobilen, utan något att installera: skanna en kod och lägg till den på hemskärmen. Det fungerar offline, och det du rättar på en av dem synkas till de andra. Allt krypteras först på den här Macen: getsimeon.com sparar bara det den inte kan läsa, och nyckeln finns i koden.",
           "Je plannen en voortgang op je iPad en telefoon, zonder iets te installeren: scan een code en zet hem op je beginscherm. Het werkt offline, en wat je op een ervan nakijkt, synchroniseert met de rest. Alles wordt eerst op deze Mac versleuteld: getsimeon.com bewaart alleen wat het niet kan lezen, en de sleutel zit in de code.")
    }
    private var recInfo: String {
        tr("A recovery code brings your plans and progress back on another Mac. While it's on, Simeon keeps an encrypted copy on getsimeon.com, which only the code can open. On two Macs, restore with it on the other one and they keep each other up to date.",
           "En återställningskod tar tillbaka dina planer och framsteg på en annan Mac. Medan den är på sparar Simeon en krypterad kopia på getsimeon.com, som bara koden kan öppna. Har du två Macar, återställ med den på den andra så håller de varandra uppdaterade.",
           "Met een herstelcode krijg je je plannen en voortgang terug op een andere Mac. Zolang hij aanstaat, bewaart Simeon een versleutelde kopie op getsimeon.com, die alleen de code kan openen. Met twee Macs: herstel ermee op de andere, dan houden ze elkaar bij.")
    }

    var body: some View {
        if let d = devices {
            SettingsCard(title: tr("On your iPad & phone", "På din iPad och i mobilen", "Op je iPad en telefoon")) {
                if !d.linkCan {
                    SettingLine(tr("Not in this browser", "Inte i den här webbläsaren", "Niet in deze browser"), status: tr("Open your study page in Safari or Chrome to set it up.", "Öppna din studiesida i Safari eller Chrome för att ställa in det.", "Open je studiepagina in Safari of Chrome om het in te stellen."))
                } else if !d.linkOn {
                    SettingLine(tr("Phone link", "Mobillänk", "Telefoonkoppeling"), info: linkInfo) {
                        Button(tr("Set up…", "Ställ in…", "Instellen…")) { showLink = true; ask("linkStart") }
                            .buttonStyle(SoftButtonStyle()).disabled(asked == "linkStart" || busy)
                    }
                } else {
                    SettingLine(tr("Phone link", "Mobillänk", "Telefoonkoppeling"), info: linkInfo, status: d.linkStatus, tone: tone(d.linkTone)) {
                        HStack(spacing: 6) {
                            Button(showLink ? tr("Hide code", "Dölj kod", "Code verbergen") : tr("Show code", "Visa kod", "Code tonen")) { showLink.toggle() }
                                .buttonStyle(QuietButtonStyle())
                            Button(tr("Stop sharing", "Sluta dela", "Stoppen met delen")) { confirm = "linkStop" }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    if showLink, !d.linkURL.isEmpty { codeBox(qr: d.linkURL, text: nil, steps: true) }
                }
            }
            .settingSpot("phone")
            if d.recCan {
                SettingsCard(title: tr("If your laptop breaks", "Om datorn går sönder", "Als je laptop kapotgaat")) {
                    if !d.recOn {
                        SettingLine(tr("Recovery code", "Återställningskod", "Herstelcode"), info: recInfo) {
                            Button(tr("Make one…", "Skapa en…", "Maak er een…")) { showCode = true; ask("recStart") }
                                .buttonStyle(SoftButtonStyle()).disabled(asked == "recStart" || busy)
                        }
                    } else {
                        SettingLine(tr("Recovery code", "Återställningskod", "Herstelcode"), info: recInfo, status: d.recStatus, tone: tone(d.recTone)) {
                            HStack(spacing: 6) {
                                Button(showCode ? tr("Hide code", "Dölj kod", "Code verbergen") : tr("Show code", "Visa kod", "Code tonen")) { showCode.toggle() }
                                    .buttonStyle(QuietButtonStyle())
                                Button(tr("Turn off", "Stäng av", "Uitzetten")) { confirm = "recStop" }.buttonStyle(QuietButtonStyle())
                            }
                        }
                        if showCode, !d.recCode.isEmpty { codeBox(qr: d.recCode, text: d.recCode, steps: false) }
                    }
                }
                .settingSpot("recovery")
            }
            HStack(spacing: 10) {
                if d.linkOn || d.recOn {
                    Button(busy ? tr("Syncing…", "Synkar…", "Synchroniseren…") : tr("Sync now", "Synka nu", "Nu synchroniseren")) { ask("sync") }
                        .buttonStyle(SoftButtonStyle()).disabled(busy)
                }
                Spacer()
                Button(tr("More on your study page", "Mer på din studiesida", "Meer op je studiepagina")) { openPage() }
                    .buttonStyle(GlowLinkStyle()).font(Theme.font(11))
            }
            .onChange(of: d) { _, now in   // done there: the button is free again
                if asked == "linkStart" && now.linkOn || asked == "recStart" && now.recOn || asked == "sync" && !now.busy
                    || asked == "linkStop" && !now.linkOn || asked == "recStop" && !now.recOn { asked = nil }
            }
            .alert(confirm == "linkStop" ? tr("Stop sharing with your iPad and phone?", "Sluta dela med din iPad och mobil?", "Stoppen met delen met je iPad en telefoon?")
                                         : tr("Turn off the recovery code?", "Stänga av återställningskoden?", "De herstelcode uitzetten?"),
                   isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
                Button(confirm == "linkStop" ? tr("Stop sharing", "Sluta dela", "Stoppen met delen") : tr("Turn off", "Stäng av", "Uitzetten"), role: .destructive) {
                    if let c = confirm { ask(c); if c == "linkStop" { showLink = false } else { showCode = false } }
                    confirm = nil
                }
                Button(tr("Cancel", "Avbryt", "Annuleren"), role: .cancel) { confirm = nil }
            } message: {
                Text(confirm == "linkStop"
                     ? tr("The encrypted copy on getsimeon.com is deleted, and the link on them stops working.", "Den krypterade kopian på getsimeon.com raderas, och länken på dem slutar fungera.", "De versleutelde kopie op getsimeon.com wordt verwijderd, en de link erop werkt niet meer.")
                     : tr("The encrypted copy on getsimeon.com is deleted, and the code stops working.", "Den krypterade kopian på getsimeon.com raderas, och koden slutar fungera.", "De versleutelde kopie op getsimeon.com wordt verwijderd, en de code werkt niet meer."))
            }
        } else {
            SettingsCard {
                SettingLine(tr("On your iPad & phone", "På din iPad och i mobilen", "Op je iPad en telefoon"), info: linkInfo).settingSpot("phone")
                SettingLine(tr("If your laptop breaks", "Om datorn går sönder", "Als je laptop kapotgaat"), info: recInfo).settingSpot("recovery")
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "safari").font(Theme.font(15)).foregroundStyle(Theme.accent).padding(.top, 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("These live in your study page, so open it to see them here.", "De här finns i din studiesida, så öppna den för att se dem här.", "Deze staan in je studiepagina, dus open die om ze hier te zien."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Open my study page", "Öppna min studiesida", "Mijn studiepagina openen")) { openPage() }.buttonStyle(SoftButtonStyle())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accentSoft.opacity(0.5)))
        }
    }

    /// A code to scan: the phone link (with how to add it), or the recovery code (written out, to photograph).
    private func codeBox(qr: String, text: String?, steps: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            if let img = PageDevices.qr(qr) {
                img.resizable().frame(width: 118, height: 118).padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white))
            }
            VStack(alignment: .leading, spacing: 6) {
                if let text { Text(text).font(.system(size: 14, weight: .semibold, design: .monospaced)).textSelection(.enabled).foregroundStyle(Theme.text) }
                Text(steps
                     ? tr("1. Point your iPad or phone's camera at the code, and open the link.\n2. In Safari, press Share, then Add to Home Screen.\n3. Open Simeon from your home screen, even offline.",
                          "1. Rikta kameran på din iPad eller mobil mot koden och öppna länken.\n2. I Safari trycker du på Dela och sedan Lägg till på hemskärmen.\n3. Öppna Simeon från hemskärmen, även offline.",
                          "1. Richt de camera van je iPad of telefoon op de code, en open de link.\n2. Tik in Safari op Deel, en dan op Zet op beginscherm.\n3. Open Simeon vanaf je beginscherm, ook offline.")
                     : tr("Take a photo of this now, or write it down. On a new Mac: install Simeon, open it, then Restore from a recovery code on the home screen.",
                          "Ta ett foto av det här nu, eller skriv ner det. På en ny Mac: installera Simeon, öppna den och tryck sedan på Återställ från en återställningskod på startskärmen.",
                          "Maak hier nu een foto van, of schrijf hem op. Op een nieuwe Mac: installeer Simeon, open hem, en kies dan Herstellen met een herstelcode op het beginscherm."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                Text(steps ? tr("The code is the key to your plans: only show it to your own iPad or phone.", "Koden är nyckeln till dina planer: visa den bara för din egen iPad eller mobil.", "De code is de sleutel tot je plannen: laat hem alleen aan je eigen iPad of telefoon zien.")
                           : tr("Anyone with the code can open your plans: keep it to yourself.", "Den som har koden kan öppna dina planer: behåll den för dig själv.", "Iedereen met de code kan je plannen openen: houd hem voor jezelf."))
                    .font(Theme.font(11)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
