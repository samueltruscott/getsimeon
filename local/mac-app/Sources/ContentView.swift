import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @AppStorage("pythonPath") private var pythonPath = Defaults.pythonPath
    @AppStorage("workingDir") private var workingDir = Defaults.projectRoot
    @AppStorage("outputDir") private var outputDir = Defaults.outputDir
    @AppStorage("model") private var model = Defaults.defaultModel
    @AppStorage("sourceDir") private var sourceDir = ""
    @ObservedObject private var system = SystemAppearance.shared   // the Mac's own light or dark, for Auto
    @AppStorage("appearance") private var appearance = "auto"  // auto | light | dark | midnight
    // the rest of how Simeon looks and sounds, shared with the study page (Prefs, Today.swift)
    @AppStorage("accent") private var accent = "orange"
    @AppStorage(Look.key) private var look = "glass"           // glass | grey | solid | matte (Glass.swift); glass only on macOS 26 and later
    @AppStorage("font") private var fontChoice = "simeon"
    @AppStorage("textSize") private var textSize = "m"
    @AppStorage("voice") private var voice = "kind"
    @AppStorage("descriptions") private var descriptions = "short"
    @AppStorage(Season.snowKey) private var snowOn = true            // snow at Christmas (Snow.swift)
    @AppStorage("visionMode") private var visionMode = false   // false = text-only, true = vision
    @AppStorage("visionModel") private var visionModel = "moondream"
    @AppStorage("engine") private var engine = "claude"            // claude | local
    @AppStorage("assistant") private var assistantRaw = "claude"   // claude | codex
    @AppStorage("claudePath") private var claudePath = ""          // empty = find it
    @AppStorage("codexPath") private var codexPath = ""            // empty = find it
    @AppStorage("claudeModel") private var claudeModel = ""        // empty = Claude Code's default
    @AppStorage("claudeDefaultModel") private var claudeDefaultModel = ""   // what that default ran, last time
    @AppStorage("simeonRoot") private var simeonRoot = Defaults.simeonRoot
    @AppStorage("canvasHost") private var canvasHost = "sse.instructure.com"
    @AppStorage("extraChecks") private var extraChecks = false     // Advanced: a second solver and an examiner, more usage
    @AppStorage("lectureByLecture") private var lectureByLecture = false   // Advanced, new: a card per file, a concept map, then the plan
    @State private var trainingTick = 0                                 // Settings' training line, after the note is answered
    @AppStorage("keepLibrary") private var keepLibrary = false         // Make a course library: kept in the plan's folder for Ask Simeon's Reference the course
    @State private var libraryOnly = false                              // an update that only makes the course library
    @AppStorage("claudeEffort") private var claudeEffort = ""       // empty = Claude Code's default
    @AppStorage("claudeAdvanced") private var advanced = false      // easy by default; turns itself off after each build
    @AppStorage("buildQuick") private var quick = true             // Quick: the course, a focus box and Build my plan
    @AppStorage("askEnabled") private var askEnabled = true         // on: it only acts when asked
    @AppStorage("homeChatOn") private var homeChatOn = false        // Simeon home screen: the chat line, off for a cleaner one
    @AppStorage("homeTodayOn") private var homeTodayOn = true       // Simeon home screen: today's plans (TodayCard)
    @AppStorage("homeSeasonOn") private var homeSeasonOn = true     // Simeon home screen: This exam season (or its setup card)
    @AppStorage("homeStreakOn") private var homeStreakOn = true     // Simeon home screen: the streak on your picture
    @AppStorage("homeButtonsOn") private var homeButtonsOn = true   // Simeon home screen: New plan, My plans and Do more
    @AppStorage("remindOffered") private var remindOffered = false        // asked once, after a first plan
    @ObservedObject private var reminders = Reminders.shared
    @ObservedObject private var updates = Updates.shared
    @State private var showUpdate = false
    @State private var showChangelog = false            // every update so far (Changelog.swift)
    @State private var whatsNew: Updates.Release?       // just updated: what's in the new version
    @State private var awaySince: Date?                 // when the window was last left: updating waits for that
    private let backupsEnabled = true    // progress, kept on this Mac: always, since November 2026
    // Studying (Settings → Studying): the study page's, and the same both ways (Prefs), as strings
    @AppStorage("focusMin") private var focusMin = "25"
    @AppStorage("breakMin") private var breakMin = "5"
    @AppStorage("pageSimeon") private var pageSimeon = "on"
    @AppStorage("pageSimeonWait") private var pageSimeonWait = "120"
    @AppStorage("motivation") private var motivation = "on"
    @AppStorage("tips") private var tips = "on"
    /// English, Swedish, or the Mac's own (Lang). Read here so a change redraws the window.
    @AppStorage(Lang.key) private var language = "auto"

    /// The app opens on the welcome screen every time, and the builder is behind it.
    private enum Screen { case welcome, build, cards, summary, update }
    @State private var screen: Screen = .welcome

    @StateObject private var runner = EngineRunner()
    @StateObject private var status = OllamaStatus()
    @StateObject private var claude = BuildRunner()
    /// Flashcards run on their own runner, so a deck and a plan never share a progress bar.
    @StateObject private var deck = BuildRunner(job: "cards")
    /// …and a summary of the whole course on its own too.
    @StateObject private var digest = BuildRunner(job: "summary")
    /// …and updating a plan on its own again, for the same reason.
    @StateObject private var updater = BuildRunner(job: "plan_update")
    @StateObject private var ask = AskServer()
    /// What Simeon is doing in the background, with the bar and the card (BackgroundWork.swift)
    @StateObject private var work = BackgroundWork()
    /// A course on its way from Canvas, after its sheet has closed (CanvasExport.swift)
    @StateObject private var canvasJob = CanvasJob()
    /// Which assistant is doing the work, and where its own path setting lives. Everyone
    /// brings their own subscription; the app only cares that something answers.
    private var who: Assistant { Assistant.from(assistantRaw) }
    private var whoPath: String { who == .claude ? claudePath : codexPath }

    @State private var claudeBin: String?
    @State private var claudeSignedIn = false
    @State private var claudeVersion: String?      // the version of the copy found: the newest there is
    /// The models that copy can use, read from it (Assistant.availableModels)
    @State private var modelChoices: [(String, String, String)] = []
    @State private var checkingClaude = false
    /// Ollama only: the model a plan would be built on, or this Mac, is small for plans (Assistant.ollamaSmallWarning).
    @State private var ollamaWarning: String?
    @State private var knowsExamDate = false
    // Advanced: the slides carry their meaning in pictures, so look at all of them.
    // Per build, like the exam date; the light look happens either way.
    @State private var imageHeavy = false
    // Optional: the student's own notes — a Google Doc downloaded as Word or Markdown. With a
    // file here the build runs /build-subject-with-notes instead of /build-subject.
    @State private var notesFile = ""
    // The student's own folders of material: papers the lecturer only named, or shared
    // somewhere other than Canvas. Read as part of the course, every one.
    @State private var ownFiles: [String] = []
    // What the course names that its export didn't have, as the run just written wrote it
    @State private var runStarted = Date.distantFuture
    // the whole report, kept with the plan (Reports.swift), and whether it's shown in full
    @State private var savedReport: URL?
    @State private var reportFull = false
    @State private var missingAfter: MissingFound?
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var examText = ""                 // as typed: "14 Jan"
    @State private var showSeason = false            // This exam season, set up here (SeasonSheet)
    @State private var seasonTick = 0                // SeasonShare changed: the rows are worked out again
    @State private var seasonExam = ""               // simeon://build?name=: the exam written down in This exam season, shown on Build
    @State private var showCalendar = false
    @State private var notes = ""
    // Your aim (BuildGoal, BuildFlow.swift): pass, good or top ("" for none), their words; an update's, filled from the plan's
    @State private var aim = ""
    @State private var aimSay = ""
    @State private var updateAim = ""
    @State private var updateAimSay = ""
    @State private var updateAimFor = ""          // the plan the update's aim was filled from
    @State private var updateAimAsked = (plan: "", aim: "")   // simeon://update?aim=: a new aim on the page, saved there, still to go into the plan
    @State private var updateAimOpen = false      // the update's full aim card: open when the plan has an aim, or on Choose
    @State private var budget: [String: Any]? = Goals.budget()   // your time and each plan's share, as the page last sent it
    @State private var buildGoal: BuildGoal?      // what the running build was given: kept beside the plan once it's built
    @State private var showClaude = false
    @State private var showSettings = false
    @State private var settingsTab = "general"
    @State private var advancedShown = false      // Settings → Advanced: a copy of your own, or ⌥-click on a tab
    @State private var settingsHit: String?       // Settings' search: the row it landed on, lit for a moment
    @State private var advancedOffered = false    // the build's Advanced: hidden until ⌥-click on the mode switch, for the session
    @State private var backHover = false
    @State private var showOllama = false
    @State private var showLog = false
    /// While a plan is built or updated: the steps folded into one card (WhileYouWait.swift), opened
    /// by its chevron, and whether a run of the game under it is on.
    @State private var gameLingers = false        // a run just ended with the job done: the words stay a moment, then the game goes
    @State private var logOffered = false         // ⌥-click on a job's card: its Activity, for the session
    @State private var gamePlaying = false
    /// Plans made before, each with its last report (Reports.kept), on the build screen; and which one is open.
    @State private var kept: [Reports.Kept] = []
    @State private var keptOpen = false
    @State private var keptShown: String?
    @State private var showInfo = false
    @State private var showNotesInfo = false
    @State private var showOutput = false
    @State private var showCommand = false
    // Building a plan, one card at a time (BuildFlow.swift): which is open, how far they've got
    @State private var flow = ShotHook.screen == "building" ? BuildFlow(open: .overview, reached: .overview)
        : ShotHook.screen == "build-model" ? BuildFlow(open: .model, reached: .model)
        : ShotHook.screen == "build-aim" ? BuildFlow(open: .aim, reached: .aim) : BuildFlow()   // a build under way, for its picture: pressed from the Overview
    @State private var updateFlow = Flow<UpdateStep>(start: .plan)
    @State private var updateChanging = false     // Change: the plan's settings, step by step; Update is one press
    @State private var updateOnArrival = ""       // the plan whose one-press Update starts when its Canvas export arrives
    @State private var updateNoteFor = ""         // the plan whose optional words and files are open on Update
    @State private var cardsFlow = Flow<CardsStep>(start: .plan)
    @State private var builtPlan: String?            // the plan the last build wrote, for Open my study plan
    @State private var pending: BuildCheckpoint? = BuildCheckpoint.load()   // a plan half-built, to continue
    @State private var pendingUpdate: UpdateCheckpoint? = UpdateCheckpoint.load()   // an update half-done, to continue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var flowFocus: BuildStep?
    // The walk through Simeon (Onboarding.swift): once, on a fresh install
    @AppStorage("onboarded") private var onboarded = false
    @State private var showOnboarding = false
    /// The walk-through's Log in to Canvas: the plan starts building as soon as that course arrives.
    @State private var buildOnArrival = false
    // "What do you want to do today?" on the home screen (HomeChat.swift)
    @State private var homeTurns: [HomeChat.Turn] = []
    // Today on the home screen: where each plan is (Today.swift), and who Simeon is greeting
    @State private var today: TodaySummary? = TodayStore.load()
    @State private var plansPageAt: Date?          // the study page's date when the plans were last read (summaryCheck)
    @State private var countsAsking = Counts.shouldAsk         // asked once: anonymous counts (Counts.swift)
    @State private var countsOn = Counts.choice == true
    @State private var now = Date()
    /// The clock behind `now` and the quiet update, made once: a timer made in `body` is made again with every redraw,
    /// so while the window keeps changing (a build's card) it never fires, and Simeon said Good morning all afternoon.
    private let minute = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var showProfile = false
    @State private var profilePhoto: NSImage? = Profile.photo()
    @AppStorage(Profile.nameKey) private var profileName = ""
    @State private var homeText = ""
    /// Build a study plan, from the home chat: the builder's first button glows to say start here
    @State private var highlightBuild = false

    // Make flashcards
    @AppStorage("cardsPlan") private var cardsPlan = ""             // the plan they are for
    @AppStorage("cardsFrom") private var cardsFrom = "plan"         // plan | export
    @State private var plans: [PlanInfo] = []
    @State private var inClaude = false                                // simeon-mcp in Claude Code or Codex
    @State private var plansError: String?
    @State private var loadingPlans = false
    @State private var cardTopics: [TopicPick] = []
    @State private var topicsFor = ""                                // what cardTopics describe
    @State private var cardNotes = ""
    @State private var topicsOut = ""                                // where the first pass writes
    @State private var deckJob: DeckJob = .none
    private enum DeckJob { case none, topics, cards }

    // Make a summary: the plan and what it's from are the flashcards' (cardsPlan, cardsFrom), the focus its own
    @State private var summaryFocus = ""
    @State private var summaryFlow = Flow<SummaryStep>(start: .plan)

    // Update a plan
    @AppStorage("updatePlan") private var updatePlan = ""          // the plan being brought up to date
    @State private var updateSource = ""                            // the newer export
    @State private var updateNotes = ""
    @State private var histories: [String: PlanHistory] = [:]
    @State private var confirmRestore: PlanVersion?
    @State private var restoring = false
    @State private var restoreNote: String?
    @State private var showVersions = false

    /// Chrome, if it is installed. Simeon runs there by choice for now: the extension
    /// that exports a course from Canvas is a Chrome extension.
    private static let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
    private var hasChrome: Bool { Self.chrome != nil }
    /// Simeon's page, when the Simeon folder really holds one.
    private var simeonPage: URL? {
        let page = PageKey.studyPage(simeonRoot: simeonRoot)
        return FileManager.default.isReadableFile(atPath: page.path) ? page : nil
    }

    /// The assistant pipeline, as opposed to the local Ollama one. Which assistant it
    /// is — Claude Code or Codex — is `who`, and a different question entirely.
    private var usesAssistant: Bool { engine == "claude" }
    private var busy: Bool { runner.isRunning || claude.isRunning || deck.isRunning || digest.isRunning || updater.isRunning || restoring || canvasJob.exporting }
    private var canBuild: Bool { !sourceDir.isEmpty && !busy }
    private var canBuildSubject: Bool { canBuild && claudeBin != nil && claudeSignedIn }
    private var claudeReady: Bool { claudeBin != nil && claudeSignedIn }
    // the progress, error and log below show whichever job this screen is about
    private var onCards: Bool { screen == .cards }
    private var onSummary: Bool { screen == .summary }
    private var onUpdate: Bool { screen == .update }
    private var activeStage: String { onUpdate ? updater.stageLabel : onSummary ? digest.stageLabel : onCards ? deck.stageLabel : usesAssistant ? claude.stageLabel : runner.stageLabel }
    private var activeError: String? { onUpdate ? updater.errorMessage : onSummary ? digest.errorMessage : onCards ? deck.errorMessage : usesAssistant ? claude.errorMessage : runner.errorMessage }
    private var activeLog: [LogLine] { onUpdate ? updater.logLines : onSummary ? digest.logLines : onCards ? deck.logLines : usesAssistant ? claude.logLines : runner.logLines }
    /// "Simeon - BE706 Statistics I.zip" → "BE706 Statistics I"
    private var courseName: String? {
        guard !sourceDir.isEmpty else { return nil }
        var name = URL(fileURLWithPath: sourceDir).lastPathComponent
        if name.lowercased().hasSuffix(".zip") { name = String(name.dropLast(4)) }
        for prefix in ["Simeon - ", "SuperCanvas - "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        return name
    }

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop()
                .sheet(isPresented: $showSettings) { settingsSheet }   // from any screen, and ⌘,
                .background(EdgeTabWindowHook())   // closing the window with miniSimeon on tucks it away
            if showOnboarding {
                OnboardingView(assistantRaw: $assistantRaw, checking: checkingClaude, bin: claudeBin,
                               signedIn: claudeSignedIn, canvas: canvasJob, recheck: { findClaude() }) { build in
                    onboarded = true
                    Counts.once("onboarded")
                    withAnimation(.easeOut(duration: 0.2)) {
                        showOnboarding = false
                        // Build my plan: the course chosen there on its way, and the plan built as soon as it's in
                        if build { screen = .build; highlightBuild = false; notes = ""; buildOnArrival = true
                                   if let ex = canvasJob.exporter { Task { await ex.export() } } }
                        else { canvasJob.drop() }
                    }
                }
                .transition(.opacity)
            } else {
            switch screen {
            case .welcome: welcome
            case .build:   builder
            case .cards:   cardsScreen
            case .summary: summaryScreen
            case .update:  updateScreen
            }
            }
            // a course on its way from Canvas: its web view carries on here, out of sight
            if let ex = canvasJob.exporter, canvasJob.exporting || canvasJob.inline, !canvasJob.showSheet {
                CanvasWebView(webView: ex.webView, focus: false)
                    .frame(width: 2, height: 2).opacity(0.01)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        // Simeon at work, or just finished: a bar along the bottom, on every screen
        .overlay(alignment: .bottom) {
            if !showOnboarding && (work.running || work.finished != nil) && !waitCardShown {
                WorkBar(work: work, detail: workDetail, here: barScreen == screen,
                        onCancel: { stopWork() }, onPause: { pauseWork() }, onShow: { goToWork() })
                    .padding(.horizontal, 20).padding(.bottom, 20)
            }
        }
        .animation(.easeOut(duration: 0.2), value: work.running)
        .sheet(isPresented: $canvasJob.showSheet, onDismiss: { canvasJob.sheetClosed(); if !canvasJob.exporting && !canvasJob.inline { buildOnArrival = false } }) {
            if let ex = canvasJob.exporter {
                CanvasSheet(ex: ex, course: canvasJob.course) { canvasJob.sheetClosed() }
            }
        }
        .frame(minWidth: 580, idealWidth: 620, minHeight: 620, idealHeight: 720)
        .tint(Look.glass ? Theme.accent : nil)      // switches and progress in Simeon's accent, not the Mac's blue
        .preferredColorScheme(preferredScheme)
        .environment(\.locale, Lang.locale)
        .id(language + (appearance == "midnight" ? "·midnight" : "") + accent + fontChoice + textSize + voice + look)   // everything redrawn in the new language, into Midnight and out, or in a new accent, font or size
        .onAppear { if engine == "local" { engine = "claude" }   // the old notebook pipeline's switch is gone: nobody stays on it
            if !advancedOffered { heavyOff() }   // Advanced is for the session it was ⌥-clicked in: left on at quitting, it doesn't come back by itself
            BundledPython.prepare(local: workingDir); if simeonRoot + "/local" != workingDir { BundledPython.prepare(local: simeonRoot + "/local") }; refresh(); findClaude(); syncServer(); pageKeyCheck(); inClaudeRefresh()
                    canvasJob.onDone = { target, path, exam in
                        if target == .build {
                            sourceDir = path
                            // the exam on the course's Canvas calendar, unless a date was already given
                            if !knowsExamDate, let d = CanvasCourse.day(exam), d > Date() { examDate = d; knowsExamDate = true; examText = Self.longDate(d) }
                            if flow.open == .course { withAnimation(flowAnimation) { flow.next(quick: quickMode, advanced: advanced) } }
                            // straight from the walk-through: no Build my plan to press (the AI terms are still asked first)
                            if buildOnArrival { buildOnArrival = false
                                if canBuildSubject && !busy { AITerms.ensure(who) { buildSubject() } } }
                        } else {
                            updateSource = path
                            if updateFlow.open == .latest { withAnimation(flowAnimation) { updateFlow.next(in: UpdateStep.steps(advanced: advanced)) } }
                            // Update's one press: the export was what it waited for (the AI terms are still asked first)
                            if !updateOnArrival.isEmpty { let p = updateOnArrival; updateOnArrival = ""
                                if p == updatePlan && canUpdate { AITerms.ensure(who) { updatePlanNow() } } }
                        }
                    }
                    canvasJob.onRunning = { running, ok in if running { work.begin(.export) } else { work.end(ok: ok); if !ok { buildOnArrival = false; updateOnArrival = "" } } }
                    updates.checkIfDue(simeonRoot: Updates.home)
                    updates.whatsNewAfterUpdate(simeonRoot: Updates.home) { r in if Updates.ask { whatsNew = r } }
                    // a fresh install sees the walk through; a copy with plans already doesn't
                    if !onboarded { if Self.hasPlans(simeonRoot) { onboarded = true } else { showOnboarding = true } }
                    if Self.hasPlans(simeonRoot) { loadPlans() }
                    shotOpen() }
        .sheet(isPresented: $showUpdate) { updateSheet }
        .sheet(isPresented: $showSeason) { seasonSheet }
        .onReceive(NotificationCenter.default.publisher(for: SeasonShare.changed)) { _ in seasonTick += 1 }
        .sheet(isPresented: $showChangelog) { ChangelogSheet(simeonRoot: Updates.home, current: updates.current) { showChangelog = false } }
        .sheet(isPresented: Binding(get: { whatsNew != nil }, set: { if !$0 { whatsNew = nil } })) { whatsNewSheet }
        // Updating by himself, without interrupting: on quitting (no reopening), or after 10 minutes (Updates.quietAfter)
        // in the background with nothing running (reopening behind the other windows).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if updates.available != nil && !busy && !updates.installing { updates.installQuietly(simeonRoot: Updates.home, reopen: .none) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in awaySince = Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in awaySince = nil; summaryCheck() }
        // signed in from Terminal (SignInWatch): Simeon's come to the front, and looks again
        .onReceive(NotificationCenter.default.publisher(for: .simeonSignedIn)) { _ in findClaude() }
        // the home screen's summary from a tab older than the page on disk: worked out again from the backup (PageSummary)
        .onReceive(NotificationCenter.default.publisher(for: PageSummary.wanted)) { _ in summaryCheck(force: true) }
        // hours moved on the home screen (TimeShare.set, once the sliders have settled): the page out of sight takes them, so the summary and
        // the Simeon calendar follow with no tab open (PageSummary: __simeonTimeShare)
        .onReceive(NotificationCenter.default.publisher(for: TimeShare.movedHere)) { _ in summaryCheck(force: true) }
        .onReceive(minute) { _ in
            summaryCheck()          // a plan built from elsewhere (a terminal, say), or a new day, without coming back to the app
            guard let away = awaySince, Date().timeIntervalSince(away) > Updates.quietAfter, !NSApp.isActive,
                  updates.available != nil, !busy, !updates.installing, updates.installError == nil else { return }
            updates.installQuietly(simeonRoot: Updates.home, reopen: .quiet)
        }
        // the menu bar: the same doors as the window's own
        .onReceive(NotificationCenter.default.publisher(for: MenuAction.note)) { n in
            switch MenuAction(rawValue: n.object as? String ?? "") {
            case .settings, .miniSimeon, .connection:
                NSApp.activate(ignoringOtherApps: true)
                EdgeTab.showMain()       // tucked away by miniSimeon (EdgeTab.swift), too
                if MenuAction(rawValue: n.object as? String ?? "") == .miniSimeon { settingsTab = SettingsTab.desktop.rawValue }
                if MenuAction(rawValue: n.object as? String ?? "") == .connection { settingsTab = "connection" }   // the page's Fix
                showSettings = false
                DispatchQueue.main.async { showSettings = true }
            case .checkUpdates: updates.check(simeonRoot: Updates.home); showUpdate = true
            case .changelog: showSettings = false; showChangelog = true
            case .build: screen = .build
            case .update: openUpdate()
            case .cards: openCards()
            case .summary: openSummary()
            case .openSimeon: openSimeon()
            case .gettingStarted: if !busy { showOnboarding = true }
            case nil: break
            }
        }
        // a plan deleted from its page: gone from the lists here too
        .onReceive(NotificationCenter.default.publisher(for: Imports.deleted)) { _ in loadPlans() }
        .onReceive(NotificationCenter.default.publisher(for: Imports.restoring)) { n in
            guard let f = n.object as? String else { return }
            NSApp.activate(ignoringOtherApps: true)
            EdgeTab.showMain()       // tucked away by miniSimeon (EdgeTab.swift), too
            let names = (n.userInfo?["names"] as? [String]) ?? []
            // a window of its own, not a SwiftUI alert: one of those never shows while a sheet (Settings, What's new)
            // or another alert is up, and the plans then wait unanswered
            DispatchQueue.main.async {
                let a = NSAlert()
                a.messageText = tr("Put your plans back?", "Lägga tillbaka dina planer?", "Je plannen terugzetten?")
                a.informativeText = tr("Your recovery code kept these, and Simeon's page asked for them back:\n\n", "Din återställningskod sparade de här, och Simeons sida bad om dem tillbaka:\n\n", "Je herstelcode heeft deze bewaard, en de pagina van Simeon vroeg ze terug:\n\n")
                    + names.joined(separator: "\n")
                a.addButton(withTitle: tr("Put them back", "Lägg tillbaka dem", "Zet ze terug"))
                a.addButton(withTitle: tr("Not now", "Inte nu", "Niet nu"))
                if a.runModal() == .alertFirstButtonReturn { restorePlans(f) } else { Imports.done(with: f) }
            }
        }
        // Every job runs in the background: the card follows it from start to finish
        .onChange(of: runner.isRunning) { _, running in
            if running { work.begin(.vault) } else { work.end(ok: runner.errorMessage == nil) }
        }
        .onChange(of: screen) { _, now in
            if now == .build { kept = Reports.kept(simeonRoot: simeonRoot) }
            if now == .build && !claude.isRunning && claude.report != nil && work.finished?.kind != .build { flowRestart() }
            if now == .update && !updater.isRunning && updater.report != nil && work.finished?.kind != .update { updateRestart() }
            if now == .cards && !deck.isRunning && deckJob == .cards && deck.report != nil && work.finished?.kind != .cards { cardsRestart() }
            if now == .summary && !digest.isRunning && digest.report != nil && work.finished?.kind != .summary { summaryRestart() }
        }
        .onChange(of: gamePlaying) { _, on in
            guard !on else { return }
            gameLingers = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { gameLingers = false }
        }
        .modifier(StepKeeper(build: claude, update: updater, onBuild: keepBuildStep, onUpdate: keepUpdateStep))
        .onChange(of: claude.isRunning) { _, running in
            if running { work.begin(.build, heavier: !claude.stepped && advanced && imageHeavy,
                                    clock: claude.stepped ? (BuildRunner.stepsClock, 2 * 3600) : nil) }
            else {
                // finishing without an error isn't finishing a plan: with no plan written, what it
                // said is why it stopped, and the build can be continued
                if let r = claude.report, claude.tampered.isEmpty,
                   Reports.built(simeonRoot: simeonRoot, since: pending?.started ?? runStarted, before: pending?.before) == nil {
                    claude.report = nil
                    claude.errorMessage = tr("\(who.name) finished without building the plan. It said:", "\(who.name) blev klar utan att bygga planen. Det sa:", "\(who.name) was klaar zonder het plan te maken. Het zei:")
                        + "\n\n" + r
                }
                work.end(ok: claude.errorMessage == nil && claude.report != nil, paused: claude.paused,
                         title: claude.check.flatMap { $0.ok ? nil : PlanCheck.title($0.things) })
                let builtBefore = pending?.before
                if claude.report != nil {
                    // built and checked: nothing to continue; Simeon's check found things: kept, to Continue
                    pending = BuildCheckpoint.finished(pending, check: claude.check, simeonRoot: simeonRoot)
                } else if var p = pending {
                    if claude.lastStep > 0 { p.step = claude.lastStep; p.of = claude.lastStepOf; p.stepLabel = claude.lastStepLabel }
                    p.usage = claude.stoppedForUsage; p.resets = claude.resets; p.paused = claude.paused
                    p.save(); pending = p
                }
                if let r = claude.report {
                    missingAfter = Missing.written(simeonRoot: simeonRoot, since: runStarted)
                    let dir = Reports.built(simeonRoot: simeonRoot, since: runStarted, before: builtBefore)
                    savedReport = dir.flatMap { Reports.save(r, kind: "Build", in: $0) }
                    builtPlan = dir.map { Reports.planId(in: $0) }
                    // the aim, beside the plan, for the page to save into its progress (docs/features.md, "Your goal")
                    if let d = dir, let g = buildGoal, !g.aim.isEmpty { Goals.write(g, in: d) }
                    // Simeon's page made again here, outside the assistant's sandbox, which kept its own run from
                    // writing what lives in Application Support (the plans list Simeon in Claude reads)
                    let root = simeonRoot, py = pythonPath
                    DispatchQueue.global(qos: .utility).async { _ = Versions.rebuild(simeonRoot: root, python: py) }
                    loadPlans()
                    heavyOff()
                    kept = Reports.kept(simeonRoot: simeonRoot)
                }
                if claude.errorMessage != nil { findClaude() }       // signed out, or too old? look again
            }
        }
        .onChange(of: deck.isRunning) { _, running in
            if running { work.begin(deckJob == .topics ? .topics : .cards) }
            else { work.end(ok: deck.errorMessage == nil); deckFinished(); if deck.errorMessage != nil { findClaude() } }
        }
        .onChange(of: digest.isRunning) { _, running in
            if running { work.begin(.summary) }
            else { work.end(ok: digest.errorMessage == nil); if digest.errorMessage == nil { loadPlans() } else { findClaude() } }
        }
        .onChange(of: updater.isRunning) { _, running in
            if running { work.begin(.update) } else {
                // finishing without an error isn't updating the plan: with nothing changed and nothing compared,
                // what it said is why it stopped, and the update can be continued (as a build, above)
                if let r = updater.report, updater.errorMessage == nil, let c = pendingUpdate,
                   !Reports.updateGotAnywhere(simeonRoot: simeonRoot, plan: c.plan, since: c.started,
                                              workFolder: c.folder(simeonRoot: simeonRoot)) {
                    updater.report = nil
                    updater.errorMessage = tr("\(who.name) finished without updating the plan. It said:", "\(who.name) blev klar utan att uppdatera planen. Det sa:", "\(who.name) was klaar zonder het plan bij te werken. Het zei:")
                        + "\n\n" + r
                }
                work.end(ok: updater.errorMessage == nil && updater.report != nil, paused: updater.paused,
                         title: updater.check.flatMap { $0.ok ? nil : PlanCheck.title($0.things) })
                if updater.report != nil && updater.errorMessage == nil {
                    // updated and checked: nothing to continue; Simeon's check found things: kept, to Continue
                    pendingUpdate = UpdateCheckpoint.finished(pendingUpdate, check: updater.check, simeonRoot: simeonRoot)
                } else if var p = pendingUpdate {
                    if updater.lastStep > 0 { p.step = updater.lastStep; p.of = updater.lastStepOf; p.stepLabel = updater.lastStepLabel }
                    p.usage = updater.stoppedForUsage; p.resets = updater.resets; p.paused = updater.paused
                    p.save(); pendingUpdate = p
                }
                if updater.tampered.isEmpty { loadPlans(); loadHistories() }
                if let r = updater.report {
                    missingAfter = Missing.written(simeonRoot: simeonRoot, since: runStarted)
                    let dir = Reports.folder(simeonRoot: simeonRoot, id: updatePlan) ?? Reports.touched(simeonRoot: simeonRoot, since: runStarted)
                    savedReport = dir.flatMap { Reports.save(r, kind: "Update", in: $0) }
                    heavyOff()
                }
                if updater.errorMessage != nil { findClaude() }
            }
        }
        .onChange(of: claudePath) { _, _ in findClaude() }
        .modifier(cardChat)
        .onChange(of: codexPath) { _, _ in findClaude() }
        .onChange(of: assistantRaw) { _, _ in
            // One assistant's model name means nothing to the other, and a stale one
            // would be passed straight through to a build.
            claudeModel = ""; claudeEffort = ""
            findClaude()
            syncServer()
        }
        .onChange(of: askEnabled) { _, _ in syncServer() }
        .onChange(of: simeonRoot) { _, _ in ask.simeonRoot = simeonRoot }
        .onOpenURL { openLink($0) }
    }

    // MARK: - welcome

    /// The way in, the same shape as Simeon's own opening screen in the browser: Simeon
    /// over his name, and the ways on from here as cards.
    private var welcome: some View {
        ZStack(alignment: .top) {
            // Scrolls only when the window is shorter than the three cards need; otherwise
            // the minHeight lets the spacers centre it, as before.
            GeometryReader { g in
            ScrollView {
            VStack(spacing: 0) {
                if countsAsking { countsCard.padding(.top, 22) }
                if hasPlansNow { focusedHome } else { firstHome }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, minHeight: g.size.height)
            .padding(.horizontal, 26)
            }
            .scrollBounceBehavior(.basedOnSize)
            }

            // the bar: Settings and the student, top right, as in most apps
            HStack(spacing: 8) {
                Spacer()
                if Updates.ask && updates.nudge != nil { updatePill }     // only if asking is switched back on (Updates.ask)
                appSettingsButton
                profileButton
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
        }
        .onReceive(NotificationCenter.default.publisher(for: TodayStore.changed)) { _ in today = TodayStore.load() }
        .onReceive(NotificationCenter.default.publisher(for: Profile.changed)) { _ in profilePhoto = Profile.photo() }
        .onReceive(minute) { now = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            now = Date(); today = TodayStore.load()
        }
    }

    /// Screenshots only: the flashcards screen on its topics, once the plans are in.
    private func shotCards(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if !plans.isEmpty && !loadingPlans { cardsFlow = Flow(open: .topics, reached: .overview) }
            else if tries > 0 { shotCards(tries: tries - 1) }
        }
    }

    /// Screenshots only: a build started by itself once the assistant's been found (claudePath a stand-in
    /// that prints a few steps and waits), looked for every half second for a while.
    private func shotBuild(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if claudeBin != nil && claudeSignedIn && !sourceDir.isEmpty && !busy { buildSubject() }
            else if tries > 0 { shotBuild(tries: tries - 1) }
        }
    }

    /// Screenshots only (SIMEON_SHOT_SCREEN): open on that screen (build, build-model, build-aim, building, update, cards, welcome, welcome-canvas, season, changelog, settings-<tab>).
    private func shotOpen() {
        switch ShotHook.screen {
        case "build", "build-model", "build-aim": screen = .build
        // a build under way, for its picture: started by itself once the assistant's been found
        // (claudePath a stand-in that prints a few steps and waits)
        case "building":
            screen = .build
            shotBuild(tries: 40)
        case "update": screen = .update
        case "cards": screen = .cards
            // its topics ticked, for the picture, the steps after them already been through: opened once the
            // plans have been read, so the step loads its topics
            shotCards(tries: 60)
        case "changelog": DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showChangelog = true }
        case "welcome": showOnboarding = true          // the walk-through
        case "welcome-canvas":                         // …with Log in to Canvas pressed
            showOnboarding = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { canvasJob.open(host: canvasHost, course: nil, for: .build, inline: true) }
        case "season": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { showSeason = true }
        case let t? where t.hasPrefix("settings"):
            settingsTab = t.contains("-") ? String(t.split(separator: "-")[1]) : "general"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showSettings = true }
        default: break
        }
    }

    // MARK: - the home screen, two ways

    /// Before there are plans: a welcome, Getting started as a short list (the step to do next the one orange
    /// button), and the example plan for a look around first.
    @ViewBuilder private var firstHome: some View {
        let connected = claudeBin != nil && claudeSignedIn
        Spacer(minLength: 72)
        HStack(alignment: .center, spacing: 18) {
            SimeonBob(pixel: 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(profileName.isEmpty ? tr("Welcome to Simeon.", "Välkommen till Simeon.", "Welkom bij Simeon.")
                                         : tr("Welcome, \(profileName).", "Välkommen, \(profileName).", "Welkom, \(profileName)."))
                    .font(Theme.font(24, .medium)).foregroundStyle(Theme.text)
                Text(firstPlanOnItsWay ? tr("Your first plan is on its way.", "Din första plan är på väg.", "Je eerste plan is onderweg.")
                     : connected ? tr("One thing left before we start: your first course.", "En sak kvar innan vi börjar: din första kurs.",
                                    "Nog één ding voordat we beginnen: je eerste cursus.")
                               : tr("Two things left before we start.", "Två saker kvar innan vi börjar.", "Nog twee dingen voordat we beginnen."))
                    .font(Theme.font(14)).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 560)
        HStack {
            Text(tr("GETTING STARTED", "KOM IGÅNG", "AAN DE SLAG")).font(Theme.font(11.5, .medium)).tracking(0.5)
            Spacer()
            Text(tr("\(connected ? 2 : 1) of 3 done", "\(connected ? 2 : 1) av 3 klara", "\(connected ? 2 : 1) van 3 klaar")).font(Theme.font(12))
        }
        .foregroundStyle(Theme.secondary)
        .frame(maxWidth: 560).padding(.top, 34)
        VStack(spacing: 0) {
            StartStep(done: true, title: tr("Meet Simeon", "Träffa Simeon", "Maak kennis met Simeon")) { EmptyView() }
            Divider().overlay(Theme.cardStroke)
            StartStep(done: connected, title: tr("Connect \(who.name)", "Anslut \(who.name)", "Verbind \(who.name)"),
                      line: tr("So he can read your course", "Så att han kan läsa din kurs", "Zodat hij je cursus kan lezen")) {
                Button(checkingClaude ? tr("Checking…", "Kontrollerar…", "Controleren…") : tr("Connect", "Anslut", "Verbinden")) {
                    settingsTab = "connection"; showSettings = true
                }
                .buttonStyle(SoftButtonStyle()).disabled(checkingClaude)
            }
            Divider().overlay(Theme.cardStroke)
            // one way in: the student's own course (a plan is built from it, never handed on: docs/features.md, Why there's no sharing)
            if firstPlanOnItsWay {
                StartStep(done: false, next: true, title: tr("Your first plan is being built", "Din första plan byggs", "Je eerste plan wordt gemaakt"),
                          line: tr("I'll tell you when it's ready. Your exams can go in meanwhile.", "Jag säger till när den är klar. Dina tentor kan du lägga in under tiden.",
                                   "Ik laat het weten als het klaar is. Je tentamens kun je intussen invullen.")) {
                    Button(tr("Show", "Visa", "Tonen")) { screen = .build }.buttonStyle(SoftButtonStyle())
                }
            } else {
            StartStep(done: false, next: true, title: tr("Build your first plan", "Bygg din första plan", "Maak je eerste plan"),
                      line: tr("Pick a course and an exam date, then leave it running.", "Välj en kurs och ett tentadatum, och låt det sedan gå.",
                               "Kies een cursus en een tentamendatum, en laat het dan lopen.")) {
                Button { screen = .build } label: {
                    Label(tr("Build a plan", "Bygg en plan", "Maak een plan"), systemImage: "plus").font(Theme.font(14, .medium))
                }
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius.card, style: .continuous))
        .panel()
        .frame(maxWidth: 560).padding(.top, 10)
        if homeSeasonOn {
            SeasonSetupCard(first: firstPlanOnItsWay, enabled: true) { showSeason = true }
                .frame(maxWidth: 560).padding(.top, 12)
        }
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Not sure yet? Look around first.", "Osäker än? Titta runt först.", "Nog niet zeker? Kijk eerst rond."))
                    .font(Theme.font(14.5, .medium)).foregroundStyle(Theme.text)
                Text(tr("An example plan, a week in, with its exam a few weeks off.", "En exempelplan, en vecka in, med tentan om några veckor.",
                        "Een voorbeeldplan, een week op weg, met het tentamen over een paar weken."))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(tr("Try the example", "Prova exemplet", "Probeer het voorbeeld")) { Links.open(Links.demo) }
                .buttonStyle(SoftButtonStyle())
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius.card, style: .continuous)
            .strokeBorder(Theme.stroke2, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
        .frame(maxWidth: 560).padding(.top, 12)
        if canvasJob.failure != nil {
            workCards(on: .welcome).frame(maxWidth: 560).padding(.top, 22)
        }
        if homeChatOn { homeChat.frame(maxWidth: 560).padding(.top, 34) }
        noPageNote
        Spacer(minLength: 40)
    }

    /// With plans: Simeon says hello beside himself, today's strip (the plan to do first is the one
    /// orange thing), the chat line, the rest as one quiet row, and the footer as small links.
    @ViewBuilder private var focusedHome: some View {
        Spacer(minLength: 72)
        HStack(alignment: .center, spacing: 18) {
            SimeonBob(pixel: 3)
            greeting
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 560)
        let hasToday = homeTodayOn && !(today?.plans.isEmpty ?? true)
        if let t = today, hasToday {
            TodayCard(summary: t, open: { p in openSimeon(hash: "#/\(p.id)/day/\(t.day(p).day)") })
                .frame(maxWidth: 560).padding(.top, 24)
        }
        if !homeSeasonOn {
            EmptyView()
        } else if !seasonRows.isEmpty {
            SeasonCard(rows: seasonRows, time: today?.time, open: { openSimeon(hash: "#/\($0.id)/dash") }, build: { seasonBuild($0) }, edit: { showSeason = true })
                .frame(maxWidth: 560).padding(.top, hasToday ? 14 : 24)
        } else {
            SeasonSetupCard(first: todayEmpty, enabled: true, plan: !seasonAddable.isEmpty) { showSeason = true }
                .frame(maxWidth: 560).padding(.top, hasToday ? 14 : 24)
        }
        if homeChatOn { homeChat.frame(maxWidth: 560).padding(.top, 22) }
        if canvasJob.failure != nil {
            workCards(on: .welcome).frame(maxWidth: 560).padding(.top, 22)
        }
        // one thing to press first: with nothing on today, a new plan; with plans on, today's strip is it
        if homeButtonsOn {
        HStack(spacing: 10) {
            if todayEmpty && !seasonEmpty {
                Button { screen = .build } label: {
                    Label(tr("Build a plan", "Bygg en plan", "Maak een plan"), systemImage: "plus").font(Theme.font(14, .medium))
                }
                .buttonStyle(PrimaryButtonStyle())
                .help(tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan"))
            } else {
                Button { screen = .build } label: {
                    Label(tr("New plan", "Ny plan", "Nieuw plan"), systemImage: "plus").homeButtonLabel()
                }
                .buttonStyle(SoftButtonStyle())
                .help(tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan"))
            }
            Button { openSimeon() } label: { Text(tr("My plans", "Mina planer", "Mijn plannen")).homeButtonLabel() }
                .buttonStyle(SoftButtonStyle()).disabled(simeonPage == nil)
                .help(tr("Open your study plans", "Öppna dina studieplaner", "Open je studieplannen"))
            DoMore(items: doMore)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 560)
        .padding(.top, todayEmpty ? 28 : 22)
        }
        noPageNote
        Spacer(minLength: 40)
    }

    /// No exams on This exam season: Set up this exam season shows instead of its card.
    private var seasonEmpty: Bool { seasonRows.isEmpty }
    /// This exam season's rows: the page's summary, with what was set up here since on top (SeasonShare.rows).
    private var seasonRows: [TodaySummary.SeasonRow] { _ = seasonTick; return SeasonShare.rows(today, plans: planBriefs) }
    /// The plans there are that aren't on the season's list: just built (the page hasn't said so yet), or hidden.
    private var seasonAddable: [SeasonShare.Plan] { _ = seasonTick; return SeasonShare.addable(today, plans: planBriefs) }
    private var planBriefs: [SeasonShare.Plan] { plans.map { SeasonShare.Plan(id: $0.id, name: $0.name, exam: $0.exam) } }
    private var seasonSheet: some View {
        SeasonSheet(rows: seasonRows, addable: seasonAddable, past: SeasonShare.past(today), pageAt: today?.seasonAt ?? 0,
                    build: { r in showSeason = false; seasonBuild(r) },
                    delete: { id, done in
                        let root = simeonRoot, py = pythonPath
                        DispatchQueue.global(qos: .userInitiated).async {
                            let why = Imports.delete(simeonRoot: root, python: py, id: id)
                            DispatchQueue.main.async { done(why); if why == nil { loadPlans() } }
                        }
                    },
                    more: simeonPage != nil ? { showSeason = false; openSimeon(hash: "#/season") } : nil,
                    close: { showSeason = false })
    }

    /// Nothing on the home screen's Today: no plan with an exam coming up.
    private var todayEmpty: Bool { today.map { $0.plans.isEmpty } ?? plans.isEmpty }

    /// Do more: everything the Mac app does besides today's study, each with a line on what it's for.
    private var doMore: [DoMore.Item] {
        [DoMore.Item(icon: "calendar", title: tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode"),
                     line: tr("Your exams and your time, in one place", "Dina tentor och din tid, på ett ställe", "Je tentamens en je tijd, op één plek")) { openSimeon(hash: "#/season") },
         DoMore.Item(icon: "rectangle.on.rectangle.angled", title: tr("Make flashcards", "Gör flashcards", "Flashcards maken"),
                     line: tr("A deck from a plan, or only the topics you pick", "En kortlek från en plan, eller bara ämnena du väljer",
                              "Een stapel uit een plan, of alleen de onderwerpen die je kiest")) { openCards() },
         DoMore.Item(icon: "doc.text", title: tr("Make a summary", "Gör en sammanfattning", "Een samenvatting maken"),
                     line: tr("A whole course on a few pages, for the day before", "En hel kurs på några sidor, för dagen innan",
                              "Een hele cursus op een paar pagina's, voor de dag ervoor")) { openSummary() },
         DoMore.Item(icon: "arrow.triangle.2.circlepath", title: tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken"),
                     line: tr("New lectures or a moved exam, your progress kept", "Nya föreläsningar eller en flyttad tenta, dina framsteg kvar",
                              "Nieuwe colleges of een verzet tentamen, je voortgang blijft")) { openUpdate() },
         DoMore.Item(icon: "sparkle", title: tr("Simeon in Claude", "Simeon i Claude", "Simeon in Claude"),
                     line: tr("Your plans inside Claude or Codex, to be quizzed there", "Dina planer i Claude eller Codex, för att bli förhörd där",
                              "Je plannen in Claude of Codex, om je daar te laten overhoren")) { settingsTab = "connection"; showSettings = true },
         DoMore.Item(icon: "square.and.arrow.up", title: tr("Tell a friend", "Tipsa en kompis", "Tip een vriend"),
                     line: tr("A link to Simeon, to send on", "En länk till Simeon, att skicka vidare", "Een link naar Simeon, om door te sturen")) { Links.shareSimeon() },
         DoMore.Item(icon: "sparkles", title: tr("Getting started", "Kom igång", "Aan de slag"),
                     line: tr("The walk-through again", "Genomgången igen", "De rondleiding opnieuw")) { if !busy { showOnboarding = true } },
         DoMore.Item(icon: "heart", title: tr("Support Simeon", "Stöd Simeon", "Steun Simeon"),
                     line: tr("He's free; a coffee keeps him going", "Han är gratis; en kaffe håller honom igång",
                              "Hij is gratis; een koffie houdt hem draaiende")) { Links.open(Links.support) },
         DoMore.Item(icon: "questionmark.circle", title: tr("Help", "Hjälp", "Hulp"),
                     line: tr("Every feature, with search", "Varje funktion, med sökning", "Elke functie, met zoeken")) { Links.open(Links.help) }]
    }

    @ViewBuilder private var noPageNote: some View {
        if simeonPage == nil {
            Text(tr("No Simeon.html in the Simeon folder yet — its path is in Settings.",
                    "Ingen Simeon.html i Simeon-mappen än – sökvägen finns i Inställningar.", "Nog geen Simeon.html in de Simeon-map — het pad staat in Instellingen."))
                .font(Theme.font(12))
                .foregroundStyle(Theme.secondary)
                .padding(.top, 16)
        }
    }

    // MARK: - hello, and today

    /// There are plans to greet the student with (the page's list once it has sent one).
    private var hasPlansNow: Bool { !plans.isEmpty || today != nil }

    /// "Good morning, Sam!" and how many plans are waiting.
    private var greeting: some View {
        let hour = ShotHook.hour ?? Calendar.current.component(.hour, from: now)
        let waiting: [String]; let total: Int
        if let t = today {                      // the page's list: the plans with an exam coming up
            let d = TodayStore.iso(now)
            waiting = t.plans.filter { t.waits($0, on: d) }.map(\.name); total = t.plans.count
        } else { waiting = plans.map(\.name); total = plans.count }
        return VStack(alignment: .leading, spacing: 5) {
            Text(Profile.hello(name: profileName, hour: hour))
                .font(Theme.font(24, .medium)).foregroundStyle(Theme.text)
            if let line = Profile.waitingLine(waiting: waiting, total: total, seasonEmpty: seasonEmpty) {
                Text(line).font(Theme.font(14)).foregroundStyle(Theme.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The student's photo (or initial), top right, with the streak on it (StreakBadge): Your progress and streak, and
    /// their name and photo, for Simeon's hello.
    private var profileButton: some View {
        let k = today.map { Profile.streak($0.dates, today: TodayStore.iso(now), rule: $0.rule) } ?? Profile.Streak()
        // today's hours round the picture, unless they're hidden (the page's Settings → Your time)
        let hours = today.flatMap { t in (t.layout?.contains("goal") ?? true) ? t.goal : nil }
        let fresh = today?.date == TodayStore.iso(now)
        return Button { showProfile = true } label: {
            ProfileAvatar(photo: profilePhoto, name: profileName, size: 30)
                .overlay { if let g = hours { HoursRing(goal: g, fresh: fresh) } }
                .overlay(alignment: .bottomTrailing) { if homeStreakOn { StreakBadge(streak: k) } }
        }
        .buttonStyle(.plain)
        .help((hours.flatMap { HoursRing.line($0, fresh: fresh) }.map { $0 + " · " } ?? "") + tr("Your progress and streak, your name and photo", "Dina framsteg och din svit, ditt namn och foto", "Je voortgang en reeks, je naam en foto"))
        .popover(isPresented: $showProfile, arrowEdge: .bottom) {
            ProfileEditor(streak: k) { showProfile = false; openSimeon(hash: "#/you") }
        }
    }

    // MARK: - what do you want to do today?

    /// A chat line on the home screen: say it in your own words, and Simeon answers with a
    /// line and the buttons that do it (HomeChat.swift).
    private var homeChat: some View {
        let talking = !homeTurns.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(homeTurns.suffix(3)) { t in
                HStack {
                    Spacer(minLength: 60)
                    Text(t.question).font(Theme.font(13)).foregroundStyle(Theme.text)
                        .padding(.vertical, 7).padding(.horizontal, 12)
                        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                HStack(alignment: .top, spacing: 10) {
                    SimeonSprite(pixel: 1.5).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 8) {
                        if t.waiting {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(tr("Simeon is thinking…", "Simeon tänker…", "Simeon denkt na…")).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                            }
                        } else {
                            Text(t.answer).font(Theme.font(13)).foregroundStyle(t.failed ? Theme.warn : Theme.text)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if !t.links.isEmpty {
                                HStack(spacing: 8) {
                                    ForEach(Array(t.links.enumerated()), id: \.offset) { i, g in
                                        if i == 0 {
                                            Button(g.label(plans: plans)) { homeGo(g) }.buttonStyle(PrimaryButtonStyle())
                                        } else {
                                            Button(g.label(plans: plans)) { homeGo(g) }.buttonStyle(SoftButtonStyle())
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 8) {
                // the suggestions are the placeholder, a new one every few seconds; Return on an
                // empty box asks the one showing
                TextField("", text: $homeText)
                    .textFieldStyle(.plain)
                    .font(Theme.font(14))
                    .onSubmit { homeAsk() }
                    .background(alignment: .leading) {
                        if homeText.isEmpty {
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                let shown = homeSuggestion(at: ctx.date)
                                Text(shown)
                                    .font(Theme.font(14)).foregroundStyle(Theme.secondary.opacity(0.8))
                                    .lineLimit(1)
                                    .id(shown)
                                    .transition(.opacity)
                                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: shown)
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .help(tr("Type anything, or press Return to ask the suggestion shown", "Skriv vad som helst, eller tryck Retur för att fråga förslaget som visas", "Typ iets, of druk op Return om de getoonde suggestie te vragen"))
                Button { homeAsk() } label: {
                    Image(systemName: "arrow.up.circle.fill").font(Theme.font(20))
                        .foregroundStyle(homeText.trimmingCharacters(in: .whitespaces).count < 2 ? Theme.stroke2 : Theme.accent)
                }
                .buttonStyle(.plain)
                .help(tr("Ask Simeon", "Fråga Simeon", "Vraag het Simeon"))
            }
            .padding(.vertical, 9).padding(.leading, 14).padding(.trailing, 9)
            .panel(Capsule(), fill: talking ? Theme.bg : Theme.card, stroke: Theme.stroke2)
            // nothing to answer with yet: say so, and where to fix it
            if !claudeReady && !checkingClaude {
                HStack(spacing: 8) {
                    Circle().fill(Theme.warn).frame(width: 7, height: 7)
                    Text(claudeBin == nil
                         ? tr("To chat with Simeon, connect Claude Code or ChatGPT Codex.", "Anslut Claude Code eller ChatGPT Codex för att chatta med Simeon.", "Verbind Claude Code of ChatGPT Codex om met Simeon te chatten.")
                         : tr("To chat with Simeon, sign in to \(who.name).", "Logga in i \(who.name) för att chatta med Simeon.", "Log in bij \(who.name) om met Simeon te chatten."))
                        .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                    Button(tr("Open Settings", "Öppna Inställningar", "Open Instellingen")) { settingsTab = "connection"; showSettings = true }.buttonStyle(SoftButtonStyle())
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(talking ? 14 : 0)
        .padding(.top, talking ? 8 : 0)
        // in a conversation it's a box of its own, and its × starts again
        .overlay(alignment: .topTrailing) {
            if talking {
                Button { withAnimation(.easeOut(duration: 0.15)) { homeTurns = [] } } label: {
                    Image(systemName: "xmark").font(Theme.font(10, .semibold)).foregroundStyle(Theme.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(tr("Clear the chat", "Rensa chatten", "Chat wissen"))
                .disabled(homeTurns.contains(where: \.waiting))
                .padding(6)
            }
        }
        .modifier(ChatBox(talking: talking))
    }

    /// The box's placeholder: the question, then the suggestions in turn, each for a few seconds
    private var homeSuggestions: [String] {
        [tr("What do you want to do today?", "Vad vill du göra i dag?", "Wat wil je vandaag doen?"), tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")] + homeIdeas
    }
    private func homeSuggestion(at d: Date) -> String {
        let all = homeSuggestions
        if ShotHook.active { return all[0] }      // a screenshot: "What do you want to do today?", not wherever the clock has got to
        return all[Int(d.timeIntervalSince1970 / 3.5) % all.count]
    }

    /// What else to ask, after Build a study plan: what's useful with the plans there are
    private var homeIdeas: [String] {
        plans.isEmpty ? [tr("Tell a friend about Simeon", "Berätta om Simeon för en kompis", "Vertel een vriend over Simeon")]
            : [tr("What should I study today?", "Vad ska jag plugga i dag?", "Wat moet ik vandaag studeren?"), tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken"),
               tr("Make flashcards", "Gör flashcards", "Flashcards maken")]
    }

    private func homeAsk() {
        // an empty box asks the suggestion showing (the question itself asks nothing)
        if homeText.trimmingCharacters(in: .whitespaces).isEmpty {
            let shown = homeSuggestion(at: Date())
            if shown == homeSuggestions.first { return }
            if shown == tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan") {
                homeGo(.build); highlightBuild = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { highlightBuild = false }
                return
            }
            homeText = shown
        }
        let q = homeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, !homeTurns.contains(where: \.waiting) else { return }
        homeText = ""
        let turn = HomeChat.ask(q, plans: plans, earlier: homeTurns, bin: claudeReady ? claudeBin : nil, who: who) { done in
            if let i = homeTurns.firstIndex(where: { $0.id == done.id }) { homeTurns[i] = done }
        }
        homeTurns.append(turn)
        if turn.unconnected { settingsTab = "connection"; showSettings = true }   // straight to where it's fixed
    }

    /// miniSimeon's card asks with what's here, and its buttons are done here (HomeChat.ask).
    private var cardChat: CardChat {
        CardChat(plans: plans, bin: claudeBin, signedIn: claudeSignedIn, assistant: assistantRaw, share: shareChat) { g in
            switch g {
            case .open, .ask, .page: break        // the study page, in the browser
            default: NSApp.activate(ignoringOtherApps: true); EdgeTab.showMain()
            }
            homeGo(g)
        }
    }

    /// What miniSimeon's card asks with (HomeChat.ask): the plans here, and the assistant when it's ready.
    private func shareChat() {
        HomeChat.plans = plans
        HomeChat.bin = claudeReady ? claudeBin : nil
        HomeChat.who = who
    }

    /// An exam on the season with no plan yet: Build, with its date filled in and its name on Build, as the page's Build does.
    /// Which exam it was for goes to the page too (SeasonShare's build, the page's S.season.wait), with the plans there are
    /// now, so the plan that comes back takes that exam's place: its name and date.
    private func seasonBuild(_ r: TodaySummary.SeasonRow) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        if let d = f.date(from: r.date) { examDate = d; knowsExamDate = true; examText = Self.longDate(d) }
        seasonExam = String(r.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if !r.plan {
            let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let had = plans.map(\.id)
            SeasonShare.set(exams: SeasonShare.base().exams, build: ["id": r.id, "at": iso.string(from: Date()), "had": had], pageAt: today?.seasonAt ?? 0)
        }
        screen = .build
    }

    private func homeGo(_ g: HomeChat.Go) {
        switch g {
        case .build: screen = .build
        case .update(let p): if let p { updatePlan = p }; openUpdate()
        case .cards(let p): if let p { cardsPlan = p }; openCards()
        case .open(let p): openSimeon(hash: p.map { "#/\($0)/dash" })
        case .ask(let p): openSimeon(hash: p.map { "#/\($0)/board" })
        case .share: Links.shareSimeon()
        case .settings: showSettings = true
        case .help: if !busy { showOnboarding = true }       // as the menu: never over a job, whose course its end would swap
        case .canvas: screen = .build; canvasJob.open(host: canvasHost, course: nil, for: .build)
        case .versions(let p): if let p { updatePlan = p }; openUpdate(); showVersions = true
        case .updates: updates.check(simeonRoot: Updates.home); showUpdate = true
        case .backups:
            try? FileManager.default.createDirectory(at: Backups.dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(Backups.dir)
        case .page(let p, let page, let arg):
            // a page of a plan: #/<plan>/<page>[/<day or topic>]; with no plan named, the one there is
            guard let id = p ?? (plans.count == 1 ? plans.first?.id : nil) else { openSimeon(); return }
            let part = { (x: String) in x.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? x }
            openSimeon(hash: "#/\(part(id))/\(page)" + (arg.map { "/" + part($0) } ?? ""))
        }
    }

    // MARK: - the builder

    /// Straight from the walk-through: the course is on its way from Canvas, and the plan starts by itself when it's in.
    private var arriving: Bool { buildOnArrival && canvasJob.exporting }
    /// The first plan is being made: the course on its way, or the build itself.
    private var firstPlanOnItsWay: Bool { arriving || claude.isRunning }
    private var arrivingCard: some View {
        HStack(alignment: .center, spacing: 16) {
            SimeonBob(pixel: 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Getting your course…", "Hämtar din kurs…", "Je cursus ophalen…")).font(Theme.font(17, .medium)).foregroundStyle(Theme.text)
                Text(tr("Your plan starts by itself as soon as it's in. You can close the window or do something else: I'll tell you when it's ready.",
                        "Din plan startar av sig själv så fort den är inne. Du kan stänga fönstret eller göra något annat: jag säger till när den är klar.",
                        "Je plan begint vanzelf zodra hij binnen is. Je kunt het venster sluiten of iets anders doen: ik laat het weten als het klaar is."))
                    .font(Theme.font(13)).foregroundStyle(Theme.secondary)
                if !canvasJob.progress.isEmpty { Text(canvasJob.progress).font(Theme.font(12)).foregroundStyle(Theme.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private var builder: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !usesAssistant { localNotice } else if !(claude.isRunning || claude.report != nil || arriving) { modeSwitch(quickToo: true) }

                    if usesAssistant {
                        if !seasonExam.isEmpty && !claude.isRunning && claude.report == nil { seasonExamNote }
                        if let p = pending, !claude.isRunning, claude.errorMessage == nil, claude.report == nil { pendingCard(p) }
                        if claude.isRunning || claude.report != nil {
                            jobPanel(.build, running: claude.isRunning, report: claude.report,
                                     summary: [courseName, knowsExamDate ? Self.longDate(examDate) : nil].compactMap { $0 }.joined(separator: " · "),
                                     detail: claude.stageLabel,
                                     openTitle: tr("Open my study plan", "Öppna min studieplan", "Open mijn studieplan"),
                                     onOpen: { openSimeon(hash: builtPlan.map { "#/\($0)/dash" }) },
                                     onStop: { claude.cancel() }, onPause: { claude.pause() },
                                     another: tr("Build another", "Bygg en till", "Maak er nog een"), onAnother: { flowRestart() },
                                     check: claude.check)
                            if claude.report != nil && !gameOn {
                                if let p = pending, p.isUnchecked, !claude.isRunning { pendingCard(p) }
                                if let m = missingAfter { missingCard(m) }
                                if !remindOffered && reminders.allowed == nil { remindOffer }
                            }
                        } else if arriving {
                            arrivingCard
                        } else {
                            ForEach(Array(buildSteps.enumerated()), id: \.element) { i, s in
                                flowCard(s, number: i + 1).id(s)
                            }
                            if !kept.isEmpty { earlierReports }
                        }
                    } else {
                    step(1, tr("Get your course", "Hämta din kurs", "Haal je cursus op"),
                         tr("Straight from Canvas, or an export you already have.",
                            "Direkt från Canvas, eller en export du redan har.", "Rechtstreeks uit Canvas, of een export die je al hebt.")) {
                        courseCard
                    }
                    step(2, tr("Select the processing method", "Välj hur det ska läsas", "Kies de verwerkingsmethode"),
                         tr("How should your lecture slides be read?", "Hur ska dina föreläsningsslides läsas?", "Hoe moeten je collegeslides worden gelezen?")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                modeToggle
                                Spacer()
                            }
                            Text(visionMode
                                 ? tr("Vision uses the AI model's vision capabilities to analyse each slide as an image — great if your slides have diagrams, charts, or handwritten notes.",
                                      "Bild låter AI-modellen titta på varje slide som en bild – bra om dina slides har diagram, grafer eller handskrivna anteckningar.", "Vision gebruikt het beeldvermogen van het AI-model om elke slide als afbeelding te analyseren — ideaal als je slides diagrammen, grafieken of handgeschreven notities hebben.")
                                 : tr("Text only reads just the text in your lecture slides and documents — fast, and great if your slides are text-heavy.",
                                      "Bara text läser endast texten i dina slides och dokument – snabbt, och bra om dina slides är texttunga.", "Alleen tekst leest alleen de tekst in je collegeslides en documenten — snel, en ideaal als je slides vooral tekst bevatten."))
                                .font(Theme.font(11.5))
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    step(3, tr("Select the AI model", "Välj AI-modell", "Kies het AI-model"),
                         visionMode
                         ? tr("Two local models: one reads your slides as images, one writes the summaries.",
                              "Två lokala modeller: en läser dina slides som bilder, en skriver sammanfattningarna.", "Twee lokale modellen: het ene leest je slides als afbeeldingen, het andere schrijft de samenvattingen.")
                         : tr("The local model that builds your course context vault.",
                              "Den lokala modellen som bygger kursens vault.", "Het lokale model dat de vault met je cursuscontext maakt.")) {
                        modelStepContent
                    }

                    step(4, tr("Build your vault", "Bygg din vault", "Maak je vault"),
                         tr("Click Build Vault, then leave your laptop for ~30 minutes while it processes. It may get warm — that's normal.",
                            "Klicka på Bygg vault och låt datorn jobba i ungefär 30 minuter. Den kan bli varm – det är normalt.", "Klik op Vault maken, en laat je laptop ~30 minuten met rust terwijl hij werkt. Hij kan warm worden — dat is normaal."),
                         accessory: AnyView(outputAccessory)) {
                        actionRow
                    }
                    }


                    workCards(on: .build)
                    if !usesAssistant, let err = activeError { errorRow(err) }
                    if activityShown { activity }
                    if !usesAssistant { footer }
                }
                .padding(.horizontal, 26)
                .padding(.top, 38)
                .padding(.bottom, 80)          // room for the bar along the bottom
            }
            .onChange(of: flow.open) { _, s in
                withAnimation(flowAnimation) { proxy.scrollTo(s, anchor: UnitPoint(x: 0.5, y: 0.12)) }
                // the card's box takes the typing, once it's in view
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { flowFocus = (s == .exam || s == .focus) ? s : (quickMode && s == .overview ? .focus : nil) }
            }
            }
        }
        .onChange(of: advanced) { was, _ in fitFlow(from: (quick, was)) }
        .onChange(of: quick) { was, _ in fitFlow(from: (was, advanced)) }
        // Quick: a course chosen opens the last card at once, the focus box beside Build my plan
        .onChange(of: sourceDir) { _, new in
            if !new.isEmpty && !claude.isRunning && (claude.report != nil || claude.errorMessage != nil) {
                flowRestart(keepCourse: true)
                withAnimation(flowAnimation) { flow.next(quick: quickMode, advanced: advanced) }
                return
            }
            if quickMode && flow.open == .course && courseName != nil && !canvasJob.exporting { withAnimation(flowAnimation) { flow.next(quick: true, advanced: false) } }
        }
    }

    // MARK: - make flashcards

    /// Flashcards are optional and belong to a plan. Which plan, what from, which topics,
    /// anything else — then the /make-flashcards skill does the work, on the same
    /// assistant a plan is built with.
    private var cardsScreen: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if noPlansYet { noPlansCard(cards: true) }
                    else if deckJob == .cards && (deck.isRunning || deck.report != nil) {
                        jobPanel(.cards, running: deck.isRunning, report: deck.report,
                                 summary: chosenPlan.map { pickerName($0) } ?? "", detail: deck.stageLabel,
                                 openTitle: tr("Open my flashcards", "Öppna mina flashcards", "Open mijn flashcards"),
                                 onOpen: { openSimeon(hash: cardsPlan.isEmpty ? nil : "#/\(cardsPlan)/cards") },
                                 onStop: { deck.cancel() },
                                 another: tr("Make more", "Gör fler", "Maak er meer"), onAnother: { cardsRestart() })
                    } else {
                    ForEach(Array(CardsStep.all.enumerated()), id: \.element) { i, st in
                        cardsCard(st, number: i + 1).id(st)
                    }
                    }

                    workCards(on: .cards)
                    if activityShown { activity }
                }
                .padding(.horizontal, 26)
                .padding(.top, 38)
                .padding(.bottom, 80)
            }
            .onChange(of: cardsFlow.open) { _, st in
                // (not for a screenshot, which opens on the topics: the screen stays at its top, as the others)
                if !ShotHook.active { withAnimation(flowAnimation) { proxy.scrollTo(st, anchor: UnitPoint(x: 0.5, y: 0.12)) } }
            }
            }
        }
        .onChange(of: cardsPlan) { _, _ in syncTopics() }
        .onChange(of: cardsFrom) { _, _ in syncTopics() }
        .onChange(of: sourceDir) { _, _ in syncTopics() }
    }

    private var chosenPlan: PlanInfo? { plans.first { $0.id == cardsPlan } }

    /// No plans in the Simeon folder (and none being read): Update and Flashcards have nothing to work on.
    private var noPlansYet: Bool { plans.isEmpty && !loadingPlans && plansError == nil }
    private func noPlansCard(cards: Bool, summary: Bool = false) -> some View {
        VStack(spacing: 14) {
            SimeonSprite(pixel: 3).padding(.top, 10)
            Text(summary ? tr("A summary comes from a plan", "En sammanfattning kommer från en plan", "Een samenvatting komt uit een plan")
                 : cards ? tr("Flashcards come from a plan", "Flashcards kommer från en plan", "Flashcards komen uit een plan")
                       : tr("Nothing to update yet", "Inget att uppdatera än", "Nog niets bij te werken"))
                .font(Theme.font(19, .medium)).foregroundStyle(Theme.text)
            Text(summary ? tr("Build your first study plan, then come back here to summarise it.",
                              "Bygg din första studieplan och kom sedan tillbaka hit för att sammanfatta den.",
                              "Maak je eerste studieplan en kom dan hier terug om het samen te vatten.")
                 : cards ? tr("Build your first study plan, then come back here to make a deck from it.",
                            "Bygg din första studieplan och kom sedan tillbaka hit för att göra en kortlek av den.",
                            "Maak je eerste studieplan en kom dan hier terug om er een stapel van te maken.")
                       : tr("Build your first study plan. When Canvas changes later, come back here to bring it up to date.",
                            "Bygg din första studieplan. När Canvas ändras senare kommer du tillbaka hit för att uppdatera den.",
                            "Maak je eerste studieplan. Als Canvas later verandert, kom je hier terug om het bij te werken."))
                .font(Theme.font(13.5)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button(tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")) { screen = .build }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                Button { loadPlans(); loadHistories() } label: { Label(tr("Look again", "Titta igen", "Opnieuw kijken"), systemImage: "arrow.clockwise") }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .card(padding: 20)
    }

    private var planPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            if loadingPlans {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Reading the plans…", "Läser planerna…", "De plannen lezen…")).font(Theme.font(12)).foregroundStyle(Theme.secondary) }
            } else if plans.isEmpty {
                Text(plansError ?? tr("There are no plans in the Simeon folder yet. Build one first — flashcards live inside a plan.",
                                      "Det finns inga planer i Simeon-mappen än. Bygg en först – flashcards hör till en plan.", "Er staan nog geen plannen in de Simeon-map. Maak er eerst een — flashcards horen bij een plan."))
                    .font(Theme.font(12)).foregroundStyle(plansError == nil ? Theme.secondary : Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")) { screen = .build }.buttonStyle(SoftButtonStyle())
                    Button { loadPlans() } label: { Label(tr("Look again", "Titta igen", "Opnieuw kijken"), systemImage: "arrow.clockwise") }
                        .buttonStyle(QuietButtonStyle())
                }
            } else {
                Menu {
                    ForEach(plans) { p in
                        Button(pickerName(p, long: true)) { cardsPlan = p.id }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack").font(Theme.font(13))
                        Text(chosenPlan.map { pickerName($0) } ?? tr("Choose a plan", "Välj en plan", "Kies een plan"))
                            .font(Theme.font(13.5, .medium))
                        Image(systemName: "chevron.up.chevron.down").font(Theme.font(9))
                    }
                    .foregroundColor(Theme.text)
                    .padding(.vertical, 8).padding(.horizontal, 12)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.cardStroke))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(busy)
                if onSummary, let p = chosenPlan, p.summary {
                    Explain(tr("It already has a summary. Making one again replaces it.",
                               "Den har redan en sammanfattning. Gör du en igen ersätts den.", "Het heeft al een samenvatting. Opnieuw maken vervangt hem."), size: 11.5)
                } else if !onSummary, let p = chosenPlan, p.deck > 0 {
                    Explain(tr("It already has \(p.deck) cards. Making them again keeps the ones that still ask the same thing — and your progress on them — and replaces the rest.",
                            "Den har redan \(p.deck) kort. Gör du dem igen behålls de som fortfarande frågar samma sak – och dina framsteg på dem – och resten ersätts.", "Het heeft al \(p.deck) kaarten. Opnieuw maken bewaart de kaarten die nog hetzelfde vragen — en je voortgang erop — en vervangt de rest."), short: tr("It already has \(p.deck) cards. Your progress on them stays.", "Den har redan \(p.deck) kort. Dina framsteg på dem finns kvar.", "Het heeft al \(p.deck) kaarten. Je voortgang erop blijft."), size: 11.5)
                }
            }
        }
    }

    private var topicsSubtitle: String {
        if cardsFrom == "export" && cardTopics.isEmpty {
            return tr("Find the course's topics first, then choose. Or skip this, and the deck covers all of them.",
                      "Hitta kursens ämnen först och välj sedan. Eller hoppa över det här, så täcker kortleken alla.", "Zoek eerst de onderwerpen van de cursus, en kies dan. Of sla dit over, dan dekt de stapel ze allemaal.")
        }
        return tr("Untick any you don't want cards for.", "Bocka ur de ämnen du inte vill ha kort för.", "Vink uit waar je geen kaarten voor wilt.")
    }

    private var topicList: some View {
        VStack(alignment: .leading, spacing: 9) {
            if cardsFrom == "export" && cardTopics.isEmpty {
                HStack(spacing: 10) {
                    Button { findTopics() } label: { Label(tr("Find the topics", "Hitta ämnena", "Zoek de onderwerpen"), systemImage: "list.bullet.rectangle") }
                        .buttonStyle(SoftButtonStyle())
                        .disabled(busy || sourceDir.isEmpty || !claudeReady)
                    Text(sourceDir.isEmpty ? tr("Choose the export first, above.", "Välj exporten först, ovan.", "Kies eerst hierboven de export.")
                         : deckJob == .topics && deck.isRunning ? tr("Reading the course…", "Läser kursen…", "De cursus lezen…")
                         : tr("A first pass over the export, a minute or two.", "En första genomläsning av exporten, en minut eller två.", "Een eerste ronde door de export, een minuutje of twee."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
            } else if cardTopics.isEmpty {
                Text(tr("This plan has no topics listed, so the deck will cover all of it.",
                        "Den här planen har inga ämnen listade, så kortleken täcker allt.", "Dit plan heeft geen onderwerpen, dus de stapel dekt alles."))
                    .font(Theme.font(12)).foregroundStyle(Theme.secondary)
            } else {
                HStack(spacing: 12) {
                    Text(tr("\(cardTopics.filter(\.on).count) of \(cardTopics.count)", "\(cardTopics.filter(\.on).count) av \(cardTopics.count)", "\(cardTopics.filter(\.on).count) van \(cardTopics.count)"))
                        .font(Theme.font(12, .medium)).foregroundStyle(Theme.secondary)
                    Button(tr("All", "Alla", "Alle")) { for i in cardTopics.indices { cardTopics[i].on = true } }
                        .buttonStyle(QuietButtonStyle())
                    Button(tr("None", "Inga", "Geen")) { for i in cardTopics.indices { cardTopics[i].on = false } }
                        .buttonStyle(QuietButtonStyle())
                    Spacer()
                    if cardsFrom == "export" {
                        Button { findTopics() } label: { Label(tr("Find again", "Hitta igen", "Opnieuw zoeken"), systemImage: "arrow.clockwise") }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(busy || sourceDir.isEmpty || !claudeReady)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10, alignment: .topLeading)],
                          alignment: .leading, spacing: 8) {
                    ForEach($cardTopics) { $t in
                        Toggle(isOn: $t.on) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                                if !t.note.isEmpty {
                                    Text(t.note).font(Theme.font(10.5)).foregroundStyle(Theme.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(busy)
                    }
                }
            }
        }
    }

    private var canMakeCards: Bool {
        chosenPlan != nil && claudeReady && !busy
            && (cardsFrom == "plan" || !sourceDir.isEmpty)
            && (cardTopics.isEmpty || cardTopics.contains(where: \.on))
    }

    // MARK: - make flashcards: what the buttons do

    private func openCards() {
        screen = .cards
        loadPlans()
    }

    /// The home screen's summary (today.json), worked out again by the study page out of sight when it's behind the page
    /// on disk or the day (PageSummary.swift); nothing happens when it isn't.
    private func summaryCheck(force: Bool = false) {
        // the page written again since the plans were last read (a plan built from a terminal, say): read them again too
        let at = (try? FileManager.default.attributesOfItem(atPath: PageKey.studyPage(simeonRoot: simeonRoot).path))?[.modificationDate] as? Date
        if plansPageAt == nil { plansPageAt = at }
        else if let at, at != plansPageAt, !loadingPlans { plansPageAt = at; loadPlans(); return }   // it looks again when done
        PageSummary.shared.refresh(simeonRoot: simeonRoot, backupsOn: backupsEnabled, force: force)
    }

    /// Read through Simeon's own subject loader, off the main thread: it imports every plan.
    private func loadPlans() {
        loadingPlans = true; plansError = nil
        let root = simeonRoot, py = pythonPath
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Flashcards.plans(simeonRoot: root, python: py)
            DispatchQueue.main.async {
                plans = r.list; plansError = r.error; loadingPlans = false
                summaryCheck()                          // a plan built, updated or deleted: the home screen hears of it too
                if !plans.contains(where: { $0.id == cardsPlan }) { cardsPlan = plans.first?.id ?? "" }
                topicsFor = ""                          // a plan's topics may have changed
                syncTopics()
            }
        }
    }

    /// A plan's topics are known at once. An export's come from a first pass, and belong to
    /// that export only — choose another and they are gone.
    private func syncTopics() {
        let key = cardsFrom == "export" ? "export:" + sourceDir : "plan:" + cardsPlan
        guard topicsFor != key else { return }
        if cardsFrom == "plan", let p = chosenPlan {
            cardTopics = p.topics.map { TopicPick(name: $0, note: "", on: true) }
            topicsFor = key
        } else {
            cardTopics = []
            topicsFor = ""
        }
    }

    private func findTopics() {
        guard let bin = claudeBin, !sourceDir.isEmpty else { return }
        topicsOut = Flashcards.topicsFile(simeonRoot: simeonRoot)
        deckJob = .topics
        deck.run(bin: bin, assistant: who, simeonRoot: simeonRoot,
                 prompt: Flashcards.topicsPrompt(export: sourceDir, out: topicsOut,
                                                 assistant: who, simeonRoot: simeonRoot),
                 readDir: URL(fileURLWithPath: sourceDir).deletingLastPathComponent().path,
                 model: jobModel(bin), effort: buildEffort)
    }

    private func makeCards() {
        guard let bin = claudeBin, let plan = chosenPlan else { return }
        let picked = cardTopics.filter(\.on).map(\.name)
        let export = cardsFrom == "export" ? sourceDir : nil
        deckJob = .cards
        deck.run(bin: bin, assistant: who, simeonRoot: simeonRoot,
                 prompt: Flashcards.cardsPrompt(plan: plan.id, export: export, topics: picked,
                                                allTopics: picked.count == cardTopics.count,
                                                notes: cardNotes, assistant: who, simeonRoot: simeonRoot),
                 readDir: export.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? "",
                 model: jobModel(bin), effort: buildEffort)
    }

    private func deckFinished() {
        switch deckJob {
        case .topics:
            defer { try? FileManager.default.removeItem(atPath: topicsOut) }
            guard deck.errorMessage == nil else { return }
            if let t = Flashcards.readTopics(topicsOut), !t.isEmpty {
                cardTopics = t
                topicsFor = "export:" + sourceDir
            } else {
                deck.errorMessage = tr("\(who.name) finished without writing a list of topics. Try again, or make the deck from all of them.",
                                       "\(who.name) blev klart utan att skriva en lista med ämnen. Försök igen, eller gör kortleken av alla.", "\(who.name) was klaar zonder een lijst onderwerpen te schrijven. Probeer het opnieuw, of maak de stapel van alle onderwerpen.")
            }
        case .cards:
            if deck.errorMessage == nil { loadPlans() }      // the plan has a deck now
        case .none:
            break
        }
    }

    // MARK: - update a plan

    /// A plan built earlier in the course, brought up to date with a newer export of the
    /// same course. Which plan, the new export, anything to know — then /update-subject
    /// saves this version, reads only what changed, and adds it. Every version is kept.
    private var updateScreen: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if usesAssistant && !noPlansYet && !(updater.isRunning || updater.report != nil) { updateTabs }

                    if noPlansYet { noPlansCard(cards: false) } else {
                    if let p = pendingUpdate, p.canContinue(simeonRoot: simeonRoot), !updater.isRunning, updater.report == nil, updater.errorMessage == nil {
                        pendingUpdateCard(p)
                    }
                    if updater.isRunning || updater.report != nil {
                        jobPanel(.update, running: updater.isRunning, report: updater.report,
                                 summary: planToUpdate.map { pickerName($0) } ?? "", detail: updater.stageLabel,
                                 openTitle: tr("Open my study plan", "Öppna min studieplan", "Open mijn studieplan"),
                                 onOpen: { openSimeon(hash: updatePlan.isEmpty ? nil : "#/\(updatePlan)/dash") },
                                 onStop: { updater.cancel() }, onPause: { updater.pause() },
                                 another: tr("Update another", "Uppdatera en till", "Werk er nog een bij"), onAnother: { updateRestart() },
                                 check: updater.check)
                        if let p = pendingUpdate, p.isUnchecked, !updater.isRunning, updater.report != nil, !gameOn { pendingUpdateCard(p) }
                    } else if updateChanging || !usesAssistant {
                        if usesAssistant { modeRow }
                        ForEach(Array(UpdateStep.steps(advanced: advanced).enumerated()), id: \.element) { i, st in
                            updateCard(st, number: i + 1).id(st)
                        }
                    } else {
                        quickUpdateList
                    }
                    }
                    if updater.report != nil && !gameOn, let m = missingAfter { missingCard(m) }

                    workCards(on: .update)
                    if activityShown { activity }
                }
                .padding(.horizontal, 26)
                .padding(.top, 38)
                .padding(.bottom, 80)
            }
            .onChange(of: advanced) { _, a in updateFlow.fit(in: UpdateStep.steps(advanced: a)) }
            .onChange(of: updateFlow.open) { _, st in
                withAnimation(flowAnimation) { proxy.scrollTo(st, anchor: UnitPoint(x: 0.5, y: 0.12)) }
            }
            }
        }
        // Update's Canvas window closed with nothing got: the one press isn't waiting any more
        .onChange(of: canvasJob.showSheet) { _, shown in if !shown && !canvasJob.exporting { updateOnArrival = "" } }
        .onChange(of: updatePlan) { _, _ in
            updateSource = ""; restoreNote = nil
            // another plan chosen after an update: that update's report goes
            if !updater.isRunning && updater.report != nil { updater.report = nil; updater.errorMessage = nil; missingAfter = nil; savedReport = nil; reportFull = false }
        }
        .alert(item: $confirmRestore) { v in
            Alert(title: Text(tr("Go back to version \(v.version)?", "Gå tillbaka till version \(v.version)?", "Terug naar versie \(v.version)?")),
                  message: Text(tr("The plan as it is now is saved first, so you can come back to it. Your marks on every question that's in both stay as they are.",
                                   "Planen som den är nu sparas först, så du kan komma tillbaka till den. Dina rättningar på varje fråga som finns i båda ligger kvar.", "Het plan zoals het nu is, wordt eerst bewaard, zodat je ernaar terug kunt. Je punten op elke vraag die in beide staat, blijven zoals ze zijn.")),
                  primaryButton: .default(Text(tr("Go back", "Gå tillbaka", "Ga terug"))) { restore(v) },
                  secondaryButton: .cancel(Text(tr("Cancel", "Avbryt", "Annuleren"))))
        }
    }

    private var planToUpdate: PlanInfo? { plans.first { $0.id == updatePlan } }
    private var updateHistory: PlanHistory? { histories[updatePlan] }

    /// A plan as the pickers name it: its name, its code, and once it's been updated its version ("v2 · updated 18 Oct"),
    /// so an updated plan can be told from the one it started as.
    private func pickerName(_ p: PlanInfo, long: Bool = false) -> String {
        var s = long ? "\(p.name) — \(p.code) · \(p.title)" : (p.code.isEmpty ? p.name : "\(p.name)  ·  \(p.code)")
        if let b = histories[p.id]?.badge { s += "  ·  " + b }
        return s
    }

    private var updatePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if loadingPlans {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Reading the plans…", "Läser planerna…", "De plannen lezen…")).font(Theme.font(12)).foregroundStyle(Theme.secondary) }
            } else if plans.isEmpty {
                Text(plansError ?? tr("There are no plans in the Simeon folder yet. Build one first.",
                                      "Det finns inga planer i Simeon-mappen än. Bygg en först.", "Er staan nog geen plannen in de Simeon-map. Maak er eerst een."))
                    .font(Theme.font(12)).foregroundStyle(plansError == nil ? Theme.secondary : Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan")) { screen = .build }.buttonStyle(SoftButtonStyle())
                    Button { loadPlans(); loadHistories() } label: { Label(tr("Look again", "Titta igen", "Opnieuw kijken"), systemImage: "arrow.clockwise") }
                        .buttonStyle(QuietButtonStyle())
                }
            } else {
                Menu {
                    ForEach(plans) { p in
                        Button(pickerName(p, long: true)) { updatePlan = p.id }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack").font(Theme.font(13))
                        Text(planToUpdate.map { pickerName($0) } ?? tr("Choose a plan", "Välj en plan", "Kies een plan"))
                            .font(Theme.font(13.5, .medium))
                        Image(systemName: "chevron.up.chevron.down").font(Theme.font(9))
                    }
                    .foregroundColor(Theme.text)
                    .padding(.vertical, 8).padding(.horizontal, 12)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.cardStroke))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(busy)
                if let h = updateHistory {
                    versionsList(h)
                }
                if let note = restoreNote {
                    Text(note).font(Theme.font(11.5)).foregroundStyle(Theme.good)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Where the plan is now, and every version before it — the saved ones can be put back.
    private func versionsList(_ h: PlanHistory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(tr("Version \(h.current)", "Version \(h.current)", "Versie \(h.current)"))
                    .font(Theme.font(12, .semibold)).foregroundStyle(Theme.text)
                if let made = h.made {
                    Text(tr("· up to date with Canvas as of \(Self.niceDate(made))", "· i fas med Canvas per \(Self.niceDate(made))", "· bijgewerkt met Canvas op \(Self.niceDate(made))"))
                        .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                if h.versions.count > 1 || !h.restorable.isEmpty {
                    Button { withAnimation(.easeOut(duration: 0.15)) { showVersions.toggle() } } label: {
                        Text(showVersions ? tr("Hide versions", "Dölj versioner", "Versies verbergen")
                                          : tr("All versions (\(max(h.versions.count, 1)))", "Alla versioner (\(max(h.versions.count, 1)))", "Alle versies (\(max(h.versions.count, 1)))"))
                            .font(Theme.font(12)).underline()
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
            if showVersions {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(h.versions.reversed()) { v in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(v.line).font(Theme.font(12))
                                    .foregroundStyle(v.version == h.current ? Theme.text : Theme.secondary)
                                if !v.summary.isEmpty {
                                    Text(v.summary).font(Theme.font(11)).foregroundStyle(Theme.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if v.version == h.current {
                                Text(tr("now", "nu", "nu")).font(Theme.font(10.5, .semibold)).foregroundStyle(Theme.accent)
                            } else if h.saved.contains(v.version) {
                                Button(tr("Restore", "Återställ", "Herstellen")) { confirmRestore = v }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(busy)
                            }
                        }
                    }
                }
                .padding(10)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .transition(.opacity)
            }
        }
        .padding(.top, 2)
    }

    private var updateSourceName: String? {
        guard !updateSource.isEmpty else { return nil }
        var name = URL(fileURLWithPath: updateSource).lastPathComponent
        if name.lowercased().hasSuffix(".zip") { name = String(name.dropLast(4)) }
        return name.hasPrefix("Simeon - ") ? String(name.dropFirst(9)) : name
    }

    private var updateSourceCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                // the step's one orange button until an export is chosen; then Continue is
                let pull = Button { canvasJob.open(host: updateHistory?.canvasHost ?? canvasHost,
                                                   course: updateHistory?.canvasCourse, for: .update) } label: {
                    Label(tr("Pull the latest version from Canvas", "Hämta den senaste versionen från Canvas", "Haal de nieuwste versie uit Canvas"), systemImage: "arrow.down.circle")
                        .fixedSize()
                }
                if updateSource.isEmpty {
                    pull.buttonStyle(PrimaryButtonStyle()).disabled(busy || planToUpdate == nil)
                } else {
                    pull.buttonStyle(SoftButtonStyle()).disabled(busy || planToUpdate == nil)
                }
                Text(updateHistory?.canvasCourse != nil ? tr("It picks this plan's course.", "Den väljer den här planens kurs.", "Hij kiest de cursus van dit plan.")
                     : tr("Signs in to \(canvasHost) here.", "Loggar in på \(canvasHost) här.", "Logt hier in bij \(canvasHost)."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let name = updateSourceName {
                Button { chooseUpdateSource() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: OwnFiles.isFolder(updateSource) ? "folder.fill" : "doc.zipper")
                            .font(Theme.font(18)).foregroundStyle(Theme.accent).frame(width: 24)
                        Text(name)
                            .font(Theme.font(13.5)).foregroundStyle(Theme.text)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(tr("Change", "Byt", "Wijzigen"))
                            .font(Theme.font(13, .medium)).foregroundStyle(Theme.accent)
                    }
                    .padding(.vertical, 9).padding(.horizontal, 12)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cardStroke))
                }
                .buttonStyle(.plain)
                .fileDrop(accepts: Drops.export) { updateSource = $0[0].path }
                .disabled(busy)
            } else {
                DropZone(title: tr("Or drop an export you already have", "Eller släpp en export du redan har", "Of zet een export neer die je al hebt"),
                         hint: tr("The course's .zip or its folder, or click to choose", "Kursens .zip eller dess mapp, eller klicka för att välja", "De .zip van de cursus of de map, of klik om te kiezen"),
                         compact: true, refusal: exportRefusal, accepts: Drops.export, choose: chooseUpdateSource) { updateSource = $0[0].path }
                    .disabled(busy || planToUpdate == nil)
            }
        }
    }

    private var canUpdate: Bool { planToUpdate != nil && updateHasWork && claudeReady && !busy }
    /// With no new export, an update needs something to do: the student's words, their files or a changed aim.
    /// The course library needs an export.
    private var updateHasWork: Bool {
        if !updateSource.isEmpty { return true }
        if libraryOnly { return false }
        let saved = Goals.saved(budget, plan: updatePlan)
        return !updateNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !ownFiles.isEmpty
            || updateAim != (saved?.aim ?? "") || updateAimSay != (saved?.say ?? "")
            || (updateAimAsked.plan == updatePlan && !updateAimAsked.aim.isEmpty && updateAim == updateAimAsked.aim)
    }

    // MARK: - update a plan: what the buttons do

    private func openUpdate() {
        screen = .update
        loadPlans()
        loadHistories()
    }

    private func loadHistories() {
        let root = simeonRoot, py = pythonPath
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Versions.list(simeonRoot: root, python: py)
            DispatchQueue.main.async {
                histories = r.all
                if updatePlan.isEmpty || !r.all.keys.contains(updatePlan) {
                    updatePlan = plans.first?.id ?? r.all.keys.sorted().first ?? ""
                }
            }
        }
    }

    private func updatePlanNow() {
        guard let bin = claudeBin, let plan = planToUpdate, updateHasWork else { return }
        // an update half-done isn't thrown away without asking: continue it, or put its plan back and start this one
        if let p = pendingUpdate, !p.isUnchecked, p.canContinue(simeonRoot: simeonRoot) {
            let name = plans.first { $0.id == p.plan }.map { pickerName($0) } ?? p.plan
            switch Self.askReplace(name, update: true) {
            case .continueIt: continueUpdate(); return
            case .cancel: return
            case .replace: undoUpdate(p) { updatePlanNow() }; return
            }
        }
        runStarted = Date(); missingAfter = nil; savedReport = nil; reportFull = false
        restoreNote = nil
        let lastReport = Reports.folder(simeonRoot: simeonRoot, id: plan.id).flatMap(Reports.last) ?? ""
        // saved here first, so there is a copy to go back to whatever the assistant does
        let saved = Versions.saved(simeonRoot: simeonRoot, python: pythonPath, plan: plan.id)
        if let why = saved.error {
            updater.errorMessage = why
            return
        }
        budget = Goals.budget()
        let goal = libraryOnly ? BuildGoal() : Goals.make(aim: updateAim, say: updateAimSay, plan: plan.id, exam: nil, budget: budget)
        if let d = Reports.folder(simeonRoot: simeonRoot, id: plan.id) { Goals.write(goal, in: d) }
        // loose files, copied into a folder the update can read; anything from Documents, Downloads or Desktop
        // copied out first, so the assistant never reads there itself (macOS would ask: Protected)
        let ownFiles = OwnFiles.folders(ownFiles).map { Protected.copyIn($0) }
        let updateSource = Protected.copyIn(updateSource)
        // a new update: a work folder and checkpoint of its own
        UpdateCheckpoint.clear(simeonRoot: simeonRoot)
        var c = UpdateCheckpoint.new(plan: plan.id, export: updateSource, notes: updateNotes, extraChecks: advanced && extraChecks,
                                     lectures: advanced && lectureByLecture,
                                     keepLibrary: !updateSource.isEmpty && (libraryOnly || keepLibrary || CourseLibrary.exists(root: URL(fileURLWithPath: simeonRoot), plan: plan.id)),
                                     libraryOnly: libraryOnly, ownFiles: ownFiles, lastReport: lastReport, goal: goal)
        c.savedVersion = saved.version
        c.save(); pendingUpdate = c
        runUpdate(bin: bin, c, resume: false)
    }

    /// Run an update from its checkpoint: a new one, or one that stopped partway, told to carry on.
    private func runUpdate(bin: String, _ c: UpdateCheckpoint, resume: Bool) {
        let folder = c.folder(simeonRoot: simeonRoot)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let sourceDir = c.export.isEmpty ? "" : URL(fileURLWithPath: c.export).deletingLastPathComponent().path
        updater.checkAfter = PlanCheck.afterUpdate(python: pythonPath, simeonRoot: simeonRoot, plan: c.plan, since: c.started,
                                                   work: folder, export: c.export, libraryOnly: c.libraryOnly)
        updater.run(bin: bin, assistant: who, simeonRoot: simeonRoot,
                    prompt: Versions.updatePrompt(plan: c.plan, export: c.export, notes: c.notes, extraChecks: c.extraChecks,
                                                  lectures: c.lectures, keepLibrary: c.keepLibrary, libraryOnly: c.libraryOnly,
                                                  ownFiles: c.ownFiles, lastReport: c.lastReport, goal: c.goal,
                                                  workFolder: folder, resume: resume, unchecked: resume ? c.unchecked ?? [] : [],
                                                  assistant: who, simeonRoot: simeonRoot),
                    readDir: sourceDir,
                    alsoRead: BuildRunner.alsoRead(sourceDir: sourceDir, notesFile: "", ownFiles: c.ownFiles),
                    model: jobModel(bin), effort: buildEffort)
    }

    /// Carry on an update that stopped partway, from its checkpoint, with what it was first asked. The plan's
    /// version was saved when it began, so it isn't saved again.
    private func continueUpdate() {
        guard let bin = claudeBin, let c = pendingUpdate else { return }
        runStarted = Date(); missingAfter = nil; savedReport = nil; reportFull = false
        restoreNote = nil
        if updatePlan != c.plan { updatePlan = c.plan }
        updater.errorMessage = nil
        runUpdate(bin: bin, c, resume: true)
    }

    /// An update left half-done (after the app was quit, say): where it got to, and the way on.
    @ViewBuilder private func pendingUpdateCard(_ p: UpdateCheckpoint) -> some View {
        if p.isUnchecked {
            uncheckedCard(p.unchecked ?? [], onContinue: continueUpdate,
                          continueTitle: tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken"),
                          onLeave: { UpdateCheckpoint.clear(simeonRoot: simeonRoot); pendingUpdate = nil })
        } else { halfDoneUpdateCard(p) }
    }

    private func halfDoneUpdateCard(_ p: UpdateCheckpoint) -> some View {
        let name = plans.first { $0.id == p.plan }.map { pickerName($0) } ?? p.plan
        let at = p.stepLabel.isEmpty ? "" : " (\(p.stepLabel))"
        let back = p.resets.isEmpty ? "" : tr(" once it's back (\(p.resets))", " när den är tillbaka (\(p.resets))", " zodra het terug is (\(p.resets))")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "pause.circle.fill").foregroundStyle(Theme.accent)
                Text(tr("An update is half-done: \(name)", "En uppdatering är halvklar: \(name)", "Een update is half af: \(name)"))
                    .font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
            }
            Text(p.paused == true ? Self.pausedLine(step: p.step, of: p.of, at: at) : p.usage
                 ? tr("Your \(who.account) usage ran out at step \(p.step) of \(p.of)\(at). Everything so far is kept, so it carries on from there\(back).",
                      "Din \(who.account)-användning tog slut vid steg \(p.step) av \(p.of)\(at). Allt hittills är sparat, så den fortsätter därifrån\(back).", "Je \(who.account)-gebruik was op bij stap \(p.step) van \(p.of)\(at). Alles tot nu toe is bewaard, dus het gaat daar verder\(back).")
                 : tr("It stopped at step \(p.step) of \(p.of)\(at). Everything so far is kept, so it carries on from there.",
                      "Den stannade vid steg \(p.step) av \(p.of)\(at). Allt hittills är sparat, så den fortsätter därifrån.", "Het stopte bij stap \(p.step) van \(p.of)\(at). Alles tot nu toe is bewaard, dus het gaat daar verder."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { continueUpdate() } label: { Label(tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken"), systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle()).disabled(!claudeReady || busy)
                Button(tr("Throw it away", "Släng den", "Weggooien")) {
                    guard Self.askThrowAway(update: true) else { return }
                    undoUpdate(p)
                }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
            }
        }
        .card()
    }

    private func restore(_ v: PlanVersion) {
        let root = simeonRoot, py = pythonPath, plan = updatePlan
        restoring = true; restoreNote = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Versions.restore(simeonRoot: root, python: py, plan: plan, version: v.version)
            let rebuilt = r.error == nil ? Versions.rebuild(simeonRoot: root, python: py) : nil
            DispatchQueue.main.async {
                restoring = false
                if let e = r.error ?? rebuilt { updater.errorMessage = e }
                else { restoreNote = tr("Back to version \(v.version). Simeon's page is rebuilt — reload it to see.",
                                        "Tillbaka på version \(v.version). Simeons sida är ombyggd – ladda om den för att se.", "Terug naar versie \(v.version). De pagina van Simeon is opnieuw gemaakt — laad hem opnieuw om het te zien.") }
                loadPlans(); loadHistories()
            }
        }
    }

    private func chooseUpdateSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder]
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.directoryURL = CanvasExporter.lookIn
        if panel.runModal() == .OK, let url = panel.url { updateSource = url.path }
    }

    /// "2026-09-23" → "23 Sep"
    static func niceDate(_ iso: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return iso }
        let g = DateFormatter(); g.locale = Lang.locale; g.setLocalizedDateFormatFromTemplate("d MMM")
        return g.string(from: d)
    }

    // MARK: - step scaffold

    private func step<Content: View>(_ number: Int, _ title: String, _ subtitle: String,
                                     accessory: AnyView? = nil,
                                     @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(Theme.font(15, .bold))
                .foregroundStyle(Theme.onFill)
                .frame(width: 30, height: 30)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: Look.glass ? 15 : 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Theme.font(15, .semibold))
                    .foregroundStyle(Theme.text)
                Text(subtitle)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                content()
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .bottomTrailing) { accessory }
        .card()
    }

    // MARK: - header

    private var header: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 5) {
                HStack(spacing: 8) {
                    Text(onUpdate ? (updateChanging ? tr("Change a plan", "Ändra en plan", "Een plan wijzigen") : tr("Update a plan", "Uppdatera en plan", "Een plan bijwerken")) : onCards ? tr("Make flashcards", "Gör flashcards", "Flashcards maken")
                         : onSummary ? tr("Make a summary", "Gör en sammanfattning", "Maak een samenvatting")
                         : usesAssistant ? tr("Build a study plan", "Bygg en studieplan", "Maak een studieplan") : tr("Build a notebook", "Bygg en anteckningsbok", "Maak een notitieboek"))
                        .font(Theme.font(20, .semibold))
                        .foregroundStyle(Theme.text)
                    if !onCards && !onSummary && !onUpdate { infoButton }
                }
                .padding(.top, 2)
                Text(onUpdate ? (updateChanging
                                 ? tr("What a plan covers, your own words and files, and anything else to change",
                                      "Vad en plan tar upp, dina egna ord och filer, och allt annat att ändra", "Wat een plan behandelt, je eigen woorden en bestanden, en alles wat je verder wilt wijzigen")
                                 : tr("What's new on Canvas, added to a plan you already have, in one press",
                                      "Det som är nytt på Canvas, tillagt i en plan du redan har, med ett tryck", "Wat er nieuw is op Canvas, met één druk toegevoegd aan een plan dat je al hebt"))
                     : onCards ? tr("A deck for one of your plans, to study in Simeon or take to Anki",
                                    "En kortlek till en av dina planer, att plugga i Simeon eller ta till Anki", "Een stapel voor een van je plannen, om te leren in Simeon of mee te nemen naar Anki")
                     : onSummary ? tr("The whole course on a few pages, for the day before the exam",
                                      "Hela kursen på några sidor, för dagen före tentan", "De hele cursus op een paar pagina's, voor de dag voor het tentamen")
                     : usesAssistant ? tr("A few short steps from your Canvas course to a plan you can follow",
                                          "Några korta steg från din Canvas-kurs till en plan du kan följa", "Een paar korte stappen van je Canvas-cursus naar een plan dat je kunt volgen")
                              : tr("Four steps from a Canvas export to a course notebook any AI can read",
                                   "Fyra steg från en Canvas-export till en anteckningsbok om kursen som vilken AI som helst kan läsa", "Vier stappen van een Canvas-export naar een cursusnotitieboek dat elke AI kan lezen"))
                    .font(Theme.font(12.5))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)

            HStack(alignment: .top) {
                backButton
                Spacer()
                // Only when there's something to do about it: not installed, or not signed in.
                // Ready (or still being checked), it says nothing.
                if usesAssistant || onCards || onSummary || onUpdate {
                    if !claudeReady && !checkingClaude { claudePill }
                } else { ollamaPill }
            }
        }
    }

    /// Back to the welcome screen, even while Simeon works: the job carries on in the
    /// background, and its card on the welcome screen leads back to it.
    private var backButton: some View {
        Button { screen = .welcome } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                Text("Simeon").font(Theme.font(13, .medium))
            }
            .foregroundStyle(backHover ? Theme.accent : Look.glass ? Theme.text : Theme.secondary)
            .padding(.vertical, Look.glass ? 7 : 6).padding(.trailing, Look.glass ? 13 : 6).padding(.leading, Look.glass ? 10 : 0)
            .glassOnly(Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { backHover = $0 }
        .help(tr("Back to the home screen", "Tillbaka till startskärmen", "Terug naar het startscherm"))
    }

    private var appSettingsButton: some View {
        Button { showSettings = true } label: {
            Image(systemName: "gearshape").font(.system(size: 15))
                .foregroundStyle(Look.glass ? Theme.text : Theme.secondary)
                .frame(width: Look.glass ? 36 : 30, height: Look.glass ? 36 : 30)
                .glassOnly(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(tr("Settings", "Inställningar", "Instellingen"))
        .accessibilityLabel(tr("Settings", "Inställningar", "Instellingen"))
    }

    /// A newer Simeon is out: one press to see what's in it, and update.
    /// A newer Simeon is out: one press updates it (in the background, then Simeon reopens on the
    /// new version); the little ⓘ beside it shows what's new first.
    private var updatePill: some View {
        HStack(spacing: 4) {
            Button { oneClickUpdate() } label: {
                HStack(spacing: 6) {
                    if updates.installing { ProgressView().controlSize(.mini).tint(Theme.onFill) }
                    else { Image(systemName: "arrow.down.circle.fill").font(Theme.font(11)) }
                    Text(updates.installing ? tr("Updating…", "Uppdaterar…", "Bijwerken…")
                         : updates.installError != nil ? tr("Update didn't finish", "Uppdateringen blev inte klar", "Bijwerken is niet afgerond")
                         : tr("Update now", "Uppdatera nu", "Nu bijwerken")).font(Theme.font(12, .medium))
                }
                .foregroundStyle(Theme.onFill)
                .padding(.vertical, 7).padding(.horizontal, 11)
                .pill(updates.installError != nil ? Theme.warn : Theme.fill)
                .modifier(Glisten())
            }
            .buttonStyle(.plain)
            .disabled(updates.installing)
            .help(updates.installing ? tr("Simeon is updating, and will reopen in a moment. Your plans and progress stay.",
                                          "Simeon uppdateras och öppnas igen om en stund. Dina planer och framsteg finns kvar.", "Simeon wordt bijgewerkt en opent zo meteen weer. Je plannen en voortgang blijven.")
                  : tr("A newer Simeon is out: one click updates it, and it reopens", "En nyare Simeon finns: ett klick uppdaterar, och den öppnas igen", "Er is een nieuwere Simeon: met één klik werk je hem bij, en hij opent weer"))
            Button { showUpdate = true } label: {
                Image(systemName: "info.circle").font(Theme.font(13)).foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
            .help(tr("What's new in it", "Vad som är nytt", "Wat er nieuw in is"))
        }
    }

    /// Just updated: what's in the version he's now on, once.
    @ViewBuilder private var whatsNewSheet: some View {
        if let r = whatsNew {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    SimeonSprite(pixel: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Simeon updated himself", "Simeon har uppdaterat sig själv", "Simeon heeft zichzelf bijgewerkt")).font(Theme.font(16, .semibold)).foregroundStyle(Theme.text)
                        Text(tr("Now \(r.tag). Here's what's new.", "Nu \(r.tag). Här är vad som är nytt.", "Nu \(r.tag). Dit is er nieuw.")).font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
                Divider().overlay(Theme.cardStroke)
                ScrollView { Self.notesView(r.notes.isEmpty ? r.name : r.notes).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                Divider().overlay(Theme.cardStroke)
                HStack { Spacer(); Button(tr("Got it", "Uppfattat", "Begrepen")) { whatsNew = nil }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction) }
                    .padding(16)
            }
            .frame(width: 460, height: 440)
            .background(Backdrop())
        }
    }

    /// Update now, from the pill or the sheet: straight away, unless a job is running (updating
    /// closes Simeon), when the sheet says to wait.
    private func oneClickUpdate() {
        if busy { showUpdate = true; return }
        if updates.installError != nil { showUpdate = true; return }   // stopped once: say why, offer Terminal
        updates.installQuietly(simeonRoot: Updates.home)
    }


    /// What's in the new release, and the button that installs it.
    @ViewBuilder private var updateSheet: some View {
        let r = updates.available
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SimeonSprite(pixel: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.map { tr("Simeon \($0.tag) is out", "Simeon \($0.tag) finns", "Simeon \($0.tag) is uit") }
                         ?? (updates.state == .checking ? tr("Checking for updates", "Letar efter uppdateringar", "Zoeken naar updates")
                             : updates.current == nil ? tr("Updates", "Uppdateringar", "Updates") : tr("You're up to date", "Du har den senaste", "Je bent helemaal bij")))
                        .font(Theme.font(16, .semibold)).foregroundStyle(Theme.text)
                    let have = updates.current ?? tr("an older version", "en äldre version", "een oudere versie")
                    Text(tr("You have \(have).", "Du har \(have).", "Je hebt \(have)."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button(r == nil ? tr("Close", "Stäng", "Sluiten") : tr("Later", "Senare", "Later")) { showUpdate = false }.buttonStyle(SoftButtonStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            Divider().overlay(Theme.cardStroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let r { Self.notesView(r.notes.isEmpty ? r.name : r.notes) }
                    else if case .failed(let why) = updates.state {
                        Text(why).font(Theme.font(12.5)).foregroundStyle(Theme.warn)
                    } else if updates.state == .checking {
                        HStack(spacing: 8) { ProgressView().controlSize(.small)
                            Text(tr("Checking…", "Kontrollerar…", "Controleren…")).font(Theme.font(12.5)).foregroundStyle(Theme.secondary) }
                    } else {
                        Text(tr("Simeon is up to date. When a new version comes out, Update available appears beside Settings.",
                                "Simeon är uppdaterad. När en ny version kommer dyker Uppdatering finns upp bredvid Inställningar.", "Simeon is bijgewerkt. Als er een nieuwe versie uitkomt, verschijnt Update beschikbaar naast Instellingen."))
                            .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            if r != nil {
                Divider().overlay(Theme.cardStroke)
                HStack(spacing: 10) {
                    Button {
                        showUpdate = false
                        updates.installQuietly(simeonRoot: Updates.home)
                    } label: { Label(updates.installing ? tr("Updating…", "Uppdaterar…", "Bijwerken…") : tr("Update now", "Uppdatera nu", "Nu bijwerken"), systemImage: "arrow.down.circle") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(r == nil || busy || updates.installing)
                    if updates.installError != nil {
                        // stopped: the same update in Terminal, where every step shows
                        Button(tr("Update in Terminal instead", "Uppdatera i Terminal i stället", "In plaats daarvan bijwerken in Terminal")) {
                            Updates.install(simeonRoot: Updates.home, prepared: updates.prepared); showUpdate = false
                        }
                        .buttonStyle(SoftButtonStyle())
                    }
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.top, 14)
                Text(busy ? tr("Wait for the build to finish first: updating closes Simeon.",
                               "Vänta tills bygget är klart: uppdateringen stänger Simeon.", "Wacht eerst tot het maken klaar is: bijwerken sluit Simeon.")
                          : updates.installError.map { tr("The update stopped: \($0)", "Uppdateringen stannade: \($0)", "Het bijwerken is gestopt: \($0)") }
                          ?? tr("One click: Simeon updates himself in the background, then closes and opens again on the new version. Every plan and all your progress stay.",
                                "Ett klick: Simeon uppdaterar sig själv i bakgrunden, och stängs sedan och öppnas igen i den nya versionen. Alla planer och dina framsteg finns kvar.", "Eén klik: Simeon werkt zichzelf op de achtergrond bij, sluit dan en opent opnieuw met de nieuwe versie. Elk plan en al je voortgang blijven."))
                    .font(Theme.font(11)).foregroundStyle(updates.installError != nil && !busy ? Theme.warn : Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
            }
        }
        .frame(width: 520, height: r == nil ? 210 : 520)
        .background(Backdrop())
    }

    /// Release notes are Markdown: headings, bullets and paragraphs, with **bold** inside.
    /// Lines wrapped by hand are joined again, as Markdown would, so a sentence reads as one.
    static func notesBlocks(_ md: String) -> [(kind: Character, text: String)] {
        var out: [(kind: Character, text: String)] = []
        var open = false                                    // the last block can take more lines
        for raw in md.replacingOccurrences(of: "\r", with: "").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { open = false; continue }
            if line.hasPrefix("#") {
                out.append(("h", line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))); open = false
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                out.append(("b", String(line.dropFirst(2)))); open = true
            } else if open, let last = out.last {
                out[out.count - 1] = (last.kind, last.text + " " + line)
            } else {
                out.append(("p", line)); open = true
            }
        }
        return out
    }

    static func notesView(_ md: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(notesBlocks(md).enumerated()), id: \.offset) { _, b in
                switch b.kind {
                case "h":
                    Theme.md(b.text).font(Theme.font(14.5, .semibold)).foregroundStyle(Theme.text).padding(.top, 8)
                case "b":
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("•").foregroundStyle(Theme.accent)
                        Theme.md(b.text).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Theme.font(12.5))
                default:
                    Theme.md(b.text).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    /// Settings → Backups: Simeon's page hands the app every save, and it keeps them here.
    /// Asked once, at the top of the home screen: anonymous counts, yes or no (Counts.swift).
    private var countsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Help Simeon get better?", "Vill du hjälpa Simeon att bli bättre?", "Simeon helpen beter te worden?"))
                .font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
            Text(Self.countsWhat).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(tr("Sure, happy to help", "Visst, gärna", "Tuurlijk, graag")) { answerCounts(true) }
                    .buttonStyle(PrimaryButtonStyle())
                Button(tr("No thanks", "Nej tack", "Nee, bedankt")) { answerCounts(false) }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
                Button(tr("What's sent", "Vad som skickas", "Wat er wordt gestuurd")) { Links.open(Links.countsHelp) }
                    .buttonStyle(GlowLinkStyle()).font(Theme.font(11.5))
            }
        }
        .padding(16)
        .frame(maxWidth: 560, alignment: .leading)
        .panel()
    }
    static var countsWhat: String {
        tr("Simeon would love to send Sam (who made him) a few anonymous totals, like \u{201C}a Mac opened Simeon today\u{201D}, \u{201C}a plan got built\u{201D} or \u{201C}flashcards got made\u{201D}. Only Sam sees them, and only to make Simeon better. Never your name, your course, your plans or your progress, and nothing that could tell your Mac from anyone else's. Pinky promise.",
           "Simeon skulle gärna skicka några anonyma summor till Sam (som gjorde honom), som \u{201D}en Mac öppnade Simeon i dag\u{201D}, \u{201D}en plan byggdes\u{201D} eller \u{201D}flashcards gjordes\u{201D}. Bara Sam ser dem, och bara för att göra Simeon bättre. Aldrig ditt namn, din kurs, dina planer eller dina framsteg, och inget som kan skilja din Mac från någon annans. Hand på hjärtat.",
           "Simeon stuurt Sam (die hem gemaakt heeft) graag een paar anonieme totalen, zoals \u{201C}een Mac opende Simeon vandaag\u{201D}, \u{201C}er is een plan gemaakt\u{201D} of \u{201C}er zijn flashcards gemaakt\u{201D}. Alleen Sam ziet ze, en alleen om Simeon beter te maken. Nooit je naam, je vak, je plannen of je voortgang, en niets wat jouw Mac van die van een ander kan onderscheiden. Erewoord.")
    }
    private func answerCounts(_ yes: Bool) {
        Counts.choose(yes); countsOn = yes
        withAnimation(.easeOut(duration: 0.2)) { countsAsking = false }
    }
    /// Settings → Privacy: the same choice, changed any time.
    private var countsSetting: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingLine(tr("Send Sam anonymous counts, to make Simeon better", "Skicka anonyma summor till Sam, för att göra Simeon bättre", "Anonieme totalen naar Sam sturen, om Simeon te verbeteren"),
                        info: Self.countsWhat) {
                SettingSwitch(on: Binding(get: { countsOn }, set: { answerCounts($0) })).disabled(!Counts.canCount)
            }
            HStack(spacing: 14) {
                Button(tr("What's sent", "Vad som skickas", "Wat er wordt gestuurd")) { Links.open(Links.countsHelp) }
                Button(tr("Privacy and terms", "Integritet och villkor", "Privacy en voorwaarden")) { Links.open(Links.privacy) }
            }
            .buttonStyle(GlowLinkStyle()).font(Theme.font(11))
        }
    }

    /// Backups of your progress: always on (AskServer.backupsEnabled), so only when the last one was, and where they are.
    private var backupsSetting: some View {
        SettingLine(tr("Backups", "Säkerhetskopior", "Back-ups"),
                    info: tr("While the app is open, everything you mark on your study page is copied to this Mac too, with a copy for each of the last two weeks. If your browser's data is ever cleared, your study page offers to put it all back. Nothing leaves your Mac.",
                             "Medan appen är öppen kopieras allt du rättar på din studiesida till den här Macen också, med en kopia för var och en av de senaste två veckorna. Om webbläsarens data någon gång rensas erbjuder din studiesida att lägga tillbaka allt. Inget lämnar din Mac.",
                             "Zolang de app open is, wordt alles wat je op je studiepagina nakijkt ook naar deze Mac gekopieerd, met een kopie voor elke dag van de laatste twee weken. Worden de gegevens van je browser ooit gewist, dan biedt je studiepagina aan om alles terug te zetten. Niets verlaat je Mac."),
                    status: ask.lastBackup.map { at in
                        tr("Last backup: \(at.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Lang.locale))).",
                           "Senaste säkerhetskopia: \(at.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Lang.locale))).",
                           "Laatste back-up: \(at.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Lang.locale))).") }
                        ?? tr("On, whenever your study page is open.", "På, när din studiesida är öppen.", "Aan, als je studiepagina open is."),
                    tone: ask.lastBackup == nil ? Theme.secondary : Theme.good) {
            Button(tr("Show backups", "Visa säkerhetskopior", "Back-ups tonen")) {
                try? FileManager.default.createDirectory(at: Backups.dir, withIntermediateDirectories: true)
                NSWorkspace.shared.open(Backups.dir)
            }
            .buttonStyle(QuietButtonStyle())
        }
    }

    /// Settings → Updates: which version this is, a check now, and the automatic check.
    private var updatesSetting: some View {
        // updates aren't optional: every copy keeps up, so nobody is left on an old one
        let status: String?, tone: Color
        switch updates.state {
        case .checking: status = tr("Checking…", "Kontrollerar…", "Controleren…"); tone = Theme.secondary
        case .upToDate: status = tr("You have the latest Simeon.", "Du har den senaste Simeon.", "Je hebt de nieuwste Simeon."); tone = Theme.good
        case .available(let r): status = tr("\(r.tag) is out.", "\(r.tag) finns.", "\(r.tag) is uit."); tone = Theme.accent
        case .failed(let why): status = why; tone = Theme.warn
        case .idle: status = nil; tone = Theme.secondary
        }
        return SettingLine(tr("Updates", "Uppdateringar", "Updates") + " · " + (updates.current ?? tr("version unknown", "okänd version", "versie onbekend")),
                           info: tr("Simeon keeps himself up to date. When he opens, and every 15 minutes while he's open, he asks GitHub, where he's published, for the newest version, and updates himself when you're not using him: when you quit him, or after a while in the background. Your plans and progress stay. Nothing about you or your Mac is sent.",
                                    "Simeon håller sig själv uppdaterad. När han öppnas, och var 15:e minut medan han är öppen, frågar han GitHub, där han publiceras, efter den senaste versionen, och uppdaterar sig själv när du inte använder honom: när du avslutar honom, eller efter en stund i bakgrunden. Dina planer och framsteg finns kvar. Inget om dig eller din Mac skickas.",
                                    "Simeon houdt zichzelf bij. Als hij opent, en elk kwartier zolang hij open is, vraagt hij GitHub, waar hij wordt gepubliceerd, naar de nieuwste versie, en werkt hij zichzelf bij als je hem niet gebruikt: als je hem afsluit, of na een tijdje op de achtergrond. Je plannen en voortgang blijven. Er wordt niets over jou of je Mac verstuurd."),
                           status: status, tone: tone) {
            HStack(spacing: 6) {
                if case .available = updates.state {
                    Button(tr("See what's new…", "Se vad som är nytt…", "Bekijk wat er nieuw is…")) { showSettings = false; showUpdate = true }.buttonStyle(QuietButtonStyle())
                } else {
                    Button(tr("Check now", "Kontrollera nu", "Nu controleren")) { updates.check(simeonRoot: Updates.home) }
                        .buttonStyle(QuietButtonStyle()).disabled(updates.state == .checking)
                }
                Button(tr("All updates", "Alla uppdateringar", "Alle updates")) { showSettings = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showChangelog = true } }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var infoButton: some View {
        Button { showInfo = true } label: {
            Image(systemName: "info.circle")
                .font(Theme.font(15))
                .foregroundStyle(Theme.secondary)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showInfo, arrowEdge: .bottom) { infoPopover }
    }

    private var infoPopover: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                Text(tr("About Simeon", "Om Simeon", "Over Simeon"))
                    .font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
            }
            Theme.md(tr("Simeon builds a **plan** from a Canvas course with **\(who.name)**, \(who.onAccount): the days up to the exam, past-paper questions with model answers, and a timed mock.",
                                       "Simeon bygger en **plan** från en Canvas-kurs med **\(who.name)**, \(who.onAccount): dagarna fram till tentan, frågor från gamla tentor med lösningsförslag, och en provtenta på tid.", "Simeon maakt een **plan** van een Canvas-cursus met **\(who.name)**, \(who.onAccount): de dagen tot het tentamen, vragen uit oude tentamens met modelantwoorden, en een getimed proeftentamen."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            Theme.md(tr("He reads the **whole course**: every lecture slide, PDF and past paper, and your own notes and files if you add them. So the plan is built from what your course actually teaches and asks, not from general knowledge.",
                                       "Han läser **hela kursen**: varje föreläsningsslide, PDF och gammal tenta, och dina egna anteckningar och filer om du lägger till dem. Så planen byggs utifrån det din kurs faktiskt lär ut och frågar, inte från allmänkunskap.", "Hij leest de **hele cursus**: elke collegeslide, pdf en elk oud tentamen, en je eigen aantekeningen en bestanden als je die toevoegt. Zo wordt het plan gemaakt van wat je cursus echt behandelt en vraagt, niet van algemene kennis."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "hammer.fill").font(Theme.font(10))
                Text(tr("Still in development — features and output may change.", "Fortfarande under utveckling – funktioner och resultat kan ändras.", "Nog in ontwikkeling — functies en resultaten kunnen veranderen."))
            }
            .font(Theme.font(11)).foregroundStyle(Theme.secondary)
        }
        .padding(16)
        .frame(width: 340)
    }

    private var ollamaPill: some View {
        Button { showOllama = true } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(status.checking ? Theme.secondary : (status.ready ? Theme.good : Theme.warn))
                    .frame(width: 8, height: 8)
                Text(status.checking ? tr("Checking…", "Kontrollerar…", "Controleren…") : (status.ready ? tr("Ollama ready", "Ollama redo", "Ollama klaar") : tr("Ollama offline", "Ollama offline", "Ollama offline")))
                    .font(Theme.font(12, .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 7).padding(.horizontal, 11)
            .panel(Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showOllama, arrowEdge: .bottom) { ollamaPopover }
    }

    // MARK: - step 1: course folder

    /// Canvas first: getting the course from Canvas is the way in. An export already on
    /// the Mac (a zip, or a folder) is the second way, and once there is one it shows,
    /// with Canvas a click away to fetch it again.
    private var courseCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            if courseName == nil {
                HStack(spacing: 10) {
                    Button { highlightBuild = false; canvasJob.open(host: canvasHost, course: nil, for: .build) } label: {
                        Label(tr("Get the course from Canvas", "Hämta kursen från Canvas", "Haal de cursus uit Canvas"), systemImage: "square.and.arrow.down")
                            .fixedSize()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .fixedSize()
                    .disabled(busy)
                    .overlay(StartHere(on: highlightBuild))
                    Text(tr("Signs in to \(canvasHost) here, no extension needed.", "Loggar in på \(canvasHost) här, utan tillägg.", "Logt hier in bij \(canvasHost), geen extensie nodig."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)       // wraps rather than cut off
                    Spacer(minLength: 0)
                }
                DropZone(title: tr("Or drop an export you already have", "Eller släpp en export du redan har", "Of zet een export neer die je al hebt"),
                         hint: tr("The course's .zip or its folder, or click to choose", "Kursens .zip eller dess mapp, eller klicka för att välja", "De .zip van de cursus of de map, of klik om te kiezen"),
                         compact: true, refusal: exportRefusal, accepts: Drops.export, choose: chooseSource) { sourceDir = $0[0].path }
                    .disabled(busy)
            } else {
                chooseCard.overlay(StartHere(on: highlightBuild))
                    .fileDrop(accepts: Drops.export) { sourceDir = $0[0].path }
                    .disabled(busy)
                HStack(spacing: 7) {
                    Button { canvasJob.open(host: canvasHost, course: nil, for: .build) } label: {
                        Label(tr("Get it again from Canvas", "Hämta den igen från Canvas", "Haal hem opnieuw uit Canvas"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(busy)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var exportRefusal: String {
        tr("That isn't a course export: drop its .zip or folder.", "Det är ingen kursexport: släpp dess .zip eller mapp.", "Dat is geen cursusexport: zet de .zip of de map neer.")
    }

    private var chooseCard: some View {
        Button { chooseSource() } label: {
            HStack(spacing: 12) {
                Image(systemName: courseName == nil ? "folder.badge.plus"
                      : sourceDir.lowercased().hasSuffix(".zip") ? "doc.zipper" : "folder.fill")
                    .font(Theme.font(20))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                Text(courseName ?? tr("Choose a course export…", "Välj en kursexport…", "Kies een cursusexport…"))
                    .font(Theme.font(14))
                    .foregroundStyle(courseName == nil ? Theme.secondary : Theme.text)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(courseName == nil ? tr("Choose", "Välj", "Kiezen") : tr("Change", "Byt", "Wijzigen"))
                    .font(Theme.font(13, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.cardStroke))
        }
        .buttonStyle(.plain)
    }

    // MARK: - step 2: processing method

    private var modeToggle: some View {
        segTrack {
            segButton(tr("Text only", "Bara text", "Alleen tekst"), selected: !visionMode) { visionMode = false; refresh() }
            segButton(tr("Vision", "Bild", "Vision"), selected: visionMode) { visionMode = true; refresh() }
        }
        .opacity(runner.isRunning ? 0.5 : 1)
        .allowsHitTesting(!runner.isRunning)
    }

    /// A switch between two or three choices: the choices in a bordered track, the one
    /// that's on filled — so it reads as a switch and not as loose words beside a button.
    private func segTrack<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 2) { content() }
            .padding(3)
            .panel(RoundedRectangle(cornerRadius: Look.glass ? 17 : 9, style: .continuous), fill: Theme.bg, stroke: Theme.stroke2)
            .fixedSize()
    }

    private func segButton(_ title: String, selected: Bool,
                           _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Only the colours fade: an animation on the whole button also moved the word
            // when the page around it changed, so it flew up or down on every switch.
            Text(title)
                .font(Theme.font(12.5, .medium))
                .animation(.easeOut(duration: 0.12)) {
                    $0.foregroundStyle(selected ? Theme.onFill : Theme.text.opacity(0.8))
                }
                .padding(.vertical, 6).padding(.horizontal, 14)
                .background {
                    RoundedRectangle(cornerRadius: Look.glass ? 14 : 6, style: .continuous)
                        .animation(.easeOut(duration: 0.12)) {
                            $0.foregroundStyle(selected ? Theme.fill : Color.clear)
                        }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var visionModelMenu: some View {
        Menu {
            visionModelMenuItems
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "eye").font(Theme.font(12))
                Text(visionModel.isEmpty ? tr("Pick a vision model", "Välj en bildmodell", "Kies een visionmodel") : visionModel)
                    .font(Theme.font(13, .medium))
                Image(systemName: "chevron.up.chevron.down").font(Theme.font(9))
            }
            .foregroundColor(Theme.text)
            .padding(.vertical, 7).padding(.horizontal, 12)
            .panel(radius: Look.glass ? Theme.radius.button : 7, stroke: Theme.stroke2)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(Theme.text)
        .fixedSize()
    }

    // MARK: - step 3: model(s)

    @ViewBuilder private var modelStepContent: some View {
        if visionMode {
            VStack(alignment: .leading, spacing: 12) {
                labeledMenu(tr("Text model — writes the summaries & concepts", "Textmodell – skriver sammanfattningar och begrepp", "Tekstmodel — schrijft de samenvattingen en concepten"), textModelMenu)
                labeledMenu(tr("Vision model — reads each slide as an image", "Bildmodell – läser varje slide som en bild", "Visionmodel — leest elke slide als afbeelding"), visionModelMenu)
            }
        } else {
            HStack { textModelMenu; Spacer() }
        }
    }

    private func labeledMenu<M: View>(_ label: String, _ menu: M) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.font(11, .medium)).foregroundStyle(Theme.secondary)
            HStack { menu; Spacer() }
        }
    }

    private var textModelMenu: some View {
        Menu {
            textModelMenuItems
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "cpu").font(Theme.font(12))
                Text(model.isEmpty ? tr("Pick a model", "Välj en modell", "Kies een model") : model)
                    .font(Theme.font(13, .medium))
                Image(systemName: "chevron.up.chevron.down").font(Theme.font(9))
            }
            .foregroundColor(Theme.text)
            .padding(.vertical, 7).padding(.horizontal, 12)
            .panel(radius: Look.glass ? Theme.radius.button : 7, stroke: Theme.stroke2)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(Theme.text)
        .fixedSize()
    }

    // MARK: - step 4: actions

    private var actionRow: some View {
        HStack(spacing: 12) {
            if runner.isRunning {
                Button { runner.cancel() } label: { Text(tr("Cancel", "Avbryt", "Annuleren")) }
                    .buttonStyle(SoftButtonStyle())
                ProgressView().controlSize(.small)
            } else {
                Button { build() } label: { Label(tr("Build Vault", "Bygg vault", "Vault maken"), systemImage: "sparkles") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canBuild)
                    .keyboardShortcut(.return, modifiers: [.command])
                if let out = runner.outputPath {
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: out)) } label: {
                        Label(tr("Open Vault", "Öppna vault", "Vault openen"), systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(SoftButtonStyle())
                }
            }
            Spacer()
        }
    }

    private var outputAccessory: some View {
        Button { showOutput = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder").font(Theme.font(11))
                Text(tr("Output folder", "Utmapp", "Uitvoermap"))
                    .font(Theme.font(11.5, .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.secondary)
            .padding(.vertical, 5).padding(.horizontal, 10)
            .background(Theme.inset, in: Capsule())
            .overlay(Capsule().stroke(Theme.cardStroke))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showOutput, arrowEdge: .bottom) { outputPopover }
    }

    private var outputPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Output settings", "Utdata", "Uitvoerinstellingen")).font(Theme.font(14, .semibold))
                .foregroundStyle(Theme.text)
            settingField(tr("Save vaults to", "Spara vaults i", "Vaults opslaan in"), $outputDir, files: false)
            Text(tr("A new vault folder is created here for each course you build.", "En ny vault-mapp skapas här för varje kurs du bygger.", "Voor elke cursus die je maakt, komt hier een nieuwe vaultmap."))
                .font(Theme.font(11)).foregroundStyle(Theme.secondary)
        }
        .padding(16)
        .frame(width: 400)
    }

    /// Which screen a job belongs to, so its bar can lead back there from anywhere else.
    private func screenFor(_ k: BackgroundWork.Kind?) -> Screen? {
        switch k {
        case .export?: return canvasJob.target == .update ? .update : .build
        case .build?, .vault?: return .build
        case .update?: return .update
        case .cards?, .topics?: return .cards
        case .summary?: return .summary
        case nil: return nil
        }
    }
    private var workScreen: Screen? { screenFor(work.kind) }
    /// A run is on, or just ended, with the job done: the game stays till then, and the report waits, so nothing moves under it.
    private var gameOn: Bool { gamePlaying || gameLingers }
    /// The log is for someone who goes looking (⌥-click on the job's card, or Advanced), or for working out why a job failed.
    private var activityShown: Bool {
        let failed = onUpdate ? updater.errorMessage : onSummary ? digest.errorMessage : onCards ? deck.errorMessage : claude.errorMessage
        return !activeLog.isEmpty && (logOffered || advancedOffered || failed != nil)
    }
    /// One job, the same on all four screens: the card, with the report once it's done, and the game while it isn't.
    @ViewBuilder private func jobPanel(_ kind: BackgroundWork.Kind, running: Bool, report: String?, summary: String, detail: String,
                                       openTitle: String, onOpen: @escaping () -> Void, onStop: @escaping () -> Void,
                                       onPause: (() -> Void)? = nil,
                                       another: String, onAnother: @escaping () -> Void, check: PlanCheck.Result? = nil) -> some View {
        let notChecked = check.flatMap { $0.ok ? nil : PlanCheck.title($0.things) }
        WaitCard(work: work, kind: kind, running: running, summary: summary, detail: detail, canOpen: simeonPage != nil,
                 openTitle: openTitle, onOpen: onOpen, onStop: onStop, onPause: onPause, another: another, onAnother: onAnother,
                 report: gameOn ? nil : report.map { AnyView(reportBody($0)) }, doneTitle: running ? nil : notChecked)
            .contentShape(Rectangle())
            .onTapGesture {
                guard NSEvent.modifierFlags.contains(.option) else { return }
                logOffered.toggle(); showLog = logOffered
            }
        if running || gameOn {
            PlayWhileYouWait(ready: report != nil, readyTitle: notChecked ?? kind.doneTitle, playing: $gamePlaying)
        }
    }

    /// The job's own card is on screen (WaitCard): the bar would say it twice.
    private var waitCardShown: Bool {
        switch (work.kind ?? work.finished?.kind, screen) {
        case (.build?, .build): return usesAssistant && (claude.isRunning || claude.report != nil)
        case (.update?, .update): return updater.isRunning || updater.report != nil
        case (.cards?, .cards): return deckJob == .cards && (deck.isRunning || deck.report != nil)
        case (.summary?, .summary): return digest.isRunning || digest.report != nil
        default: return false
        }
    }
    /// …running, or just finished
    private var barScreen: Screen? { screenFor(work.kind ?? work.finished?.kind) }
    private func goToWork() {
        guard let s = barScreen else { return }
        screen = s
        if s == .update || s == .cards || s == .summary { loadPlans(); loadHistories() }
    }

    /// What the job itself last said, under the bar.
    private var workDetail: String {
        switch work.kind {
        case .export?: return canvasJob.progress
        case .build?: return claude.stageLabel
        case .vault?: return runner.stageLabel
        case .update?: return updater.stageLabel
        case .cards?, .topics?: return deck.stageLabel
        case .summary?: return digest.stageLabel
        case nil: return ""
        }
    }

    /// Pause a build or an update (the bar's Pause): kept, to continue later.
    private func pauseWork() {
        switch work.kind {
        case .build?: claude.pause()
        case .update?: updater.pause()
        default: stopWork()
        }
    }

    private func stopWork() {
        switch work.kind {
        case .export?: canvasJob.stop()
        case .build?: claude.cancel()
        case .vault?: runner.cancel()
        case .update?: updater.cancel()
        case .cards?, .topics?: deck.cancel()
        case .summary?: digest.cancel()
        case nil: break
        }
    }

    /// The job's card on `here`: in full on its own screen, with a Show button elsewhere.
    /// A Canvas export that failed says so where it was started, with another go.
    @ViewBuilder private func workCards(on here: Screen) -> some View {
        if let why = canvasJob.failure, here == .welcome || here == (canvasJob.target == .update ? .update : .build) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Text(tr("The course didn't come from Canvas", "Kursen kom inte från Canvas", "De cursus kwam niet uit Canvas"))
                        .font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
                }
                Text(why).font(Theme.font(12)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(tr("Try again", "Försök igen", "Probeer opnieuw")) {
                        let t = canvasJob.target
                        canvasJob.dismissFailure()
                        if t == .update { canvasJob.open(host: updateHistory?.canvasHost ?? canvasHost, course: updateHistory?.canvasCourse, for: .update) }
                        else { canvasJob.open(host: canvasHost, course: nil, for: .build) }
                    }.buttonStyle(SoftButtonStyle())
                    Button(tr("Dismiss", "Stäng", "Sluiten")) { canvasJob.dismissFailure() }.buttonStyle(QuietButtonStyle())
                    Spacer()
                }
            }
            .padding(12)
            .background(Theme.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
        // an export that came, but not whole: said where it was started, the plan going ahead on the rest (review D-2)
        if let what = canvasJob.missing, here == .welcome || here == (canvasJob.missingFor == .update ? .update : .build) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Text(tr("Part of the course didn't come from Canvas", "En del av kursen kom inte från Canvas", "Een deel van de cursus kwam niet uit Canvas"))
                        .font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
                }
                Text(what).font(Theme.font(12)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(tr("Dismiss", "Stäng", "Sluiten")) { canvasJob.missing = nil }.buttonStyle(QuietButtonStyle())
                    Spacer()
                }
            }
            .padding(12)
            .background(Theme.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// Signed out: by what it said, or because the check after the failure says so.
    private func isSignedOut(_ err: String) -> Bool {
        Assistant.signedOut(err) || (claudeBin != nil && !claudeSignedIn && !checkingClaude)
    }

    /// A failure, said plainly, with the way out as buttons when there is one, and always
    /// copyable: to search for it, or send it to whoever is helping.
    private func errorRow(_ err: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                VStack(alignment: .leading, spacing: 4) {
                    Text(claude.stoppedForUsage && err == claude.errorMessage ? tr("Your usage ran out", "Din användning tog slut", "Je gebruik is op")
                         : isSignedOut(err) ? tr("\(who.name) is signed out", "\(who.name) är utloggat", "\(who.name) is uitgelogd")
                         : Assistant.tooOld(err) ? tr("\(who.name) needs updating", "\(who.name) behöver uppdateras", "\(who.name) moet worden bijgewerkt")
                         : tr("Simeon had to stop", "Simeon fick stanna", "Simeon moest stoppen"))
                        .font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    Text(err).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { copyError(err) } label: { Label(tr("Copy", "Kopiera", "Kopiëren"), systemImage: "doc.on.doc") }
                    .buttonStyle(QuietButtonStyle())
                    .help(tr("Copy the error and what happened just before it", "Kopiera felet och det som hände precis innan", "Kopieer de fout en wat er net daarvoor gebeurde"))
            }
            if isSignedOut(err) { signedOutFix }
            // Claude Code (or Codex) older than the model chosen: the ways out, as buttons
            else if Assistant.tooOld(err) { tooOldFix }
        }
        .padding(12)
        .background(Theme.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private func copyError(_ err: String) {
        let log = activeLog.suffix(40).map(\.text).joined(separator: "\n")
        let about = "Simeon \(updates.current ?? "") · \(who.name) \(claudeVersion ?? "")"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(err + "\n\n" + about + (log.isEmpty ? "" : "\n\n" + log), forType: .string)
    }

    @ViewBuilder private var signedOutFix: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Sign in again: your browser opens, and Simeon notices when you're done. Then start once more. Nothing you've done is lost.",
                    "Logga in igen: webbläsaren öppnas, och Simeon märker när du är klar. Börja sedan om. Inget du har gjort försvinner.", "Log opnieuw in: je browser opent, en Simeon merkt wanneer je klaar bent. Start dan nog eens. Niets van wat je hebt gedaan gaat verloren."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let bin = claudeBin {
                    Button(tr("Sign in…", "Logga in…", "Inloggen…")) { who.openSignIn(bin) }.buttonStyle(PrimaryButtonStyle())
                }
                Button(tr("Signed in: check again", "Inloggad: kontrollera igen", "Ingelogd: opnieuw controleren")) { findClaude() }
                    .buttonStyle(SoftButtonStyle())
                if checkingClaude { ProgressView().controlSize(.small) }
                else if claudeReady { Label(tr("Signed in", "Inloggad", "Ingelogd"), systemImage: "checkmark.circle.fill").font(Theme.font(12)).foregroundStyle(Theme.good) }
            }
            InstallProgress(who: who)
        }
    }

    @ViewBuilder private var tooOldFix: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(who == .claude && claudeBin.map(Assistant.isDesktopCopy) == true
                 ? tr("Your Claude Code is older than the model it was asked to use. It's the one inside the Claude app, so update the Claude app (Claude, then Check for Updates), then check again. Or build with the default model, which any version can use.",
                      "Ditt Claude Code är äldre än modellen det ombads använda. Det är det som finns i Claude-appen, så uppdatera Claude-appen (Claude och sedan Sök efter uppdateringar) och kontrollera sedan igen. Eller bygg med standardmodellen, som alla versioner kan använda.", "Je Claude Code is ouder dan het model dat hij moest gebruiken. Het is die in de Claude-app, dus werk de Claude-app bij (Claude, dan Zoek naar updates), en controleer het opnieuw. Of maak het plan met het standaardmodel, dat elke versie kan gebruiken.")
                 : tr("Your \(who.name) is older than the model it was asked to use. Update it, then check again. Or build with its default model, which any version can use.",
                      "Ditt \(who.name) är äldre än modellen det ombads använda. Uppdatera det och kontrollera sedan igen. Eller bygg med dess standardmodell, som alla versioner kan använda.", "Je \(who.name) is ouder dan het model dat hij moest gebruiken. Werk hem bij, en controleer het opnieuw. Of maak het plan met zijn standaardmodel, dat elke versie kan gebruiken."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let bin = claudeBin {
                    Button(who == .claude && Assistant.isDesktopCopy(bin)
                           ? tr("Update the Claude app", "Uppdatera Claude-appen", "Werk de Claude-app bij")
                           : tr("Update \(who.name)", "Uppdatera \(who.name)", "\(who.name) bijwerken")) { who.openUpdate(bin) }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Button(tr("Updated: check again", "Uppdaterat: kontrollera igen", "Bijgewerkt: opnieuw controleren")) { findClaude() }
                    .buttonStyle(SoftButtonStyle())
                if !claudeModel.isEmpty {
                    Button(tr("Use the default model", "Använd standardmodellen", "Gebruik het standaardmodel")) { claudeModel = "" }
                        .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private var activity: some View {
        DisclosureGroup(isExpanded: $showLog) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(activeLog) { line in
                            Text(line.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                }
                .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 190)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cardStroke))
                .onChange(of: activeLog.count) { _, _ in
                    if let last = activeLog.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .padding(.top, 6)
        } label: {
            Text(tr("Activity", "Aktivitet", "Activiteit"))
                .font(Theme.font(13, .medium))
                .foregroundStyle(Theme.secondary)
        }
        .tint(Theme.secondary)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 11) {
            Divider().overlay(Theme.cardStroke)
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Button { openSimeon() } label: {
                    Text(hasChrome ? tr("Open Simeon in Chrome", "Öppna Simeon i Chrome", "Open Simeon in Chrome") : tr("Open Simeon", "Öppna Simeon", "Open Simeon"))
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(simeonPage == nil)
                Text(simeonPage == nil
                     ? tr("No Simeon.html in the Simeon folder yet — its path is in Settings.",
                          "Ingen Simeon.html i Simeon-mappen än – sökvägen finns i Inställningar.", "Nog geen Simeon.html in de Simeon-map — het pad staat in Instellingen.")
                     : tr("Chrome is how Simeon is meant to be used for now.", "Simeon är tänkt att användas i Chrome för tillfället.", "Chrome is voorlopig de manier om Simeon te gebruiken."))
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.secondary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Image(systemName: usesAssistant || onCards || onSummary ? "person.crop.circle" : "lock.fill").font(Theme.font(9))
                Text(usesAssistant || onCards || onSummary
                     ? who.aiLine
                     : tr("Runs locally with Ollama — nothing leaves your Mac.", "Körs lokalt med Ollama – inget lämnar din Mac.", "Draait lokaal met Ollama — niets verlaat je Mac."))
                Spacer()
            }
            .font(Theme.font(11))
            .foregroundStyle(Theme.secondary.opacity(0.85))
        }
    }

    /// The local model is off the main path now: the only way in is Settings. This is the
    /// way out again, so it is never something you are stuck in.
    private var localNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "cpu").font(Theme.font(11))
            Text(tr("Building a course notebook with a local model.", "Bygger en anteckningsbok om kursen med en lokal modell.", "Een cursusnotitieboek maken met een lokaal model.")).font(Theme.font(12))
            Button(tr("Use Claude Code", "Använd Claude Code", "Gebruik Claude Code")) { engine = "claude" }
                .buttonStyle(QuietButtonStyle())
                .disabled(busy)
            Spacer()
        }
        .foregroundStyle(Theme.secondary)
        .padding(.vertical, 9).padding(.horizontal, 13)
        .panel(radius: Theme.radius.button)
    }

    /// What --effort does, in the CLI's own words plus what it means for a subject.
    static var efforts: [(String, String)] { [
        ("low",    tr("quickest, least checking", "snabbast, minst kontroll", "het snelst, het minst controleren")),
        ("medium", tr("a middle setting", "ett mellanläge", "een middenstand")),
        ("high",   tr("thinks longer before acting", "tänker längre innan den agerar", "denkt langer na voor hij iets doet")),
        ("xhigh",  tr("slower still", "ännu långsammare", "nog langzamer")),
        ("max",    tr("as thorough as it gets", "så noggrant det går", "zo grondig als het kan")),
    ] }
    /// An effort level as a word: "High", "Hög".
    static func effortName(_ level: String) -> String {
        if Lang.isSwedish { return ["low": "Låg", "medium": "Medel", "high": "Hög", "xhigh": "Mycket hög", "max": "Max"][level] ?? level.capitalized }
        if Lang.isDutch { return ["low": "Laag", "medium": "Gemiddeld", "high": "Hoog", "xhigh": "Zeer hoog", "max": "Max"][level] ?? level.capitalized }
        return level.capitalized
    }

    /// The model a job runs. Out of Advanced it's always the everyday one, whatever was picked there once: the newest
    /// Sonnet (Assistant.claudeEveryday), or Codex's everyday model; in Advanced, the one picked, the everyday one when
    /// none is. Never Claude Code's own default, which on a Max plan is Opus. Ollama's is the one chosen in Settings.
    private var buildModel: String {
        if who == .ollama { return claudeModel }
        return advanced && !claudeModel.isEmpty ? claudeModel : everydayModel
    }
    /// The same for a job about to start, with Claude Code looked at again: it may have updated since Simeon opened, with a
    /// newer Sonnet in it (Assistant.claudeJobModel). The list on screen catches up in the background.
    private func jobModel(_ bin: String) -> String {
        guard who == .claude, !advanced || claudeModel.isEmpty else { return buildModel }
        let now = who.stillThere(bin)
        DispatchQueue.global(qos: .utility).async {
            let ver = Assistant.version(now), models = Assistant.claude.availableModels(now)
            DispatchQueue.main.async { if who == .claude && claudeBin == bin { claudeBin = now; claudeVersion = ver; modelChoices = models } }
        }
        return Assistant.claudeJobModel(now)
    }
    /// How long it thinks: only what Advanced picked, and only in Advanced; else the assistant's own default.
    private var buildEffort: String { advanced && who.offersEffort ? claudeEffort : "" }
    private var everydayModel: String {
        switch who {
        case .claude: return Assistant.claudeEveryday(modelChoices)
        case .codex: return Assistant.codexEveryday(modelChoices)
        case .ollama: return claudeModel
        }
    }
    private var codexEverydayName: String? { who == .ollama ? nil : everydayName }
    /// The everyday model by name ("Sonnet 5.5"), or nil when there's none to name.
    private var everydayName: String? {
        let id = everydayModel
        guard !id.isEmpty else { return nil }
        return modelChoices.first { $0.0 == id }?.1 ?? Assistant.modelName(id)
    }
    /// What this build runs that uses much more of the student's usage than a Quick build, each named.
    private var heavyChoices: [String] {
        guard advanced else { return [] }
        var out: [String] = []
        if who != .ollama, Assistant.heavyModel(buildModel) { out.append(Assistant.modelName(buildModel)) }
        if Assistant.heavyEffort(buildEffort) { out.append(tr("\(Self.effortName(buildEffort)) effort", "\(Self.effortName(buildEffort)) ansträngning", "\(Self.effortName(buildEffort)) inspanning")) }
        if extraChecks { out.append(tr("Extra checks", "Extra kontroller", "Extra controles")) }
        if lectureByLecture { out.append(tr("Lecture by lecture", "Föreläsning för föreläsning", "College voor college")) }
        return out
    }
    /// A build or update done: Advanced and its heavy options go off, so the next one is light unless chosen again.
    /// The model and effort picked stay remembered, used only when Advanced is opened again.
    private func heavyOff() { advanced = false; extraChecks = false; lectureByLecture = false }
    /// Quick on and Advanced off: the course, the focus box and Build my plan.
    private var quickMode: Bool { quick && !advanced }
    private var buildSteps: [BuildStep] { BuildStep.steps(quick: quickMode, advanced: advanced) }
    /// The mode changed: keep the place, but Quick with no course yet starts at the course.
    /// Quick, Step by step or Advanced chosen: keep the place, but a card the student hasn't seen yet opens
    /// (a course chosen in Quick, then Step by step, opens Your exam) rather than showing done.
    private func fitFlow(from was: (quick: Bool, advanced: Bool)) {
        flow.fit(from: was, quick: quickMode, advanced: advanced)
        if quickMode && courseName == nil && flow.open != .course { flow = BuildFlow() }
    }
    /// What the default is called in the list: the everyday model by name, recommended.
    private var defaultModelLabel: String {
        if let n = everydayName {
            return tr("\(n), the everyday model (recommended)", "\(n), vardagsmodellen (rekommenderas)", "\(n), het alledaagse model (aanbevolen)")
        }
        return tr("\(who.name)'s default", "\(who.name)s standard", "standaard van \(who.name)")
    }
    /// The small heading over a drop-down.
    private func dropCaption(_ s: String) -> some View {
        Text(s.uppercased()).font(Theme.font(10, .semibold)).tracking(0.8).foregroundStyle(Theme.secondary)
    }
    private var effortBlurb: String {
        let m = claudeModel.isEmpty
            ? (everydayName.map { n in who == .codex
                ? tr("\(n) is ChatGPT's everyday model: smart, and easy on your usage. Right for most courses.",
                     "\(n) är ChatGPT:s vardagsmodell: smart, och snål med din användning. Rätt för de flesta kurser.", "\(n) is het alledaagse model van ChatGPT: slim, en zuinig met je gebruik. Goed voor de meeste cursussen.")
                : tr("\(n) is Claude's everyday model: careful enough for nearly every course, and easy on your usage. Quick and Step by step always use it.",
                     "\(n) är Claudes vardagsmodell: noggrann nog för nästan varje kurs, och snål med din användning. Snabb och Steg för steg använder alltid den.", "\(n) is het alledaagse model van Claude: zorgvuldig genoeg voor bijna elke cursus, en zuinig met je gebruik. Snel en Stap voor stap gebruiken het altijd.") }
               ?? tr("The model is whatever \(who.name) is set to.", "Modellen är den som \(who.name) är inställt på.", "Het model is wat \(who.name) ingesteld heeft."))
            : Assistant.heavyModel(claudeModel)
              ? tr("\(Assistant.modelName(claudeModel)) reads most carefully, but uses several times as much of your \(who.account) usage as \(everydayName ?? "Sonnet"): a whole week's allowance can go on one big course.",
                   "\(Assistant.modelName(claudeModel)) läser noggrannast, men använder flera gånger så mycket av din \(who.account)-användning som \(everydayName ?? "Sonnet"): en hel veckas kvot kan gå åt på en stor kurs.", "\(Assistant.modelName(claudeModel)) leest het zorgvuldigst, maar gebruikt meerdere keren zoveel van je \(who.account)-gebruik als \(everydayName ?? "Sonnet"): een hele week aan tegoed kan opgaan aan één grote cursus.")
              : tr("\(Assistant.modelName(claudeModel)) is quicker and usually enough for a course that is mostly text.",
                   "\(Assistant.modelName(claudeModel)) är snabbare och räcker oftast för en kurs som mest är text.", "\(Assistant.modelName(claudeModel)) is sneller en meestal genoeg voor een cursus die vooral tekst is.")
        guard who.offersEffort else { return m }
        let e = claudeEffort.isEmpty
            ? tr("Effort is \(who.name)'s default.", "Ansträngningen är \(who.name)s standard.", "De inspanning is de standaard van \(who.name).")
            : tr("Effort is how long it thinks before acting: higher is slower and uses more of your \(who.account) usage at every step.",
                 "Ansträngning är hur länge den tänker innan den agerar: högre är långsammare och använder mer av din \(who.account)-användning i varje steg.", "Inspanning is hoe lang hij nadenkt voor hij iets doet: hoger is langzamer en gebruikt bij elke stap meer van je \(who.account)-gebruik.")
        return m + " " + e
    }

    /// Quick asks for the course, and what to focus on if anything; Step by step adds the exam, your aim and your own
    /// files; Advanced the model, effort and the heavy options, in red, and turns itself off after each build. Updating
    /// a plan has Easy and Advanced.
    private var modeRow: some View { modeSwitch(quickToo: false) }
    private func modeSwitch(quickToo: Bool) -> some View {
        HStack(spacing: 10) {
            segTrack {
                if quickToo {
                    segButton(tr("Quick", "Snabb", "Snel"), selected: quickMode) { if !offerAdvanced() { quick = true; advanced = false } }
                    segButton(tr("Step by step", "Steg för steg", "Stap voor stap"), selected: !quick && !advanced) { if !offerAdvanced() { quick = false; advanced = false } }
                } else {
                    segButton(tr("Easy", "Enkel", "Eenvoudig"), selected: !advanced) { if !offerAdvanced() { advanced = false } }
                }
                if advanced || advancedOffered {
                    segButton(tr("Advanced", "Avancerad", "Geavanceerd"), selected: advanced) { advanced = true }
                }
            }
            Group {
                if advanced {
                    Text(tr("The model, effort and extra checks. Some use far more of your usage.", "Modell, ansträngning och extra kontroller. Vissa använder mycket mer av din användning.", "Model, inspanning en extra controles. Sommige gebruiken veel meer van je gebruik."))
                        .foregroundStyle(Theme.bad)
                } else if quickToo && quickMode {
                    Text(tr("Choose the course, press the button. Easy on your usage.", "Välj kursen, tryck på knappen. Snålt med din användning.", "Kies de cursus, druk op de knop. Zuinig met je gebruik."))
                        .foregroundStyle(Theme.secondary)
                } else if quickToo {
                    Text(tr("Your exam, what to cover and your own files too.", "Din tenta, vad som ska ingå och dina egna filer också.", "Ook je tentamen, wat erin moet en je eigen bestanden."))
                        .foregroundStyle(Theme.secondary)
                } else {
                    Text(tr("Pick the course, press the button.", "Välj kursen, tryck på knappen.", "Kies de cursus, druk op de knop."))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .font(Theme.font(11.5))
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .opacity(busy ? 0.5 : 1)
        .allowsHitTesting(!busy)
    }

    /// ⌥-click on the mode switch brings in Advanced and turns it on: the model, effort and the heavy options are
    /// there only for someone who goes looking, since Opus once used up a whole allowance (the usage guard).
    private func offerAdvanced() -> Bool {
        guard NSEvent.modifierFlags.contains(.option) else { return false }
        withAnimation(.easeOut(duration: 0.2)) { advancedOffered = true; advanced = true }
        return true
    }

    /// The small red tag beside an option that uses much more of the student's usage.
    private var heavyTag: some View {
        Text(tr("Heavy on usage", "Tung för användningen", "Zwaar voor je gebruik")).font(Theme.font(10, .semibold)).foregroundStyle(Theme.bad)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(Theme.bad.opacity(0.14), in: Capsule())
    }

    /// A red warning: something that uses much more of the student's usage.
    private func usageWarning(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(Theme.font(12)).foregroundStyle(Theme.bad)
            Text(text).font(Theme.font(12)).foregroundStyle(Theme.bad)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.bad.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.bad.opacity(0.45)))
    }

    /// The red line above Build my plan (or Update): what's on that uses much more of the student's usage. Nil when nothing is.
    private var heavyWarningText: String? {
        let h = heavyChoices
        guard !h.isEmpty else { return nil }
        let list = h.joined(separator: ", ")
        return h.count > 1
            ? tr("\(list) are all on. Together they multiply: this can use up several days of your \(who.account) usage, or all of it. A Quick build is right for nearly every course.",
                 "\(list) är alla på. Tillsammans multipliceras de: det här kan ta flera dagars \(who.account)-användning, eller allt. Ett snabbt bygge räcker för nästan varje kurs.",
                 "\(list) staan allemaal aan. Samen vermenigvuldigen ze: dit kan dagen van je \(who.account)-gebruik kosten, of alles. Een snelle build is goed voor bijna elke cursus.")
            : tr("\(list) is on, and uses far more of your \(who.account) usage than a Quick build. On a big course it can use it all up.",
                 "\(list) är på, och använder mycket mer av din \(who.account)-användning än ett snabbt bygge. På en stor kurs kan den ta slut.",
                 "\(list) staat aan, en gebruikt veel meer van je \(who.account)-gebruik dan een snelle build. Bij een grote cursus kan het helemaal op raken.")
    }

    // MARK: - updating a plan, one card at a time

    private func exportName(_ path: String) -> String {
        var name = URL(fileURLWithPath: path).lastPathComponent
        if name.lowercased().hasSuffix(".zip") { name = String(name.dropLast(4)) }
        for prefix in ["Simeon - ", "SuperCanvas - "] where name.hasPrefix(prefix) { name = String(name.dropFirst(prefix.count)) }
        return name
    }

    private func updateTitle(_ s: UpdateStep) -> String {
        switch s {
        case .plan: return tr("Which plan?", "Vilken plan?", "Welk plan?")
        case .latest: return tr("The latest from Canvas", "Det senaste från Canvas", "Het nieuwste uit Canvas")
        case .know: return tr("Anything to know?", "Något att veta?", "Nog iets om te weten?")
        case .aim: return flowTitle(.aim)
        case .model: return flowTitle(.model)
        case .overview: return tr("Overview", "Översikt", "Overzicht")
        }
    }
    private func updateWhy(_ s: UpdateStep) -> String {
        switch s {
        case .plan: return tr("The plan keeps your progress: an update adds to it and corrects it, and never renames or removes a question.",
                              "Planen behåller dina framsteg: en uppdatering lägger till och rättar, och byter aldrig namn på eller tar bort en fråga.", "Het plan houdt je voortgang: een update vult het aan en verbetert het, en hernoemt of verwijdert nooit een vraag.")
        case .latest: return updateHistory?.canvasCourse != nil
            ? tr("Export the course again. Simeon compares it with the export the plan was built from.",
                 "Exportera kursen igen. Simeon jämför den med exporten planen byggdes från.", "Exporteer de cursus opnieuw. Simeon vergelijkt hem met de export waar het plan van is gemaakt.")
            : tr("Export the course again. This plan was built before Simeon kept a record of its export, so the first update compares with the plan itself.",
                 "Exportera kursen igen. Planen byggdes innan Simeon sparade sin export, så den första uppdateringen jämför med själva planen.", "Exporteer de cursus opnieuw. Dit plan is gemaakt voordat Simeon de export bijhield, dus de eerste update vergelijkt met het plan zelf.")
        case .know: return tr("Optional, in your own words — e.g. \"the exam moved to 14 January\" or \"we skipped Lecture 9\".",
                              "Valfritt, med dina egna ord – t.ex. \"tentan flyttades till 14 januari\" eller \"vi hoppade över föreläsning 9\".", "Optioneel, in je eigen woorden — bijv. \"het tentamen is verschoven naar 14 januari\" of \"we hebben college 9 overgeslagen\".")
        case .aim: return flowWhy(.aim)
        case .model: return flowWhy(.model)
        case .overview: return tr("Check it over, then update.", "Titta igenom det, och uppdatera sedan.", "Kijk het na, en werk dan bij.")
        }
    }
    private func updateSummary(_ s: UpdateStep) -> String {
        switch s {
        case .plan: return planToUpdate.map { pickerName($0) } ?? tr("none yet", "ingen än", "nog geen")
        case .latest: return updateSource.isEmpty ? tr("skipped: no new export", "hoppades över: ingen ny export", "overgeslagen: geen nieuwe export") : exportName(updateSource)
        case .know:
            let t = updateNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            var parts: [String] = []
            if !t.isEmpty { parts.append(t.count > 60 ? String(t.prefix(58)) + "…" : t) }
            if !ownFiles.isEmpty { parts.append(ownFilesCount) }
            return parts.isEmpty ? tr("nothing in particular", "inget särskilt", "niets bijzonders") : parts.joined(separator: " · ")
        case .aim: return aimSummary(updateAim, updateAimSay)
        case .model: return flowSummary(.model)
        case .overview: return ""
        }
    }
    private func updateCanContinue(_ s: UpdateStep) -> Bool {
        switch s {
        case .plan: return planToUpdate != nil
        case .latest: return !updateSource.isEmpty && !canvasJob.exporting
        default: return true
        }
    }
    private func updateNext() { withAnimation(flowAnimation) { updateFlow.next(in: UpdateStep.steps(advanced: advanced)) } }

    @ViewBuilder private func updateCard(_ s: UpdateStep, number: Int) -> some View {
        stepCard(state: updateFlow.state(of: s, in: UpdateStep.steps(advanced: advanced)), number: number, title: updateTitle(s), why: updateWhy(s),
                 summary: updateSummary(s), last: s == .overview,
                 skip: s.optional && (s == .latest ? updateSource.isEmpty && !canvasJob.exporting
                                      : s == .aim ? !updateAimOpen && updateAim.isEmpty && updateAimSay.isEmpty : updateNotes.isEmpty && ownFiles.isEmpty) ? tr("Skip", "Hoppa över", "Overslaan") : nil,
                 canContinue: updateCanContinue(s),
                 onContinue: { updateNext() },
                 onChange: { withAnimation(flowAnimation) { updateFlow.change(to: s, in: UpdateStep.steps(advanced: advanced)) } }) {
            switch s {
            case .plan: updatePicker
            case .latest: updateSourceCard
            case .know:
                        VStack(alignment: .leading, spacing: 14) {
                            TextField(tr("Anything the course doesn't say", "Något som kursen inte säger", "Alles wat de cursus niet zegt"), text: $updateNotes, axis: .vertical)
                                .simeonBox()
                                .disabled(busy)
                            // what the last build or update said: it goes with this one, to look at again
                            if let p = planToUpdate, let r = Reports.folder(simeonRoot: simeonRoot, id: p.id).flatMap(Reports.last) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(tr("Simeon's last report on this plan goes with the update", "Simeons senaste rapport om planen följer med uppdateringen", "Het laatste verslag van Simeon over dit plan gaat mee met de update"),
                                          systemImage: "doc.text")
                                        .font(Theme.font(12, .medium)).foregroundStyle(Theme.text)
                                    Text(Reports.short(r, lines: 3).text)
                                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            // what the plan's export was missing, found since: in one folder
                            ownFilesRow
                            courseLibraryRow(update: true)
                        }
            case .aim:
                Group {
                    // a plan built without an aim: one line, and the card only if they ask for it
                    if updateAimOpen || !updateAim.isEmpty || !updateAimSay.isEmpty { aimContent(aim: $updateAim, say: $updateAimSay, plan: updatePlan, exam: nil) }
                    else { addAimRow }
                }
                .onAppear {
                    // the plan's own aim, as saved on the page, the first time this plan's card opens
                    guard updateAimFor != updatePlan else { return }
                    updateAimFor = updatePlan
                    budget = Goals.budget()
                    let saved = Goals.saved(budget, plan: updatePlan)
                    updateAim = saved?.aim ?? ""; updateAimSay = saved?.say ?? ""
                    updateAimOpen = saved != nil
                }
            case .model: VStack(alignment: .leading, spacing: 16) { modelContent; lecturesContent; extraChecksContent }
            case .overview: updateOverview
            }
        }
    }

    @ViewBuilder private var updateOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            recap(UpdateStep.steps(advanced: advanced).filter { $0 != .overview }.map { st in
                (updateTitle(st), updateSummary(st), { withAnimation(flowAnimation) { updateFlow.change(to: st, in: UpdateStep.steps(advanced: advanced)) } })
            })
            Explain(tr("About \(minutesFor(.update)) minutes. \(who.name) saves this version first, reads only what's new or changed, adds it to the plan, checks every answer and runs Simeon's tests. Your progress stays.",
                    "Ungefär \(minutesFor(.update)) minuter. \(who.name) sparar den här versionen först, läser bara det som är nytt eller ändrat, lägger till det i planen, kontrollerar varje svar och kör Simeons tester. Dina framsteg finns kvar.", "Ongeveer \(minutesFor(.update)) minuten. \(who.name) bewaart eerst deze versie, leest alleen wat nieuw of veranderd is, voegt het toe aan het plan, controleert elk antwoord en draait de tests van Simeon. Je voortgang blijft."), short: tr("About \(minutesFor(.update)) minutes. Your progress stays.", "Ungefär \(minutesFor(.update)) minuter. Dina framsteg finns kvar.", "Ongeveer \(minutesFor(.update)) minuten. Je voortgang blijft."), size: 12)
            if let w = heavyWarningText { usageWarning(w) }
            if planToUpdate != nil && !updateHasWork {
                Text(libraryOnly
                     ? tr("The course library needs an export: choose one under The latest from Canvas.", "Kursbiblioteket behöver en export: välj en under Det senaste från Canvas.", "De cursusbibliotheek heeft een export nodig: kies er een onder Het nieuwste uit Canvas.")
                     : tr("With no new export, say what to change under Anything to know, or add your own files.", "Utan en ny export, skriv vad som ska ändras under Något att veta, eller lägg till dina egna filer.", "Zonder nieuwe export: zeg onder Nog iets om te weten wat er moet veranderen, of voeg je eigen bestanden toe."))
                    .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            aiLine
            if let err = updater.errorMessage { errorRow(err) }
            HStack(spacing: 12) {
                if !claudeReady && !checkingClaude { notReadyButton } else if updater.errorMessage != nil, let p = pendingUpdate,
                          p.plan == updatePlan, p.canContinue(simeonRoot: simeonRoot) {
                    // stopped partway: carry on from the checkpoint, or begin again
                    Button { continueUpdate() } label: {
                        Label(tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken"), systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy || !claudeReady)
                    .keyboardShortcut(.return, modifiers: [.command])
                    Button(tr("Start over", "Börja om", "Opnieuw beginnen")) {
                        guard Self.askThrowAway(update: true, startOver: true) else { return }
                        // the plan back as it was first, so the update begins again on the plan, not on its half-changed copy (review B-1)
                        AITerms.ensure(who) { undoUpdate(p) { updatePlanNow() } }
                    }
                        .buttonStyle(SoftButtonStyle()).disabled(!canUpdate)
                } else {
                    Button { AITerms.ensure(who) { updatePlanNow() } } label: {
                        Label(updater.errorMessage == nil ? tr("Update my plan", "Uppdatera min plan", "Werk mijn plan bij") : tr("Try again", "Försök igen", "Probeer opnieuw"),
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canUpdate)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
                Spacer()
            }
        }
    }

    private func updateRestart() {
        updater.report = nil; updater.errorMessage = nil; updater.logLines = []
        updateSource = ""; updateNotes = ""; ownFiles = []; updateNoteFor = ""; updateOnArrival = ""
        missingAfter = nil; savedReport = nil; reportFull = false
        withAnimation(flowAnimation) { updateFlow = Flow(start: .plan); updateChanging = false }
    }

    // MARK: - Update, in one press; Change, step by step

    /// Update or Change: one press that brings a plan up to date with Canvas, or the plan's settings, step by step.
    private var updateTabs: some View {
        HStack(spacing: 10) {
            segTrack {
                segButton(tr("Update", "Uppdatera", "Bijwerken"), selected: !updateChanging) { withAnimation(flowAnimation) { updateChanging = false } }
                segButton(tr("Change", "Ändra", "Wijzigen"), selected: updateChanging) { changePlan(updatePlan) }
            }
            Text(updateChanging ? tr("What it covers, your words and files, step by step.", "Vad den tar upp, dina ord och filer, steg för steg.", "Wat het behandelt, je woorden en bestanden, stap voor stap.")
                                : tr("The latest from Canvas, in one press. Your progress stays.", "Det senaste från Canvas, med ett tryck. Dina framsteg finns kvar.", "Het nieuwste uit Canvas, met één druk. Je voortgang blijft."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    /// Change, for a plan: the step-by-step cards with the plan chosen, opened at what it covers.
    private func changePlan(_ id: String) {
        if !id.isEmpty && updatePlan != id { updatePlan = id }
        updateOnArrival = ""
        withAnimation(flowAnimation) {
            updateChanging = true
            updateFlow = Flow(start: .plan)
            if planToUpdate != nil { updateFlow.next(in: UpdateStep.steps(advanced: advanced)) }
        }
    }

    /// The plans, the one picked first (This exam season's Update picks one).
    private var updateRows: [PlanInfo] {
        guard let i = plans.firstIndex(where: { $0.id == updatePlan }), i > 0 else { return plans }
        var p = plans; p.insert(p.remove(at: i), at: 0); return p
    }

    @ViewBuilder private var quickUpdateList: some View {
        if loadingPlans && plans.isEmpty {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Reading the plans…", "Läser planerna…", "De plannen lezen…")).font(Theme.font(12)).foregroundStyle(Theme.secondary) }
        } else if plans.isEmpty {
            updatePicker
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(updateRows) { p in quickRow(p) }
                if let err = updater.errorMessage { errorRow(err) }
                if !claudeReady && !checkingClaude { notReadyButton }
                if let note = restoreNote {
                    Text(note).font(Theme.font(11.5)).foregroundStyle(Theme.good).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// One plan: its name, whether Canvas has changed since its export, Update, and Change.
    private func quickRow(_ p: PlanInfo) -> some View {
        let h = histories[p.id]
        let open = updateNoteFor == p.id
        let waiting = updateOnArrival == p.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pickerName(p)).font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.tail)
                    canvasLine(p, h)
                }
                Spacer(minLength: 8)
                Button(tr("Change", "Ändra", "Wijzigen")) { changePlan(p.id) }
                    .buttonStyle(SoftButtonStyle()).disabled(busy)
                Button { quickUpdate(p) } label: {
                    if waiting { HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(tr("Getting it…", "Hämtar…", "Ophalen…")) } }
                    else { Label(tr("Update", "Uppdatera", "Bijwerken"), systemImage: "arrow.triangle.2.circlepath") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || !claudeReady)
            }
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(tr("Anything the course doesn't say, e.g. \"the exam moved to 14 January\"", "Något som kursen inte säger, t.ex. \"tentan flyttades till 14 januari\"", "Alles wat de cursus niet zegt, bijv. \"het tentamen is verschoven naar 14 januari\""),
                              text: $updateNotes, axis: .vertical)
                        .simeonBox().disabled(busy)
                    ownFilesRow
                }
                .transition(.opacity)
            } else {
                Button { withAnimation(flowAnimation) {
                    if updateNoteFor != p.id { updateNotes = ""; ownFiles = [] }
                    updateNoteFor = p.id
                } } label: {
                    Label(tr("Anything to know? (optional)", "Något att veta? (valfritt)", "Nog iets om te weten? (optioneel)"), systemImage: "plus")
                        .font(Theme.font(12))
                }
                .buttonStyle(QuietButtonStyle()).disabled(busy)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .panel(radius: Look.glass ? 16 : 12)
    }

    /// When the plan last came from Canvas, said under its name (nothing is looked up: Canvas's sign-in doesn't last).
    @ViewBuilder private func canvasLine(_ p: PlanInfo, _ h: PlanHistory?) -> some View {
        Group {
            if h?.canvasCourse == nil {
                Text(tr("Not linked to a Canvas course yet: Update asks which one, once.", "Inte kopplad till en Canvas-kurs än: Uppdatera frågar vilken, en gång.", "Nog niet gekoppeld aan een Canvas-cursus: Bijwerken vraagt eenmalig welke."))
            } else if let made = h?.made {
                Text(tr("Last from Canvas on \(Self.niceDate(made))", "Senast från Canvas \(Self.niceDate(made))", "Laatst uit Canvas op \(Self.niceDate(made))"))
            }
        }
        .font(Theme.font(12)).foregroundStyle(Theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Update's one press: the plan's own course pulled from Canvas (its window only if Canvas wants a sign-in, or to ask
    /// which course a plan with no record of one is), then the update starts by itself. What to cover stays as it is.
    private func quickUpdate(_ p: PlanInfo) {
        guard !busy, claudeReady else { return }
        if updateNoteFor != p.id { updateNotes = ""; ownFiles = []; updateNoteFor = "" }
        if updatePlan != p.id { updatePlan = p.id }
        updater.errorMessage = nil; restoreNote = nil
        updateSource = ""; libraryOnly = false
        budget = Goals.budget()
        let saved = Goals.saved(budget, plan: p.id)
        updateAim = saved?.aim ?? ""; updateAimSay = saved?.say ?? ""; updateAimFor = p.id; updateAimOpen = saved != nil
        updateAimAsked = ("", "")
        updateOnArrival = p.id
        let h = histories[p.id]
        canvasJob.open(host: h?.canvasHost ?? canvasHost, course: h?.canvasCourse, for: .update, auto: h?.canvasCourse != nil)
    }

    // MARK: - making flashcards, one card at a time

    private func cardsTitle(_ s: CardsStep) -> String {
        switch s {
        case .plan: return tr("Which plan are they for?", "Vilken plan är de till?", "Voor welk plan zijn ze?")
        case .from: return tr("What should they come from?", "Vad ska de göras från?", "Waar moeten ze vandaan komen?")
        case .topics: return tr("Which topics?", "Vilka ämnen?", "Welke onderwerpen?")
        case .extra: return tr("Anything else?", "Något mer?", "Nog iets?")
        case .overview: return tr("Overview", "Översikt", "Overzicht")
        }
    }
    private func cardsWhy(_ s: CardsStep) -> String {
        switch s {
        case .plan: return tr("Flashcards live in a plan: they get their own page in it, and go to Anki from there.",
                              "Flashcards hör till en plan: de får en egen sida i den, och går till Anki därifrån.", "Flashcards horen bij een plan: ze krijgen daarin een eigen pagina, en gaan vandaar naar Anki.")
        case .from: return cardsFrom == "plan"
            ? tr("The plan already holds the questions, their model answers, the formula sheet and the topics.",
                 "Planen har redan frågorna, lösningsförslagen, formelbladet och ämnena.", "Het plan bevat al de vragen, hun modelantwoorden, het formuleblad en de onderwerpen.")
            : tr("Everything in the course export — every slide, reading and past paper, not only what made it into the plan.",
                 "Allt i kursexporten – varje slide, text och gammal tenta, inte bara det som kom med i planen.", "Alles in de cursusexport — elke slide, tekst en elk oud tentamen, niet alleen wat in het plan terechtkwam.")
        case .topics: return topicsSubtitle
        case .extra: return tr("Optional, in your own words — it's passed on as you write it.",
                               "Valfritt, med dina egna ord – det skickas vidare som du skriver det.", "Optioneel, in je eigen woorden — het wordt doorgegeven zoals je het schrijft.")
        case .overview: return tr("Check it over, then make the deck.", "Titta igenom det, och gör sedan kortleken.", "Kijk het na, en maak dan de stapel.")
        }
    }
    private func cardsSummary(_ s: CardsStep) -> String {
        switch s {
        case .plan: return chosenPlan.map { $0.code.isEmpty ? $0.name : "\($0.name) · \($0.code)" } ?? tr("none yet", "ingen än", "nog geen")
        case .from: return cardsFrom == "plan" ? tr("the plan", "planen", "het plan")
            : tr("the course export", "kursexporten", "de cursusexport") + (sourceDir.isEmpty ? "" : ": " + exportName(sourceDir))
        case .topics:
            if cardTopics.isEmpty { return tr("all of it", "allt", "alles") }
            let on = cardTopics.filter(\.on).count
            return on == cardTopics.count ? tr("all \(on)", "alla \(on)", "alle \(on)") : tr("\(on) of \(cardTopics.count)", "\(on) av \(cardTopics.count)", "\(on) van \(cardTopics.count)")
        case .extra:
            let t = cardNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? tr("nothing in particular", "inget särskilt", "niets bijzonders") : (t.count > 60 ? String(t.prefix(58)) + "…" : t)
        case .overview: return ""
        }
    }
    private func cardsCanContinue(_ s: CardsStep) -> Bool {
        switch s {
        case .plan: return chosenPlan != nil
        case .from: return cardsFrom == "plan" || (!sourceDir.isEmpty && !canvasJob.exporting)
        case .topics: return cardTopics.isEmpty || cardTopics.contains(where: \.on)
        default: return true
        }
    }
    private func cardsNext() { withAnimation(flowAnimation) { cardsFlow.next(in: CardsStep.all) } }

    @ViewBuilder private func cardsCard(_ s: CardsStep, number: Int) -> some View {
        stepCard(state: cardsFlow.state(of: s, in: CardsStep.all), number: number, title: cardsTitle(s), why: cardsWhy(s),
                 summary: cardsSummary(s), last: s == .overview,
                 skip: s.optional && cardNotes.isEmpty ? tr("Skip", "Hoppa över", "Overslaan") : nil,
                 canContinue: cardsCanContinue(s),
                 onContinue: { cardsNext() },
                 onChange: { withAnimation(flowAnimation) { cardsFlow.change(to: s, in: CardsStep.all) } }) {
            switch s {
            case .plan: planPicker
            case .from:
                        VStack(alignment: .leading, spacing: 10) {
                            segTrack {
                                segButton(tr("The plan", "Planen", "Het plan"), selected: cardsFrom == "plan") { cardsFrom = "plan" }
                                segButton(tr("The course export", "Kursexporten", "De cursusexport"), selected: cardsFrom == "export") { cardsFrom = "export" }
                            }
                            .disabled(busy)
                            if cardsFrom == "export" { courseCard }
                        }
            case .topics: topicList
            case .extra:
                        TextField(tr("e.g. definitions only · about 40 cards · formulas both ways round · skip Lecture 1",
                                     "t.ex. bara definitioner · ungefär 40 kort · formler åt båda hållen · hoppa över föreläsning 1", "bijv. alleen definities · ongeveer 40 kaarten · formules allebei de kanten op · sla college 1 over"),
                                  text: $cardNotes, axis: .vertical)
                            .simeonBox()
                            .disabled(busy)
            case .overview: cardsOverview
            }
        }
    }

    @ViewBuilder private var cardsOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            recap(CardsStep.all.filter { $0 != .overview }.map { st in
                (cardsTitle(st), cardsSummary(st), { withAnimation(flowAnimation) { cardsFlow.change(to: st, in: CardsStep.all) } })
            })
            Explain(tr("About \(minutesFor(.cards)) minutes. \(who.name) writes the cards, checks every number and runs Simeon's tests.",
                    "Ungefär \(minutesFor(.cards)) minuter. \(who.name) skriver korten, kontrollerar varje siffra och kör Simeons tester.", "Ongeveer \(minutesFor(.cards)) minuten. \(who.name) schrijft de kaarten, controleert elk getal en draait de tests van Simeon."), short: tr("About \(minutesFor(.cards)) minutes.", "Ungefär \(minutesFor(.cards)) minuter.", "Ongeveer \(minutesFor(.cards)) minuten."), size: 12)
            aiLine
            if deckJob == .cards, let err = deck.errorMessage { errorRow(err) }
            HStack(spacing: 12) {
                if !claudeReady && !checkingClaude { notReadyButton } else {
                    Button { AITerms.ensure(who) { makeCards() } } label: {
                        Label(deckJob == .cards && deck.errorMessage != nil ? tr("Try again", "Försök igen", "Probeer opnieuw") : tr("Make my flashcards", "Gör mina flashcards", "Maak mijn flashcards"),
                              systemImage: "rectangle.on.rectangle.angled")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canMakeCards)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
                Spacer()
            }
        }
    }

    private func cardsRestart() {
        deck.report = nil; deck.errorMessage = nil; deck.logLines = []
        cardNotes = ""; deckJob = .none
        withAnimation(flowAnimation) { cardsFlow = Flow(start: .plan) }
    }

    // MARK: - make a summary

    /// A summary of the whole course, for the day before the exam: optional, and it belongs to a plan, as flashcards do.
    /// Which plan, what from, anything to focus on (in the student's own words, and skippable), then the /make-summary
    /// skill does the work, on the same assistant a plan is built with.
    private var summaryScreen: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if noPlansYet { noPlansCard(cards: true, summary: true) }
                    else if digest.isRunning || digest.report != nil {
                        jobPanel(.summary, running: digest.isRunning, report: digest.report,
                                 summary: chosenPlan.map { pickerName($0) } ?? "", detail: digest.stageLabel,
                                 openTitle: tr("Open my summary", "Öppna min sammanfattning", "Open mijn samenvatting"),
                                 onOpen: { openSimeon(hash: cardsPlan.isEmpty ? nil : "#/\(cardsPlan)/summary") },
                                 onStop: { digest.cancel() },
                                 another: tr("Make another", "Gör en till", "Maak er nog een"), onAnother: { summaryRestart() })
                    } else {
                    ForEach(Array(SummaryStep.all.enumerated()), id: \.element) { i, st in
                        summaryCard(st, number: i + 1).id(st)
                    }
                    }

                    workCards(on: .summary)
                    if activityShown { activity }
                }
                .padding(.horizontal, 26)
                .padding(.top, 38)
                .padding(.bottom, 80)
            }
            .onChange(of: summaryFlow.open) { _, st in
                withAnimation(flowAnimation) { proxy.scrollTo(st, anchor: UnitPoint(x: 0.5, y: 0.12)) }
            }
            }
        }
    }

    private func openSummary() {
        screen = .summary
        loadPlans()
    }

    private func makeSummary() {
        guard let bin = claudeBin, let plan = chosenPlan else { return }
        let export = cardsFrom == "export" ? sourceDir : nil
        digest.run(bin: bin, assistant: who, simeonRoot: simeonRoot,
                   prompt: Flashcards.summaryPrompt(plan: plan.id, export: export, focus: summaryFocus,
                                                    assistant: who, simeonRoot: simeonRoot),
                   readDir: export.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? "",
                   model: jobModel(bin), effort: buildEffort)
    }

    private var canMakeSummary: Bool {
        chosenPlan != nil && claudeReady && !busy && (cardsFrom == "plan" || !sourceDir.isEmpty)
    }

    private func summaryTitle(_ s: SummaryStep) -> String {
        switch s {
        case .plan: return tr("Which plan is it for?", "Vilken plan är den till?", "Voor welk plan is hij?")
        case .from: return tr("What should it come from?", "Vad ska den göras från?", "Waar moet hij vandaan komen?")
        case .focus: return tr("Anything to focus on?", "Något att fokusera på?", "Iets om op te focussen?")
        case .overview: return tr("Overview", "Översikt", "Overzicht")
        }
    }
    private func summaryWhy(_ s: SummaryStep) -> String {
        switch s {
        case .plan: return tr("The summary goes in the plan: a page of its own, and first on Today the day before the exam.",
                              "Sammanfattningen hamnar i planen: en egen sida, och först under I dag dagen före tentan.", "De samenvatting komt in het plan: een eigen pagina, en bovenaan Vandaag de dag voor het tentamen.")
        case .from: return cardsFrom == "plan"
            ? tr("The plan already holds the topics, the questions with their marking points and the formula sheet.",
                 "Planen har redan ämnena, frågorna med rättningspunkter och formelbladet.", "Het plan bevat al de onderwerpen, de vragen met hun beoordelingspunten en het formuleblad.")
            : tr("Everything in the course export — every slide, reading and past paper, not only what made it into the plan.",
                 "Allt i kursexporten – varje slide, text och gammal tenta, inte bara det som kom med i planen.", "Alles in de cursusexport — elke slide, tekst en elk oud tentamen, niet alleen wat in het plan terechtkwam.")
        case .focus: return tr("Optional, in your own words — it's passed on as you write it. Every topic is still in it; this says where the words go.",
                               "Valfritt, med dina egna ord – det skickas vidare som du skriver det. Alla ämnen finns ändå med; det här säger var orden hamnar.", "Optioneel, in je eigen woorden — het wordt doorgegeven zoals je het schrijft. Elk onderwerp blijft erin; dit zegt waar de woorden heen gaan.")
        case .overview: return tr("Check it over, then make the summary.", "Titta igenom det, och gör sedan sammanfattningen.", "Kijk het na, en maak dan de samenvatting.")
        }
    }
    private func summaryLine(_ s: SummaryStep) -> String {
        switch s {
        case .plan: return chosenPlan.map { $0.code.isEmpty ? $0.name : "\($0.name) · \($0.code)" } ?? tr("none yet", "ingen än", "nog geen")
        case .from: return cardsFrom == "plan" ? tr("the plan", "planen", "het plan")
            : tr("the course export", "kursexporten", "de cursusexport") + (sourceDir.isEmpty ? "" : ": " + exportName(sourceDir))
        case .focus:
            let t = summaryFocus.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? tr("the whole course, evenly", "hela kursen, jämnt", "de hele cursus, gelijk verdeeld") : (t.count > 60 ? String(t.prefix(58)) + "…" : t)
        case .overview: return ""
        }
    }
    private func summaryCanContinue(_ s: SummaryStep) -> Bool {
        switch s {
        case .plan: return chosenPlan != nil
        case .from: return cardsFrom == "plan" || (!sourceDir.isEmpty && !canvasJob.exporting)
        default: return true
        }
    }

    @ViewBuilder private func summaryCard(_ s: SummaryStep, number: Int) -> some View {
        stepCard(state: summaryFlow.state(of: s, in: SummaryStep.all), number: number, title: summaryTitle(s), why: summaryWhy(s),
                 summary: summaryLine(s), last: s == .overview,
                 skip: s.optional && summaryFocus.isEmpty ? tr("Skip", "Hoppa över", "Overslaan") : nil,
                 canContinue: summaryCanContinue(s),
                 onContinue: { withAnimation(flowAnimation) { summaryFlow.next(in: SummaryStep.all) } },
                 onChange: { withAnimation(flowAnimation) { summaryFlow.change(to: s, in: SummaryStep.all) } }) {
            switch s {
            case .plan: planPicker
            case .from:
                        VStack(alignment: .leading, spacing: 10) {
                            segTrack {
                                segButton(tr("The plan", "Planen", "Het plan"), selected: cardsFrom == "plan") { cardsFrom = "plan" }
                                segButton(tr("The course export", "Kursexporten", "De cursusexport"), selected: cardsFrom == "export") { cardsFrom = "export" }
                            }
                            .disabled(busy)
                            if cardsFrom == "export" { courseCard }
                        }
            case .focus:
                        TextField(tr("e.g. the topics I keep getting wrong · more on how to answer the essay questions · keep it to four pages",
                                     "t.ex. ämnena jag ofta gör fel på · mer om hur man svarar på essäfrågorna · högst fyra sidor", "bijv. de onderwerpen die ik steeds fout doe · meer over hoe je de essayvragen beantwoordt · hooguit vier pagina's"),
                                  text: $summaryFocus, axis: .vertical)
                            .lineLimit(3...8)
                            .simeonBox()
                            .disabled(busy)
            case .overview: summaryOverview
            }
        }
    }

    @ViewBuilder private var summaryOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            recap(SummaryStep.all.filter { $0 != .overview }.map { st in
                (summaryTitle(st), summaryLine(st), { withAnimation(flowAnimation) { summaryFlow.change(to: st, in: SummaryStep.all) } })
            })
            Explain(tr("About \(minutesFor(.summary)) minutes. \(who.name) writes the summary, checks every number and runs Simeon's tests.",
                    "Ungefär \(minutesFor(.summary)) minuter. \(who.name) skriver sammanfattningen, kontrollerar varje siffra och kör Simeons tester.", "Ongeveer \(minutesFor(.summary)) minuten. \(who.name) schrijft de samenvatting, controleert elk getal en draait de tests van Simeon."), short: tr("About \(minutesFor(.summary)) minutes.", "Ungefär \(minutesFor(.summary)) minuter.", "Ongeveer \(minutesFor(.summary)) minuten."), size: 12)
            aiLine
            if let err = digest.errorMessage { errorRow(err) }
            HStack(spacing: 12) {
                if !claudeReady && !checkingClaude { notReadyButton } else {
                    Button { AITerms.ensure(who) { makeSummary() } } label: {
                        Label(digest.errorMessage != nil ? tr("Try again", "Försök igen", "Probeer opnieuw") : tr("Make my summary", "Gör min sammanfattning", "Maak mijn samenvatting"),
                              systemImage: "doc.text")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canMakeSummary)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
                Spacer()
            }
        }
    }

    private func summaryRestart() {
        digest.report = nil; digest.errorMessage = nil; digest.logLines = []
        summaryFocus = ""
        withAnimation(flowAnimation) { summaryFlow = Flow(start: .plan) }
    }

    // MARK: - building, one card at a time (BuildFlow.swift)

    private var flowAnimation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.25) }

    private func flowTitle(_ s: BuildStep) -> String {
        switch s {
        case .course: return tr("Your course", "Din kurs", "Je cursus")
        case .exam: return tr("Your exam", "Din tenta", "Je tentamen")
        case .focus: return tr("Anything to focus on?", "Något att fokusera på?", "Iets om op te focussen?")
        case .aim: return tr("What to cover", "Vad som ska ingå", "Wat erin moet")
        case .files: return tr("Your own files and notes", "Dina egna filer och anteckningar", "Je eigen bestanden en aantekeningen")
        case .pictures: return tr("Pictures", "Bilder", "Afbeeldingen")
        case .model: return tr("Model and effort", "Modell och ansträngning", "Model en inspanning")
        case .overview: return tr("Overview", "Översikt", "Overzicht")
        }
    }

    private func flowWhy(_ s: BuildStep) -> String {
        switch s {
        case .course: return tr("Straight from Canvas, or an export you already have.", "Direkt från Canvas, eller en export du redan har.", "Rechtstreeks uit Canvas, of een export die je al hebt.")
        case .exam: return tr("So the plan runs up to it. Leave it, and \(who.name) reads it from the course.",
                              "Så att planen går fram till den. Lämna den, så läser \(who.name) den från kursen.", "Zodat het plan ernaartoe loopt. Laat het leeg, dan haalt \(who.name) het uit de cursus.")
        case .focus: return tr("In your own words: what matters most, what to leave out, how you study.",
                               "Med dina egna ord: vad som är viktigast, vad du kan hoppa över, hur du pluggar.", "In je eigen woorden: wat het belangrijkst is, wat je weg wilt laten, hoe je studeert.")
        case .aim: return tr("This decides how much goes in the plan, and your time decides how long each day is.",
                             "Det här avgör hur mycket som ingår i planen, och din tid avgör hur lång varje dag är.", "Dit bepaalt hoeveel er in het plan zit, en je tijd bepaalt hoe lang elke dag is.")
        case .files: return tr("Papers Canvas doesn't have, and your own notes. Both optional.",
                               "Tentor som inte finns på Canvas, och dina egna anteckningar. Båda valfria.", "Tentamens die Canvas niet heeft, en je eigen aantekeningen. Allebei optioneel.")
        case .pictures: return tr("\(who.name) reads the dates from the course where it can. Anything you add here wins.",
                                  "\(who.name) läser datumen från kursen där det går. Det du skriver här gäller före.", "\(who.name) haalt de data uit de cursus waar het kan. Wat je hier toevoegt, gaat voor.")
        case .model: return modelChoices.isEmpty && !who.offersEffort
            ? tr("\(who.name) brings its own, and they are right for most courses.", "\(who.name) har sina egna, och de passar de flesta kurser.", "\(who.name) neemt zijn eigen standaard, en die past bij de meeste cursussen.")
            : tr("\(who.name)'s own defaults are right for most courses. Choose from the lists to override them.",
                 "\(who.name)s egna standardval passar de flesta kurser. Välj i listorna för att ändra dem.", "De standaardinstellingen van \(who.name) passen bij de meeste cursussen. Kies uit de lijsten om ze te veranderen.")
        case .overview: return tr("Check it over, then build.", "Titta igenom det, och bygg sedan.", "Kijk het na, en maak dan het plan.")
        }
    }

    /// What was chosen, on the folded line
    private func flowSummary(_ s: BuildStep) -> String {
        switch s {
        case .course: return courseName ?? tr("none yet", "ingen än", "nog geen")
        case .exam: return knowsExamDate ? Self.longDate(examDate) : tr("read from the course", "läses från kursen", "uit de cursus gehaald")
        case .focus:
            let t = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return tr("nothing in particular", "inget särskilt", "niets bijzonders") }
            let line = t.split(separator: "\n").first.map(String.init) ?? t
            return line.count > 70 ? String(line.prefix(68)) + "…" : line
        case .aim: return aimSummary(aim, aimSay)
        case .files:
            var parts: [String] = []
            if !ownFiles.isEmpty { parts.append(ownFilesCount) }
            if !notesFile.isEmpty { parts.append(tr("notes: ", "anteckningar: ", "aantekeningen: ") + URL(fileURLWithPath: notesFile).lastPathComponent) }
            if keepLibrary { parts.append(tr("course library", "kursbibliotek", "cursusbibliotheek")) }
            return parts.isEmpty ? tr("none", "inga", "geen") : parts.joined(separator: " · ")
        case .pictures: return imageHeavy ? tr("every picture", "varje bild", "elke afbeelding") : tr("the ones that matter most", "de som betyder mest", "de belangrijkste")
        case .model:
            return (claudeModel.isEmpty ? (codexEverydayName ?? tr("\(who.name)'s default", "\(who.name)s standard", "standaard van \(who.name)")) : Assistant.modelName(claudeModel))
                + (claudeEffort.isEmpty ? "" : " · " + Self.effortName(claudeEffort))
                + (lectureByLecture ? " · " + tr("Lecture by lecture", "Föreläsning för föreläsning", "College voor college") : "")
                + (extraChecks ? " · " + tr("Extra checks", "Extra kontroller", "Extra controles") : "")
        case .overview: return ""
        }
    }

    /// Nothing entered yet: an optional step offers Skip beside Continue
    private func flowEmpty(_ s: BuildStep) -> Bool {
        switch s {
        case .exam: return examText.trimmingCharacters(in: .whitespaces).isEmpty
        case .focus: return notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .aim: return false   // the full plan is already chosen: Continue says it
        case .files: return ownFiles.isEmpty && notesFile.isEmpty
        default: return false
        }
    }

    private func flowCanContinue(_ s: BuildStep) -> Bool {
        switch s {
        case .course: return courseName != nil && !canvasJob.exporting
        case .exam: return flowEmpty(.exam) || knowsExamDate
        default: return true
        }
    }

    private func flowNext() { withAnimation(flowAnimation) { flow.next(quick: quickMode, advanced: advanced) } }

    @ViewBuilder private func flowCard(_ s: BuildStep, number: Int) -> some View {
        stepCard(state: flow.state(of: s, quick: quickMode, advanced: advanced), number: number, title: flowTitle(s), why: flowWhy(s),
                 summary: flowSummary(s), last: s == .overview,
                 skip: s.optional && flowEmpty(s) ? (s == .exam ? tr("Let \(who.name) find it", "Låt \(who.name) hitta den", "Laat \(who.name) het zoeken") : tr("Skip", "Hoppa över", "Overslaan")) : nil,
                 canContinue: flowCanContinue(s),
                 onContinue: { flowNext() },
                 onChange: { withAnimation(flowAnimation) { flow.change(to: s, quick: quickMode, advanced: advanced) } }) {
            flowContent(s)
        }
    }

    /// One card of a screen in steps (Flow): open, with Continue (and Skip); done, folded to a
    /// line with what was chosen and Change; or waiting, a greyed title.
    @ViewBuilder private func stepCard<C: View>(state: FlowState, number: Int, title: String, why: String, summary: String,
                                                last: Bool, skip: String?, canContinue: Bool,
                                                onContinue: @escaping () -> Void, onChange: @escaping () -> Void,
                                                @ViewBuilder content: () -> C) -> some View {
        switch state {
        case .open:
            step(number, title, why) {
                VStack(alignment: .leading, spacing: 14) {
                    content()
                    if !last {
                        HStack(spacing: 10) {
                            Spacer()
                            if let skip { Button(skip) { onContinue() }.buttonStyle(QuietButtonStyle()) }
                            Button { onContinue() } label: { Label(tr("Continue", "Fortsätt", "Verder"), systemImage: "arrow.down") }
                                .buttonStyle(PrimaryButtonStyle())
                                .disabled(!canContinue)
                                .keyboardShortcut(.defaultAction)
                        }
                    }
                }
            }
            .transition(.opacity)
        case .done:
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(Theme.font(12, .bold)).foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Theme.good, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                // one column, wide enough for every step's name on one line ("What should they come from?"),
                // so the summaries beside them line up
                Text(title).font(Theme.font(13.5, .medium)).foregroundStyle(Theme.text)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .frame(width: 215, alignment: .leading)
                Text(summary).font(Theme.font(13)).foregroundStyle(Theme.secondary)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Button(tr("Change", "Ändra", "Wijzigen")) { onChange() }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(busy)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .panel(radius: Look.glass ? 16 : 12)
            .transition(.opacity)
        case .waiting:
            HStack(spacing: 12) {
                Text("\(number)").font(Theme.font(12, .bold)).foregroundStyle(Theme.secondary)
                    .frame(width: 24, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.stroke2))
                Text(title).font(Theme.font(13.5)).foregroundStyle(Theme.secondary)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .opacity(0.7)
        }
    }

    /// An overview's list of what was chosen, each with Change
    private func recap(_ rows: [(String, String, () -> Void)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(r.0).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                        .frame(width: 160, alignment: .leading)
                    Text(r.1).font(Theme.font(13)).foregroundStyle(Theme.text)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(tr("Change", "Ändra", "Wijzigen")) { r.2() }.buttonStyle(QuietButtonStyle()).disabled(busy)
                }
                .padding(.vertical, 7)
                if i < rows.count - 1 { Divider().overlay(Theme.cardStroke) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Where the course material goes, and the school's rules on AI
    private var aiLine: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "person.crop.circle").font(Theme.font(10))
            Text(who.aiLine)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.font(11)).foregroundStyle(Theme.secondary.opacity(0.85))
    }

    /// About how long a job takes, from the times it took before (JobClock)
    private func minutesFor(_ k: BackgroundWork.Kind, heavier: Bool = false) -> Int {
        max(2, Int((JobClock.estimate(k.rawValue, usual: k.usual) * (heavier ? 1.6 : 1) / 60).rounded()))
    }

    /// Not ready to run: what to fix
    @ViewBuilder private var notReadyButton: some View {
        Button { showClaude = true } label: {
            Text(claudeBin == nil ? tr("Needs \(who.name) — see the pill above", "Kräver \(who.name) – se knappen ovan", "Heeft \(who.name) nodig — zie het label hierboven")
                                  : tr("Sign in to \(who.name) first", "Logga in i \(who.name) först", "Log eerst in bij \(who.name)"))
                .font(Theme.font(12)).underline()
        }
        .buttonStyle(QuietButtonStyle())
    }

    @ViewBuilder private func flowContent(_ s: BuildStep) -> some View {
        switch s {
        case .course: courseCard
        case .exam: examDateField
        case .focus: focusField
        case .aim: aimContent(aim: $aim, say: $aimSay, plan: nil, exam: knowsExamDate ? examDate : nil)
        case .files: VStack(alignment: .leading, spacing: 14) { ownFilesRow; notesRow; courseLibraryRow(update: false) }
        case .pictures: picturesContent.disabled(busy)
        case .model: VStack(alignment: .leading, spacing: 16) { modelContent; lecturesContent; extraChecksContent }
        case .overview: overviewContent
        }
    }

    /// Advanced: every picture in the course, or the ones that matter most
    private var picturesContent: some View {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(isOn: $imageHeavy) {
                        Text(tr("Read every picture in the course", "Läs varje bild i kursen", "Lees elke afbeelding in de cursus")).font(Theme.font(13))
                    }
                    .toggleStyle(.checkbox)
                    Explain(imageHeavy
                         ? tr("\(who.name) looks at every diagram, graph, scan and handwritten page, not only the ones that matter most. Slower, and uses noticeably more of your subscription.",
                              "\(who.name) tittar på varje diagram, graf, skanning och handskriven sida, inte bara de viktigaste. Långsammare, och använder märkbart mer av ditt abonnemang.", "\(who.name) bekijkt elk diagram, elke grafiek, scan en handgeschreven pagina, niet alleen de belangrijkste. Langzamer, en gebruikt merkbaar meer van je abonnement.")
                         : tr("Off, \(who.name) still looks at the 15 or so pictures that matter most: scanned solutions, past-paper figures, the key diagrams. Tick it when the slides are mostly diagrams, graphs or handwriting, or the solutions are scanned.",
                              "Avstängt tittar \(who.name) ändå på de ungefär 15 bilder som betyder mest: skannade lösningar, figurer i gamla tentor, de viktigaste diagrammen. Bocka i det när slidesen mest är diagram, grafer eller handskrift, eller lösningarna är skannade.", "Uit bekijkt \(who.name) nog steeds de 15 of zo belangrijkste afbeeldingen: gescande uitwerkingen, figuren uit oude tentamens, de belangrijkste diagrammen. Vink het aan als de slides vooral diagrammen, grafieken of handschrift zijn, of als de uitwerkingen gescand zijn."), short: imageHeavy ? tr("Slower, and uses more of your usage.", "Långsammare, och använder mer av din kvot.", "Langzamer, en gebruikt meer van je tegoed.")
                                     : tr("Off, the 15 or so that matter most.", "Avstängt, de ungefär 15 som betyder mest.", "Uit, de 15 of zo die het belangrijkst zijn."), size: 11.5)
                }
    }

    /// Make a course library: the course itself, organised, kept in the plan's folder for Ask Simeon's Reference the course
    /// (and Claude's and Codex's course tools, when they're on). Off by default. An update keeps a library the plan has.
    @ViewBuilder private func courseLibraryRow(update: Bool) -> some View {
        let has = update && planToUpdate.map { CourseLibrary.exists(root: URL(fileURLWithPath: simeonRoot), plan: $0.id) } == true
        VStack(alignment: .leading, spacing: 3) {
            if has {
                Label(tr("This plan's course library is brought up to date too", "Planens kursbibliotek uppdateras också", "De cursusbibliotheek van dit plan wordt ook bijgewerkt"),
                      systemImage: "books.vertical").font(Theme.font(13)).foregroundStyle(Theme.text)
            } else {
                Toggle(isOn: $keepLibrary) {
                    Text(tr("Make a course library", "Gör ett kursbibliotek", "Maak een cursusbibliotheek")).font(Theme.font(13))
                }
                .toggleStyle(.checkbox)
                .disabled(busy || libraryOnly)
            }
            Explain(tr("Simeon also keeps the course itself on this Mac, organised: every slide, reading and page by file and page, what's on its scanned and handwritten pages, and the concepts linking them. Then Reference the course in Ask Simeon can look things up in it and say where an answer comes from. Ask Simeon stays as quick as it is unless you turn that on. Adds a few minutes, and some usage for the pictures.",
                       "Simeon sparar också själva kursen på den här Macen, ordnad: varje slide, text och sida per fil och sida, vad som står på inskannade och handskrivna sidor, och begreppen som binder ihop dem. Då kan Fråga Simeon, med Slå upp i kursen påslaget, leta där och säga var ett svar kommer från. Utan det är Fråga Simeon lika snabb som nu. Tar några minuter till, och lite användning för bilderna.",
                       "Simeon bewaart ook de cursus zelf op deze Mac, geordend: elke slide, tekst en pagina per bestand en pagina, wat er op gescande en handgeschreven pagina's staat, en de begrippen die ze verbinden. Dan kan Vraag het Simeon, met Zoek in de cursus aan, daarin zoeken en zeggen waar een antwoord vandaan komt. Zonder dat blijft Vraag het Simeon even snel als nu. Kost een paar minuten extra, en wat gebruik voor de afbeeldingen."),
                    short: tr("For Reference the course in Ask Simeon. Stays on this Mac.", "För Slå upp i kursen i Fråga Simeon. Stannar på den här Macen.", "Voor Zoek in de cursus in Vraag het Simeon. Blijft op deze Mac."),
                    size: 11.5)
            if update && !has {
                Toggle(isOn: $libraryOnly) {
                    Text(tr("Only make the course library, and leave the plan as it is", "Gör bara kursbiblioteket, och låt planen vara som den är", "Maak alleen de cursusbibliotheek, en laat het plan zoals het is"))
                        .font(Theme.font(12))
                }
                .toggleStyle(.checkbox)
                .disabled(busy)
            }
        }
    }

    /// Advanced, new: reading the course lecture by lecture (the skill's Lecture by lecture section). Opt-in for now;
    /// once a side-by-side build shows it's better, Auto can choose it for big courses.
    private var lecturesContent: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: $lectureByLecture) {
                HStack(spacing: 6) {
                    Text(tr("Read the course lecture by lecture", "Läs kursen föreläsning för föreläsning", "Lees de cursus college voor college")).font(Theme.font(13))
                    heavyTag
                }
            }
            .toggleStyle(.checkbox)
            .disabled(busy)
            Explain(tr("Simeon reads each lecture, seminar and reading on its own and writes a card for it: what it teaches, its definitions and methods, and which slides cover what. Then he maps the concepts, weighted by how often the past papers test them, and designs the plan from all of that together. Past papers are still read in full. It helps most on big courses: time goes where the past papers put the marks, model answers use your lecturer's own terms and methods, and each day's reading points to the exact slides. On a small course it makes little difference. It uses much more of your usage: the helpers that read the files each start fresh, and in one test they used more than the rest of the job together.",
                       "Simeon läser varje föreläsning, seminarium och text för sig och skriver ett kort för den: vad den lär ut, dess definitioner och metoder, och vilka slides som täcker vad. Sedan kartlägger han begreppen, viktade efter hur ofta gamla tentor testar dem, och bygger planen utifrån allt det tillsammans. Gamla tentor läses fortfarande i sin helhet. Det hjälper mest på stora kurser: tiden går dit gamla tentor lägger poängen, lösningsförslagen använder föreläsarens egna begrepp och metoder, och varje dags läsning pekar på exakta slides. På en liten kurs gör det liten skillnad. Det använder mycket mer av din användning: hjälparna som läser filerna börjar var och en från början, och i ett test använde de mer än resten av jobbet tillsammans.",
                       "Simeon leest elk college, werkcollege en elke tekst apart en schrijft er een kaart voor: wat het behandelt, de definities en methodes, en welke slides wat behandelen. Daarna brengt hij de begrippen in kaart, gewogen naar hoe vaak oude tentamens ze toetsen, en maakt het plan vanuit dat alles samen. Oude tentamens worden nog steeds volledig gelezen. Het helpt het meest bij grote cursussen: de tijd gaat naar waar oude tentamens de punten leggen, modelantwoorden gebruiken de eigen begrippen en methodes van je docent, en de leesstof van elke dag wijst naar de precieze slides. Bij een kleine cursus maakt het weinig verschil. Het gebruikt veel meer van je gebruik: de helpers die de bestanden lezen beginnen elk opnieuw, en in een test gebruikten ze meer dan de rest van het werk samen."),
                    short: tr("Sharper plans for big courses: time follows the past papers' marks.", "Skarpare planer för stora kurser: tiden följer gamla tentors poäng.", "Scherpere plannen voor grote cursussen: de tijd volgt de punten van oude tentamens."),
                    size: 11.5)
        }
    }

    /// Advanced: Extra checks, a second solver and a strict examiner (the skill's Extra checks section)
    private var extraChecksContent: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: $extraChecks) {
                HStack(spacing: 6) {
                    Text(tr("Extra checks", "Extra kontroller", "Extra controles")).font(Theme.font(13))
                    heavyTag
                }
            }
            .toggleStyle(.checkbox)
            .disabled(busy)
            Explain(tr("Once the plan is written, a second helper solves every question again without seeing the answers, and another reviews the plan as a strict examiner would. What they find is fixed and listed in the report. Takes longer, and uses a lot more of your \(who.account) usage: each helper reads every past paper again from the start, and with Opus they run on Opus too.",
                    "När planen är skriven löser en andra hjälpare varje fråga igen utan att se svaren, och en till granskar planen som en sträng examinator skulle göra. Det de hittar rättas och listas i rapporten. Tar längre tid och använder mycket mer av din \(who.account)-användning: varje hjälpare läser alla gamla tentor igen från början, och med Opus körs de också på Opus.",
                    "Als het plan geschreven is, lost een tweede helper elke vraag opnieuw op zonder de antwoorden te zien, en een andere beoordeelt het plan zoals een strenge examinator zou doen. Wat ze vinden wordt verbeterd en in het verslag gezet. Duurt langer, en gebruikt veel meer van je \(who.account)-gebruik: elke helper leest alle oude tentamens opnieuw vanaf het begin, en met Opus draaien ze ook op Opus."), short: tr("A second check of every answer, and a strict review. Slower.", "En andra kontroll av varje svar, och en sträng granskning. Långsammare.", "Een tweede controle van elk antwoord, en een strenge beoordeling. Langzamer."), size: 11.5)
        }
    }

    /// Advanced: the model and how long it thinks
    @ViewBuilder private var modelContent: some View {
            if modelChoices.isEmpty && !who.offersEffort {
                Text(who.ownSettingsNote)
                    .font(Theme.font(11.5))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    dropCaption(tr("Model", "Modell", "Model"))
                    // macOS's own pop-up button: it looks like what it is, a list to choose from
                    Picker(selection: $claudeModel) {
                        Text(defaultModelLabel).tag("")
                        Divider()
                        ForEach(modelChoices, id: \.0) { id, name, blurb in
                            Text((blurb.isEmpty ? name : "\(name) — \(blurb)") + (Assistant.heavyModel(id) ? " ⚠︎ " + tr("heavy on usage", "tung för användningen", "zwaar voor je gebruik") : "")).tag(id)
                        }
                        // one saved earlier that this copy doesn't list stays choosable until changed
                        if !claudeModel.isEmpty && !modelChoices.contains(where: { $0.0 == claudeModel }) {
                            Text(Assistant.modelName(claudeModel)).tag(claudeModel)
                        }
                    } label: { EmptyView() }
                    // as wide as its longest choice, up to a limit: beside the effort menu, two long ones pushed
                    // the card past the window's edge; narrower, it shortens the choice shown
                    .pickerStyle(.menu).labelsHidden().frame(minWidth: 150, maxWidth: 320, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .help(tr("Choose the model", "Välj modell", "Kies het model"))
                    .disabled(busy)
                }
                if who.offersEffort {
                VStack(alignment: .leading, spacing: 5) {
                    dropCaption(tr("Effort", "Ansträngning", "Inspanning"))
                    Picker(selection: $claudeEffort) {
                        Text(tr("\(who.name)'s default", "\(who.name)s standard", "standaard van \(who.name)")).tag("")
                        Divider()
                        ForEach(Self.efforts, id: \.0) { level, blurb in
                            Text("\(Self.effortName(level)) — \(blurb)" + (Assistant.heavyEffort(level) ? " ⚠︎ " + tr("heavy on usage", "tung för användningen", "zwaar voor je gebruik") : "")).tag(level)
                        }
                    } label: { EmptyView() }
                    .pickerStyle(.menu).labelsHidden().frame(minWidth: 120, maxWidth: 260, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .help(tr("Choose how long it thinks", "Välj hur länge den tänker", "Kies hoe lang hij nadenkt"))
                    .disabled(busy)
                }
                }
                Spacer()
            }
            if !modelChoices.isEmpty {
                Text(tr("These are the models your \(who.name) can use\(claudeVersion.map { " (version \($0))" } ?? ""). Update it and newer ones appear here by themselves.",
                        "Det här är modellerna ditt \(who.name) kan använda\(claudeVersion.map { " (version \($0))" } ?? ""). Uppdatera det så dyker nyare upp här av sig själva.", "Dit zijn de modellen die je \(who.name) kan gebruiken\(claudeVersion.map { " (versie \($0))" } ?? ""). Werk hem bij, dan verschijnen nieuwere hier vanzelf."))
                    .font(Theme.font(11)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            if who != .ollama && (Assistant.heavyModel(claudeModel) || Assistant.heavyEffort(claudeEffort)) {
                usageWarning(tr("This uses far more of your \(who.account) usage than \(everydayName ?? "the everyday model"). On a big course, one build can use it all up.",
                                "Det här använder mycket mer av din \(who.account)-användning än \(everydayName ?? "vardagsmodellen"). På en stor kurs kan ett enda bygge ta slut på den.",
                                "Dit gebruikt veel meer van je \(who.account)-gebruik dan \(everydayName ?? "het alledaagse model"). Bij een grote cursus kan één build alles opmaken."))
                    .padding(.top, 8)
            }
            Explain(effortBlurb, size: 11.5)
                .padding(.top, 8)
            }
    }

    /// The last card: what was chosen, then Build my plan; if it failed, what went wrong and Try again.
    /// While it builds and once it's done, the job's card is there instead (jobPanel).
    @ViewBuilder private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if quickMode {
                // Quick: what to focus on, if anything, and Simeon picks the rest
                focusField
                Text(quickPicks).font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            VStack(spacing: 0) {
                ForEach(buildSteps.filter { $0 != .overview }, id: \.self) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(flowTitle(s)).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                            .frame(width: 160, alignment: .leading)
                        Text(flowSummary(s)).font(Theme.font(13)).foregroundStyle(Theme.text)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(tr("Change", "Ändra", "Wijzigen")) { withAnimation(flowAnimation) { flow.change(to: s, quick: quickMode, advanced: advanced) } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy)
                    }
                    .padding(.vertical, 7)
                    if s != buildSteps.dropLast().last { Divider().overlay(Theme.cardStroke) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if let w = heavyWarningText { usageWarning(w) }
            if who == .ollama, let w = ollamaWarning { ollamaNote(w) }

            let minutes = who.steppedBuild ? max(5, Int((JobClock.estimate(BuildRunner.stepsClock, usual: 2 * 3600) / 60).rounded()))
                : max(5, Int((JobClock.estimate("build", usual: BackgroundWork.Kind.build.usual) * (advanced && imageHeavy ? 1.6 : 1) * (advanced && extraChecks ? 1.3 : 1) / 60).rounded()))
            Explain(tr("About \(minutes) minutes. \(who.name) reads the course, writes the plan, checks every answer and runs Simeon's tests. It runs in the background, so you can carry on; he keeps your Mac awake, as long as the lid stays open.",
                    "Ungefär \(minutes) minuter. \(who.name) läser kursen, skriver planen, kontrollerar varje svar och kör Simeons tester. Det går i bakgrunden, så du kan göra annat; han håller din Mac vaken, så länge locket är öppet.", "Ongeveer \(minutes) minuten. \(who.name) leest de cursus, schrijft het plan, controleert elk antwoord en draait de tests van Simeon. Het draait op de achtergrond, dus je kunt verder; hij houdt je Mac wakker, zolang hij openstaat."), short: tr("About \(minutes) minutes, in the background. Keep the lid open.", "Ungefär \(minutes) minuter, i bakgrunden. Håll locket öppet.", "Ongeveer \(minutes) minuten, op de achtergrond. Houd het deksel open."), size: 12)
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "person.crop.circle").font(Theme.font(10))
                Text(who.aiLine)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.font(11)).foregroundStyle(Theme.secondary.opacity(0.85))
            if let err = claude.errorMessage { errorRow(err) }
            HStack(spacing: 12) {
                if !claudeReady && !checkingClaude {
                    Button { showClaude = true } label: {
                        Text(claudeBin == nil ? tr("Needs \(who.name) — see the pill above", "Kräver \(who.name) – se knappen ovan", "Heeft \(who.name) nodig — zie het label hierboven")
                                              : tr("Sign in to \(who.name) first", "Logga in i \(who.name) först", "Log eerst in bij \(who.name)"))
                            .font(Theme.font(12)).underline()
                    }
                    .buttonStyle(QuietButtonStyle())
                } else if claude.errorMessage != nil, let p = pending, p.step > 0 || p.hasProgress(simeonRoot: simeonRoot) {
                    // stopped partway: carry on from the checkpoint, or begin again
                    Button { continueBuild() } label: {
                        Label(tr("Continue building", "Fortsätt bygga", "Verder maken"), systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canBuildSubject)
                    .keyboardShortcut(.return, modifiers: [.command])
                    Button(tr("Start over", "Börja om", "Opnieuw beginnen")) {
                        guard Self.askThrowAway(update: false, startOver: true) else { return }
                        BuildCheckpoint.throwAway(simeonRoot: simeonRoot); pending = nil; buildSubject()
                    }
                        .buttonStyle(SoftButtonStyle()).disabled(!canBuildSubject)
                } else {
                    Button { AITerms.ensure(who) { buildSubject() } } label: {
                        Label(claude.errorMessage == nil ? tr("Build my plan", "Bygg min plan", "Maak mijn plan") : tr("Try again", "Försök igen", "Probeer opnieuw"), systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canBuildSubject)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
                if advanced {
                    Button { showCommand.toggle() } label: {
                        Text(showCommand ? tr("Hide the command", "Dölj kommandot", "Opdracht verbergen") : tr("Show the command", "Visa kommandot", "Opdracht tonen"))
                            .font(Theme.font(12)).underline()
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                Spacer()
            }
            if advanced && showCommand {
                Text(plannedCommand)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    /// Quick's line under the focus box: what it chose, so nothing is hidden.
    private var quickPicks: String {
        let m = who == .ollama ? (claudeModel.isEmpty ? "Ollama" : claudeModel) : (everydayName ?? who.name)
        return tr("\(m), the everyday model, easy on your usage. The exam date is read from the course. Want to set your exam, what to cover or own files? Choose Step by step.",
                  "\(m), vardagsmodellen, snål med din användning. Tentadatumet läses från kursen. Vill du ange tenta, vad som ska ingå eller egna filer? Välj Steg för steg.",
                  "\(m), het alledaagse model, zuinig met je gebruik. De tentamendatum wordt uit de cursus gehaald. Je tentamen, wat erin moet of eigen bestanden instellen? Kies Stap voor stap.")
    }

    /// Build another: a fresh flow, from the course
    /// Build another: everything chosen goes, or everything but the course just picked.
    private func flowRestart(keepCourse: Bool = false) {
        claude.report = nil; claude.errorMessage = nil; claude.logLines = []
        if !keepCourse { sourceDir = "" }
        notes = ""; examText = ""; knowsExamDate = false; seasonExam = ""
        ownFiles = []; notesFile = ""; imageHeavy = false
        missingAfter = nil; savedReport = nil; reportFull = false; builtPlan = nil
        withAnimation(flowAnimation) { flow = BuildFlow() }
        kept = Reports.kept(simeonRoot: simeonRoot)
    }

    private var examDateField: some View {
        VStack(alignment: .leading, spacing: 6) {
            (Text(tr("Exam date", "Tentadatum", "Tentamendatum")).foregroundStyle(Theme.text)
             + Text(tr("  (optional)", "  (valfritt)", "  (optioneel)")).foregroundStyle(Theme.secondary))
                .font(Theme.font(13, .medium))
            HStack(spacing: 8) {
                TextField(tr("e.g. 14 Jan", "t.ex. 14 jan", "bijv. 14 jan"), text: $examText)
                    .focused($flowFocus, equals: .exam)
                    .textFieldStyle(.plain)
                    .font(Theme.font(15))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(width: 200)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.stroke2))
                    .onChange(of: examText) { _, t in
                        if knowsExamDate, t == Self.longDate(examDate) { return }   // the app's own words for the date it has
                        if let d = DateEntry.parse(t) { examDate = d; knowsExamDate = true } else { knowsExamDate = false }
                    }
                Button { showCalendar = true } label: {
                    Label(tr("Calendar", "Kalender", "Kalender"), systemImage: "calendar")
                }
                .buttonStyle(SoftButtonStyle())
                .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("When is the exam?", "När är tentan?", "Wanneer is het tentamen?")).font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
                        DatePicker("", selection: Binding(get: { examDate }, set: { d in
                            examDate = d; knowsExamDate = true; examText = Self.longDate(d)
                        }), in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden()
                            .scaleEffect(1.25, anchor: .topLeading)
                            .frame(width: 340, height: 260, alignment: .topLeading)
                        HStack { Spacer(); Button(tr("Done", "Klar", "Klaar")) { showCalendar = false }.buttonStyle(PrimaryButtonStyle()) }
                    }
                    .padding(18)
                }
                Spacer(minLength: 0)
            }
            Group {
                if examText.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(tr("Leave it empty and \(who.name) reads it from the course.", "Lämna tomt så läser \(who.name) det från kursen.", "Laat het leeg, dan haalt \(who.name) het uit de cursus."))
                        .foregroundStyle(Theme.secondary)
                } else if knowsExamDate {
                    Text("→ " + Self.longDate(examDate)).foregroundStyle(Theme.good)
                } else {
                    Text(tr("That isn't a date Simeon can read. Try \"14 Jan\" or \"14/1\".", "Det är inget datum Simeon kan läsa. Prova \"14 jan\" eller \"14/1\".", "Dat is geen datum die Simeon kan lezen. Probeer \"14 jan\" of \"14/1\"."))
                        .foregroundStyle(Theme.warn)
                }
            }
            .font(Theme.font(11.5))
        }
    }

    /// "Thursday 14 January 2027", in the app's language.
    static func longDate(_ d: Date) -> String { DateEntry.long(d, locale: Lang.locale) }

    /// Exactly what gets run, with the prompt folded down to its first line — the rest of
    /// it is the build-subject procedure, and it is long.
    private var plannedCommand: String {
        let prompt = BuildRunner.prompt(source: sourceDir.isEmpty ? "<course export>" : sourceDir,
                                        examDate: knowsExamDate ? examDate : nil, notes: notes,
                                        imageHeavy: advanced && imageHeavy, extraChecks: advanced && extraChecks,
                                        lectures: advanced && lectureByLecture, keepLibrary: keepLibrary, notesFile: notesFile, ownFiles: ownFiles,
                                        assistant: who, simeonRoot: simeonRoot)
        let args = BuildRunner.arguments(prompt: prompt, source: sourceDir, model: buildModel,
                                         effort: buildEffort, assistant: who, notesFile: notesFile, ownFiles: ownFiles)
        let shown = args.map { a -> String in
            if a == prompt { return "\"" + (prompt.split(separator: "\n").first.map(String.init) ?? "") + " …\"" }
            return a.contains(" ") ? "\"\(a)\"" : a
        }
        return "cd \(simeonRoot)\n\(who.binaryName) " + shown.joined(separator: " ")
    }

    private func reportCard(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.good)
                Text(tr("\(who.name)'s report", "Rapport från \(who.name)", "Verslag van \(who.name)")).font(Theme.font(14)).foregroundStyle(Theme.text)
            }
            reportBody(report)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Plans made before, each with a tick and its last report a click away (Reports.kept): so starting
    /// a new plan doesn't lose what the last one said.
    private var earlierReports: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.2)) { keptOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: keptOpen ? "chevron.down" : "chevron.right").font(Theme.font(10, .semibold))
                    Text(tr("Reports on plans you've made", "Rapporter om planer du har gjort", "Verslagen over plannen die je hebt gemaakt"))
                        .font(Theme.font(13, .medium))
                    Text("\(kept.count)").font(Theme.font(11)).foregroundStyle(Theme.secondary.opacity(0.8))
                    Spacer()
                }
                .foregroundStyle(Theme.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if keptOpen {
                VStack(spacing: 0) {
                    ForEach(kept) { k in
                        keptRow(k)
                        if k.id != kept.last?.id { Divider().overlay(Theme.cardStroke) }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .panel()
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder private func keptRow(_ k: Reports.Kept) -> some View {
        let shown = keptShown == k.id
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.15)) { keptShown = shown ? nil : k.id } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                    Text(plans.first { $0.id == k.plan }.map { pickerName($0) } ?? k.folder.lastPathComponent)
                        .font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 8)
                    if let at = k.at {
                        Text((k.kind == "Update" ? tr("Updated ", "Uppdaterad ", "Bijgewerkt ") : tr("Built ", "Byggd ", "Gemaakt "))
                             + at.formatted(.dateTime.day().month(.abbreviated).locale(Lang.locale)))
                            .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    }
                    Image(systemName: shown ? "chevron.up" : "chevron.down").font(Theme.font(10, .semibold)).foregroundStyle(Theme.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if shown {
                ReportText(report: k.text, size: 12)       // Claude writes Markdown
                HStack(spacing: 10) {
                    Button(tr("Open the plan", "Öppna planen", "Open het plan")) { openSimeon(hash: "#/\(k.plan)/dash") }
                        .buttonStyle(SoftButtonStyle()).disabled(simeonPage == nil)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([k.folder.appendingPathComponent(Reports.file)]) } label: {
                        Label(tr("Every report on it", "Alla rapporter om den", "Alle verslagen erover"), systemImage: "doc.text")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .help(tr("In the plan's folder, as reports.md", "I planens mapp, som reports.md", "In de map van het plan, als reports.md"))
                    Spacer()
                }
            }
        }
        .padding(.vertical, 9)
    }

    /// The report's first lines, the whole of it a click away, and where it's kept
    private func reportBody(_ report: String) -> some View {
        let more = Reports.lines(report).count > 5
        return VStack(alignment: .leading, spacing: 10) {
            ReportText(report: report, limit: reportFull ? nil : 5)       // Claude writes Markdown
            HStack(spacing: 10) {
                if more {
                    Button(reportFull ? tr("Show less", "Visa mindre", "Minder tonen") : tr("Show the whole report", "Visa hela rapporten", "Toon het hele verslag")) {
                        withAnimation(.easeOut(duration: 0.15)) { reportFull.toggle() }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                if let f = savedReport {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([f]) } label: {
                        Label(tr("Kept with the plan", "Sparad med planen", "Bewaard bij het plan"), systemImage: "doc.text")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .help(tr("In the plan's folder, as reports.md. The next update of this plan reads it.",
                             "I planens mapp, som reports.md. Nästa uppdatering av planen läser den.", "In de map van het plan, als reports.md. De volgende update van dit plan leest het."))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the course names that its Canvas export didn't have, from the plan the run just
    /// wrote: so the student knows the plan is built without them, and how to add them.
    private func missingCard(_ m: MissingFound) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "tray").foregroundStyle(Theme.warn)
                Text(tr("Not in the Canvas export: \(m.items.count)", "Inte med i Canvas-exporten: \(m.items.count)", "Niet in de Canvas-export: \(m.items.count)"))
                    .font(Theme.font(14)).foregroundStyle(Theme.text)
            }
            Text(tr("The course names these, but Simeon couldn't get them from Canvas, so the plan is built without them.",
                    "Kursen nämner de här, men Simeon kunde inte hämta dem från Canvas, så planen är byggd utan dem.", "De cursus noemt deze, maar Simeon kon ze niet uit Canvas halen, dus het plan is zonder ze gemaakt."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(m.items.prefix(6)) { x in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(x.what).font(Theme.font(12.5, .medium)).foregroundStyle(Theme.text)
                        Text("\(x.place) · \(x.reason)").font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if m.items.count > 6 {
                    Text(tr("…and \(m.items.count - 6) more, listed on the plan's dashboard.",
                            "…och \(m.items.count - 6) till, listade på planens översikt.", "…en nog \(m.items.count - 6), op het dashboard van het plan."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                }
            }
            HStack(spacing: 10) {
                Button(tr("Update the plan with them…", "Uppdatera planen med dem…", "Werk het plan ermee bij…")) {
                    if plans.contains(where: { $0.id == m.plan }) { updatePlan = m.plan }
                    if screen != .update { openUpdate() }
                }
                .buttonStyle(SoftButtonStyle())
                Text(tr("Once you have them, come back and update the plan: put them in one folder and add it under Your own files.",
                        "När du har dem, kom tillbaka och uppdatera planen: lägg dem i en mapp och lägg till den under Dina egna filer.", "Heb je ze? Kom dan terug en werk het plan bij: zet ze in één map en voeg die toe onder Je eigen bestanden."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Offered once, when a first plan is ready, and never at launch: asked for
    /// notifications before there is anything to be reminded of, most people say no.
    /// Only a yes here brings up macOS's own question.
    private var remindOffer: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "bell.badge").foregroundStyle(Theme.accent)
                Text(tr("Want a nudge to study it?", "Vill du ha en påminnelse att plugga?", "Wil je een seintje om ermee te studeren?")).font(Theme.font(14)).foregroundStyle(Theme.text)
            }
            Text(tr("Simeon can remind you each day, with where your plan has got to and how long is "
                    + "left before the exam. You choose when, and can change or stop them any time.",
                    "Simeon kan påminna dig varje dag om var du är i planen och hur länge det är kvar "
                    + "till tentan. Du väljer när, och kan ändra eller stänga av dem när som helst.",
           "Simeon kan je elke dag herinneren aan waar je plan staat en hoe lang het nog is "
                    + "tot het tentamen. Jij kiest wanneer, en kunt ze altijd wijzigen of stoppen."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { acceptReminders() } label: { Label(tr("Remind me", "Påminn mig", "Herinner me"), systemImage: "bell") }
                    .buttonStyle(PrimaryButtonStyle())
                Button(tr("Not now", "Inte nu", "Niet nu")) { remindOffered = true }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// macOS asks now; given, Simeon opens with reminders on, at that plan's settings.
    private func acceptReminders() {
        remindOffered = true
        reminders.ask { ok in
            guard ok else { return }
            ask.turnOnReminders = true
            openSimeon()
        }
    }

    private var claudePill: some View {
        Button { showClaude = true } label: {
            HStack(spacing: 7) {
                Circle().fill(checkingClaude ? Theme.secondary : claudeReady ? Theme.good : Theme.warn)
                    .frame(width: 8, height: 8)
                Text(checkingClaude ? tr("Checking…", "Kontrollerar…", "Controleren…") : claudeReady ? tr("\(who.name) ready", "\(who.name) redo", "\(who.name) klaar")
                     : claudeBin == nil ? tr("\(who.name) not found", "\(who.name) hittades inte", "\(who.name) niet gevonden") : tr("\(who.name): sign in", "\(who.name): logga in", "\(who.name): inloggen"))
                    .font(Theme.font(12, .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 7).padding(.horizontal, 11)
            .panel(Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showClaude, arrowEdge: .bottom) { claudePopover }
    }

    private var claudePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(claudeReady ? tr("\(who.name) is ready", "\(who.name) är redo", "\(who.name) is klaar")
                 : claudeBin == nil ? tr("\(who.name) isn’t installed", "\(who.name) är inte installerat", "\(who.name) is niet geïnstalleerd")
                 : tr("\(who.name) needs signing in", "\(who.name) behöver loggas in", "\(who.name) moet inloggen")).font(Theme.font(14)).foregroundStyle(Theme.text)
            if let bin = claudeBin {
                Text(bin).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
                    .textSelection(.enabled)
                if claudeSignedIn {
                    if let v = claudeVersion {
                        Text(tr("Version \(v)", "Version \(v)", "Versie \(v)") + (who == .claude && Assistant.isDesktopCopy(bin) ? tr(", the one the Claude app keeps", ", den som Claude-appen har", ", die van de Claude-app") : ""))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                    }
                    Text(tr("It runs \(who.onAccount), in the Simeon folder, on Simeon's build-subject procedure.",
                            "Det körs \(who.onAccount), i Simeon-mappen, enligt Simeons procedur för att bygga en plan.", "Het draait \(who.onAccount), in de Simeon-map, volgens de build-subject-procedure van Simeon."))
                        .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                } else {
                    SignInGuide(who: who, bin: bin)
                }
            } else {
                InstallGuide(who: who)
            }
            chosenPathRow
            Divider()
            Button { findClaude() } label: { Label(tr("Recheck", "Kontrollera igen", "Opnieuw controleren"), systemImage: "arrow.clockwise") }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: - popovers

    private var ollamaPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(status.ready ? Theme.good : Theme.warn).frame(width: 9, height: 9)
                Text(status.ready ? tr("Ollama is ready", "Ollama är redo", "Ollama is klaar") : tr("Ollama isn’t ready", "Ollama är inte redo", "Ollama is niet klaar"))
                    .font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
            }
            if status.ready {
                Text(tr("\(status.models.count) model(s) available. Selected: \(model).", "\(status.models.count) modell(er) tillgängliga. Vald: \(model).", "\(status.models.count) model(len) beschikbaar. Gekozen: \(model)."))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            } else {
                ForEach(problemsToShow, id: \.self) { p in
                    Text("• \(p)").font(Theme.font(12)).foregroundStyle(Theme.secondary)
                }
                HStack(spacing: 8) {
                    Button(tr("Open Ollama", "Öppna Ollama", "Open Ollama")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Ollama.app"))
                    }.buttonStyle(SoftButtonStyle())
                    Button(tr("Copy pull command", "Kopiera pull-kommandot", "Pull-opdracht kopiëren")) {
                        let cmd = "ollama pull \(model)\nollama pull nomic-embed-text"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(cmd, forType: .string)
                    }.buttonStyle(QuietButtonStyle())
                }
            }
            Divider()
            Button { refresh() } label: { Label(tr("Recheck", "Kontrollera igen", "Opnieuw controleren"), systemImage: "arrow.clockwise") }
                .buttonStyle(QuietButtonStyle())
                .disabled(status.checking)
        }
        .padding(16)
        .frame(width: 320)
    }

    /// Which subscription does the work. Two programs, one job: both run on this Mac,
    /// both take a prompt and give back text, and neither one sends anything anywhere
    /// the other would not. Pick whichever you already pay for.
    private var assistantSetting: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingLine(tr("Your assistant", "Din assistent", "Je assistent"),
                        info: who == .claude
                            ? tr("Claude Code, on your own Claude subscription.", "Claude Code, på ditt eget Claude-abonnemang.", "Claude Code, op je eigen Claude-abonnement.")
                            : who == .codex ? tr("ChatGPT Codex, on your own ChatGPT subscription.", "ChatGPT Codex, på ditt eget ChatGPT-abonnemang.", "ChatGPT Codex, op je eigen ChatGPT-abonnement.")
                            : tr("Most private: your course stays on this Mac. Ollama is free, and nothing leaves it. Plans are rougher: it needs 16 GB of memory or more, and does best with 32 GB or more.", "Mest privat: din kurs stannar på den här Macen. Ollama är gratis, och inget lämnar den. Planerna blir grövre: den behöver 16 GB minne eller mer, och klarar sig bäst med 32 GB eller mer.", "Meest privé: je cursus blijft op deze Mac. Ollama is gratis, en er verlaat niets de Mac. Plannen zijn ruwer: het heeft 16 GB geheugen of meer nodig, en werkt het best met 32 GB of meer.")) {
                Picker("", selection: $assistantRaw) {
                    Text("Claude Code").tag("claude")
                    Text(tr("ChatGPT Codex", "ChatGPT Codex", "ChatGPT Codex")).tag("codex")
                    Text(tr("Ollama", "Ollama", "Ollama")).tag("ollama")
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
                .disabled(busy || claude.isRunning)
            }
            connectRow
            if who == .ollama, let w = ollamaWarning { ollamaNote(w).padding(.top, 4) }
        }
        .onChange(of: claudeModel) { _, _ in checkOllamaSize() }
    }

    /// Training (Training.swift): turned off before a job reads a course.
    private var trainingRow: some View {
        let since = trainingTick >= 0 ? Training.offSince(who) : nil
        return SettingLine(tr("Training", "Träning", "Training"),
                           info: tr("Whether \(who.company) may use what Simeon sends to train its models. Simeon asks you to turn it off, in your own account, before a plan reads your course.",
                                    "Om \(who.company) får använda det Simeon skickar för att träna sina modeller. Simeon ber dig stänga av det, i ditt eget konto, innan en plan läser din kurs.",
                                    "Of \(who.company) wat Simeon stuurt mag gebruiken om zijn modellen te trainen. Simeon vraagt je het uit te zetten, in je eigen account, voordat een plan je cursus leest."),
                           status: since.map { tr("You turned it off on \($0.formatted(date: .abbreviated, time: .omitted)).", "Du stängde av den \($0.formatted(date: .abbreviated, time: .omitted)).", "Je hebt het uitgezet op \($0.formatted(date: .abbreviated, time: .omitted)).") }
                                ?? tr("Not turned off yet.", "Inte avstängd än.", "Nog niet uitgezet."),
                           tone: since == nil ? Theme.secondary : Theme.good) {
            Button(since == nil ? tr("How…", "Hur…", "Hoe…") : tr("Open the setting", "Öppna inställningen", "Open de instelling")) {
                if since == nil { AITerms.ensure(who, again: true) } else { NSWorkspace.shared.open(Training.settingsURL(who)) }
                trainingTick += 1
            }
            .buttonStyle(QuietButtonStyle())
        }
        .settingSpot("training")
    }

    /// Choosing an assistant and connecting to it are the same thought, so they are in
    /// the same place. The pill on the build screen says the same thing, for when you are
    /// already there — but nobody should have to find it to sign in.
    /// " · 2.1.286, the Claude app's": which copy is in use, so an old one is plain to see.
    private var whichCopy: String {
        guard let v = claudeVersion else { return "" }
        let app = who == .claude && claudeBin.map(Assistant.isDesktopCopy) == true
        return " · " + v + (app ? tr(", the Claude app's", ", Claude-appens", ", die van de Claude-app") : "")
    }

    @ViewBuilder private var connectRow: some View {
        HStack(spacing: 7) {
            Circle().fill(checkingClaude ? Theme.secondary : claudeReady ? Theme.good : Theme.warn)
                .frame(width: 7, height: 7)
            Text(checkingClaude ? tr("Checking…", "Kontrollerar…", "Controleren…")
                 : claudeReady ? tr("Connected", "Ansluten", "Verbonden") + whichCopy
                 : claudeBin == nil ? tr("Not installed", "Inte installerat", "Niet geïnstalleerd") : tr("Not signed in", "Inte inloggad", "Niet ingelogd"))
                .font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
            Spacer()
            Button { findClaude() } label: {
                Image(systemName: "arrow.clockwise").font(Theme.font(10.5))
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(checkingClaude)
            .help(tr("Recheck", "Kontrollera igen", "Opnieuw controleren"))
        }
        .padding(.top, 2)
        if claudeBin == nil && !checkingClaude {
            InstallGuide(who: who, size: 11.5).padding(.top, 4)
        }

        if let bin = claudeBin, !claudeSignedIn, !checkingClaude {
            SignInGuide(who: who, bin: bin, size: 11.5).padding(.top, 4)
            Text(bin).font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.secondary.opacity(0.8)).textSelection(.enabled)
        }
    }

    /// How study reminders stand on this Mac (RemindersSettings under it sets them up).
    private var remindersSetting: some View {
        let status: String, tone: Color
        if reminders.allowed == false {
            status = tr("Notifications are off for Simeon.", "Notiser är avstängda för Simeon.", "Meldingen staan uit voor Simeon."); tone = Theme.warn
        } else if let next = reminders.next {
            status = tr("\(reminders.waiting) waiting. Next: \(next.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale))).",
                        "\(reminders.waiting) väntar. Nästa: \(next.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale))).",
                        "\(reminders.waiting) wachtend. Volgende: \(next.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)))."); tone = Theme.good
        } else {
            status = tr("None waiting yet.", "Inga väntar än.", "Nog niets wachtend."); tone = Theme.secondary
        }
        return SettingLine(tr("Study reminders", "Studiepåminnelser", "Studieherinneringen"),
                           info: tr("They arrive as notifications on this Mac, even with the app shut, on the days your schedule gives a plan. A plan can have its own times on your study page.",
                                    "De kommer som notiser på den här Macen, även när appen är stängd, de dagar ditt schema ger en plan. En plan kan ha egna tider på din studiesida.",
                                    "Ze komen als meldingen op deze Mac, ook als de app dicht is, op de dagen die je schema aan een plan geeft. Een plan kan eigen tijden hebben op je studiepagina."),
                           status: status, tone: tone) {
            if reminders.allowed == false {
                Button(tr("Open System Settings", "Öppna Systeminställningar", "Open Systeeminstellingen")) { Reminders.openSettings() }.buttonStyle(QuietButtonStyle())
            }
        }
        .onAppear { reminders.refresh() }
    }

    private var chosenPath: Binding<String> { who == .claude ? $claudePath : $codexPath }

    /// Finding it covers the usual installs, but a Mac app gets no shell PATH, so one put
    /// somewhere else (nvm, Volta, a custom npm prefix) needs choosing by hand. Offered
    /// only when it isn't found, and shown while a chosen one is in use so it can be undone.
    @ViewBuilder private var chosenPathRow: some View {
        if !whoPath.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Using the one you chose:", "Använder den du valde:", "De gekozen versie wordt gebruikt:")).font(Theme.font(10.5)).foregroundStyle(Theme.secondary)
                Text((whoPath as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.secondary.opacity(0.8)).textSelection(.enabled)
                HStack(spacing: 8) {
                    Button(tr("Choose another…", "Välj en annan…", "Kies een andere…")) { chooseAssistant() }.buttonStyle(QuietButtonStyle())
                    Button(tr("Find it automatically", "Hitta den automatiskt", "Zoek hem automatisch")) { chosenPath.wrappedValue = "" }
                        .buttonStyle(QuietButtonStyle())
                }
            }
        } else if claudeBin == nil && !checkingClaude {
            HStack(spacing: 8) {
                Text(tr("Can’t find \(who.name).", "Hittar inte \(who.name).", "Kan \(who.name) niet vinden.")).font(Theme.font(10.5)).foregroundStyle(Theme.secondary)
                Button(tr("Choose it…", "Välj den…", "Kiezen…")) { chooseAssistant() }.buttonStyle(SoftButtonStyle())
            }
        }
    }

    private func chooseAssistant() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.showsHiddenFiles = true                   // ~/.nvm, ~/.volta and the like
        panel.treatsFilePackagesAsDirectories = true    // the copy inside an .app
        panel.message = tr("Choose the \(who.binaryName) program. In Terminal, "
                           + "\"which \(who.binaryName)\" shows where it is.",
                           "Välj programmet \(who.binaryName). I Terminal visar "
                           + "\"which \(who.binaryName)\" var det ligger.",
           "Kies het programma \(who.binaryName). In Terminal laat "
                           + "\"which \(who.binaryName)\" zien waar het staat.")
        panel.directoryURL = whoPath.isEmpty
            ? URL(fileURLWithPath: NSHomeDirectory())
            : URL(fileURLWithPath: whoPath).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { chosenPath.wrappedValue = url.path }
    }

    /// Settings, as a Mac app has them: tabs along the top (SettingsTab, Settings.swift), in a sheet that opens from
    /// anywhere (the button on the home screen, or ⌘,). Each tab is one view below.
    private var settingsSheet: some View {
        let section = SettingsTab(rawValue: settingsTab) ?? .general
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                SettingsSidebar(selection: $settingsTab, advanced: $advancedShown,
                                open: { f in
                    if let study = f.study { showSettings = false; openSimeon(hash: "#/settings/\(study)"); return }
                    if let tab = f.tab { settingsTab = tab.rawValue }
                    settingsHit = f.isSection ? nil : f.id
                })
                    .modifier(SidebarSurface())
                    .zIndex(1)   // its search's list hangs over the pane
                if !Look.glass { Divider().overlay(Theme.cardStroke) }
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(section.label).font(Theme.font(17, .semibold)).foregroundStyle(Theme.text)
                            Text(section.header).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, 4)
                        switch section {
                        case .time: YourTimeSettings(summary: today)
                        case .general: settingsGeneral
                        case .appearance: settingsAppearance
                        case .home: settingsHome
                        case .desktop: EdgeTabSettings()
                        case .studying: settingsStudying
                        case .devices: settingsDevices
                        case .connection: settingsConnection
                        case .canvas: settingsCanvas
                        case .reminders: settingsReminders
                        case .privacy: SettingsCard { countsSetting.settingSpot("counts") }
                        case .advanced: settingsAdvanced
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(section)   // each section opens at its top
                .environment(\.settingsHit, settingsHit)
                .onChange(of: settingsHit) { _, hit in
                    guard let hit else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(hit, anchor: .center) } }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if settingsHit == hit { settingsHit = nil } }
                }
                }
            }
            if !Look.glass { Divider().overlay(Theme.cardStroke) }
            HStack {
            HStack(spacing: 4) {
                    Image(systemName: "ladybug").font(Theme.font(11)).foregroundStyle(Theme.secondary)
                    Text(tr("Found a bug? Email", "Hittat ett fel? Mejla", "Een bug gevonden? Mail")).font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
                    Button(Links.bugAddress) { Links.open(Links.bug()) }
                        .buttonStyle(.plain).font(Theme.font(11.5)).foregroundStyle(Theme.accent)
                }
                Spacer()
                Button(tr("Done", "Klar", "Klaar")) { showSettings = false }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 620, height: 580)   // the window's own width, so it never hangs over its sides
        .background(Backdrop())
        .onAppear { if updates.current == nil { advancedShown = true } }   // a copy of your own: Advanced is for it
    }

    /// A choice from a short list, at the right of its row.
    private func menu(_ value: Binding<String>, _ options: [(String, String)], touch: Bool = false) -> some View {
        Picker("", selection: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; if touch { Prefs.touch() } })) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize()
    }
    private func segments(_ value: Binding<String>, _ options: [(String, String)], touch: Bool = false) -> some View {
        Picker("", selection: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; if touch { Prefs.touch() } })) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
    private func onOff(_ value: Binding<String>, touch: Bool = true) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != "off" }, set: { value.wrappedValue = $0 ? "on" : "off"; if touch { Prefs.touch() } })
    }

    /// Language, opening at login, and updates.
    @ViewBuilder private var settingsGeneral: some View {
        SettingsCard {
            // Auto is the Mac's language, or the one set for Simeon in System Settings
            SettingLine(tr("Language", "Språk", "Taal"), info: tr("Auto follows your Mac's language. A plan stays in the language it was built in.",
                                                                  "Auto följer din Macs språk. En plan är kvar på det språk den byggdes på.",
                                                                  "Auto volgt de taal van je Mac. Een plan blijft in de taal waarin het is gemaakt.")) {
                Picker("", selection: Binding(get: { language }, set: { language = $0; Lang.refresh() })) {
                    Text("Auto").tag("auto"); Text("English").tag("en"); Text("Svenska").tag("sv"); Text("Nederlands").tag("nl")
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
            }
            .settingSpot("language")
            LoginItemSetting().settingSpot("login")
            updatesSetting.settingSpot("updates")
        }
    }

    /// Study reminders, and backups of your progress.
    @ViewBuilder private var settingsReminders: some View {
        SettingsCard {
            remindersSetting.settingSpot("reminders.study")
            RemindersSettings(openPage: { showSettings = false; openSimeon() })
        }
        SettingsCard {
            backupsSetting.settingSpot("backups")
            PutBackSetting(openPage: { showSettings = false; openSimeon() })
        }
    }

    /// How Simeon looks: here and on the study page (Prefs), whichever changed last.
    @ViewBuilder private var settingsAppearance: some View {
        let names: [String: String] = ["orange": tr("Simeon orange", "Simeon-orange", "Simeon-oranje"), "blue": tr("Blue", "Blå", "Blauw"),
                                       "green": tr("Green", "Grön", "Groen"), "purple": tr("Purple", "Lila", "Paars"),
                                       "pink": tr("Pink", "Rosa", "Roze"), "graphite": tr("Graphite", "Grafit", "Grafiet")]
        SettingsCard {
            SettingLine(tr("Appearance", "Utseende", "Weergave")) {
                menu($appearance, [("auto", "Auto"), ("light", tr("Light", "Ljust", "Licht")), ("dark", tr("Dark", "Mörkt", "Donker")),
                                   ("midnight", tr("Midnight", "Midnatt", "Middernacht"))], touch: true)
            }
            .settingSpot("appearance.theme")
            // glass, grey glass, solid or matte: only where there's glass to choose; the study page's Finish is the same setting (Prefs)
            if Look.available {
                SettingLine(tr("Finish", "Yta", "Afwerking"), info: tr("Glass; grey glass, with no colour behind it; solid, the cards solid and glass only on what floats; or flat, as Simeon was before.", "Glas; grått glas, utan färg bakom; fast, korten fasta och glas bara på det som svävar; eller platt, som Simeon var förut.", "Glas; grijs glas, zonder kleur erachter; effen, de kaarten effen en glas alleen op wat zweeft; of vlak, zoals Simeon eerst was.")) {
                    segments($look, [("glass", tr("Glass", "Glas", "Glas")), ("grey", tr("Grey glass", "Grått glas", "Grijs glas")),
                                     ("solid", tr("Solid", "Fast", "Effen")), ("matte", tr("Matte", "Matt", "Mat"))], touch: true)
                }
                .settingSpot("finish")
            }
            // snow behind the cards: a switch only while it's falling, 1 December to 6 January (Snow.swift)
            if Season.christmas() {
                SettingLine(tr("Snow", "Snö", "Sneeuw"), info: tr("From 1 December to 6 January, snow falls behind your cards. With Reduce Motion on, it stays still.",
                                                                  "Från 1 december till 6 januari faller snö bakom dina kort. Med Minska rörelse på står den still.",
                                                                  "Van 1 december tot 6 januari valt er sneeuw achter je kaarten. Met Minder beweging aan blijft hij stil.")) {
                    SettingSwitch(on: $snowOn)
                }
                .settingSpot("snow")
            }
            SettingLine(tr("Accent", "Accentfärg", "Accentkleur")) {
                HStack(spacing: 8) {
                    ForEach(["orange", "blue", "green", "purple", "pink", "graphite"], id: \.self) { k in
                        let t = Theme.accents[k]!
                        Button { accent = k; Prefs.touch() } label: {
                            Circle().fill(Color(nsColor: NSColor(srgbRed: Double((t.fillLight >> 16) & 0xFF) / 255, green: Double((t.fillLight >> 8) & 0xFF) / 255,
                                                                 blue: Double(t.fillLight & 0xFF) / 255, alpha: 1)))
                                .frame(width: 16, height: 16)
                                .overlay(Circle().stroke(accent == k ? Theme.text : .clear, lineWidth: 1.5).padding(-2.5))
                        }
                        .buttonStyle(.plain).help(names[k] ?? k)
                    }
                }
                .padding(.trailing, 3)
            }
            .settingSpot("accent")
            SettingLine(tr("Font", "Typsnitt", "Lettertype"), info: tr("Easy to read is Verdana, wide and clear, which many people with dyslexia find easier.",
                                                                       "Lättläst är Verdana, brett och tydligt, som många med dyslexi tycker är lättare.",
                                                                       "Makkelijk leesbaar is Verdana, breed en duidelijk, wat veel mensen met dyslexie makkelijker vinden.")) {
                menu($fontChoice, [("simeon", "Simeon"), ("system", tr("Plain", "Enkelt", "Eenvoudig")), ("easy", tr("Easy to read", "Lättläst", "Makkelijk leesbaar")),
                                   ("serif", tr("Serif", "Antikva", "Schreef"))], touch: true)
            }
            .settingSpot("font")
            SettingLine(tr("Text size", "Textstorlek", "Tekstgrootte")) {
                segments($textSize, [("s", "A−"), ("m", "A"), ("l", "A+"), ("xl", "A++")], touch: true)
            }
            .settingSpot("size")
            SettingLine(tr("Simeon's voice", "Simeons ton", "De toon van Simeon"), info: tr("Cheeky makes him tease you a little, in his hellos, reminders and notes, and he means well.",
                                                                                             "Kaxig gör att han retas lite, i hälsningar, påminnelser och lappar, och han menar väl.",
                                                                                             "Brutaal laat hem je een beetje plagen, in begroetingen, herinneringen en briefjes, en hij bedoelt het goed.")) {
                segments($voice, [("kind", tr("Kind", "Snäll", "Vriendelijk")), ("cheeky", tr("Cheeky", "Kaxig", "Brutaal"))], touch: true)
            }
            .settingSpot("voice")
            SettingLine(tr("Descriptions", "Beskrivningar", "Beschrijvingen"), info: tr("Short keeps each step to a line, with the rest behind ⓘ. Full shows every description.",
                                                                                        "Korta håller varje steg till en rad, med resten bakom ⓘ. Fullständiga visar alla beskrivningar.",
                                                                                        "Kort houdt elke stap bij één regel, met de rest achter ⓘ. Volledig toont alle beschrijvingen.")) {
                segments($descriptions, [("short", tr("Short", "Korta", "Kort")), ("full", tr("Full", "Fullständiga", "Volledig"))], touch: true)
            }
            .settingSpot("descriptions")
        }
    }

    /// What's on the home screen. (miniSimeon and the menu bar are their own section: EdgeTabSettings, EdgeTab.swift.)
    @ViewBuilder private var settingsHome: some View {
        SettingsCard {
            homeToggle($homeTodayOn, spot: "hometoday",
                       tr("Today's plans", "Dagens planer", "De plannen van vandaag"),
                       tr("The strip with the plan to do first, and Continue. Your plans are always under My plans.",
                          "Remsan med planen att göra först, och Fortsätt. Dina planer finns alltid under Mina planer.",
                          "De strook met het plan dat eerst moet, en Verder. Je plannen staan altijd onder Mijn plannen."))
            homeToggle($homeSeasonOn, spot: "homeseason",
                       tr("This exam season", "Den här tentaperioden", "Deze tentamenperiode"),
                       tr("Your exams and your time, or the card to set them up. Off, it's still under Do more.",
                          "Dina tentor och din tid, eller kortet för att lägga in dem. Av finns den fortfarande under Gör mer.",
                          "Je tentamens en je tijd, of de kaart om ze in te stellen. Uit staat hij nog steeds onder Meer doen."))
            homeToggle($homeStreakOn, spot: "homestreak",
                       tr("Your streak, on your picture", "Din svit, på din bild", "Je reeks, op je foto"),
                       tr("The flame and the days in a row, top right. Your streak still counts with it off.",
                          "Lågan och dagarna i rad, uppe till höger. Din svit räknas fortfarande när den är av.",
                          "De vlam en de dagen op rij, rechtsboven. Je reeks telt nog steeds als hij uit staat."))
            homeToggle($homeButtonsOn, spot: "homebuttons",
                       tr("New plan, My plans and Do more", "Ny plan, Mina planer och Gör mer", "Nieuw plan, Mijn plannen en Meer doen"),
                       tr("The row of buttons under the cards. Off, they're all still in the File menu: ⌘N for a new plan, ⌘O for your plans.",
                          "Raden med knappar under korten. Av finns de alla kvar i Arkiv-menyn: ⌘N för en ny plan, ⌘O för dina planer.",
                          "De rij knoppen onder de kaarten. Uit staan ze allemaal nog in het menu Archief: ⌘N voor een nieuw plan, ⌘O voor je plannen."))
            homeToggle($homeChatOn, spot: "homechat",
                       tr("Chat with Simeon", "Chatta med Simeon", "Chatten met Simeon"),
                       tr("A line on the home screen to ask Simeon anything, or say what you want to do. Off by default, for a cleaner home screen; everything it offers is also in the buttons below it.",
                          "En rad på startskärmen där du kan fråga Simeon vad som helst, eller säga vad du vill göra. Av som standard, för en renare startskärm; allt den erbjuder finns också i knapparna under den.",
                          "Een regel op het startscherm om Simeon van alles te vragen, of te zeggen wat je wilt doen. Standaard uit, voor een rustiger startscherm; alles wat hij biedt staat ook in de knoppen eronder."))
        }
    }

    /// One of Simeon home screen's switches: what it shows, with a line on it behind ⓘ.
    private func homeToggle(_ on: Binding<Bool>, spot: String, _ title: String, _ line: String) -> some View {
        SettingLine(title, info: line) { SettingSwitch(on: on) }.settingSpot(spot)
    }

    /// Studying: the study page's focus timer, Simeon along its bottom, its messages and tips. The page has them too, and a
    /// change in either shows in the other within a couple of seconds (Prefs, the page's apTick).
    @ViewBuilder private var settingsStudying: some View {
        let mins = { (n: Int) in tr("\(n) min", "\(n) min", "\(n) min") }
        SettingsCard {
            SettingLine(tr("Focus", "Fokus", "Focus"), info: tr("How long a focus block lasts on the study page's timer.", "Hur länge ett fokuspass varar på studiesidans timer.", "Hoe lang een focusblok duurt op de timer van de studiepagina.")) {
                Stepper(mins(Int(focusMin) ?? 25), value: Binding(get: { Int(focusMin) ?? 25 }, set: { focusMin = String(min(90, max(5, $0))); Prefs.touch() }), in: 5...90, step: 5)
                    .font(Theme.font(12)).fixedSize()
            }
            .settingSpot("focus")
            SettingLine(tr("Break", "Paus", "Pauze")) {
                Stepper(mins(Int(breakMin) ?? 5), value: Binding(get: { Int(breakMin) ?? 5 }, set: { breakMin = String(min(30, max(1, $0))); Prefs.touch() }), in: 1...30)
                    .font(Theme.font(12)).fixedSize()
            }
        }
        SettingsCard {
            SettingLine(tr("Simeon along the bottom", "Simeon längs nederkanten", "Simeon langs de onderkant"),
                        info: tr("A squirrel along the bottom of your study page. He hides while you focus. Press S to call him.",
                                 "En ekorre längs nederkanten av din studiesida. Han gömmer sig medan du fokuserar. Tryck S för att kalla fram honom.",
                                 "Een eekhoorn langs de onderkant van je studiepagina. Hij verstopt zich als je focust. Druk op S om hem te roepen.")) {
                SettingSwitch(on: onOff($pageSimeon))
            }
            .settingSpot("pagesimeon")
            if pageSimeon != "off" {
                SettingLine(tr("He comes out after", "Han kommer fram efter", "Hij komt tevoorschijn na")) {
                    menu($pageSimeonWait, [("10", tr("10 seconds", "10 sekunder", "10 seconden")), ("20", tr("20 seconds", "20 sekunder", "20 seconden")),
                                           ("60", tr("1 minute", "1 minut", "1 minuut")), ("120", tr("2 minutes", "2 minuter", "2 minuten")),
                                           ("300", tr("5 minutes", "5 minuter", "5 minuten")), ("900", tr("15 minutes", "15 minuter", "15 minuten"))], touch: true)
                }
            }
            SettingLine(tr("Motivational messages", "Peppande meddelanden", "Motiverende berichten"),
                        info: tr("A short message beside your study page when its window is wide, with a countdown to the exam.",
                                 "Ett kort meddelande bredvid din studiesida när fönstret är brett, med nedräkning till tentan.",
                                 "Een kort bericht naast je studiepagina als het venster breed is, met een aftelling tot het tentamen.")) {
                SettingSwitch(on: onOff($motivation))
            }
            .settingSpot("moti")
            SettingLine(tr("Tips", "Tips", "Tips"), info: tr("How to use this, How it works and each page's tip line. Hide them once you know your way round.",
                                                             "Så använder du det, Så fungerar det och varje sidas tipsrad. Dölj dem när du hittar runt.",
                                                             "Zo gebruik je dit, Hoe het werkt en de tipregel van elke pagina. Verberg ze als je de weg kent.")) {
                SettingSwitch(on: onOff($tips))
            }
            .settingSpot("tips")
        }
    }

    /// iPad & phone: the study page's phone link and recovery code (PageDevices). They're the page's, so with no page open
    /// this says so and opens one; with one open, it shows them and its buttons are done there.
    @ViewBuilder private var settingsDevices: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let live = ask.devicesSeen.map { Date().timeIntervalSince($0) < 75 } ?? false   // a tab out of sight is asked about once a minute
            DevicesSettings(devices: live ? ask.devices : nil, busy: ask.devices?.busy ?? false,
                            act: { ask.devicesNext = $0 },
                            openPage: { showSettings = false; openSimeon(hash: "#/settings/safe") })
        }
    }

    /// Which assistant does the work and whether it's ready, Ask Simeon on the study page answered through it, then Simeon in Claude.
    @ViewBuilder private var settingsConnection: some View {
        SettingsCard {
            assistantSetting.settingSpot("assistant")
            if !who.local { trainingRow }
            SettingLine(tr("Answer questions from Simeon in the browser", "Svara på frågor från Simeon i webbläsaren", "Vragen van Simeon in de browser beantwoorden"),
                        info: tr("Highlight anything in Simeon and press Ask Simeon, and the answer comes back through \(who.name) here. While this is on, the app listens on 127.0.0.1:\(AskServer.port): this Mac only, and only for Simeon's own pages.",
                                 "Markera något i Simeon och tryck på Fråga Simeon, så kommer svaret tillbaka via \(who.name) här. Medan det här är på lyssnar appen på 127.0.0.1:\(AskServer.port): bara den här Macen, och bara för Simeons egna sidor.",
                                 "Markeer iets in Simeon en kies Vraag het Simeon, dan komt het antwoord hier terug via \(who.name). Zolang dit aanstaat, luistert de app op 127.0.0.1:\(AskServer.port): alleen deze Mac, en alleen voor de eigen pagina's van Simeon."),
                        status: ask.lastError ?? (ask.running && askEnabled && ask.answered > 0
                            ? tr("\(ask.answered) answered this session.", "\(ask.answered) besvarade den här sessionen.", "\(ask.answered) beantwoord in deze sessie.") : nil),
                        tone: ask.lastError == nil ? Theme.good : Theme.warn) {
                SettingSwitch(on: $askEnabled)
            }
            .settingSpot("ask")
        }
        chosenPathRow                        // a program of your own, when it isn't found
        ChecksCard(who: who, customPath: whoPath, python: pythonPath, simeonRoot: simeonRoot) { findClaude() }.settingSpot("checks")
        SimeonInClaudeCard().settingSpot("inclaude")   // Simeon inside Claude and Codex (SimeonInClaude.swift)
    }

    /// Your school's Canvas, and what to do without one.
    @ViewBuilder private var settingsCanvas: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 6) {
                SettingLine(tr("Your school's Canvas", "Din skolas Canvas", "De Canvas van je onderwijsinstelling"),
                            info: tr("The address you open Canvas at, like sse.instructure.com.", "Adressen du öppnar Canvas på, som sse.instructure.com.", "Het adres waarop je Canvas opent, zoals sse.instructure.com."))
                TextField("", text: $canvasHost).simeonField()
            }
            .settingSpot("canvashost")
        }
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "folder").font(Theme.font(15)).foregroundStyle(Theme.accent).padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("No Canvas? Use a folder", "Ingen Canvas? Använd en mapp", "Geen Canvas? Gebruik een map")).font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.text)
                Text(tr("Put everything for the course in one folder: slides, notes, past papers and their solutions. Then choose that folder when you build a plan, and Simeon reads it all.",
                        "Lägg allt för kursen i en mapp: bilder, anteckningar, gamla tentor och deras lösningar. Välj sedan den mappen när du bygger en plan, så läser Simeon allt.",
                        "Zet alles voor de cursus in één map: slides, aantekeningen, oude tentamens en hun uitwerkingen. Kies die map dan als je een plan maakt, en Simeon leest alles."))
                    .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accentSoft.opacity(0.5)))
        .settingSpot("nocanvas")
    }

    /// Only for running Simeon from a copy of your own (SettingsTab.shown).
    @ViewBuilder private var settingsAdvanced: some View {
            settingField(tr("Simeon folder", "Simeon-mapp", "Simeon-map"), $simeonRoot, files: false).settingSpot("root")
            settingField("Python", $pythonPath, files: true).settingSpot("python")
            settingField(tr("Working dir", "Arbetsmapp", "Werkmap"), $workingDir, files: false).settingSpot("workdir")
            Explain(tr("Simeon brings its own Python, inside this app: nothing to install. These are only for running it from a copy of your own.",
                    "Simeon har med sig sin egen Python, inuti appen: inget att installera. De här behövs bara om du kör den från en egen kopia.", "Simeon heeft zijn eigen Python, in deze app: niets te installeren. Deze zijn alleen om hem vanuit een eigen kopie te draaien."), size: 11.5)
    }

    /// A plain setting, with nothing on disk to browse for.
    private func settingText(_ label: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
            TextField("", text: value).simeonField()
        }
    }

    private func settingField(_ label: String, _ value: Binding<String>, files: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.font(11.5, .medium)).foregroundStyle(Theme.secondary)
            HStack(spacing: 8) {
                TextField("", text: value).simeonField()
                Button(tr("Choose…", "Välj…", "Kiezen…")) { choose(value, files: files) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    // MARK: - model menus (curated)

    // Curated text models offered in the picker (downloaded on demand via Ollama).
    private let suggestedTextModels = [
        "qwen2.5:7b-instruct",   // recommended — best at the structured summary/concept JSON
        "llama3.2:3b",           // fast & light
        "qwen2.5:3b",            // fast
        "gemma3:4b",             // small, capable
        "mistral:7b",            // general 7B
        "llama3.1:8b",           // larger 8B
        "phi4-mini",             // very small
    ]
    private let recommendedTextModel = "qwen2.5:7b-instruct"

    @ViewBuilder private var textModelMenuItems: some View {
        Section(tr("Suggested", "Förslag", "Aanbevolen")) {
            ForEach(suggestedTextModels, id: \.self) { tag in
                Button { model = tag; refresh() } label: { Text(textModelLabel(tag)) }
            }
        }
        // Any other installed models (excluding embeddings) the user already has.
        let extras = status.models.filter {
            !suggestedTextModels.contains($0) && !$0.lowercased().contains("embed")
        }
        if !extras.isEmpty {
            Section(tr("Installed", "Installerade", "Geïnstalleerd")) {
                ForEach(extras, id: \.self) { tag in
                    Button { model = tag; refresh() } label: { Text(tag) }
                }
            }
        }
    }

    private func isInstalled(_ tag: String) -> Bool {
        status.models.contains { $0 == tag || $0 == tag + ":latest" || $0.hasPrefix(tag + ":") }
    }

    private func textModelLabel(_ tag: String) -> String {
        var s = tag
        if tag == recommendedTextModel { s += tr("  (recommended)", "  (rekommenderas)", "  (aanbevolen)") }
        s += isInstalled(tag) ? tr("  · installed", "  · installerad", "  · geïnstalleerd") : tr("  · download", "  · ladda ner", "  · downloaden")
        return s
    }

    // Curated vision models (VLMs). Cloud tags run via Ollama cloud (not a local download).
    private let suggestedVisionModels = [
        "moondream",          // recommended — tiny (~1.7GB), the realistic local fit on 8 GB
        "llava",              // 7B, better quality (~4.7GB)
        "qwen2.5vl:3b",       // strong small VLM
        "llava-phi3",         // small
        "gemma4:e2b",         // local Gemma 4 (~7GB, heavy on 8 GB)
        "gemma4:31b-cloud",   // cloud Gemma 4 — best quality, images leave the Mac
    ]
    private let recommendedVisionModel = "moondream"

    @ViewBuilder private var visionModelMenuItems: some View {
        Section(tr("Suggested", "Förslag", "Aanbevolen")) {
            ForEach(suggestedVisionModels, id: \.self) { tag in
                Button { visionModel = tag; refresh() } label: { Text(visionModelLabel(tag)) }
            }
        }
    }

    private func visionModelLabel(_ tag: String) -> String {
        var s = tag
        if tag == recommendedVisionModel { s += tr("  (recommended)", "  (rekommenderas)", "  (aanbevolen)") }
        if tag.hasSuffix("-cloud") { s += tr("  · cloud", "  · moln", "  · cloud") }
        else { s += isInstalled(tag) ? tr("  · installed", "  · installerad", "  · geïnstalleerd") : tr("  · download", "  · ladda ner", "  · downloaden") }
        return s
    }

    // MARK: - helpers

    private var preferredScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark", "midnight": return .dark
        default: return system.dark ? .dark : .light   // follow the system (SystemAppearance), as it changes
        }
    }

    private var problemsToShow: [String] {
        status.problems.isEmpty && !status.lastError.isEmpty ? [status.lastError] : status.problems
    }

    private func refresh() {
        status.refresh(pythonPath: pythonPath, workingDir: workingDir, model: model,
                       visionModel: visionMode ? visionModel : "")
    }

    /// simeon://build, simeon://cards, simeon://summary and simeon://library: the links on Simeon's own page in the browser. Anything
    /// else just brings the app forward. (A function of its own: inline, the body grew past what the compiler
    /// will check in time.)
    private func openLink(_ url: URL) {
        let host = url.host() ?? ""
        let plan = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "plan" })?.value ?? ""
        if host == "build" && !busy {
            // simeon://build?exam=<yyyy-MM-dd>: This exam season's Build, with the date written there
            let exam = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "exam" })?.value ?? ""
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            if let d = f.date(from: exam) { examDate = d; knowsExamDate = true; examText = Self.longDate(d) }
            // simeon://build?name=<the exam's name>: so Build says which exam it was pressed for
            let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "name" })?.value ?? ""
            seasonExam = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            screen = .build
        }
        // simeon://update?plan=<id>: This exam season's Update, with that plan picked
        if host == "update" && !busy {
            if !plan.isEmpty { updatePlan = plan }
            libraryOnly = false
            let aim = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "aim" })?.value ?? ""
            if BuildGoal.aims.contains(aim) && !plan.isEmpty {
                updateAimAsked = (plan, aim); updateAim = aim; updateAimFor = plan; updateAimOpen = true
                updateAimSay = Goals.saved(Goals.budget(), plan: plan)?.say ?? ""
                changePlan(plan)              // a new aim is a change: Change, with the plan and its aim filled in
            } else {
                updateChanging = false        // Update, that plan's row first
            }
            openUpdate()
        }
        // simeon://share (an older page's Share this plan): plans aren't shared any more, so Tell a friend instead
        if host == "share" { Links.shareSimeon() }
        // simeon://library?plan=<id> — Map this course, from Ask Simeon's Reference the course on a plan with no map yet: its
        // Update, with Only map the course ticked
        if host == "library" && !busy {
            if !plan.isEmpty { updatePlan = plan }
            libraryOnly = true
            changePlan(plan.isEmpty ? updatePlan : plan)
            openUpdate()
        }
        // simeon://cards?plan=<id> — the Flashcards page of a plan with no deck yet
        if host == "cards" && !busy {
            if !plan.isEmpty { cardsPlan = plan }
            openCards()
        }
        // simeon://summary?plan=<id>&focus=<their words> — the Summary page's Make a summary: that plan, and the focus
        // written there in the box, ready to read over before Continue
        if host == "summary" && !busy {
            let focus = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "focus" })?.value ?? ""
            if !plan.isEmpty { cardsPlan = plan }
            summaryFocus = String(focus.prefix(600))
            digest.report = nil; digest.errorMessage = nil
            summaryFlow = plan.isEmpty ? Flow(start: .plan) : Flow(open: .focus, reached: .focus)
            openSummary()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Simeon inside Claude and Codex, when it's on: pointed at this copy again and its skill this version's, after an update.
    private func inClaudeRefresh() {
        guard UserDefaults.standard.bool(forKey: SimeonInClaude.key) else { return }
        DispatchQueue.global(qos: .utility).async {
            SimeonInClaude.refresh(claude: Assistant.claude.find(custom: ""), codex: Assistant.codex.find(custom: ""))
        }
    }

    /// A study page built before it had a key (PageKey) can't use the helper, and one built before plans.json
    /// leaves Simeon in Claude (simeon-mcp) with nothing to read: built again, once, in the background.
    private func pageKeyCheck() {
        let root = simeonRoot, py = pythonPath
        DispatchQueue.global(qos: .utility).async {
            let plans = FileManager.default.fileExists(atPath: PageKey.folder.appendingPathComponent("plans.json").path)
            guard !PageKey.value.isEmpty, !PageKey.pageHasIt(simeonRoot: root) || !plans else { return }
            _ = Versions.rebuild(simeonRoot: root, python: py)
        }
    }

    private func findClaude() {
        let custom = whoPath, pick = who
        checkingClaude = true
        DispatchQueue.global(qos: .userInitiated).async {
            let bin = pick.find(custom: custom, fresh: true)
            let ver = bin.flatMap { Assistant.version($0) }
            let models = pick.availableModels(bin)
            // nil means it would not say — treat that as ready rather than blocking a
            // perfectly good install over a question its version does not answer.
            let ok = bin.map { pick.signedIn($0) ?? true } ?? false
            DispatchQueue.main.async { claudeBin = bin; claudeVersion = ver; modelChoices = models; claudeSignedIn = ok; checkingClaude = false
                if ok && bin != nil { Counts.once("connected", ["a": pick.rawValue]) }
                keepAssistantCurrent(pick, bin)
                checkOllamaSize() }
        }
    }

    /// Ollama: whether the model a plan would be built on, on this Mac, is small for plans. Asks Ollama, so in the background.
    private func checkOllamaSize() {
        guard who == .ollama else { ollamaWarning = nil; return }
        let chosen = claudeModel
        DispatchQueue.global(qos: .utility).async {
            let w = Assistant.ollamaSmallWarning(chosen: chosen)
            DispatchQueue.main.async { if who == .ollama && claudeModel == chosen { ollamaWarning = w } }
        }
    }

    /// The honest warning (Ollama, small model or small Mac): said plainly, never blocking anything.
    private func ollamaNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle").font(Theme.font(12)).foregroundStyle(Theme.secondary)
            Text(text).font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// Once a day, the assistant brought up to date in the background (Assistant.keepCurrent), never while a job runs;
    /// then its version and models read again, so the everyday model is one it can use.
    private func keepAssistantCurrent(_ pick: Assistant, _ bin: String?) {
        guard let bin, pick.dueForUpdate(bin), !claude.isRunning else { return }
        DispatchQueue.global(qos: .utility).async {
            guard pick.keepCurrent(bin) != nil else { return }
            let ver = Assistant.version(bin), models = pick.availableModels(bin)
            DispatchQueue.main.async { if who == pick && claudeBin == bin { claudeVersion = ver; modelChoices = models } }
        }
    }

    private func buildSubject() {
        guard let bin = claudeBin else { return }
        // a half-built plan isn't thrown away without asking: continue it, or throw it away and build (review X1-7, F-2)
        if let p = pending, p.worthKeeping(simeonRoot: simeonRoot) {
            switch Self.askReplace(p.courseName, update: false) {
            case .continueIt: continueBuild(); return
            case .cancel: return
            case .replace: BuildCheckpoint.throwAway(simeonRoot: simeonRoot); pending = nil
            }
        }
        runStarted = Date(); missingAfter = nil; savedReport = nil; reportFull = false
        // a new build: a new work folder and checkpoint (one that finished with things to fix is done with)
        BuildCheckpoint.clear(simeonRoot: simeonRoot)
        budget = Goals.budget()
        let goal = Goals.make(aim: aim, say: aimSay, plan: nil, exam: knowsExamDate ? examDate : nil, budget: budget)
        // loose files, copied into a folder the build can read; anything from Documents, Downloads or Desktop
        // copied out first, so the assistant never reads there itself (macOS would ask: Protected)
        let ownFiles = OwnFiles.folders(ownFiles).map { Protected.copyIn($0) }
        let sourceDir = Protected.copyIn(sourceDir), notesFile = Protected.copyIn(notesFile)
        let c = BuildCheckpoint.new(source: sourceDir, notes: notes, notesFile: notesFile,
                                    examDate: knowsExamDate ? examDate : nil, imageHeavy: advanced && imageHeavy,
                                    extraChecks: advanced && extraChecks, lectures: advanced && lectureByLecture, keepLibrary: keepLibrary, ownFiles: ownFiles,
                                    goal: goal.isEmpty ? nil : goal, before: Reports.folders(simeonRoot: simeonRoot))
        c.save(); pending = c; buildGoal = c.goal
        claude.checkAfter = PlanCheck.afterBuild(python: pythonPath, simeonRoot: simeonRoot, since: runStarted,
                                                 work: c.folder(simeonRoot: simeonRoot), export: c.source, before: c.before)
        claude.run(bin: bin, assistant: who, simeonRoot: simeonRoot, source: sourceDir,
                   examDate: c.examDate, notes: notes,
                   imageHeavy: c.imageHeavy, extraChecks: c.extraChecks ?? false, lectures: c.lectures ?? false, keepLibrary: c.keepLibrary ?? false,
                   notesFile: notesFile, ownFiles: ownFiles,
                   workFolder: c.folder(simeonRoot: simeonRoot), goal: goal,
                   model: jobModel(bin), effort: buildEffort, python: pythonPath)
    }

    /// Carry on a build that stopped partway, from its checkpoint, with what it was first asked.
    private func continueBuild() {
        guard let bin = claudeBin, let c = pending else { return }
        runStarted = Date(); missingAfter = nil; savedReport = nil; reportFull = false
        sourceDir = c.source; notes = c.notes; notesFile = c.notesFile; ownFiles = c.ownFiles
        if let d = c.examDate { examDate = d; knowsExamDate = true }
        aim = c.goal?.aim ?? ""; aimSay = c.goal?.say ?? ""; buildGoal = c.goal
        claude.checkAfter = PlanCheck.afterBuild(python: pythonPath, simeonRoot: simeonRoot, since: c.started,
                                                 work: c.folder(simeonRoot: simeonRoot), export: c.source, before: c.before)
        claude.run(bin: bin, assistant: who, simeonRoot: simeonRoot, source: c.source,
                   examDate: c.examDate, notes: c.notes,
                   imageHeavy: c.imageHeavy, extraChecks: c.extraChecks ?? false, lectures: c.lectures ?? false, keepLibrary: c.keepLibrary ?? false,
                   notesFile: c.notesFile, ownFiles: c.ownFiles,
                   workFolder: c.folder(simeonRoot: simeonRoot), resume: true, unchecked: c.unchecked ?? [], goal: c.goal ?? BuildGoal(),
                   planFolder: c.planFolder(simeonRoot: simeonRoot), model: jobModel(bin), effort: buildEffort, python: pythonPath)
    }

    /// The step a build is at, saved into its checkpoint as it goes: a quit or a crash keeps how far it got (review X1-6).
    private func keepBuildStep(_ n: Int, _ of: Int, _ label: String) {
        guard var p = pending else { return }
        p.step = n; p.of = of; p.stepLabel = label; p.save(); pending = p
    }
    private func keepUpdateStep(_ n: Int, _ of: Int, _ label: String) {
        guard var p = pendingUpdate else { return }
        p.step = n; p.of = of; p.stepLabel = label; p.save(); pendingUpdate = p
    }

    enum Replace { case continueIt, replace, cancel }

    /// Asked before a new build or update would throw away one that's half-done (review X1-7, F-2). A window of its
    /// own, not a SwiftUI alert, which never shows while a sheet is up.
    static func askReplace(_ name: String, update: Bool) -> Replace {
        let a = NSAlert()
        a.messageText = update ? tr("An update of \(name) is half-done", "En uppdatering av \(name) är halvklar", "Een update van \(name) is half af")
                               : tr("A plan is half-built: \(name)", "En plan är halvbyggd: \(name)", "Een plan is half af: \(name)")
        a.informativeText = update
            ? tr("Starting this one throws it away: \(name) goes back to how it was before that update.",
                 "Om du börjar den här slängs den: \(name) blir som den var före den uppdateringen.",
                 "Als je deze begint, wordt die weggegooid: \(name) wordt weer zoals het was vóór die update.")
            : tr("Building a new one throws it away: its work so far, and the half-written plan, go to the Bin.",
                 "Om du bygger en ny slängs den: arbetet hittills och den halvskrivna planen hamnar i papperskorgen.",
                 "Als je een nieuw plan maakt, wordt dit weggegooid: het werk tot nu toe en het half geschreven plan gaan naar de prullenmand.")
        a.addButton(withTitle: update ? tr("Continue updating", "Fortsätt uppdatera", "Verder bijwerken") : tr("Continue building", "Fortsätt bygga", "Verder maken"))
        a.addButton(withTitle: tr("Throw it away", "Släng den", "Weggooien"))
        a.addButton(withTitle: tr("Cancel", "Avbryt", "Annuleren"))
        switch a.runModal() {
        case .alertFirstButtonReturn: return .continueIt
        case .alertSecondButtonReturn: return .replace
        default: return .cancel
        }
    }

    /// Asked before Throw it away or Start over: what goes. True to go ahead.
    static func askThrowAway(update: Bool, startOver: Bool = false) -> Bool {
        let a = NSAlert()
        a.messageText = startOver ? tr("Start over?", "Börja om?", "Opnieuw beginnen?") : tr("Throw it away?", "Släng den?", "Weggooien?")
        a.informativeText = update
            ? tr("The plan goes back to how it was before this update, and the update's work so far is thrown away.",
                 "Planen blir som den var före den här uppdateringen, och uppdateringens arbete hittills slängs.",
                 "Het plan wordt weer zoals het was vóór deze update, en het werk van de update tot nu toe wordt weggegooid.")
            : tr("Its work so far, and the half-written plan, go to the Bin.",
                 "Arbetet hittills och den halvskrivna planen hamnar i papperskorgen.",
                 "Het werk tot nu toe en het half geschreven plan gaan naar de prullenmand.")
        a.addButton(withTitle: startOver ? tr("Start over", "Börja om", "Opnieuw beginnen") : tr("Throw it away", "Släng den", "Weggooien"))
        a.addButton(withTitle: tr("Cancel", "Avbryt", "Annuleren"))
        return a.runModal() == .alertFirstButtonReturn
    }

    /// An update thrown away, or started over: the plan back as it was before it, from the copy saved when it began
    /// (review X1-4, B-1), then `then`. One that finished with things to fix is left as it is.
    private func undoUpdate(_ c: UpdateCheckpoint, then: @escaping () -> Void = {}) {
        let root = simeonRoot, py = pythonPath
        UpdateCheckpoint.clear(simeonRoot: root); pendingUpdate = nil
        guard let v = c.savedVersion, !c.isUnchecked else { then(); return }
        restoring = true
        DispatchQueue.global(qos: .userInitiated).async {
            let e = Versions.revert(simeonRoot: root, python: py, plan: c.plan, version: v)
            let rebuilt = e == nil ? Versions.rebuild(simeonRoot: root, python: py) : nil
            DispatchQueue.main.async {
                restoring = false
                if let e = e ?? rebuilt { updater.errorMessage = e }
                loadPlans(); loadHistories()
                then()
            }
        }
    }

    /// A build or an update the student paused: where it got to. The step it was in begins again; the ones before are kept.
    static func pausedLine(step: Int, of: Int, at: String) -> String {
        step > 0
            ? tr("You paused it at step \(step) of \(of)\(at). Everything so far is kept: continue whenever you like, and it carries on from there.",
                 "Du pausade den vid steg \(step) av \(of)\(at). Allt hittills är sparat: fortsätt när du vill, så fortsätter den därifrån.",
                 "Je hebt het gepauzeerd bij stap \(step) van \(of)\(at). Alles tot nu toe is bewaard: ga verder wanneer je wilt, dan gaat het daar verder.")
            : tr("You paused it before the first step was done. Continue whenever you like.",
                 "Du pausade den innan första steget var klart. Fortsätt när du vill.",
                 "Je hebt het gepauzeerd voordat de eerste stap klaar was. Ga verder wanneer je wilt.")
    }

    /// A plan left half-built (after the app was quit, say): where it got to, and the way on.
    /// Build pressed for an exam written down in This exam season: which one, so it's clear which course to pick
    private var seasonExamNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "graduationcap.fill").foregroundStyle(Theme.accent)
            Text(tr("Let's build \(seasonExam)", "Nu bygger vi \(seasonExam)", "Laten we \(seasonExam) maken"))
                .font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { seasonExam = "" } label: { Image(systemName: "xmark").font(Theme.font(11)) }
                .buttonStyle(.plain).foregroundStyle(Theme.secondary)
                .help(tr("Hide", "Dölj", "Verbergen"))
        }
        .card()
    }

    @ViewBuilder private func pendingCard(_ p: BuildCheckpoint) -> some View {
        if p.isUnchecked {
            uncheckedCard(p.unchecked ?? [], onContinue: continueBuild,
                          continueTitle: tr("Continue building", "Fortsätt bygga", "Verder maken"),
                          onLeave: { BuildCheckpoint.clear(simeonRoot: simeonRoot); pending = nil })
        } else { halfBuiltCard(p) }
    }

    /// Built, but Simeon's own check found things (PlanCheck): never a plain "ready". The plan is kept and opens as
    /// usual; Continue asks the assistant to fix them, and the check runs again once it has. A build's or an update's.
    private func uncheckedCard(_ problems: [String], onContinue: @escaping () -> Void, continueTitle: String,
                               onLeave: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                Text(PlanCheck.title(problems.count)).font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
            }
            Text(PlanCheck.line(who)).font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(PlanCheck.shown(problems).enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(Theme.secondary)
                        Text(line).foregroundStyle(Theme.text).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Theme.font(12))
                }
            }
            HStack(spacing: 10) {
                Button(action: onContinue) { Label(continueTitle, systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle()).disabled(!claudeReady || busy)
                Button(tr("Leave it as it is", "Låt den vara som den är", "Laat het zo"), action: onLeave)
                    .buttonStyle(SoftButtonStyle())
                Spacer()
            }
        }
        .card()
    }

    private func halfBuiltCard(_ p: BuildCheckpoint) -> some View {
        let at = p.stepLabel.isEmpty ? "" : " (\(p.stepLabel))"
        let back = p.resets.isEmpty ? "" : tr(" once it's back (\(p.resets))", " när den är tillbaka (\(p.resets))", " zodra het terug is (\(p.resets))")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "pause.circle.fill").foregroundStyle(Theme.accent)
                Text(tr("A plan is half-built: \(p.courseName)", "En plan är halvbyggd: \(p.courseName)", "Een plan is half af: \(p.courseName)"))
                    .font(Theme.font(14, .medium)).foregroundStyle(Theme.text)
            }
            Text(p.paused == true ? Self.pausedLine(step: p.step, of: p.of, at: at) : p.usage
                 ? tr("Your \(who.account) usage ran out at step \(p.step) of \(p.of)\(at). Everything so far is kept, so it carries on from there\(back).",
                      "Din \(who.account)-användning tog slut vid steg \(p.step) av \(p.of)\(at). Allt hittills är sparat, så den fortsätter därifrån\(back).", "Je \(who.account)-gebruik was op bij stap \(p.step) van \(p.of)\(at). Alles tot nu toe is bewaard, dus het gaat daar verder\(back).")
                 : tr("It stopped at step \(p.step) of \(p.of)\(at). Everything so far is kept, so it carries on from there.",
                      "Den stannade vid steg \(p.step) av \(p.of)\(at). Allt hittills är sparat, så den fortsätter därifrån.", "Het stopte bij stap \(p.step) van \(p.of)\(at). Alles tot nu toe is bewaard, dus het gaat daar verder."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { continueBuild() } label: { Label(tr("Continue building", "Fortsätt bygga", "Verder maken"), systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle()).disabled(!claudeReady || busy)
                Button(tr("Throw it away", "Släng den", "Weggooien")) {
                    guard Self.askThrowAway(update: false) else { return }
                    BuildCheckpoint.throwAway(simeonRoot: simeonRoot); pending = nil
                }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
            }
        }
        .card()
    }

    /// Simeon's page, in Chrome when it is there, otherwise whatever opens HTML.
    /// The server reads the paths every time it answers, so Settings stays live.
    /// The listener runs while either needs it: Ask Simeon, or study reminders.
    private func syncServer() {
        ask.askEnabled = askEnabled
        ask.remindersEnabled = true          // the page's Remind me to study is the one switch
        if UserDefaults.standard.object(forKey: "remindersEnabled") as? Bool == false { ask.turnOffReminders = true }
        startAsk()
    }

    private func startAsk() {
        ask.binPath = whoPath
        ask.assistant = who
        ask.simeonRoot = simeonRoot
        ask.pythonPath = pythonPath
        ask.start()
    }

    /// Whether the Simeon folder has any plan of its own yet: a folder in src/subjects that
    /// the loader would read (not _template, _lib or a dot-folder).
    static func hasPlans(_ root: String) -> Bool {
        let dir = URL(fileURLWithPath: root).appendingPathComponent("src/subjects")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.contains { n in
            !n.hasPrefix("_") && !n.hasPrefix(".")
                && FileManager.default.fileExists(atPath: dir.appendingPathComponent(n + "/__init__.py").path)
        }
    }

    /// The plans a recovery code kept, added as the student's own, then Simeon rebuilt with them.
    private func restorePlans(_ file: String) {
        let root = simeonRoot, py = pythonPath
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Imports.restore(simeonRoot: root, python: py, file: file)
            Imports.done(with: file)
            DispatchQueue.main.async {
                loadPlans(); loadHistories()
                let a = NSAlert()
                a.messageText = r.error ?? tr("\(r.added) plan(s) back. Open Simeon, and your progress is there too.",
                                            "\(r.added) plan(er) tillbaka. Öppna Simeon, så finns dina framsteg där också.", "\(r.added) plan(nen) terug. Open Simeon, dan is je voortgang er ook.")
                a.addButton(withTitle: tr("Open Simeon", "Öppna Simeon", "Open Simeon"))
                a.addButton(withTitle: tr("Close", "Stäng", "Sluiten"))
                if a.runModal() == .alertFirstButtonReturn { openSimeon() }
            }
        }
    }

    /// `hash`: a place in it, "#/<plan>/dash"
    private func openSimeon(hash: String? = nil) { SimeonPage.open(root: simeonRoot, hash: hash) }

    private func build() {
        runner.run(pythonPath: pythonPath, workingDir: workingDir,
                   source: sourceDir, output: outputDir,
                   model: model, cacheDir: workingDir + "/.cache",
                   vision: visionMode, visionModel: visionModel)
    }

    /// The student's own files: when the lecturer only names the papers, or shares them
    /// somewhere else. Files and folders, as many as they like, dropped on the box or chosen;
    /// the build reads every one with the course (OwnFiles: loose files go in a folder of their own).
    private var ownFilesRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            (Text(tr("Your own files", "Dina egna filer", "Je eigen bestanden")).foregroundStyle(Theme.text)
             + Text(tr("  (optional)", "  (valfritt)", "  (optioneel)")).foregroundStyle(Theme.secondary))
                .font(Theme.font(13, .medium))
            ForEach(ownFiles, id: \.self) { path in
                HStack(spacing: 7) {
                    Image(systemName: OwnFiles.isFolder(path) ? "folder.fill" : "doc.fill").foregroundStyle(Theme.accent)
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(Theme.font(12.5)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.middle)
                        .help(path)
                    Spacer(minLength: 0)
                    Button { withAnimation(flowAnimation) { ownFiles.removeAll { $0 == path } } } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Theme.secondary).disabled(busy)
                        .help(tr("Leave this out", "Lämna bort det här", "Dit weglaten"))
                }
                .padding(.vertical, 5).padding(.horizontal, 9)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            DropZone(title: ownFiles.isEmpty ? tr("Drop files or folders here", "Släpp filer eller mappar här", "Zet hier bestanden of mappen neer")
                                             : tr("Drop more here", "Släpp fler här", "Zet er hier meer neer"),
                     hint: tr("PDFs, slides, documents, whole folders, or click to choose", "PDF:er, slides, dokument, hela mappar, eller klicka för att välja", "Pdf's, slides, documenten, hele mappen, of klik om te kiezen"),
                     compact: !ownFiles.isEmpty, accepts: Drops.any, choose: chooseOwnFiles, dropped: addOwnFiles)
                .disabled(busy)
            Explain(tr("Papers your lecturer only named, or shared somewhere other than Canvas? Drop them here, files or whole folders, as many as you like: Simeon reads them as part of the course.",
                    "Tentor som din föreläsare bara nämnt, eller delat någon annanstans än på Canvas? Släpp dem här, filer eller hela mappar, så många du vill: Simeon läser dem som en del av kursen.", "Tentamens die je docent alleen noemde, of ergens anders dan op Canvas deelde? Zet ze hier neer, bestanden of hele mappen, zoveel als je wilt: Simeon leest ze als deel van de cursus."), short: tr("Papers Canvas doesn't have: drop them here.", "Tentor som inte finns på Canvas: släpp dem här.", "Tentamens die Canvas niet heeft: zet ze hier neer."), size: 11.5)
        }
    }

    /// "2 files · 1 folder"
    private var ownFilesCount: String {
        let folders = ownFiles.filter(OwnFiles.isFolder).count, files = ownFiles.count - folders
        var bits: [String] = []
        if files > 0 { bits.append(files == 1 ? tr("1 file", "1 fil", "1 bestand") : tr("\(files) files", "\(files) filer", "\(files) bestanden")) }
        if folders > 0 { bits.append(folders == 1 ? tr("1 folder", "1 mapp", "1 map") : tr("\(folders) folders", "\(folders) mappar", "\(folders) mappen")) }
        return bits.joined(separator: " · ")
    }

    private func addOwnFiles(_ urls: [URL]) {
        withAnimation(flowAnimation) { for url in urls where !ownFiles.contains(url.path) { ownFiles.append(url.path) } }
    }

    private func chooseOwnFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.prompt = tr("Add", "Lägg till", "Toevoegen")
        panel.message = tr("Your own course material: past papers, solutions, anything Canvas doesn't have. Files or folders; hold ⌘ to choose more than one.",
                           "Ditt eget kursmaterial: gamla tentor, lösningar, allt som inte finns på Canvas. Filer eller mappar; håll in ⌘ för att välja fler än en.", "Je eigen cursusmateriaal: oude tentamens, uitwerkingen, alles wat Canvas niet heeft. Bestanden of mappen; houd ⌘ ingedrukt om er meer dan één te kiezen.")
        panel.directoryURL = ownFiles.last.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK { addOwnFiles(panel.urls) }
    }

    /// What the plan should make of the course, in the student's own words: what to focus
    /// on, what to leave out, how they study. Passed on to the build as written, in Easy
    /// and Advanced alike.
    /// Your aim, folded to a line
    private func aimSummary(_ a: String, _ say: String) -> String {
        let t = say.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = [BuildGoal.aimName(a.isEmpty ? "good" : a), t.count > 50 ? String(t.prefix(48)) + "…" : t].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    /// Hours and minutes, as the page writes them: 1 h 20 min, 45 min.
    private func hm(_ m: Int) -> String {
        let m = Int((Double(m) / 5).rounded()) * 5, h = m / 60, r = m % 60, u = Lang.isDutch ? "u" : "h"
        return h > 0 ? (r > 0 ? "\(h) \(u) \(r) min" : "\(h) \(u)") : "\(r) min"
    }

    /// Your time in a line: 2 h a day · 1 h at weekends · off Sun
    private func timeWords(_ t: StudyTime) -> String {
        var bits = [tr("\(hm(Int(t.hours * 60))) a day", "\(hm(Int(t.hours * 60))) om dagen", "\(hm(Int(t.hours * 60))) per dag")]
        if let w = t.weekend, w != t.hours { bits.append(tr("\(hm(Int(w * 60))) at weekends", "\(hm(Int(w * 60))) på helger", "\(hm(Int(w * 60))) in het weekend")) }
        if !t.off.isEmpty {
            let f = DateFormatter(); f.locale = Lang.locale
            let names = [1, 2, 3, 4, 5, 6, 0].filter { t.off.contains($0) }.map { f.shortWeekdaySymbols[$0] }
            bits.append(tr("off", "ledigt", "vrij") + " " + names.joined(separator: ", "))
        }
        return bits.joined(separator: " · ")
    }

    /// An update of a plan with no aim: a line saying so, what the days are sized to, and Choose for the full card.
    private var addAimRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Nothing chosen for this plan, so it stays the full plan.",
                        "Inget valt för den här planen, så den förblir hela planen.",
                        "Niets gekozen voor dit plan, dus het blijft het hele plan."))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                if let t = Goals.time(budget) {
                    Text(tr("The days are sized to your time: \(timeWords(t)).", "Dagarna anpassas efter din tid: \(timeWords(t)).", "De dagen worden afgestemd op je tijd: \(timeWords(t))."))
                        .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button(tr("Choose", "Välj", "Kiezen")) { withAnimation(flowAnimation) { updateAimOpen = true } }
                .buttonStyle(SoftButtonStyle()).disabled(busy)
        }
    }

    /// What to cover (BuildGoal): the essentials, the full plan (chosen until they say) or everything, a line in their words, and the time the plan's
    /// days are sized to, read-only (it's set on the page, for every plan). All optional.
    @ViewBuilder private func aimContent(aim: Binding<String>, say: Binding<String>, plan: String?, exam: Date?) -> some View {
        let g = Goals.make(aim: aim.wrappedValue, say: say.wrappedValue, plan: plan, exam: exam, budget: budget)
        VStack(alignment: .leading, spacing: 12) {
            segTrack {
                ForEach(BuildGoal.aims, id: \.self) { a in
                    segButton(a == "good" ? BuildGoal.aimName(a) + " " + tr("(default)", "(standard)", "(standaard)") : BuildGoal.aimName(a), selected: (aim.wrappedValue.isEmpty ? "good" : aim.wrappedValue) == a) { aim.wrappedValue = a }
                }
            }
            .disabled(busy)
            Text(aim.wrappedValue == "pass" ? tr("The questions most likely to come up come first, with fewer extras. For when time is short.", "Frågorna som oftast kommer på tentan kommer först, med färre extra. För när tiden är knapp.", "De vragen die het vaakst terugkomen komen eerst, met minder extra's. Voor als de tijd krap is.")
                 : aim.wrappedValue == "top" ? tr("Every question in the course, and a second mock before the exam. Takes the most hours.", "Varje fråga i kursen, och en andra provtenta före tentan. Tar flest timmar.", "Elke vraag uit de cursus, en een tweede proeftentamen voor het tentamen. Kost de meeste uren.")
                 : tr("Every past-paper question, the key ones first, and one mock.", "Varje fråga från gamla tentor, de viktiga först, och en provtenta.", "Elke vraag uit oude tentamens, de belangrijke eerst, en één proeftentamen."))
                .font(Theme.font(12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(tr("In your own words (optional): the grade you need, what you're already strong in. E.g. I need a B to keep my place · I'm solid on part 2",
                         "Med dina egna ord (valfritt): betyget du behöver, vad du redan kan. T.ex. jag behöver ett B för att behålla min plats · jag kan del 2 bra",
                         "In je eigen woorden (optioneel): het cijfer dat je nodig hebt, waar je al sterk in bent. Bijv. ik heb een 7 nodig om mijn plek te houden · deel 2 ken ik goed"),
                      text: say, axis: .vertical)
                .simeonBox()
                .lineLimit(1...4)
                .disabled(busy)
            VStack(alignment: .leading, spacing: 4) {
                Label(tr("Your time", "Din tid", "Je tijd"), systemImage: "clock")
                    .font(Theme.font(12, .medium)).foregroundStyle(Theme.text)
                if let t = g.time {
                    Text(timeWords(t)).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                    if let m = g.total {
                        Text(g.estimate
                             ? tr("About \(hm(m)) in all for this course before its exam. An estimate: your time, less what your earlier exams still need.",
                                  "Ungefär \(hm(m)) totalt för den här kursen före tentan. En uppskattning: din tid, minus vad dina tidigare tentor fortfarande behöver.",
                                  "Ongeveer \(hm(m)) in totaal voor deze cursus voor het tentamen. Een schatting: je tijd, min wat je eerdere tentamens nog nodig hebben.")
                             : tr("About \(hm(m)) in all for this course before its exam, after what your nearer exams need.",
                                  "Ungefär \(hm(m)) totalt för den här kursen före tentan, efter vad dina närmare tentor behöver.",
                                  "Ongeveer \(hm(m)) in totaal voor deze cursus voor het tentamen, na wat je eerdere tentamens nodig hebben."))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(tr("With no exam date yet, the plan's length isn't limited.", "Utan tentadatum än är planens längd inte begränsad.", "Zonder tentamendatum is de lengte van het plan niet beperkt."))
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(tr("To change it: Time a day, on the home screen. It's shared by every plan.",
                            "För att ändra den: Tid om dagen, på startskärmen. Den delas av alla planer.",
                            "Om hem te veranderen: Tijd per dag, op het startscherm. Hij wordt door elk plan gedeeld."))
                        .font(Theme.font(11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(tr("You haven't set your study time, so the plan will be sized to a normal study day. Set it in Simeon: Today → Set a goal.",
                            "Du har inte angett din studietid, så planen anpassas efter en vanlig studiedag. Ange den i Simeon: I dag → Sätt ett mål.",
                            "Je hebt je studietijd niet ingesteld, dus het plan wordt afgestemd op een gewone studiedag. Stel hem in bij Simeon: Vandaag → Stel een doel."))
                        .font(Theme.font(12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .onAppear { budget = Goals.budget() }
    }

    private var focusField: some View {
        VStack(alignment: .leading, spacing: 6) {
            (Text(tr("What should it focus on, or leave out?", "Vad ska den fokusera på, eller hoppa över?", "Waar moet het zich op richten, of wat moet eruit?")).foregroundStyle(Theme.text)
             + Text(tr("  (optional)", "  (valfritt)", "  (optioneel)")).foregroundStyle(Theme.secondary))
                .font(Theme.font(13, .medium))
            TextField(tr("e.g. the 2024 and 2025 papers matter most · skip Chapter 7, it isn't examined · I'm weak on bonds · only four days to go",
                         "t.ex. tentorna från 2024 och 2025 är viktigast · hoppa över kapitel 7, det examineras inte · jag är svag på obligationer · bara fyra dagar kvar", "bijv. de tentamens van 2024 en 2025 zijn het belangrijkst · sla hoofdstuk 7 over, dat wordt niet getoetst · ik ben zwak in obligaties · nog maar vier dagen te gaan"),
                      text: $notes, axis: .vertical)
                .focused($flowFocus, equals: .focus)
                .textFieldStyle(.plain)
                .font(Theme.font(13))
                .lineLimit(3...10)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.stroke2))
                .disabled(busy)
        }
    }

    /// A course export: the extension's zip, or a folder. Starts in Documents → Simeon, else Downloads.
    /// Optional: your own notes on the course, to build the plan with.
    private var notesRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                (Text(tr("Add your notes", "Lägg till dina anteckningar", "Voeg je aantekeningen toe")).foregroundStyle(Theme.text)
                 + Text(tr("  (optional)", "  (valfritt)", "  (optioneel)")).foregroundStyle(Theme.secondary))
                    .font(Theme.font(13, .medium))
                Button { showNotesInfo = true } label: {
                    Image(systemName: "info.circle").font(Theme.font(13)).foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .help(tr("How to add your notes", "Så lägger du till dina anteckningar", "Zo voeg je je aantekeningen toe"))
                .popover(isPresented: $showNotesInfo, arrowEdge: .bottom) { notesInfo }
                Spacer(minLength: 0)
            }
            if notesFile.isEmpty {
                DropZone(title: tr("Drop your notes here", "Släpp dina anteckningar här", "Zet je aantekeningen hier neer"),
                         hint: tr("Your Google Doc as .docx, an Anki deck, any file — or click to choose", "Ditt Google-dokument som .docx, en Anki-kortlek, vilken fil som helst – eller klicka för att välja", "Je Google Doc als .docx, een Anki-stapel, elk bestand — of klik om te kiezen"),
                         compact: true,
                         refusal: tr("Notes are one file, not a folder.", "Anteckningar är en fil, inte en mapp.", "Aantekeningen zijn één bestand, geen map."),
                         accepts: Drops.notes, choose: chooseNotes) { notesFile = $0[0].path }
                    .disabled(busy)
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "doc.text.fill").foregroundStyle(Theme.accent)
                    Text(URL(fileURLWithPath: notesFile).lastPathComponent)
                        .font(Theme.font(12.5)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button(tr("Change", "Byt", "Wijzigen")) { chooseNotes() }.buttonStyle(QuietButtonStyle()).disabled(busy)
                    Button { notesFile = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Theme.secondary).disabled(busy)
                        .help(tr("Build without notes", "Bygg utan anteckningar", "Maken zonder aantekeningen"))
                }
                .padding(.vertical, 5).padding(.horizontal, 9)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .fileDrop(accepts: Drops.notes) { notesFile = $0[0].path }
                .disabled(busy)
            }
        }
    }

    /// What "Add your notes" is, and how to get a Google Doc out in the right shape.
    private var notesInfo: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Your notes", "Dina anteckningar", "Je aantekeningen")).font(Theme.font(14, .semibold)).foregroundStyle(Theme.text)
            Text(tr("Your own Google Doc for this course, with a tab or heading per lecture. \(who.name) reads it alongside the course: what you flagged for the exam and what you found hard shape the plan, and Simeon shows your notes beside it, linked from each day.",
                    "Ditt eget Google-dokument för kursen, med en flik eller rubrik per föreläsning. \(who.name) läser det tillsammans med kursen: det du markerat inför tentan och det du tyckte var svårt formar planen, och Simeon visar dina anteckningar bredvid, länkade från varje dag.", "Je eigen Google Doc voor deze cursus, met een tabblad of kop per college. \(who.name) leest het naast de cursus: wat je voor het tentamen hebt gemarkeerd en wat je moeilijk vond, bepaalt mee het plan, en Simeon toont je aantekeningen ernaast, gelinkt vanuit elke dag."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            Divider()
            Text(tr("To download it", "Så laddar du ner det", "Zo download je het")).font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.text)
            VStack(alignment: .leading, spacing: 4) {
                // Google Docs' own menu names, in each language
                Text(tr("1.  In the Doc: File → Download", "1.  I dokumentet: Arkiv → Ladda ned", "1.  In het Doc: Bestand → Downloaden"))
                Text(tr("2.  Format: Microsoft Word (.docx)", "2.  Format: Microsoft Word (.docx)", "2.  Indeling: Microsoft Word (.docx)"))
                Text(tr("3.  Tab: All Tabs — otherwise only the tab you're on comes with it",
                        "3.  Flik: Alla flikar – annars följer bara fliken du står på med", "3.  Tabblad: Alle tabbladen — anders komt alleen het tabblad mee waar je op staat"))
                Text(tr("4.  Export, then choose the file here", "4.  Exportera och välj sedan filen här", "4.  Exporteer, en kies het bestand dan hier"))
            }
            .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            Text(tr("Notes kept somewhere else work too: an Anki deck (.apkg) is read deck by deck, and any other file \(who.name) works out.",
                    "Anteckningar från annat håll går också: en Anki-kortlek (.apkg) läses kortlek för kortlek, och vilken annan fil som helst listar \(who.name) ut.", "Aantekeningen van elders werken ook: een Anki-stapel (.apkg) wordt per stapel gelezen, en elk ander bestand zoekt \(who.name) zelf uit."))
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            Text(tr("Your notes never override the course: where they differ, the plan goes with the course material and says so.",
                    "Dina anteckningar går aldrig före kursen: där de skiljer sig följer planen kursmaterialet och säger det.", "Je aantekeningen gaan nooit boven de cursus: waar ze verschillen, volgt het plan het cursusmateriaal en zegt het dat."))
                .font(Theme.font(11.5)).foregroundStyle(Theme.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 330)
        .padding(18)
    }

    private func chooseNotes() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.message = tr("Your Google Doc as Microsoft Word (.docx) with Tab set to All Tabs, an Anki deck, or any other file.",
                           "Ditt Google-dokument som Microsoft Word (.docx) med Flik inställd på Alla flikar, en Anki-kortlek eller vilken annan fil som helst.", "Je Google Doc als Microsoft Word (.docx) met Tabblad op Alle tabbladen, een Anki-stapel of elk ander bestand.")
        panel.directoryURL = notesFile.isEmpty
            ? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            : URL(fileURLWithPath: notesFile).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { notesFile = url.path }
    }

    private func chooseSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder]
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.directoryURL = sourceDir.isEmpty
            ? CanvasExporter.lookIn
            : URL(fileURLWithPath: sourceDir).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { sourceDir = url.path }
    }

    private func choose(_ binding: Binding<String>, files: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !files
        panel.canChooseFiles = files
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        if !binding.wrappedValue.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: binding.wrappedValue)
        }
        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
    }
}

/// ContentView's half of Ask Simeon in miniSimeon's card: keeps HomeChat's plans and assistant current,
/// and does the buttons pressed there.
private struct CardChat: ViewModifier {
    let plans: [PlanInfo]
    let bin: String?
    let signedIn: Bool
    let assistant: String
    let share: () -> Void
    let go: (HomeChat.Go) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: plans) { _, _ in share() }
            .onChange(of: bin) { _, _ in share() }
            .onChange(of: signedIn) { _, _ in share() }
            .onChange(of: assistant) { _, _ in share() }
            .onReceive(NotificationCenter.default.publisher(for: HomeChat.go)) { n in
                if let g = n.object as? HomeChat.Go { go(g) }
            }
    }
}

/// The home screen's chat, once there's a conversation: a box of its own.
private struct ChatBox: ViewModifier {
    let talking: Bool
    func body(content: Content) -> some View {
        if !talking { content }
        else if Look.glass { content.panel(radius: Theme.radius.card) }
        else {
            content
                .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card) }
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.cardStroke) }
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        }
    }
}

/// Settings' sidebar: on glass a panel of its own, floating a little in from the sheet's edge, as the Mac's own
/// sidebars do now; flat, a faint tint down the side.
private struct SidebarSurface: ViewModifier {
    func body(content: Content) -> some View {
        if Look.glass {
            content.panel(radius: 18).padding(.leading, SettingsSidebar.inset).padding(.top, SettingsSidebar.inset)
        } else {
            content.background(Theme.text.opacity(0.03))
        }
    }
}

/// Hears each step a build or an update announces, for its checkpoint (ContentView.keepBuildStep).
private struct StepKeeper: ViewModifier {
    @ObservedObject var build: BuildRunner
    @ObservedObject var update: BuildRunner
    let onBuild: (Int, Int, String) -> Void
    let onUpdate: (Int, Int, String) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: build.lastStep) { _, n in
                if n > 0 && build.isRunning { onBuild(n, build.lastStepOf, build.lastStepLabel) }
            }
            .onChange(of: update.lastStep) { _, n in
                if n > 0 && update.isRunning { onUpdate(n, update.lastStepOf, update.lastStepLabel) }
            }
    }
}
