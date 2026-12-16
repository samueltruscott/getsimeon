//! Check everything (Settings → Connection): one check after another, each saying plainly what it found
//! and, when something's wrong, what to do with a button that does it (Checks.swift on a Mac). For a
//! student who doesn't want to know what a PATH is: it should get them past the technical part.

use crate::assistant::{self, Assistant};
use crate::lang::tr;
use crate::{engine, proc, store};
use serde_json::{json, Value};
use std::path::Path;
use std::time::Duration;

/// One check: ok (true, false, or null when it couldn't run because an earlier one failed), what it
/// checked, what it found, what to do, and the button's action (install, signin, python, git, help).
fn check(ok: Option<bool>, title: String, found: String, fix: Option<String>, action: Option<&str>) -> Value {
    json!({"ok": ok, "title": title, "found": found, "fix": fix, "action": action})
}

pub fn run_all() -> Vec<Value> {
    let who = Assistant::chosen();
    let name = who.name();
    let mut out = vec![];

    // 1. the assistant is on this computer
    proc::refresh();
    let bin = who.find(true);
    match &bin {
        Some(b) => out.push(check(Some(true), tr(&format!("{name} is installed"), &format!("{name} är installerat"), &format!("{name} is geïnstalleerd")), b.display().to_string(), None, None)),
        None => {
            let fix = if who.local() {
                tr("Press Set up Ollama: it installs Ollama and a model that fits this computer.", "Tryck på Installera Ollama: det installerar Ollama och en modell som passar den här datorn.", "Kies Ollama instellen: het installeert Ollama en een model dat bij deze computer past.")
            } else if assistant::chat_app(who) {
                let app = if who == Assistant::Codex { "ChatGPT" } else { "Claude" };
                tr(
                    &format!("You have the {app} app, which is for chatting. Simeon needs {name}, a separate program on the same {} account. Press Install and sign in.", who.account()),
                    &format!("Du har {app}-appen, som är till för att chatta. Simeon behöver {name}, ett separat program på samma {}-konto. Tryck på Installera och logga in.", who.account()),
                    &format!("Je hebt de {app}-app, die is om te chatten. Simeon heeft {name} nodig, een apart programma op hetzelfde {}-account. Kies Installeren en inloggen.", who.account()),
                )
            } else {
                tr("Press Install and sign in: it takes about a minute.", "Tryck på Installera och logga in: det tar ungefär en minut.", "Kies Installeren en inloggen: het duurt ongeveer een minuut.")
            };
            out.push(check(Some(false), tr(&format!("{name} is installed"), &format!("{name} är installerat"), &format!("{name} is geïnstalleerd")),
                tr("Not found on this computer.", "Hittades inte på den här datorn.", "Niet gevonden op deze computer."), Some(fix), Some("install")));
        }
    }

    // 2. it starts
    let version = bin.as_deref().and_then(assistant::version);
    out.push(match (&bin, &version) {
        (None, _) => check(None, tr(&format!("{name} starts"), &format!("{name} startar"), &format!("{name} start")), String::new(), None, None),
        (Some(_), Some(v)) => check(Some(true), tr(&format!("{name} starts"), &format!("{name} startar"), &format!("{name} start")), tr(&format!("Version {v}"), &format!("Version {v}"), &format!("Versie {v}")), None, None),
        (Some(_), None) => check(Some(false), tr(&format!("{name} starts"), &format!("{name} startar"), &format!("{name} start")),
            tr("It's there, but didn't answer when asked its version.", "Det finns, men svarade inte när det fick frågan om sin version.", "Het staat er, maar antwoordde niet toen om de versie werd gevraagd."),
            Some(tr("Install it again with Install and sign in: that puts a fresh copy in.", "Installera det igen med Installera och logga in: då kommer en ny kopia på plats.", "Installeer het opnieuw met Installeren en inloggen: dan komt er een verse kopie.")), Some("install")),
    });

    // 2b. it knows every switch a build gives it: a daily update that renamed one would make every build fail, or
    // quietly do less (review X3-5). Its own help, read: no model is asked.
    if let (Some(b), Some(_)) = (&bin, &version) {
        if let Some(help) = proc::capture(b, who.help_arguments(), Duration::from_secs(20)) {
            let root = store::simeon_root().unwrap_or_default();
            let args = who.build_arguments(&root, "/x", &[], "m", if who == Assistant::Claude { "high" } else { "" });
            let missing = assistant::missing_flags(&args, &format!("{}\n{}", help.out, help.err));
            let t = tr(&format!("{name} knows what a build asks of it"), &format!("{name} känner till det ett bygge ber om"), &format!("{name} kent wat een plan maken ervan vraagt"));
            out.push(if missing.is_empty() {
                check(Some(true), t, tr("Yes.", "Ja.", "Ja."), None, None)
            } else {
                check(Some(false), t,
                    tr("This version doesn't know: ", "Den här versionen känner inte till: ", "Deze versie kent niet: ") + &missing.join(", "),
                    Some(tr(&format!("An update of {name} changed what it takes. Press Help and send Sam what it says here: Simeon needs an update for it."),
                            &format!("En uppdatering av {name} ändrade vad det tar emot. Tryck på Hjälp och skicka Sam det som står här: Simeon behöver en uppdatering för det."),
                            &format!("Een update van {name} heeft veranderd wat het aanneemt. Kies Help en stuur Sam wat hier staat: Simeon heeft er een update voor nodig."))),
                    Some("help"))
            });
        }
    }

    // 3. Git for Windows, which Claude Code needs for its shell
    if cfg!(windows) && who == Assistant::Claude {
        let git = proc::which("git").is_some() || Path::new(r"C:\Program Files\Git\bin\bash.exe").is_file();
        out.push(check(Some(git), tr("Git for Windows is installed", "Git för Windows är installerat", "Git voor Windows is geïnstalleerd"),
            if git { tr("Claude Code can use its shell.", "Claude Code kan använda dess skal.", "Claude Code kan de shell ervan gebruiken.") } else { tr("Not found: Claude Code needs it.", "Hittades inte: Claude Code behöver det.", "Niet gevonden: Claude Code heeft het nodig.") },
            (!git).then(|| tr("Press Install Git (the options it suggests are fine), then Check everything again.", "Tryck på Installera Git (alternativen det föreslår går bra), och sedan Kontrollera allt igen.", "Kies Git installeren (de voorgestelde opties zijn goed), en dan opnieuw Alles controleren.")),
            (!git).then_some("git")));
    }

    // 4. signed in (Ollama: running, with a model that fits)
    let signed = bin.as_deref().and_then(|b| who.signed_in(b));
    let t4 = if who.local() { tr("Ollama is running, with a model", "Ollama körs, med en modell", "Ollama draait, met een model") } else { tr(&format!("Signed in to {}", who.account()), &format!("Inloggad på {}", who.account()), &format!("Ingelogd bij {}", who.account())) };
    out.push(match (&bin, signed) {
        (None, _) => check(None, t4, String::new(), None, None),
        (Some(_), Some(false)) => check(Some(false), t4, tr("Not yet.", "Inte än.", "Nog niet."),
            Some(if who.local() { tr("Open the Ollama app, or press Set up Ollama to get a model that fits.", "Öppna Ollama-appen, eller tryck på Installera Ollama för att hämta en modell som passar.", "Open de Ollama-app, of kies Ollama instellen voor een model dat past.") }
                 else { tr("Press Sign in: your browser opens, and you sign in with the account you pay for.", "Tryck på Logga in: webbläsaren öppnas och du loggar in med kontot du betalar för.", "Kies Inloggen: je browser opent en je logt in met het account waarvoor je betaalt.") }),
            Some(if who.local() { "install" } else { "signin" })),
        (Some(_), _) => check(Some(true), t4, tr("Yes.", "Ja.", "Ja."), None, None),
    });

    // 5. the internet reaches the company (Ollama needs none)
    if !who.local() {
        let host = if who == Assistant::Claude { "https://api.anthropic.com" } else { "https://chatgpt.com" };
        let reached = reaches(host);
        out.push(check(Some(reached), tr("This computer reaches the internet", "Datorn når internet", "Deze computer bereikt het internet"),
            if reached { host.trim_start_matches("https://").to_string() } else { tr(&format!("Couldn't reach {}.", host.trim_start_matches("https://")), &format!("Kunde inte nå {}.", host.trim_start_matches("https://")), &format!("Kon {} niet bereiken.", host.trim_start_matches("https://"))) },
            (!reached).then(|| tr("Check your Wi-Fi. On a school network that blocks it, try your phone's hotspot.", "Kolla ditt wifi. På ett skolnätverk som blockerar det, prova mobilens surfzon.", "Controleer je wifi. Op een schoolnetwerk dat het blokkeert, probeer de hotspot van je telefoon.")),
            None));
    }

    // 6. a real question, answered: the whole chain works, and usage hasn't run out
    let t6 = tr(&format!("{name} answers a question"), &format!("{name} svarar på en fråga"), &format!("{name} beantwoordt een vraag"));
    out.push(match (&bin, signed) {
        (Some(b), s) if s != Some(false) => match crate::server::run(b, who, "This is a connection test. Reply with just: OK", &[], Duration::from_secs(120)) {
            Ok(_) => check(Some(true), t6, tr("It answered: everything works.", "Det svarade: allt fungerar.", "Het antwoordde: alles werkt."), None, None),
            Err(e) => {
                let (fix, action) = if assistant::usage_ran_out(&e) {
                    (tr(&format!("Your {} usage has run out for now. It comes back by itself: try again later.", who.account()), &format!("Din {}-användning är slut för tillfället. Den kommer tillbaka av sig själv: försök igen senare.", who.account()), &format!("Je {}-gebruik is voorlopig op. Het komt vanzelf terug: probeer het later opnieuw.", who.account())), None)
                } else if assistant::signed_out(&e) {
                    (tr("Press Sign in, then Check everything again.", "Tryck på Logga in, och sedan Kontrollera allt igen.", "Kies Inloggen, en dan opnieuw Alles controleren."), Some("signin"))
                } else if let Some(f) = assistant::fix_for(&e, who) {
                    (f, None)
                } else {
                    (tr("Try again in a minute. If it still fails, press Help and send Sam what it says here.", "Försök igen om en minut. Om det fortfarande misslyckas, tryck på Hjälp och skicka Sam det som står här.", "Probeer het over een minuut opnieuw. Mislukt het nog steeds, kies Help en stuur Sam wat hier staat."), Some("help"))
                };
                check(Some(false), t6, crate::prompts::pre(&e, 300), Some(fix), action)
            }
        },
        _ => check(None, t6, String::new(), None, None),
    });

    // 7. Simeon's own Python, which reads the course's files
    if let Some(root) = store::simeon_root() {
        let py = engine::python(&root);
        let works = py.as_deref().and_then(|p| proc::capture(p, &["-c", "import sys; print(sys.version_info[0])"], Duration::from_secs(20))).map_or(false, |r| r.out.trim() == "3");
        out.push(check(Some(works), tr("Simeon's Python works", "Simeons Python fungerar", "De Python van Simeon werkt"),
            if works { py.map(|p| p.display().to_string()).unwrap_or_default() } else { tr("It isn't set up, or didn't start.", "Den är inte installerad, eller startade inte.", "Hij is niet ingesteld, of startte niet.") },
            (!works).then(|| tr("Press Set up Python: it takes a few minutes.", "Tryck på Installera Python: det tar några minuter.", "Kies Python instellen: dit duurt een paar minuten.")),
            (!works).then_some("python")));
    }

    // 8. room on the disk
    if let Some(gb) = free_gb() {
        let roomy = gb >= 2.0;
        out.push(check(Some(roomy), tr("Room on the disk", "Utrymme på disken", "Ruimte op de schijf"),
            tr(&format!("{gb:.0} GB free"), &format!("{gb:.0} GB ledigt"), &format!("{gb:.0} GB vrij")),
            (!roomy).then(|| tr("A build needs a few GB. Empty the Bin and delete big downloads you don't need.", "Ett bygge behöver några GB. Töm papperskorgen och radera stora nedladdningar du inte behöver.", "Een plan maken heeft een paar GB nodig. Leeg de prullenbak en verwijder grote downloads die je niet nodig hebt.")),
            None));
    }
    out
}

fn reaches(url: &str) -> bool {
    let Ok(tls) = native_tls::TlsConnector::new() else { return false };
    let agent = ureq::AgentBuilder::new().tls_connector(std::sync::Arc::new(tls)).timeout(Duration::from_secs(10)).build();
    match agent.get(url).call() {
        Ok(_) => true,
        Err(ureq::Error::Status(_, _)) => true, // it answered, with whatever status: the way there works
        Err(_) => false,
    }
}

/// GB free where Simeon's folder is.
fn free_gb() -> Option<f64> {
    let root = store::simeon_root().unwrap_or_else(store::home);
    let bytes: f64 = if cfg!(windows) {
        let drive = root.display().to_string().chars().next()?;
        let r = proc::capture(Path::new("powershell"), &["-NoProfile", "-Command", &format!("(Get-PSDrive -Name {drive}).Free")], Duration::from_secs(20))?;
        r.out.trim().parse().ok()?
    } else {
        let r = proc::capture(Path::new("/bin/df"), &["-k", &root.display().to_string()], Duration::from_secs(5))?;
        let kb: f64 = r.out.lines().nth(1)?.split_whitespace().nth(3)?.parse().ok()?;
        kb * 1024.0
    };
    Some(bytes / 1e9)
}

#[cfg(test)]
mod tests {
    /// Every check on this computer, printed: `cargo test checks_here -- --ignored --nocapture` (asks a real question).
    #[test]
    #[ignore]
    fn checks_here() {
        for c in super::run_all() {
            println!("{}", c);
        }
    }
}
