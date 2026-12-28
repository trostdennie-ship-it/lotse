import SwiftUI
import AppKit
import Combine
import EventKit
import ServiceManagement

/// Der Einrichtungsassistent für den ersten Start. Er führt durch alles, was Lotse von außen braucht:
/// die Verbindung zu Claude Code, den Kalender, die Mitteilungen anderer Apps (samt Chrome) und die
/// Freigaben, die nur du selbst in den Systemeinstellungen erteilen kannst.
/// Jeder Schritt zeigt live, ob er erledigt ist; nichts davon ist Pflicht.
final class OnboardingWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: IslandModel
    private let snap: WindowSnap

    init(model: IslandModel, snap: WindowSnap) { self.model = model; self.snap = snap }

    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: "onboarded") }
        set { UserDefaults.standard.set(newValue, forKey: "onboarded") }
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = L("Lotse einrichten", "Set up Lotse")
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: OnboardingView(model: model, snap: snap) { [weak self] in self?.finish() })
            w.center()
            window = w
        }
        if model.pinnedOpen { model.togglePinned() }
        if model.mode == .expanded { model.mode = .compact }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        window?.close()
    }

    /// Auch wer das Fenster einfach schließt, wird beim nächsten Start nicht erneut gefragt.
    func windowWillClose(_ notification: Notification) {
        Self.done = true
        UserDefaults.standard.set(true, forKey: "snapAsked")
        window = nil
    }
}

/// Was der Assistent über den Zustand des Macs weiß. Wird im Sekundentakt neu gelesen.
struct SetupStatus: Equatable {
    var hooks = ClaudeHooks.State.missing
    /// Die anderen Coding-KIs auf diesem Mac und ob sie verbunden sind.
    var others: [Agent: ClaudeHooks.State] = [:]
    var claudeApp = false
    var calendar = EKAuthorizationStatus.notDetermined
    var notices = false
    var chrome = false
    var accessibility = false
    /// Claude Code wird auf diesem Mac benutzt (sonst fehlt an den Hooks nichts).
    var claudeCode = false
    /// Zahl der Kalender, die macOS kennt; nil = noch nicht gelesen.
    var calendars: Int?

    static func read(model: IslandModel, snap: WindowSnap) -> SetupStatus {
        SetupStatus(hooks: ClaudeHooks.state(),
                    others: Dictionary(uniqueKeysWithValues: Agent.others.filter(\.found).map { ($0, ClaudeHooks.state($0)) }),
                    claudeApp: Apps.url(Apps.claude) != nil,
                    calendar: EKEventStore.authorizationStatus(for: .event),
                    notices: !model.notificationsDenied,
                    chrome: Apps.url("com.google.Chrome") != nil,
                    accessibility: snap.trusted,
                    claudeCode: FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude"),
                    calendars: model.calendarsRead ? model.calendars.count : nil)
    }

    /// Kurzfassung als Text. Die laufende App schreibt sie nach „einrichtung.txt“, damit auch Claude den Stand prüfen kann.
    var report: String {
        func line(_ ok: Bool, _ name: String, _ todo: String) -> String { (ok ? "✓ " : "– ") + name + (ok ? "" : " – " + todo) }
        return ([
            line(hooks == .connected, L("Claude Code verbunden", "Claude Code connected"),
                 hooks == .unreadable ? L("~/.claude/settings.json ist kein gültiges JSON", "~/.claude/settings.json is not valid JSON") : L("im Assistenten „Mit Claude verbinden“ klicken", "click “Connect to Claude” in the setup assistant")),
        ] + Agent.others.compactMap { a in others[a].map {
            line($0 == .connected, L("\(a.name) verbunden (optional)", "\(a.name) connected (optional)"),
                 $0 == .unreadable ? L("~/\(a.settingsPath) ist kein gültiges JSON", "~/\(a.settingsPath) is not valid JSON") : L("im Assistenten unter „Weitere KIs“ verbinden", "connect it in the setup assistant under “Other AIs”"))
        } } + [
            line(claudeApp, L("Claude-App gefunden", "Claude app found"), L("Claude für den Mac installieren (für Sprung zur Session und Nutzungsstände)", "install Claude for Mac (needed to jump to sessions and for usage levels)")),
            line(calendar == .fullAccess && calendars != 0, L("Kalenderzugriff", "Calendar access"), calendar == .fullAccess
                 ? L("erteilt, aber kein Konto gefunden: Systemeinstellungen → Internetaccounts → Konto hinzufügen, „Kalender“ einschalten", "granted, but no account found: System Settings → Internet Accounts → add account, turn on “Calendars”")
                 : L("im Assistenten erlauben oder Systemeinstellungen → Datenschutz & Sicherheit → Kalender → Lotse: Vollzugriff", "allow it in the setup assistant or in System Settings → Privacy & Security → Calendars → Lotse: Full Access")),
            line(notices, L("Mitteilungen anderer Apps lesbar", "Notifications from other apps readable"), L("Systemeinstellungen → Datenschutz & Sicherheit → Festplattenvollzugriff → Lotse einschalten, dann Lotse neu starten", "System Settings → Privacy & Security → Full Disk Access → turn on Lotse, then restart Lotse")),
            line(accessibility, L("Fenster einrasten (optional)", "Window snapping (optional)"), L("Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → Lotse einschalten", "System Settings → Privacy & Security → Accessibility → turn on Lotse")),
        ]).joined(separator: "\n")
    }
}

private struct OnboardingView: View {
    @ObservedObject var model: IslandModel
    let snap: WindowSnap
    let close: () -> Void
    @State var step = Probe.setupStep
    @State private var status = SetupStatus()
    @State private var hookError = ""
    @State private var city = ""
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var snapping = false
    @State private var copied = ""
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private static let steps = [L("Willkommen", "Welcome"), "Claude", L("Weitere KIs", "Other AIs"), L("Kalender", "Calendar"), L("Mitteilungen", "Notifications"), "Extras", L("Fertig", "Done")]

    private func ok(_ i: Int) -> Bool? {
        switch i {
        case 1: return status.hooks == .connected
        case 3: return status.calendar == .fullAccess
        case 4: return status.notices
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Links: die Schritte mit ihrem Stand.
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Image(nsImage: LotseSymbol.menuBar()).foregroundStyle(Color.accentColor)
                    Text("Lotse").font(.system(size: 15, weight: .semibold))
                }
                .padding(.bottom, 14).padding(.leading, 8)
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, name in
                    Button { step = i } label: {
                        HStack(spacing: 8) {
                            Group {
                                if let ok = ok(i) {
                                    Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(ok ? Color.green : Color.secondary)
                                } else {
                                    Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.tertiary)
                                }
                            }
                            .frame(width: 16)
                            Text(name).font(.system(size: 13, weight: step == i ? .semibold : .regular))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(step == i ? Color.primary.opacity(0.10) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(14)
            .frame(width: 176)
            .background(Color.primary.opacity(0.04))
            Divider()
            // Rechts: der Schritt selbst, darunter Zurück/Weiter.
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) { page }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 26).padding(.top, 24)
                Divider()
                HStack {
                    if step > 0 { Button(L("Zurück", "Back")) { step -= 1 } }
                    Spacer()
                    if step < Self.steps.count - 1 {
                        Button(ok(step) == false ? L("Überspringen", "Skip") : L("Weiter", "Next")) { step += 1 }.keyboardShortcut(.defaultAction)
                    } else {
                        Button(L("Vorführung zeigen", "Show demo")) { close(); model.runTour() }
                        Button(L("Los geht’s", "Let’s go")) { close() }.keyboardShortcut(.defaultAction)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .frame(width: 760, height: 540)
        .onAppear {
            status = .read(model: model, snap: snap)
            city = model.weatherCity
            snapping = snap.enabled
        }
        .onReceive(tick) { _ in
            let now = SetupStatus.read(model: model, snap: snap)
            if now != status { status = now }
        }
    }

    // MARK: Bausteine

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(t).font(.system(size: 20, weight: .semibold))
            Text(sub).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }

    private func state(_ ok: Bool, _ yes: String, _ no: String) -> some View {
        Label(ok ? yes : no, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ok ? Color.green : Color.orange)
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func point(_ n: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(n).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 14, alignment: .trailing)
            Text(.init(t)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func open(_ url: String) { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if copied == text { copied = "" } }
    }

    private func restart() { Relaunch.now() }

    // MARK: Seiten

    @ViewBuilder private var page: some View {
        switch step {
        case 0: welcome
        case 1: claude
        case 2: others
        case 3: calendar
        case 4: notices
        case 5: extras
        default: finish
        }
    }

    @ViewBuilder private var welcome: some View {
        title(L("Willkommen an Bord", "Welcome aboard"), L("Lotse ist die kleine Insel oben in der Mitte deines Bildschirms. Sie zeigt, woran Claude arbeitet, deinen nächsten Termin, Musik und Mitteilungen – und klappt auf, wenn du mit dem Zeiger darauf ruhst.", "Lotse is the small island at the top centre of your screen. It shows what Claude is working on, your next event, music and notifications, and it expands when you rest the pointer on it."))
        point("1", L("**Zeiger auf die Insel** – sie klappt auf. Zeiger weg – sie klappt wieder zu.", "**Pointer on the island:** it expands. Pointer away: it closes again."))
        point("2", L("**Rechtsklick auf die Insel** oder den Ring in der Menüleiste öffnet die Einstellungen.", "**Right-click the island** or the ring in the menu bar to get to the settings."))
        point("3", L("**Dateien auf die Insel ziehen** legt sie für kurze Zeit in der Ablage ab.", "**Drag files onto the island** to park them on the shelf for a while."))
        Spacer().frame(height: 6)
        note(L("Die nächsten Schritte verbinden Lotse mit Claude, deinem Kalender und den Mitteilungen deiner Apps. Einige Freigaben kann nur du selbst in den Systemeinstellungen erteilen – der Assistent öffnet jeweils die richtige Stelle und zeigt, sobald es geklappt hat. Du kannst jeden Schritt überspringen und später über Einstellungen → Hilfe zurückkommen.", "The next steps connect Lotse to Claude, your calendar and your apps’ notifications. Only you can grant some of the permissions, in System Settings. The assistant opens the right place each time and shows when it has worked. You can skip any step and come back later via Settings → Help."))
    }

    @ViewBuilder private var claude: some View {
        title(L("Claude verbinden", "Connect Claude"), L("Damit die Insel zeigt, woran Claude Code arbeitet, wann es fertig ist und wann es eine Freigabe braucht, trägt Lotse ein paar Hooks in die Einstellungen von Claude Code ein.", "Lotse adds a few hooks to Claude Code’s settings so the island can show what Claude Code is working on, when it is done and when it needs an approval."))
        switch status.hooks {
        case .connected: state(true, L("Claude Code ist verbunden.", "Claude Code is connected."), "")
        case .partial: state(false, "", L("Die Verbindung ist unvollständig – bitte erneut verbinden.", "The connection is incomplete. Please connect again."))
        case .missing: state(false, "", L("Claude Code ist noch nicht verbunden.", "Claude Code is not connected yet."))
        case .unreadable: state(false, "", L("Die Datei ~/.claude/settings.json ist beschädigt. Lotse fasst sie nicht an.", "The file ~/.claude/settings.json is damaged. Lotse won’t touch it."))
        }
        if status.hooks != .connected, status.hooks != .unreadable {
            Button(L("Mit Claude verbinden", "Connect to Claude")) {
                do { try ClaudeHooks.install(); hookError = "" } catch { hookError = error.localizedDescription }
                status = .read(model: model, snap: snap)
            }
            .controlSize(.large)
        }
        if !hookError.isEmpty { Text(hookError).font(.system(size: 12)).foregroundStyle(.red) }
        if status.hooks == .connected {
            note(L("Wichtig: Die Hooks gelten erst für Sessions, die danach beginnen. Eine laufende Claude-Session erscheint erst in der Insel, wenn du sie neu startest oder eine neue öffnest.", "Important: the hooks only apply to sessions that start afterwards. A Claude session that is already running appears in the island once you restart it or open a new one."))
        }
        Spacer().frame(height: 2)
        note(L("Was dabei passiert: Lotse ergänzt Einträge in ~/.claude/settings.json und legt vorher einmalig die Sicherung settings.json.vor-lotse daneben. Einträge anderer Werkzeuge bleiben stehen. Die Hooks geben nur das Nötige weiter (Projekt, Status, Name des Werkzeugs) – keine Dateiinhalte, keine Prompts – und alles bleibt auf diesem Mac.", "What happens: Lotse adds entries to ~/.claude/settings.json and first makes a one-time backup next to it, settings.json.vor-lotse. Entries from other tools are left alone. The hooks pass on only what is needed (project, status, tool name), no file contents and no prompts, and everything stays on this Mac."))
        if !status.claudeApp {
            state(false, "", L("Die Claude-App für den Mac wurde nicht gefunden.", "The Claude app for Mac was not found."))
            note(L("Ohne sie fehlen der Sprung zur Session und die Nutzungsstände (5-Stunden- und Wochenlimit).", "Without it you can’t jump to a session or see usage levels (5-hour and weekly limit)."))
        } else {
            note(L("Nutzungsstände (5-Stunden- und Wochenlimit): Dafür muss Claude Code einmal im Terminal angemeldet sein – Terminal öffnen, „claude“ starten, dann „/login“. Fehlt die Anmeldung, bleibt nur diese Anzeige leer.", "Usage levels (5-hour and weekly limit): Claude Code has to be signed in once in the terminal. Open Terminal, run “claude”, then “/login”. Without the sign-in, only this display stays empty."))
        }
    }

    @ViewBuilder private var others: some View {
        title(L("Weitere KIs verbinden", "Connect other AIs"), L("Arbeitest du auch mit einer anderen Coding-KI, zeigt die Insel sie genauso: woran sie arbeitet und wann sie fertig ist. Alles hier ist freiwillig.", "If you also use another coding AI, the island shows it the same way: what it is working on and when it is done. Everything here is optional."))
        ForEach(Agent.others.filter { status.others[$0] != nil }) { a in
            let now = status.others[a] ?? .missing
            HStack(spacing: 8) {
                Image(systemName: now == .connected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(now == .connected ? Color.green : Color.secondary).frame(width: 16)
                    .accessibilityLabel(now == .connected ? L("verbunden", "connected") : L("nicht verbunden", "not connected"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title).font(.system(size: 13, weight: .medium))
                    Text(now == .unreadable ? L("~/\(a.settingsPath) ist beschädigt. Lotse fasst sie nicht an.", "~/\(a.settingsPath) is damaged. Lotse won’t touch it.") : a.offers)
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if now != .unreadable {
                    Button(now == .connected ? L("Trennen", "Disconnect") : L("Verbinden", "Connect")) {
                        do {
                            if now == .connected { try ClaudeHooks.remove(a) } else { try ClaudeHooks.install(a) }
                            hookError = ""
                        } catch { hookError = error.localizedDescription }
                        status = .read(model: model, snap: snap)
                    }
                    .accessibilityLabel(now == .connected ? L("\(a.name) trennen", "Disconnect \(a.name)") : L("\(a.name) verbinden", "Connect \(a.name)"))
                }
            }
        }
        if status.others.isEmpty { state(false, "", L("Auf diesem Mac wurde keine andere Coding-KI gefunden.", "No other coding AI was found on this Mac.")) }
        if !hookError.isEmpty { Text(hookError).font(.system(size: 12)).foregroundStyle(.red) }
        if status.others[.codex] == .connected {
            note(L("Codex fragt einmal nach, ob es Lotses Hooks vertrauen soll. Vorher meldet es nichts: in der ChatGPT-App unter Einstellungen → Hooks, im Terminal mit „/hooks“.", "Codex asks once whether to trust Lotse’s hooks. Until then it reports nothing: in the ChatGPT app under Settings → Hooks, in the terminal with “/hooks”."))
        }
        Spacer().frame(height: 2)
        note(L("Die Verbindung gilt für Sessions, die danach beginnen. Lotse ergänzt nur eigene Einträge und legt vorher eine Sicherung daneben (Endung .vor-lotse). Prompts und Dateiinhalte gibt es nicht weiter, alles bleibt auf diesem Mac.", "The connection applies to sessions that start afterwards. Lotse only adds its own entries and first makes a backup next to the file (ending in .vor-lotse). It doesn’t pass on prompts or file contents, and everything stays on this Mac."))
        note(L("Claude und Codex melden sich auch dann, wenn du sie in VS Code benutzt. Cloud-Aufgaben laufen nicht auf diesem Mac und erscheinen deshalb nicht.", "Claude and Codex also report when you use them in VS Code. Cloud tasks don’t run on this Mac and therefore don’t appear."))
    }

    private var accounts: [String] {
        var out: [String] = []
        for c in model.calendars where !out.contains(c.account) { out.append(c.account) }
        return out
    }

    @ViewBuilder private var calendar: some View {
        title(L("Kalender", "Calendar"), L("Lotse zeigt deinen nächsten Termin, erinnert fünf Minuten vorher und zum Beginn und bietet bei Zoom-, Teams- und Meet-Links „Beitreten“ an. Es liest dafür die Kalender, die in der Kalender-App deines Macs eingerichtet sind.", "Lotse shows your next event, reminds you five minutes before and at the start, and offers “Join” for Zoom, Teams and Meet links. It reads the calendars set up in your Mac’s Calendar app."))
        switch status.calendar {
        case .fullAccess:
            state(true, L("Kalenderzugriff erteilt.", "Calendar access granted."), "")
            if model.calendars.isEmpty {
                note(L("Es wurden keine Kalender gefunden. Füge dein Konto (z. B. Google) unter Systemeinstellungen → Internetaccounts hinzu und schalte dort „Kalender“ ein.", "No calendars were found. Add your account (e.g. Google) under System Settings → Internet Accounts and turn on “Calendars” there."))
                Button(L("Internetaccounts öffnen", "Open Internet Accounts")) { open("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") }
            } else {
                note(L("Welche Kalender sollen in der Insel erscheinen, und welche gehören zur Arbeit, welche sind privat? Lotse hat einen Vorschlag gemacht – korrigiere, was nicht stimmt. Private Termine zeigt Lotse im Besprechungsmodus ohne Titel.", "Which calendars should appear in the island, and which are work or private? Lotse has made a suggestion, so correct whatever is wrong. In meeting mode, Lotse shows private events without a title."))
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(accounts, id: \.self) { account in
                            Text(account).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 6)
                            ForEach(model.calendars.filter { $0.account == account }) { c in
                                HStack {
                                    Toggle(c.title, isOn: Binding(get: { c.enabled }, set: { _ in model.toggleCalendar?(c.id) }))
                                        .toggleStyle(.checkbox).font(.system(size: 13))
                                    Spacer()
                                    Picker("", selection: Binding(get: { c.role }, set: { model.setCalendarRole?(c.id, $0) })) {
                                        ForEach(CalRole.allCases, id: \.self) { Text($0.title).tag($0) }
                                    }
                                    .labelsHidden().controlSize(.small).frame(width: 120).disabled(!c.enabled)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 190)
                note(L("Fehlt ein Konto? Systemeinstellungen → Internetaccounts → Konto hinzufügen und „Kalender“ einschalten.", "Missing an account? System Settings → Internet Accounts → add account and turn on “Calendars”."))
            }
        case .notDetermined:
            state(false, "", L("Lotse darf den Kalender noch nicht lesen.", "Lotse can’t read the calendar yet."))
            Button(L("Kalenderzugriff erlauben", "Allow calendar access")) { model.requestCalendar?() }.controlSize(.large)
            note(L("macOS fragt gleich nach – bitte „Vollzugriff erlauben“ wählen. Lotse liest Termine nur, es ändert nichts.", "macOS will ask in a moment. Please choose “Allow Full Access”. Lotse only reads events and changes nothing."))
        default:
            state(false, "", L("Der Kalenderzugriff wurde abgelehnt oder nur eingeschränkt erteilt.", "Calendar access was denied or only partly granted."))
            Button(L("Systemeinstellungen öffnen", "Open System Settings")) { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") }
            note(L("Dort bei Lotse „Vollzugriff“ wählen. Tut sich hier danach nichts, Lotse neu starten.", "Choose “Full Access” for Lotse there. If nothing changes here afterwards, restart Lotse."))
            Button(L("Lotse neu starten", "Restart Lotse")) { restart() }
        }
    }

    @ViewBuilder private var notices: some View {
        title(L("Mitteilungen anderer Apps", "Notifications from other apps"), L("Lotse hat keinen eigenen Draht zu Slack, Mail oder Chrome. Es liest mit, was macOS in die Mitteilungszentrale einträgt – dafür braucht es Festplattenvollzugriff.", "Lotse has no direct line to Slack, Mail or Chrome. It reads what macOS puts into Notification Center, and that requires Full Disk Access."))
        state(status.notices, L("Lotse kann Mitteilungen lesen.", "Lotse can read notifications."), L("Der Festplattenvollzugriff fehlt noch.", "Full Disk Access is still missing."))
        if !status.notices {
            point("1", L("Systemeinstellungen öffnen und bei **Lotse** den Schalter einschalten.", "Open System Settings and turn on the switch for **Lotse**."))
            point("2", L("macOS will Lotse danach neu starten – das ist richtig so.", "macOS will then want to restart Lotse. That is as it should be."))
            HStack {
                Button(L("Festplattenvollzugriff öffnen", "Open Full Disk Access")) { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }.controlSize(.large)
                Button(L("Lotse neu starten", "Restart Lotse")) { restart() }
            }
        }
        Divider().padding(.vertical, 2)
        Text(L("Damit auch wirklich etwas ankommt", "To make sure something arrives")).font(.system(size: 13, weight: .semibold))
        point("•", L("Mitteilungen einer App **nicht ganz abschalten** – sonst trägt macOS nichts ein und Lotse sieht nichts. Stören die Banner, in Systemeinstellungen → Mitteilungen → App nur den Haken bei **„Schreibtisch“** entfernen; „Mitteilungszentrale“ muss an bleiben.", "**Don’t turn an app’s notifications off completely**, or macOS records nothing and Lotse sees nothing. If the banners bother you, go to System Settings → Notifications → the app and untick only **“Desktop”**; “Notification Center” has to stay on."))
        if status.chrome {
            point("•", L("**Gmail in Chrome:** in Gmail unter Einstellungen → Allgemein → „Desktop-Benachrichtigungen“ einschalten und Chrome die Benachrichtigungen für mail.google.com erlauben.", "**Gmail in Chrome:** in Gmail, turn on Settings → General → “Desktop notifications” and let Chrome show notifications for mail.google.com."))
            point("•", L("**Google Kalender in Chrome blockieren** (calendar.google.com) – Lotse meldet Termine selbst, sonst kommt jeder doppelt. Wer mag, blockiert auch claude.ai.", "**Block Google Calendar in Chrome** (calendar.google.com). Lotse announces events itself, otherwise each one arrives twice. You can block claude.ai too if you like."))
            HStack {
                Button(L("Mitteilungen in den Systemeinstellungen", "Notifications in System Settings")) { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }
                Button(copied.isEmpty ? L("Chrome-Adresse kopieren", "Copy Chrome address") : L("Kopiert – in Chrome einfügen", "Copied, paste into Chrome")) { copy("chrome://settings/content/notifications") }
            }
        } else {
            Button(L("Mitteilungen in den Systemeinstellungen", "Notifications in System Settings")) { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }
        }
        note(L("Welche Apps die Insel aufklappen dürfen, stellst du später unter Einstellungen → Mitteilungen ein.", "You can choose later which apps may expand the island, under Settings → Notifications."))
    }

    @ViewBuilder private var extras: some View {
        title("Extras", L("Alles hier ist freiwillig und lässt sich später in den Einstellungen ändern.", "Everything here is optional and can be changed later in the settings."))
        Toggle(L("Fenster beim Ziehen an den Bildschirmrand einrasten", "Snap windows when dragged to the screen edge"), isOn: $snapping)
            .onChange(of: snapping) { _, on in if on != snap.enabled { snap.enabled = on } }
        if snapping {
            if status.accessibility {
                state(true, L("Freigabe „Bedienungshilfen“ erteilt.", "Accessibility permission granted."), "")
            } else {
                HStack {
                    state(false, "", L("Dafür fehlt die Freigabe „Bedienungshilfen“.", "This needs the Accessibility permission."))
                    Button(L("Freigabe öffnen", "Open permission")) { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") }
                }
            }
        }
        Divider().padding(.vertical, 2)
        HStack {
            Text(L("Wetter-Ort", "Weather location")).font(.system(size: 13))
            TextField(L("Ort", "Place"), text: $city, prompt: Text(L("z. B. Berlin", "e.g. London"))).frame(width: 200)
                .onSubmit { model.setWeatherCity?(city) }
            Button(L("Sichern", "Save")) { model.setWeatherCity?(city) }.disabled(city == model.weatherCity)
        }
        note(L("Nur der Ortsname geht an den Wetterdienst Open-Meteo. Leer lassen, um das Wetter abzuschalten.", "Only the place name goes to the weather service Open-Meteo. Leave it empty to turn weather off."))
        Picker(L("Farben", "Colours"), selection: $model.palette) {
            ForEach(Palette.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .frame(width: 330)
        Toggle(L("Lotse beim Anmelden starten", "Start Lotse at login"), isOn: $login)
            .onChange(of: login) { _, on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                catch { login = SMAppService.mainApp.status == .enabled }
            }
        Divider().padding(.vertical, 2)
        note(L("Erst beim ersten Benutzen fragt macOS nach: Mitschnitt eines Calls (Bildschirm- und Systemaudioaufnahme, Mikrofon), Transkript (Spracherkennung) und Musiksteuerung für Spotify (Automation). Jeweils erlauben – Lotse nimmt nur auf, wenn du selbst „Aufnehmen“ drückst, und alles bleibt auf diesem Mac.", "macOS asks for these only when you first use them: recording a call (screen and system audio recording, microphone), transcripts (speech recognition) and music control for Spotify (automation). Allow each one. Lotse only records when you press “Record audio” yourself, and everything stays on this Mac."))
    }

    @ViewBuilder private var finish: some View {
        title(L("Alles klar zum Ablegen", "Ready to cast off"), L("So steht es um die Einrichtung:", "This is where your setup stands:"))
        state(status.hooks == .connected, L("Claude Code ist verbunden.", "Claude Code is connected."), L("Claude Code ist nicht verbunden – die Insel zeigt dann keine Sessions.", "Claude Code is not connected, so the island shows no sessions."))
        state(status.calendar == .fullAccess, L("Der Kalender ist freigegeben.", "Calendar access is granted."), L("Kein Kalenderzugriff – Termine und Erinnerungen fehlen.", "No calendar access, so events and reminders are missing."))
        state(status.notices, L("Mitteilungen anderer Apps kommen an.", "Notifications from other apps are arriving."), L("Kein Festplattenvollzugriff – Mitteilungen anderer Apps fehlen.", "No Full Disk Access, so notifications from other apps are missing."))
        Spacer().frame(height: 4)
        note(L("Offene Punkte kannst du links direkt anklicken. Den Assistenten findest du später unter Einstellungen → Hilfe → „Einrichtung erneut öffnen“. Wenn etwas nicht klappt, steht in ~/Library/Logs/Lotse.log, was Lotse gerade tut – Claude kann die Datei für dich lesen.", "You can click open items directly on the left. You will find the assistant later under Settings → Help → “Open setup again”. If something doesn’t work, ~/Library/Logs/Lotse.log shows what Lotse is doing (in German). Claude can read the file for you."))
    }
}

extension Demo {
    /// Probebild einer Assistenten-Seite: `Lotse --snapshot-setup <png> <schritt 0…6>`.
    @MainActor static func snapshotSetup(to path: String, step: Int) {
        Probe.setupStep = step
        let m = IslandModel(persist: false)
        m.calendars = [CalendarChoice(id: "1", title: L("Arbeit", "Work"), account: "Google", enabled: true),
                       CalendarChoice(id: "2", title: L("Privat", "Private"), account: "Google", enabled: true),
                       CalendarChoice(id: "3", title: L("Feiertage in Deutschland", "Holidays in Germany"), account: "Google", enabled: false)]
        let host = NSHostingView(rootView: OnboardingView(model: m, snap: WindowSnap()) {})
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 540)
        let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
