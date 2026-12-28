import SwiftUI
import AppKit
import ServiceManagement

/// Das Einstellungsfenster: alles, was vorher in Untermenüs des Menüleisten-Menüs verteilt war.
/// Bewusst ein gewöhnliches Mac-Fenster mit Reitern – Einstellungen sollen vertraut aussehen, nicht wie die Insel.
final class SettingsWindow {
    private var window: NSWindow?
    private let model: IslandModel
    private let snap: WindowSnap

    init(model: IslandModel, snap: WindowSnap) { self.model = model; self.snap = snap }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("Lotse – Einstellungen", "Lotse – Settings")
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: model, snap: snap))
            w.center()
            window = w
        }
        // Die Insel klappt zu, damit sie das Fenster nicht verdeckt.
        if model.pinnedOpen { model.togglePinned() }
        if model.mode == .expanded { model.mode = .compact }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var model: IslandModel
    let snap: WindowSnap

    @State var tab = 0
    private static let tabs: [(String, String)] = [
        (L("Allgemein", "General"), "gearshape"), (L("Mitteilungen", "Notifications"), "bell"), (L("Kalender", "Calendar"), "calendar"),
        (L("Schnellzugriff und Ablage", "Quick access and shelf"), "folder"), (L("Fenster", "Windows"), "macwindow"), (L("Hilfe", "Help"), "questionmark.circle"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Eigene Reiterleiste: die von macOS versteckt Reiter hinter einem Pfeil, sobald der Platz knapp wird.
            HStack(spacing: 4) {
                ForEach(Array(Self.tabs.enumerated()), id: \.offset) { i, t in
                    Button { tab = i } label: {
                        VStack(spacing: 4) {
                            Image(systemName: t.1).font(.system(size: 17))
                            Text(t.0).font(.system(size: 11)).lineLimit(1).fixedSize()
                        }
                        .foregroundStyle(tab == i ? Color.accentColor : Color.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(tab == i ? Color.primary.opacity(0.10) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 10).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            Divider()
            Group {
                switch tab {
                case 0: GeneralPane(model: model)
                case 1: NoticesPane(model: model)
                case 2: CalendarPane(model: model)
                case 3: QuickPane(model: model)
                case 4: WindowsPane(model: model, snap: snap)
                default: HelpPane(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 760, height: 540)
    }
}

// MARK: Allgemein

private struct GeneralPane: View {
    @ObservedObject var model: IslandModel
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var language = Lang.saved
    /// Umgeschaltet wird erst mit dem Neustart; solange steht der Knopf dafür daneben.
    private let savedAtStart = Lang.savedAtStart

    private func part(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(get: { model.shows(key) },
                                    set: { on in if on { model.hidden.remove(key) } else { model.hidden.insert(key) } }))
    }

    /// Ohne „Bedienungshilfen“ kennt Lotse die Lage des Docks nicht und zeigt daneben nichts.
    @State private var dockReadable = AXIsProcessTrusted()

    var body: some View {
        Form {
            // Dieselbe Liste wie Karte und Sprechblase; hier auch, was dort auf „Nicht mehr zeigen“ steht.
            if !model.gaps.isEmpty {
                Section(L("Das fehlt noch", "Still missing")) {
                    ForEach(model.gaps) { g in
                        LabeledContent {
                            Button(g.button) { model.fixGap?(g) }
                        } label: {
                            Text(g.title)
                            Text(g.todo(relearn: model.setupRelearn))
                        }
                    }
                }
            }
            Section {
                // Beide Sprachen im Namen: Wer sich vertan hat, muss den Weg zurück lesen können.
                LabeledContent("Sprache / Language") {
                    HStack {
                        if language != savedAtStart {
                            Button(L("Lotse neu starten", "Restart Lotse")) { Relaunch.now() }
                        }
                        Picker("", selection: $language) {
                            Text(L("Wie das System", "Same as system")).tag("")
                            Text("Deutsch").tag("de")
                            Text("English").tag("en")
                        }
                        .labelsHidden().fixedSize()
                        .onChange(of: language) { _, v in
                            if v.isEmpty { UserDefaults.standard.removeObject(forKey: Lang.key) } else { UserDefaults.standard.set(v, forKey: Lang.key) }
                        }
                    }
                }
                Toggle(L("Lotse beim Anmelden starten", "Start Lotse at login"), isOn: $login)
                    .onChange(of: login) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { log("Login-Item: \(error)") }
                        login = SMAppService.mainApp.status == .enabled
                    }
            }
            Section(L("Bedienung", "Behaviour")) {
                LabeledContent(L("Aufklappen nach", "Expand after")) {
                    HStack {
                        Slider(value: $model.hoverDelay, in: 0.05...1.0, step: 0.05).frame(width: 180)
                        Text(String(format: "%.2f s", model.hoverDelay)).monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                }
                Text(L("So lange muss der Zeiger auf der Pille ruhen, bevor die Insel aufklappt.", "How long the pointer has to rest on the pill before the island expands."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Was die Insel zeigt", "What the island shows")) {
                part(L("Reiter „Fokus, Zwischenablage, Termine“", "“Focus, clipboard, events” tab"), "tab.work")
                part(L("Reiter „Lautstärke“", "“Volume” tab"), "tab.mix")
                part(L("Reiter „Ablage“", "“Shelf” tab"), "tab.stow")
                part(L("Überblick: Musik", "Overview: music"), "home.music")
                part(L("Überblick: Wetter", "Overview: weather"), "home.weather")
                part(L("Überblick: Datum und nächster Termin", "Overview: date and next event"), "home.date")
                part(L("Überblick: Mitteilungen", "Overview: notifications"), "home.notices")
            }
            Section(L("Mitschnitt", "Recording")) {
                Toggle(L("Nach dem Mitschnitt automatisch mitschreiben", "Transcribe automatically after recording"), isOn: $model.autoTranscribe)
                Picker(L("Sprache des Calls", "Language of the call"), selection: $model.transcriptLanguage) {
                    Text(L("Deutsch", "German")).tag(L("de-DE", "en-US"))
                    Text(L("Englisch", "English")).tag("en-US")
                }
                Text(L("Mitgeschrieben wird auf diesem Mac; der Ton verlässt ihn nicht. Beim ersten Mal lädt macOS einmalig das Sprachmodell von Apple.", "Transcription runs on this Mac and the audio never leaves it. The first time, macOS downloads Apple’s speech model once."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Dock") {
                if !dockReadable, model.dockUsageOn || model.dockEventOn || model.dockShelfOn {
                    LabeledContent(L("Neben dem Dock erscheint nichts: Dafür fehlt die Freigabe „Bedienungshilfen“.", "Nothing appears next to the Dock because the Accessibility permission is missing.")) {
                        Button(L("Freigabe öffnen", "Open permission")) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                Toggle(L("Claude-Nutzung neben dem Dock", "Claude usage next to the Dock"), isOn: $model.dockUsageOn)
                Text(L("Zeigt rechts neben dem Dock, wie viel vom 5-Stunden- und vom Wochenlimit verbraucht ist und wann es wieder frei wird.", "Shows to the right of the Dock how much of the 5-hour and weekly limits is used and when they reset."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Musik-Lippe am rechten Bildschirmrand", "Music lip at the right edge of the screen"), isOn: $model.dockMusicOn)
                Text(L("In der Mitte des rechten Bildschirmrands sitzt eine schmale Lippe mit ▶ – blau, wenn Musik läuft. Fahr mit der Maus darauf, dann kommt die Musik heraus. Oben bleibt nur das Cover.", "A slim lip with ▶ sits in the middle of the right screen edge, blue while music is playing. Move the pointer onto it and the music controls slide out. Only the cover stays at the top."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Nächster Termin neben dem Dock", "Next event next to the Dock"), isOn: $model.dockEventOn)
                Text(L("Zeigt den nächsten Termin links neben dem Dock, mit Knopf zum Beitreten oder Losgehen. Oben in der Insel steht er dann nicht noch einmal.", "Shows the next event to the left of the Dock, with a button to join or leave. It is then not repeated in the island at the top."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Ablage neben dem Dock", "Shelf next to the Dock"), isOn: $model.dockShelfOn)
                Text(L("Zeigt geparkte Dateien links neben dem Dock, außen neben dem Termin. Erscheint nur, wenn etwas in der Ablage liegt oder du eine Datei ziehst.", "Shows parked files to the left of the Dock, beyond the event. Only appears when something is on the shelf or you are dragging a file."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            SpotifySection(model: model)
            Section(L("Losgehen", "Time to leave")) {
                Toggle(L("Rechtzeitig zum Aufbruch erinnern", "Remind me when it’s time to leave"), isOn: $model.leaveOn)
                Text(model.locationDenied
                     ? L("Standort ist für Lotse ausgeschaltet – in Systemeinstellungen → Datenschutz & Sicherheit → Ortungsdienste einschalten.", "Location is off for Lotse. Turn it on in System Settings → Privacy & Security → Location Services.")
                     : L("Bei Terminen mit Adresse rechnet Lotse mit Apple Karten die Fahrzeit aus und meldet sich fünf Minuten vor dem Losgehen. Die Route öffnet Google Maps.", "For events with an address, Lotse works out the travel time with Apple Maps and tells you five minutes before you need to leave. The route opens in Google Maps."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Zwischenablage", "Clipboard")) {
                Toggle(L("Verlauf der Zwischenablage führen", "Keep a clipboard history"), isOn: $model.clipboardOn)
                Text(L("Lotse merkt sich die letzten 40 kopierten Texte, Bilder und Dateien – nur im Arbeitsspeicher, nach dem Beenden sind sie weg. Als vertraulich markierte Inhalte aus Passwort-Managern werden übersprungen.", "Lotse remembers the last 40 texts, images and files you copied, in memory only, and forgets them when it quits. Content that password managers mark as confidential is skipped."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Aussehen", "Appearance")) {
                Picker(L("Farben", "Colours"), selection: $model.palette) {
                    ForEach(Palette.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker(L("Fläche der Insel", "Island surface"), selection: $model.glass) {
                    ForEach([GlassStyle.liquid, .frosted, .solid], id: \.self) { Text($0.title).tag($0) }
                }
                Picker(L("Anzeige, wenn Claude arbeitet", "Display while Claude is working"), selection: Binding(get: { model.wave }, set: { style in
                    model.wave = style
                    // 20 Sekunden zur Ansicht laufen lassen, auch wenn Claude gerade nicht arbeitet.
                    model.wavePreviewUntil = Date().addingTimeInterval(20)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 20.5) { model.now = Date() }
                })) {
                    ForEach(WaveStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text(L("Nach dem Umstellen läuft die Anzeige 20 Sekunden zur Ansicht an der Pille.", "After a change, the display runs on the pill for 20 seconds as a preview."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Das Leuchtfeuer", "The beacon")) {
                LabeledContent(L("Arbeitet, Plan, braucht dich, Limit-Warnung, fertig", "Working, plan, needs you, limit warning, done")) {
                    Button(L("Zustände vorführen", "Show the states")) { model.runTour() }
                }
                Text(L("Gelber Schein: Vom 5-Stunden-Limit sind 80 % verbraucht. Rote Flammen: 95 %.", "Yellow glow: 80% of the 5-hour limit is used. Red flames: 95%."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in dockReadable = AXIsProcessTrusted() }
    }
}

// MARK: Mitteilungen

private struct NoticesPane: View {
    @ObservedObject var model: IslandModel

    private var apps: [(id: String, name: String)] {
        var ids = NoticeFilter.messengers + ["com.apple.mail", "com.google.chrome", "com.apple.ical", Apps.claude]
        for n in model.notices { if let a = n.appID?.lowercased(), !ids.contains(a) { ids.append(a) } }
        var seen = Set<String>()
        return ids.filter { Apps.url($0) != nil }.compactMap { id in
            let name = Apps.name(id)
            return seen.insert(name).inserted ? (id, name) : nil
        }
    }

    var body: some View {
        Form {
            Section(L("Besprechungsmodus", "Meeting mode")) {
                Picker(L("Modus", "Mode"), selection: $model.meetingSetting) {
                    Text(L("Automatisch", "Automatic")).tag(IslandModel.Meeting.auto)
                    Text(L("Jetzt einschalten", "Turn on now")).tag(IslandModel.Meeting.on)
                    Text(L("Aus", "Off")).tag(IslandModel.Meeting.off)
                }
                .pickerStyle(.segmented)
                Text(L("Automatisch: Im Call zeigt Lotse Hinweise ohne Inhalt, beim Teilen des Bildschirms klappt nichts auf.", "Automatic: during a call, Lotse shows notifications without their content; while you share your screen, nothing expands."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Diese Apps dürfen die Insel aufklappen", "These apps may expand the island")) {
                ForEach(apps, id: \.id) { app in
                    Toggle(app.name, isOn: Binding(get: { model.filter.popsUp(app: app.id) },
                                                   set: { on in if on != model.filter.popsUp(app: app.id) { model.filter.toggle(app: app.id) } }))
                }
                Text(L("Ohne Haken erscheinen Mitteilungen der App nur leise in der Liste.", "Without a tick, the app’s notifications only appear quietly in the list."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Kalender & Wetter

private struct CalendarPane: View {
    @ObservedObject var model: IslandModel
    @State private var city = ""

    private var accounts: [String] {
        var out: [String] = []
        for c in model.calendars where !out.contains(c.account) { out.append(c.account) }
        return out
    }

    var body: some View {
        Form {
            Section(L("Wetter", "Weather")) {
                HStack {
                    TextField(L("Ort", "Place"), text: $city, prompt: Text(L("z. B. Hamburg", "e.g. London")))
                        .onSubmit { model.setWeatherCity?(city) }
                    Button(L("Sichern", "Save")) { model.setWeatherCity?(city) }.disabled(city == model.weatherCity)
                }
                Text(L("Der Ortsname wird an den Wetterdienst Open-Meteo geschickt. Leer lassen, um das Wetter abzuschalten.", "The place name is sent to the weather service Open-Meteo. Leave it empty to turn weather off."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Erinnerungen", "Reminders")) {
                Toggle(L("Ton, wenn ein Termin beginnt", "Sound when an event starts"), isOn: Binding(
                    get: { UserDefaults.standard.object(forKey: "calendarSound") as? Bool ?? true },
                    set: { UserDefaults.standard.set($0, forKey: "calendarSound") }))
                Button(L("Ton anhören", "Play sound")) { IslandModel.playMeetingSound() }
                Text(L("Lotse erinnert fünf Minuten vorher ohne Ton (bleibt zwölf Sekunden stehen) und zum Beginn mit Ton – diese Erinnerung bleibt eine Minute stehen, bis du sie wegklickst oder beitrittst. Im Call bleibt der Ton aus.", "Lotse reminds you five minutes before without sound (for twelve seconds) and at the start with sound. That reminder stays for one minute, or until you dismiss it or join. During a call the sound stays off."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.calendars.isEmpty {
                Section(L("Kalender", "Calendar")) { Text(L("Keine Kalender gefunden.", "No calendars found.")).foregroundStyle(.secondary) }
            } else {
                Section {
                    Text(L("Lege je Kalender fest, ob er zur Arbeit gehört oder privat ist. Termine tragen dann eine Aktentasche oder ein Haus, die Wochenansicht lässt sich danach filtern, und im Besprechungsmodus zeigt Lotse private Termine ohne Titel.", "Mark each calendar as work or private. Events then carry a briefcase or a house, the week view can be filtered by it, and in meeting mode Lotse shows private events without a title."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(accounts, id: \.self) { account in
                Section(account) {
                    ForEach(model.calendars.filter { $0.account == account }) { c in
                        HStack {
                            Toggle(c.title, isOn: Binding(get: { c.enabled }, set: { _ in model.toggleCalendar?(c.id) }))
                            Spacer()
                            Picker("", selection: Binding(get: { c.role }, set: { model.setCalendarRole?(c.id, $0) })) {
                                ForEach(CalRole.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().frame(width: 130).disabled(!c.enabled)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { city = model.weatherCity }
    }
}

// MARK: Fenster & Ordner

private struct WindowsPane: View {
    @ObservedObject var model: IslandModel
    let snap: WindowSnap
    @State private var snapping = false
    @State private var trusted = false

    var body: some View {
        Form {
            Section(L("Fenster anordnen", "Arrange windows")) {
                Toggle(L("Fenster beim Ziehen an den Bildschirmrand einrasten", "Snap windows when dragged to the screen edge"), isOn: $snapping)
                    .onChange(of: snapping) { _, on in if on != snap.enabled { snap.enabled = on }; trusted = snap.trusted }
                if snapping, !trusted {
                    LabeledContent(L("Dafür fehlt die Freigabe „Bedienungshilfen“.", "This needs the Accessibility permission.")) {
                        Button(L("Freigabe öffnen", "Open permission")) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                Text(L("Links und rechts: Hälfte · oben: ganzer Bildschirm · Ecken: Viertel · unten: Drittel, je nach Stelle.", "Left and right: half · top: full screen · corners: quarter · bottom: thirds, depending on the spot."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            snapping = snap.enabled; trusted = snap.trusted
        }
    }
}

// MARK: Schnellzugriff und Ablage

private struct QuickPane: View {
    @ObservedObject var model: IslandModel
    @State private var folders: [String] = []

    var body: some View {
        Form {
            Section(L("Schnellzugriff auf Ordner", "Quick access to folders")) {
                if folders.isEmpty { Text(L("Noch kein Ordner festgelegt.", "No folder chosen yet.")).foregroundStyle(.secondary) }
                ForEach(folders, id: \.self) { path in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(FileManager.default.displayName(atPath: path))
                            Text((path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Button(L("Entfernen", "Remove")) { save(folders.filter { $0 != path }) }
                    }
                }
                Button(L("Ordner hinzufügen …", "Add folder …")) { add() }
                Text(L("Die Ordner öffnest du über das Ordner-Symbol oben rechts in der Insel.", "Open the folders with the folder icon at the top right of the island."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Ablage", "Shelf")) {
                Picker(L("Dateien verschwinden aus der Ablage", "Files leave the shelf"), selection: $model.shelfMinutes) {
                    Text(L("nach 10 Minuten", "after 10 minutes")).tag(10)
                    Text(L("nach 30 Minuten", "after 30 minutes")).tag(30)
                    Text(L("nach 1 Stunde", "after 1 hour")).tag(60)
                    Text(L("nach 4 Stunden", "after 4 hours")).tag(240)
                    Text(L("nie", "never")).tag(0)
                }
                Text(L("Die Ablage merkt sich nur, wo eine Datei liegt. Es wird nichts kopiert, und beim Verschwinden wird nichts gelöscht.", "The shelf only remembers where a file is. Nothing is copied, and nothing is deleted when a file leaves the shelf."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { folders = UserDefaults.standard.stringArray(forKey: "quickFolders") ?? [] }
    }

    private func save(_ list: [String]) {
        folders = list
        UserDefaults.standard.set(list, forKey: "quickFolders")
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        panel.prompt = L("Hinzufügen", "Add")
        panel.message = L("Wähle Ordner für den Schnellzugriff in Lotse.", "Choose folders for quick access in Lotse.")
        panel.begin { answer in
            guard answer == .OK else { return }
            var list = folders
            for u in panel.urls where !list.contains(u.path) { list.append(u.path) }
            save(list)
        }
    }
}

// MARK: Kurz erklärt

private struct HelpPane: View {
    @ObservedObject var model: IslandModel

    private static let keys: [(String, String)] = [
        ("⌃⌥I", L("Insel öffnen und offen halten", "Open the island and keep it open")), ("Esc", L("Insel wieder schließen", "Close the island again")),
        ("⌃⌥J", L("Zur Claude-Session springen, die dich braucht", "Jump to the Claude session that needs you")),
        ("⌃⌥Y", L("Sichtbare Claude-Freigabe erlauben (nicht bei riskanten Befehlen)", "Allow the visible Claude request (not for risky commands)")),
        ("⌃⌥N", L("Sichtbare Claude-Freigabe ablehnen", "Deny the visible Claude request")),
    ]
    private static let tricks: [(String, String)] = [
        (L("Dateien parken", "Park files"), L("Dateien auf die Insel ziehen. Im Reiter „Ablage“ liegen sie bereit und lassen sich in jede App herausziehen.", "Drag files onto the island. They wait in the “Shelf” tab, and you can drag them into any app.")),
        (L("Bilder umwandeln", "Convert images"), L("In der Ablage auf „Bilder umwandeln“ klicken – die Kopie landet neben dem Original.", "Click “Convert images” on the shelf. The copy lands next to the original.")),
        (L("Fenster in Drittel", "Windows in thirds"), L("Ein Fenster an den unteren Bildschirmrand ziehen: links, Mitte oder rechts.", "Drag a window to the bottom edge of the screen: left, middle or right.")),
        (L("Früher Kopiertes wieder einfügen", "Paste something you copied earlier"), L("Im Reiter mit der Uhr steht der Verlauf der Zwischenablage – anklicken, dann wie gewohnt einfügen.", "The tab with the clock holds the clipboard history. Click an entry, then paste as usual.")),
        (L("Ton umschalten", "Switch audio output"), L("Im Reiter „Lautstärke“ unten ein Ausgabegerät anklicken.", "Click an output device at the bottom of the “Volume” tab.")),
        (L("Kalender und Wetter", "Calendar and weather"), L("Ein Klick auf die Kachel öffnet die jeweilige App.", "Clicking the tile opens the app.")),
        (L("Hinweis später lesen", "Read a notice later"), L("„Später“ schließt die Karte, der Hinweis bleibt in der Liste.", "“Later” closes the card, the notice stays in the list.")),
    ]

    var body: some View {
        Form {
            Section(L("Tastenkürzel", "Keyboard shortcuts")) {
                ForEach(Self.keys, id: \.0) { key, what in
                    LabeledContent(what) { Text(key).font(.system(.body, design: .monospaced)) }
                }
            }
            Section(L("Was man leicht übersieht", "Easy to miss")) {
                ForEach(Self.tricks, id: \.0) { title, what in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text(what).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button(L("Einrichtung erneut öffnen", "Open setup again")) { model.openSetup?() }
                Button(L("Einen Test-Hinweis zeigen", "Show a test notice")) {
                    model.post(Notice(kind: .claude, appID: Apps.claude, appName: "Lotse", title: L("So sieht ein Hinweis aus", "This is what a notice looks like"),
                                      body: L("Fahr mit der Maus über die Insel, um alles zu sehen.", "Move the pointer over the island to see everything.")))
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Spotify Connect: Client-ID eintragen, anmelden, abmelden. Für die Raumwahl im Musik-Widget am Dock.
private struct SpotifySection: View {
    @ObservedObject var model: IslandModel
    @State private var id = SpotifyConnect.shared.clientID

    var body: some View {
        Section(L("Musik in andere Räume", "Music in other rooms")) {
            if model.spotifyConnected {
                HStack {
                    Label(L("Mit Spotify verbunden", "Connected to Spotify"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button(L("Abmelden", "Sign out")) { SpotifyConnect.shared.signOut() }
                }
                Text(L("Über den Lautsprecher-Knopf im Musik-Widget am Dock schickst du die Musik in einen Sonos-Raum oder auf ein anderes Gerät.", "Use the speaker button in the music lip to send the music to a Sonos room or another device."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                TextField(L("Client-ID", "Client ID"), text: $id).textFieldStyle(.roundedBorder)
                    .onChange(of: id) { _, v in SpotifyConnect.shared.clientID = v }
                HStack {
                    Button(L("Mit Spotify anmelden", "Sign in to Spotify")) { SpotifyConnect.shared.signIn() }.disabled(id.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(L("Spotify-Entwicklerseite öffnen", "Open Spotify developer page")) { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) }
                }
                Text(L("Einmalig: Auf der Entwicklerseite eine App anlegen, bei „Redirect URI“ \(SpotifyConnect.redirect) eintragen und „Web API“ anhaken. Die Client-ID hier einfügen und anmelden. Braucht Spotify Premium.", "Once only: create an app on the developer page, enter \(SpotifyConnect.redirect) as “Redirect URI” and tick “Web API”. Paste the client ID here and sign in. Requires Spotify Premium."))
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }
}

extension Demo {
    /// Probebild der Einstellungen (`--snapshot-settings <png> <reiter 0…5>`): echtes Fenster außerhalb des Bildschirms,
    /// damit AppKit-Bedienelemente mitgezeichnet werden.
    @MainActor static func snapshotSettings(to path: String, tab: Int) {
        let m = IslandModel(persist: false)
        m.calendars = [CalendarChoice(id: "1", title: L("Arbeit", "Work"), account: "Google", enabled: true),
                       CalendarChoice(id: "2", title: L("Privat", "Private"), account: "Google", enabled: true)]
        let host = NSHostingView(rootView: SettingsView(model: m, snap: WindowSnap(), tab: tab))
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 540)
        let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["LOTSE_LIGHT"] == "1" ? .aqua : .darkAqua)
        w.contentView = host
        w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
