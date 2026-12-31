import SwiftUI
import AppKit

enum IslandMode { case compact, peek, drop, expanded }
/// Wohin „Session öffnen" geführt hat.
enum SessionRoute {
    case claudeSession          // genau diese Unterhaltung in der Claude-App (per Link)
    case terminal(String)       // die App, in der die Session läuft
    case none                   // nur die Claude-App, ohne bestimmte Unterhaltung
}
enum Tab: String, CaseIterable { case home, work, mix, stow }

struct Notice: Identifiable {
    enum Kind { case system, claude, calendar, info }
    let id = UUID()
    var kind: Kind
    var appID: String?
    var appName: String
    var title: String
    var body: String
    var date: Date = Date()
    var url: URL? = nil
    var sessionID: String? = nil
    var agent = Agent.claude       // welche Coding-KI sich meldet (bei `kind == .claude`)
    var brief = false              // kurze Bestätigung ohne Knöpfe
    var symbol: String? = nil      // Symbol für kleine Meldungen (Laden, Kopfhörer …)
    var card: String? = nil        // gestaltete Geräte-Karte, z. B. "headphones"
    /// Claude wartet auf dich (Freigabe, Frage, Eingabe): Punkt, Ring und Hauptknopf sind dann golden.
    var needsYou: Bool { kind == .claude && [agent.needsYou, agent.waits, agent.asks].contains(title) }
    /// Nummer des Eintrags in der Mitteilungszentrale – verschwindet er dort (gelesen, weggeklickt), geht er auch hier.
    var recordID: Int64? = nil
    /// Wie lange der Hinweis stehen bleibt (Sekunden); nil = übliche Dauer. Termin-Erinnerungen bleiben länger.
    var hold: TimeInterval? = nil
    /// Leiser Ton beim Erscheinen (Termin beginnt gleich).
    var sound = false
    /// Der Termin hinter einer Erinnerung – daraus baut die Insel die Terminkarte.
    var event: CalEvent? = nil
    /// Kleine Meldung ohne Knöpfe (Pille oder Geräte-Karte).
    var small: Bool { brief || (card != nil && !bigCard) }
    /// Große Karten mit eigenen Knöpfen („Während du weg warst", „Losgehen").
    var bigCard: Bool { card == "away" || card == "leave" || card == "leave-ask" || card == IslandModel.setupCard || card == IslandModel.payCard }
}

extension Notice.Kind {
    init(demo: String) {
        switch demo {
        case "calendar": self = .calendar
        case "claude": self = .claude
        case "info": self = .info
        default: self = .system
        }
    }
}

/// Eine App, die gerade Ton ausgibt (für den Mixer).
struct MixApp: Identifiable, Equatable {
    let id: String
    var name: String
    var url: URL?
    var scriptable: Bool           // hat einen eigenen Regler (Spotify, Musik)
    var level: Double? = nil       // 0…1, nur für Apps mit eigenem Regler
}

/// Wozu ein Kalender gehört. Die Zuordnung hängt am Kalender; jeder Termin erbt sie.
enum CalRole: String, CaseIterable {
    case none, work, personal
    var title: String { self == .work ? L("Arbeit", "Work") : self == .personal ? L("Privat", "Private") : L("Ohne Angabe", "Not set") }
    var symbol: String? { self == .work ? "briefcase.fill" : self == .personal ? "house.fill" : nil }

    /// Vorschlag aus Konto und Name – nur solange du nichts selbst festgelegt hast.
    static func guess(account: String, title: String, exchange: Bool) -> CalRole {
        let t = (account + " " + title).lowercased()
        if ["feiertag", "holiday", "geburtstag", "birthday"].contains(where: t.contains) { return .none }
        if ["privat", "familie", "family", "zuhause", "home", "personal"].contains(where: t.contains) { return .personal }
        if ["arbeit", "work", "büro", "buero", "office", "firma", "team"].contains(where: t.contains) { return .work }
        if ["gmail.com", "googlemail.com", "icloud", "me.com", "mac.com", "gmx.", "web.de", "t-online", "outlook.com", "hotmail", "yahoo"].contains(where: t.contains) { return .personal }
        if exchange || t.contains("@") { return .work }      // Exchange oder Adresse mit eigener Domain
        return .none
    }
}

struct CalendarChoice: Identifiable, Equatable {
    let id: String
    var title: String
    var account: String
    var enabled: Bool
    var role: CalRole = .none
}

struct CalEvent: Identifiable {
    let id: String
    var title: String
    var start: Date
    var end: Date
    var color: Color
    var joinURL: URL?
    var allDay = false
    /// Über einen ganzen Tag oder mehrere (z. B. Abwesenheit „OOO“ von 00:00 bis 00:00), ohne als ganztägig markiert zu sein.
    /// Zählt nicht als anstehender Termin: keine Erinnerung, keine Losgehen-Karte; die Dock-Pille zeigt ihn nur, wenn sonst nichts ansteht.
    var spansDays: Bool { !allDay && end.timeIntervalSince(start) >= 24 * 3600 - 60 }
    var role: CalRole = .none
    /// Ort des Termins (leer, wenn keiner eingetragen ist) und Name des Kalenders.
    var place = ""
    var calendar = ""

    /// Wo der Termin stattfindet: der Dienst des Beitritts-Links oder der eingetragene Ort.
    var whereLabel: String {
        if let h = joinURL?.host?.lowercased() {
            if h.contains("meet.google") { return "Google Meet" }
            if h.contains("zoom") { return "Zoom" }
            if h.contains("teams") { return "Teams" }
            if h.contains("webex") { return "Webex" }
            return L("Videocall", "Video call")
        }
        return place.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Der Titel, wie er gezeigt werden darf: Im Besprechungsmodus bleiben private Termine ohne Namen.
    func label(discreet: Bool) -> String { discreet && role == .personal ? L("Privater Termin", "Private event") : title }

    /// Titel mit kleinem Symbol davor (Aktentasche = Arbeit, Haus = privat).
    func marked(discreet: Bool) -> Text {
        guard let s = role.symbol else { return Text(label(discreet: discreet)) }
        return Text("\(Text(Image(systemName: s)).font(.system(size: 8.5)).baselineOffset(1))\u{00A0}\(label(discreet: discreet))")
    }
}

/// Eine geparkte Datei in der Ablage.
struct ShelfItem: Identifiable, Equatable {
    var id: String { url.path }
    var url: URL
    var added: Date

    static func load() -> [ShelfItem] {
        let raw = UserDefaults.standard.array(forKey: "shelf") as? [[String: Any]] ?? []
        return raw.compactMap { d in
            guard let p = d["path"] as? String, let t = d["added"] as? Double else { return nil }
            return ShelfItem(url: URL(fileURLWithPath: p), added: Date(timeIntervalSince1970: t))
        }
    }
    static func save(_ items: [ShelfItem]) {
        UserDefaults.standard.set(items.map { ["path": $0.url.path, "added": $0.added.timeIntervalSince1970] }, forKey: "shelf")
    }
}

enum WaveStyle: String, CaseIterable {
    case fine, bold, comet, breath, outline, off
    var title: String {
        switch self {
        case .fine: return L("Feine Welle", "Fine wave")
        case .bold: return L("Kräftige Welle", "Bold wave")
        case .comet: return L("Komet (Lichtpunkt läuft am Rand entlang)", "Comet (a point of light runs along the edge)")
        case .breath: return L("Atem (Rand glimmt auf und ab)", "Breath (the edge glows up and down)")
        case .outline: return L("Umriss (Licht läuft um die ganze Pille)", "Outline (light runs around the whole pill)")
        case .off: return L("Aus", "Off")
        }
    }
}

struct ClaudeSession: Identifiable {
    enum Status { case working, waiting, done }
    let id: String
    var project: String
    var status: Status
    var message: String
    var updated: Date
    var cwd: String = ""
    var transcript: String = ""
    var detail: String = ""        // was Claude gerade tut, z. B. „Bash · swift build“
    var model: String = ""
    var planDone = 0
    var planTotal = 0
    var planStep = ""
    var contextPercent: Int? = nil
    var summary = ""               // ein Satz: was Claude zuletzt erreicht hat
    var tookSeconds: Int? = nil    // Dauer des letzten Durchgangs
    var doneAt: Date? = nil
    var startedAt: Date? = nil     // Beginn des laufenden Durchgangs
    var host = ""                  // Kennung der Session in der Claude-App (local_…)
    var bundle = ""
    var titled = false
    var agent = Agent.claude
    /// Kennung des laufenden Auftrags, nur wenn die Session Nachrichten annehmen kann (sie meldet das selbst).
    var promptID = ""
    /// Dateien, die Claude in diesem Auftrag geändert hat (Pfade, jede einmal).
    var changed: [String] = []
    /// Nur bei Arbeiten aus der Cloud (`CloudSource`).
    var cloud: CloudPlace? = nil
}

/// Eine Freigabe, die Claude gerade erfragt und die aus der Insel beantwortet werden kann.
struct PermissionAsk: Identifiable {
    let id: String                 // Dateiname der Antwort
    var sessionID: String
    var project: String
    var tool: String
    var detail: String             // der vollständige Befehl bzw. die Datei
    var summary = ""               // Claudes eigene Kurzbeschreibung in Klartext
    var risk = ""                  // warum der Befehl heikel ist – leer = unauffällig
    /// Stellt Claude eine Frage (statt um eine Freigabe zu bitten), stehen hier Frage und Antwortmöglichkeiten.
    var questions: [Question] = []
    var agent = Agent.claude
    var isQuestion: Bool { !questions.isEmpty }
    /// Die Frage kam, bevor Claude sie selbst stellt: Sie bleibt in der Insel, bis sie beantwortet ist.
    var early = false
    /// Der Hook wartet noch auf einen Klick. Danach (Zeit um, an Claude abgegeben) geht die Antwort nur noch in Claude.
    var live = false
    /// „Später“ gedrückt: kein Aufklappen mehr, die Frage bleibt in der kleinen Insel.
    var later = false

    struct Question: Identifiable {
        let id = UUID()
        var header: String
        var text: String
        var options: [String]
        var multi: Bool
        /// Erklärung je Option (gleiche Reihenfolge), erscheint als Tooltip.
        var hints: [String] = []
    }
    var date = Date()
}

struct UsageLimit: Identifiable {
    var id: String { label }
    /// Schlüssel des Fensters, immer deutsch („5 Stunden“, „Woche“, „Woche (nur Fable)“). Gezeigt wird `title`.
    var label: String
    var title: String { Self.title(label) }
    var percent: Double
    var resets: Date?
    /// Platzhalter, solange die Nutzung noch lädt: gleiche Zeilen wie später, damit beim Nachladen nichts springt.
    static let pending = [UsageLimit(label: "5 Stunden", percent: 0), UsageLimit(label: "Woche", percent: 0)]

    static func title(_ label: String) -> String {
        if label == "5 Stunden" { return L("5 Stunden", "5 hours") }
        return L(label, label.replacingOccurrences(of: "Woche (nur ", with: "Week (").replacingOccurrences(of: "Woche", with: "Week"))
    }
}

struct Track {
    var title: String
    var artist: String
    var isPlaying: Bool
    var artworkURL: String?
    var artwork: NSImage?
    /// Stelle im Titel (Sekunden) zum Zeitpunkt `positionAt` und Länge (Sekunden); fehlt bei Sonos.
    var position: Double? = nil
    var duration: Double? = nil
    var positionAt = Date()
}

final class IslandModel: ObservableObject {
    @Published var mode: IslandMode = .compact {
        didSet {
            if oldValue != mode { modeChangedAt = Date() }
            if !hoverChanging { hoverDriven = false }
            if oldValue != mode {
                let on = stage?.begin(self, hoverDriven ? .ease(Self.hoverMotionDuration) : mode == .compact ? Self.closeCurve : Self.openCurve) ?? false
                if on != morphing { morphing = on }
            }
            // Zugeklappt ist die Insel wieder klein: alles Vorübergehende an einer Stelle zurücksetzen.
            if oldValue == .expanded, mode != .expanded { resetTransient() }
            // Nach dem Zuklappen eine wartende Termin-Erinnerung nachreichen (höchstens drei Minuten alt).
            guard mode == .compact, oldValue == .expanded, let w = waitingPeek else { return }
            waitingPeek = nil
            guard Date().timeIntervalSince(w.since) < (w.notice.bigCard ? 1800 : 180) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.post(w.notice) }
        }
    }
    @Published var tab: Tab = .home
    @Published var glass: GlassStyle = GlassStyle(rawValue: UserDefaults.standard.string(forKey: "glass") ?? "") ?? .liquid {
        didSet { if loaded, glass != .preview { UserDefaults.standard.set(glass.rawValue, forKey: "glass") } }
    }
    @Published var usageHint = ""

    /// Farbschema der Insel.
    @Published var palette = Theme.palette {
        didSet { Theme.palette = palette; if loaded { UserDefaults.standard.set(palette.rawValue, forKey: "palette") } }
    }

    /// Wie die Ruhe-Pille zeigt, dass Claude arbeitet.
    @Published var wave: WaveStyle = WaveStyle(rawValue: UserDefaults.standard.string(forKey: "wave") ?? "") ?? .fine {
        didSet { if loaded { UserDefaults.standard.set(wave.rawValue, forKey: "wave") } }
    }
    /// Bis dahin läuft die Welle zur Ansicht, auch wenn Claude gerade nicht arbeitet.
    @Published var wavePreviewUntil = Date.distantPast

    // Mitschnitt eines Calls (nur Ton)
    @Published var recState: RecState = .idle {
        didSet {
            // Ein neuer Mitschnitt beginnt ohne altes Transkript; ein fertiger wird auf Wunsch gleich mitgeschrieben.
            if case .done(let url) = recState {
                transcript = .none
                if autoTranscribe, url.pathExtension == "m4a" { transcribe?(url) }
            } else if recState == .starting { transcript = .none }
        }
    }
    var toggleRecording: (() -> Void)?
    @Published var transcript: TranscriptState = .none
    @Published var autoTranscribe = UserDefaults.standard.object(forKey: "autoTranscribe") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(autoTranscribe, forKey: "autoTranscribe") } }
    }
    @Published var transcriptLanguage = UserDefaults.standard.string(forKey: "transcriptLanguage") ?? L("de-DE", "en-US") {
        didSet { if loaded { UserDefaults.standard.set(transcriptLanguage, forKey: "transcriptLanguage") } }
    }
    var transcribe: ((URL) -> Void)?
    var askClaude: ((URL) -> Void)?

    /// Claudes Verbrauch von heute (aus den Protokollen auf diesem Mac).
    @Published var today: ClaudeDay?
    /// Wetter der nächsten Stunden – erscheint nach einem Klick auf die Wetter-Kachel.
    @Published var forecast: [HourWeather] = []
    @Published var showForecast = false

    // Verlauf der Zwischenablage
    @Published var clips: [Clip] = []
    @Published var clipboardOn = UserDefaults.standard.object(forKey: "clipboardOn") as? Bool ?? true {
        didSet {
            if loaded { UserDefaults.standard.set(clipboardOn, forKey: "clipboardOn") }
            if !clipboardOn { clips = [] }
        }
    }
    var copyClip: ((Clip) -> Void)?

    // Wetter, Schnellzugriffe
    @Published var weather: Weather?
    @Published var weatherCity = ""
    var setWeatherCity: ((String) -> Void)?
    var askWeatherCity: (() -> Void)?
    var showFolders: (() -> Void)?

    // Mixer
    @Published var volume = 0.0            // Gesamtlautstärke 0…1
    @Published var muted = false
    @Published var volumeAdjustable = false
    @Published var outputName = ""
    @Published var outputs: [AudioOut] = []
    var setOutput: ((AudioOut) -> Void)?
    @Published var mixApps: [MixApp] = []
    var setVolume: ((Double) -> Void)?
    var setMuted: ((Bool) -> Void)?
    var setAppLevel: ((String, Double) -> Void)?

    // Besprechungsmodus: im Call keine Inhalte in Hinweisen, beim Bildschirmteilen gar keine Hinweise.
    enum Meeting: String { case auto, on, off }
    @Published var meetingSetting = Meeting(rawValue: UserDefaults.standard.string(forKey: "meeting") ?? "") ?? .auto {
        didSet { if loaded { UserDefaults.standard.set(meetingSetting.rawValue, forKey: "meeting") } }
    }
    @Published var inCall = false
    @Published var sharing = false
    /// Inhalte von Hinweisen verbergen (im Call).
    var discreet: Bool { meetingSetting == .on || (meetingSetting == .auto && (inCall || sharing)) }
    /// Gar nicht aufklappen (Bildschirm wird geteilt oder der Modus ist von Hand eingeschaltet).
    var silent: Bool { meetingSetting == .on || (meetingSetting == .auto && sharing) }

    /// Welche Mitteilungen aufklappen dürfen.
    @Published var filter = NoticeFilter.load() { didSet { filter.save() } }
    /// Gehört eine Mitteilung der Claude-App zu einer Session, die Lotse schon über die Hooks kennt?
    func isHookSession(thread: String, ident: String) -> Bool {
        let hay = (thread + " " + ident).lowercased()
        return sessions.contains { s in
            let ids = [s.id, s.host.replacingOccurrences(of: "local_", with: "")].map { $0.lowercased() }.filter { $0.count >= 8 }
            return ids.contains { hay.contains($0) }
        }
    }

    /// Ist die Insel gerade auf dem Bildschirm zu sehen (nicht in einem Vollbild-Space)?
    @Published var islandVisible = true

    /// Die Freigabe, die der Nutzer in diesem Moment wirklich vor sich hat.
    var visibleAsk: PermissionAsk? {
        guard islandVisible else { return nil }
        switch mode {
        case .peek: return peekAsk
        case .expanded: return tab == .home ? asks.first : nil
        default: return nil
        }
    }

    /// Holt eine wartende Freigabe wieder nach vorn (z. B. wenn ein Kürzel gedrückt wird, sie aber verdeckt ist).
    func resurfaceAsk() {
        guard let ask = asks.first else { return }
        if mode == .expanded { withAnimation(Motion.content) { tab = .home }; return }
        post(Notice(kind: .claude, appID: ask.agent.bundle, appName: "\(ask.agent.name) · \(ask.project)",
                    title: ask.agent.waits, body: ask.summary.isEmpty ? ask.detail : ask.summary,
                    sessionID: ask.sessionID, agent: ask.agent))
    }
    @Published var hasNotch = false
    @Published var notchWidth: CGFloat = 0
    @Published var topInset: CGFloat = 28

    @Published var notices: [Notice] = []        // gespiegelte System-Mitteilungen
    @Published var peekNotice: Notice?
    @Published var unread = 0
    @Published var events: [CalEvent] = []
    /// Alle Termine der nächsten sieben Tage (mit ganztägigen) – für die Wochenansicht im Überblick.
    /// Titel von Terminen, die nur in ausgeblendeten Kalendern stehen – deren Mac-Mitteilungen bleiben draußen.
    var hiddenEventTitles: Set<String> = []
    /// Titel aller Termine in den angezeigten Kalendern (nil, solange der Kalender nicht gelesen wurde).
    var shownEventTitles: Set<String>?
    @Published var week: [CalEvent] = []
    @Published var showWeek = false
    @Published var calendars: [CalendarChoice] = []
    var toggleCalendar: ((String) -> Void)?
    var requestCalendar: (() -> Void)?
    var setCalendarRole: ((String, CalRole) -> Void)?
    /// Filter der Wochenansicht: alle, nur Arbeit oder nur Privates.
    @Published var weekRole: CalRole = .none
    var openSetup: (() -> Void)?
    @Published var sessions: [ClaudeSession] = []
    /// Claude-Arbeiten außerhalb dieses Macs (`CloudSource`). Getrennt gehalten: Hooks, Freigaben und Nachrichten gelten nur für `sessions`.
    @Published var cloud: [ClaudeSession] = []
    /// Aufgeklappte Projekte in der Claude-Karte.
    @Published var cloudOpen: Set<String> = []
    /// Wird eine Freigabe erledigt, während ihr Kurz-Hinweis steht, geht er zu – egal auf welchem Weg sie verschwindet
    /// (Antwort in der Insel, in Claude beantwortet, Frage beantwortet, Session vorbei, veraltet). Der Zeitgeber des Hinweises
    /// hat bei offener Freigabe schon aufgegeben; ohne diese Stelle bliebe die Insel oben stehen.
    @Published var asks: [PermissionAsk] = [] { didSet { askSettled(oldValue) } }
    @Published var limits: [UsageLimit] = []
    @Published var limitsUpdated: Date?
    @Published var track: Track?
    @Published var now = Date()
    @Published var calendarDenied = false
    @Published var notificationsDenied = false
    /// Sind die Kalender in diesem Lauf schon einmal gelesen? Vorher heißt eine leere Liste nichts.
    var calendarsRead = false

    // Fehlende Freigaben (SetupHints.swift)
    @Published var gaps: [SetupGap] = []
    /// Gerade erledigt: Für einen Moment steht dort der Haken.
    @Published var gapsDone: Set<SetupGap> = []
    @Published var setupLater: Set<String> = []
    @Published var setupNever: Set<String> = []
    /// Per Klick auf die Datums-Kachel geöffnet, auch wenn der Hinweis auf „Später“ steht.
    @Published var hintForced = false
    /// Die Signatur hat sich geändert: Der Schalter in den Systemeinstellungen steht auf an und wirkt trotzdem nicht.
    @Published var setupRelearn = false
    /// Der Testtreiber hat die Liste gesetzt; der echte Stand kommt danach zurück.
    var gapsTest = false
    var fixGap: ((SetupGap) -> Void)?
    var saveMutes: (() -> Void)?

    // Zahlungen (Payment.swift)
    @Published var payments: [Payment] = []
    /// Bis dahin soll die Zahlungskarte stehen; nil = nicht zeigen.
    var payUntil: Date?
    var payRemove: ((Payment) -> Void)?
    var payCheck: (() -> Void)?

    // Arbeitsplatz
    @Published var note = "" { didSet { save() } }
    @Published var focusMinutes = 25 { didSet { save() } }
    @Published var focusEnd: Date?
    @Published var focusPaused: TimeInterval?

    // Ablage
    // Ablage: geparkte Dateien. Lotse merkt sich nur, wo sie liegen – kopiert wird nichts,
    // und nach der eingestellten Zeit verschwindet der Eintrag wieder (die Datei selbst bleibt, wo sie ist).
    @Published var shelf: [ShelfItem] = ShelfItem.load() { didSet { if loaded { ShelfItem.save(shelf) } } }   // Selbsttest (persist: false) schreibt nicht
    /// Minuten, nach denen ein Eintrag die Ablage verlässt. 0 = bleibt, bis du ihn entfernst.
    @Published var shelfMinutes = UserDefaults.standard.object(forKey: "shelfMinutes") as? Int ?? 30 {
        didSet { if loaded { UserDefaults.standard.set(shelfMinutes, forKey: "shelfMinutes") }; pruneShelf() }
    }
    /// Sekunden, die die Maus auf der Pille ruhen muss, bevor die Insel aufklappt.
    /// Vorgabe wie das Dock (0,4 s). Der frühere Standard 0,2 wird einmalig angehoben; selbst gewählte Werte bleiben.
    @Published var hoverDelay = IslandModel.migratedHoverDelay() {
        didSet { if loaded { UserDefaults.standard.set(hoverDelay, forKey: "hoverDelay") } }
    }
    /// Abgeschaltete Reiter und Kacheln (Einstellungen → Allgemein).
    @Published var hidden = Set(UserDefaults.standard.stringArray(forKey: "hiddenParts") ?? []) {
        didSet {
            if loaded { UserDefaults.standard.set(Array(hidden), forKey: "hiddenParts") }
            if hidden.contains("tab." + tab.rawValue) { tab = .home }
        }
    }
    func shows(_ part: String) -> Bool { !hidden.contains(part) }

    func pruneShelf() {
        let fm = FileManager.default
        let limit = TimeInterval(shelfMinutes * 60)
        let keep = shelf.filter { fm.fileExists(atPath: $0.url.path) && (shelfMinutes == 0 || Date().timeIntervalSince($0.added) < limit) }
        if keep.count != shelf.count { withAnimation(Motion.content) { shelf = keep } }
    }

    func convertShelfImages() {
        let images = shelf.map(\.url).filter { Stow.isImage($0) }
        guard !images.isEmpty else { return }
        withAnimation(Motion.content) { stowResult = []; stowMessage = ""; stowFiles = images }
    }

    @Published var stowFiles: [URL] = []
    /// Dateien, die gerade an Claude gehen sollen (Ablage → „An Claude“).
    @Published var claudeFiles: [URL] = []
    /// Beim Hineinziehen: über welcher Session die Datei gerade schwebt (nil = Ablage).
    @Published var dropTarget: String?
    /// Wo die Session-Ziele in der Insel liegen (Fensterkoordinaten, oben links = 0).
    var dropFrames: [String: CGRect] = [:]
    /// Sessions, an die man eine Datei geben kann: die drei zuletzt aktiven. Nur Claude: Bei den anderen lässt sich nicht
    /// sicherstellen, dass das Eingabefeld vorn ist – der Pfad landete sonst womöglich mitten im Code.
    var dropSessions: [ClaudeSession] {
        Array(sessions.filter { $0.agent == .claude && $0.status != .done && (!$0.host.isEmpty || !$0.bundle.isEmpty || !$0.cwd.isEmpty) }
            .sorted { $0.updated > $1.updated }.prefix(3))
    }
    @Published var stowBusy = false
    @Published var stowResult: [URL] = []
    @Published var stowMessage = ""

    /// Aktuelle Größe der Insel, vom View gemeldet – für die Maus-Erkennung.
    var pillSize: CGSize = CGSize(width: 310, height: 28)
    /// Gemessene Breite dessen, was rechts in der Ruhe-Pille steht (Laufzeit, Zähler, Timer).
    @Published var trailWidth: CGFloat = 0
    var musicAction: ((String) -> Void)?
    /// Zustand vor einem Druck auf Play/Pause, bis die Quelle (Spotify, Sonos) geantwortet hat.
    private var musicBefore: Bool?
    /// „Spotify fortsetzen“ ist gedrückt und Spotify spielt noch nicht: Der Knopf zeigt schon „Spielt gleich …“.
    @Published var musicStarting = false
    /// „Gelandet“ am Dock oder an der Lippe (`land`), sonst nil.
    @Published var landed: Landed?

    /// Ein Musik-Knopf wurde gedrückt. Play/Pause quittiert sofort (optimistisch), die Quelle bestätigt per `settleMusic`.
    func musicCommand(_ cmd: String) {
        if cmd == "playpause", let t = track {
            musicBefore = musicBefore ?? t.isPlaying
            track?.setPlaying(!t.isPlaying)
        }
        musicAction?(cmd)
    }

    /// Antwort der Quelle nach Play/Pause: ihr wirklicher Zustand, oder `nil`, wenn sie nicht folgte – dann zurück.
    func settleMusic(_ playing: Bool?) {
        guard let before = musicBefore else { return }
        musicBefore = nil
        track?.setPlaying(playing ?? before)
    }
    var answer: ((PermissionAsk, String) -> Void)?
    var openSession: ((ClaudeSession) -> Void)?
    /// Wie `openSession`, sagt aber, wohin es ging – damit „Datei auf Session" nur dort einfügt, wo sicher die richtige Session offen ist.
    var openSessionRoute: ((ClaudeSession) -> SessionRoute)?
    /// „Während du weg warst": die Bilanz der letzten Pause, bis sie als gesehen markiert ist.
    @Published var away: AwaySummary?
    var awayLater: (() -> Void)?
    /// „Losgehen": die Karte zum nächsten Aufbruch, die Erlaubnis-Karte und die Termine, deren 5-Minuten-Erinnerung entfällt.
    @Published var leave: LeaveCard?
    /// Musik-Lippe am rechten Bildschirmrand (Einstellungen → Dock).
    @Published var dockMusicOn: Bool = UserDefaults.standard.object(forKey: "dockMusicOn") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(dockMusicOn, forKey: "dockMusicOn") } }
    }
    /// Ablage als Glasfeld links neben dem Dock (Einstellungen → Allgemein).
    @Published var dockShelfOn: Bool = UserDefaults.standard.object(forKey: "dockShelfOn") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(dockShelfOn, forKey: "dockShelfOn") } }
    }
    /// Nächster Termin als Glas-Widget links neben dem Dock (Einstellungen → Dock).
    @Published var dockEventOn: Bool = UserDefaults.standard.object(forKey: "dockEventOn") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(dockEventOn, forKey: "dockEventOn") } }
    }
    /// Der Termin steht unten am Dock: Die Laufschrift oben nennt ihn dann nicht noch einmal.
    @Published var dockEventHint = false
    /// Die Ablage hat links keinen Platz mehr neben dem Termin und liegt solange an seiner Stelle.
    @Published var dockShelfCovers = false
    /// Spotify Connect: verbunden und die Geräte, auf denen Spotify spielen kann (Sonos-Räume, Mac …).
    @Published var spotifyConnected = false
    @Published var spotifyDevices: [SpotifyDevice] = []
    var openSettings: (() -> Void)?
    /// Sonos-Räume im WLAN und der Raum, an den Lotse zuletzt übergeben hat.
    @Published var sonosRooms: [SonosRoom] = []
    /// Spotify spielt auf einem anderen Gerät (Lautsprecher, Handy, Fernseher): Titel, Tasten und Lautstärke laufen dann über Spotify.
    @Published var spotifyRemote: SpotifyDevice?
    /// Sofort bei Spotify nachsehen, was wo spielt (Menü auf, Gerät gewechselt).
    var musicPoll: (() -> Void)?
    @Published var sonosActive: String? = UserDefaults.standard.string(forKey: "sonosActive") {
        didSet { if loaded { UserDefaults.standard.set(sonosActive, forKey: "sonosActive") } }
    }
    /// Gerade wird irgendwo eine Datei gezogen.
    @Published var filesDragging = false
    /// Lautstärke des Raums, in dem die Musik läuft (Regler im Musik-Menü).
    let room = RoomVolume()
    /// Hinweis im Musik-Menü, wenn „Spotify fortsetzen“ nicht klappt (Freigabe fehlt, nicht installiert).
    @Published var musicHint: String?
    /// Das Musik-Menü an der Lippe ist gerade herausgefahren.
    @Published var dockMusicShown = false
    /// Claude-Nutzung rechts neben dem Dock.
    @Published var dockUsageOn: Bool = UserDefaults.standard.object(forKey: "dockUsageOn") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(dockUsageOn, forKey: "dockUsageOn") } }
    }
    @Published var dockUsageShown = false
    /// Musik-Lippe eingeschaltet: Die Pille zeigt dann nur das Cover.
    @Published var dockMusicHint = false
    @Published var leaveOn: Bool = UserDefaults.standard.object(forKey: "leaveOn") as? Bool ?? true {
        didSet { if loaded { UserDefaults.standard.set(leaveOn, forKey: "leaveOn") } }
    }
    @Published var locationDenied = false
    var leaveSuppressed = Set<String>()
    /// Termine, deren Erinnerung fünf Minuten vorher schon kam.
    var remindedEarly = Set<String>()
    var leaveLater: (() -> Void)?
    var leavePick: ((TravelMode) -> Void)?
    var leaveAllow: (() -> Void)?
    var leaveNotNow: (() -> Void)?
    var showAway: ((Date) -> Void)?
    var releaseKeyboard: (() -> Void)?
    var takeKeyboard: (() -> Void)?

    // Nachricht an die laufende Session (Message.swift)
    /// Session, deren Eingabefeld offen ist.
    @Published var messageOpen: String?
    /// Angefangener Text je Session; überlebt das Zuklappen, aber nicht das Ende von Lotse.
    @Published var messageDrafts: [String: String] = [:]
    @Published var sessionNotes: [String: SessionNote] = [:]
    var deliver: ((SessionNote) -> Bool)?

    private var hovering = false { didSet { hoverSeen?() } }
    /// Der Zeiger kam auf die Insel oder ging (siehe `isHovering`).
    var hoverSeen: (() -> Void)?
    private var hoverWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var focusWork: DispatchWorkItem?
    private var clock: Timer?
    private var loaded = false

    /// Wie im Referenzfilm: zügig, aber ohne Nachfedern.
    static let spring = Animation.spring(response: openSpring.response, dampingFraction: openSpring.damping)
    /// Dieselben Federn für den Fensterserver (`IslandStage`).
    static let openCurve = IslandStage.Curve.spring(response: openSpring.response, damping: openSpring.damping)
    static let closeCurve = IslandStage.Curve.spring(response: shutSpring.response, damping: shutSpring.damping)
    private static let openSpring = (response: 0.42, damping: 0.95), shutSpring = (response: 0.3, damping: 1.0)
    /// Führt das Auf- und Zuklappen; ohne sie (Probebilder) bewegt SwiftUI die Größe selbst.
    weak var stage: IslandStage?
    /// Die Form wandert gerade in `IslandStage`: Der Aufbau steht schon in Endgröße, die Fläche malt so lange nicht SwiftUI.
    @Published var morphing = false
    /// Zuklappen außerhalb des Hovers (Hinweise, Tastenkürzel …): kürzere Feder ohne Nachschwingen.
    static let closeSpring = Animation.spring(response: shutSpring.response, dampingFraction: shutSpring.damping)

    // Auf- und Zuklappen per Maus – gemeinsam für Insel und Musik-Lippe, damit beide sich gleich anfühlen (wie das Dock):
    /// Verweilen bis zum Aufklappen (Vorgabe; die Insel nimmt den Regler `hoverDelay`).
    static let hoverOpenDelay: TimeInterval = 0.4
    /// Verlässt die Maus Fläche samt Puffer-Zone, klappt es sofort zu.
    static let closeDelay: TimeInterval = 0
    /// Gleichmäßiges Schieben statt Feder, in beide Richtungen.
    static let hoverMotionDuration: TimeInterval = 0.35
    static let hoverMotion = Animation.easeInOut(duration: hoverMotionDuration)
    /// Wann `mode` zuletzt wechselte – trennt Öffnen (Feder) von Inhaltswechsel bei offener Insel (`widthMotion`).
    private(set) var modeChangedAt = Date.distantPast
    /// Bewegung der Inselbreite: Hover gleichmäßig, Zuklappen kurze Feder, Öffnen per Hinweis/Kürzel/Ziehen die Feder,
    /// Inhaltswechsel (Reiter, neuer Text der kleinen Insel) gleichmäßig: Die Feder überspränge mit den ersten Bildern ein Drittel des Wegs. Mit „Bewegung reduzieren“ keine.
    var widthMotion: Animation? {
        let a: Animation = hoverDriven ? Self.hoverMotion
            : Date().timeIntervalSince(modeChangedAt) >= 0.1 ? Motion.ease
            : mode == .compact ? Self.closeSpring : Self.spring
        return Motion.size(a)
    }
    /// Die laufende Größenänderung kommt vom Hover (dann `hoverMotion`, sonst die Federn).
    var hoverDriven = false
    private var hoverChanging = false

    static func migratedHoverDelay(_ d: UserDefaults = .standard) -> Double {
        if !d.bool(forKey: "hoverDelayDock") {
            d.set(true, forKey: "hoverDelayDock")
            if let v = d.object(forKey: "hoverDelay") as? Double, abs(v - 0.2) < 0.001 { d.set(hoverOpenDelay, forKey: "hoverDelay") }
        }
        return d.object(forKey: "hoverDelay") as? Double ?? hoverOpenDelay
    }

    init(persist: Bool = true) {
        if persist { load() }
        loaded = persist
        clock = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.now = Date()
            self?.pruneShelf()
        }
        pruneShelf()
    }

    // MARK: Hinweise und Hover

    /// Offen halten, solange etwas auf eine Entscheidung wartet.
    /// Steht gerade ein Eingabefeld in der Insel? Nur dann darf ein Klick sie zum Tastaturfenster machen.
    var wantsKeyboard: Bool { mode == .expanded && ((tab == .stow && !claudeFiles.isEmpty) || tab == .work || messageFieldShown) }
    var pinned: Bool { !stowFiles.isEmpty || !claudeFiles.isEmpty || pinnedOpen }

    /// Per Tastenkürzel geöffnet – bleibt offen, bis Esc oder das Kürzel erneut gedrückt wird.
    @Published var pinnedOpen = false

    func togglePinned() {
        withAnimation(Motion.size(Self.spring)) {
            pinnedOpen.toggle()
            if pinnedOpen {
                if mode != .expanded { tab = .home }
                mode = .expanded; unread = 0
            } else {
                releaseKeyboard?()
                // Lag die Maus nie auf der Insel, klappt sonst niemand sie wieder zu.
                if !hovering, stowFiles.isEmpty, claudeFiles.isEmpty, mode == .expanded { hoverWork?.cancel(); mode = .compact }
            }
        }
    }

    // „Leeren" lässt sich ein paar Sekunden lang zurücknehmen.
    @Published var cleared: [Notice] = []
    private var clearWork: DispatchWorkItem?

    func clearNotices() {
        clearWork?.cancel()
        withAnimation(Motion.content) { cleared = notices; notices = [] }
        let work = DispatchWorkItem { [weak self] in withAnimation(Motion.content) { self?.cleared = [] } }
        clearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func restoreNotices() {
        clearWork?.cancel()
        withAnimation(Motion.content) { notices = cleared + notices; cleared = [] }
    }

    /// - peek: Insel kurz aufklappen.  - count: im Zähler der zugeklappten Pille mitzählen.
    /// Während eines Testlaufs: Nur Hinweise, die der Treiber selbst schickt, dürfen als Kurz-Hinweis erscheinen.
    /// Echte Mitteilungen landen wie sonst in der Liste und werden nach dem Lauf nachgereicht (`heldPeeks`).
    var peekGate: ((Notice) -> Bool)?
    var heldPeeks: [Notice] = []

    func post(_ notice: Notice, peek: Bool = true, count: Bool? = nil) {
        // Eine (auch nachgereichte) Losgehen-Karte nur, solange ihr Termin noch aussteht und sie zu ihm gehört.
        if notice.card == "leave", !Leave.cardValid(leave, eventID: notice.event?.id, now: Date()) { return }
        if notice.kind == .system {
            notices.insert(notice, at: 0)
            if notices.count > 30 { notices.removeLast(notices.count - 30) }
            if mode != .expanded, count ?? peek { unread += 1 }
        }
        if peek, let gate = peekGate, !gate(notice) { heldPeeks.append(notice); return }
        // Freigaben und kurze Bestätigungen kommen immer durch; alles andere schweigt, solange der Bildschirm geteilt wird.
        // Nur Lotses eigene kleine Meldungen (Laden, Kopfhörer) kommen immer durch – eine Mail-Karte nicht.
        // „Termin beginnt gleich" kommt auch beim Bildschirmteilen durch – dann ohne Titel.
        let meetingNow = notice.kind == .calendar && notice.sound
        let urgent = meetingNow || (notice.small && notice.kind == .info) || (notice.sessionID != nil && asks.contains { $0.sessionID == notice.sessionID })
        if notice.kind == .calendar { log("Termin-Erinnerung\(silent && !urgent ? " · stumm (Bildschirm wird geteilt)" : mode == .expanded ? " · Insel offen, folgt beim Zuklappen" : "")") }
        if notice.sound, UserDefaults.standard.object(forKey: "calendarSound") as? Bool ?? true, !inCall { Self.playMeetingSound() }
        if silent, !urgent {
            if notice.kind != .system, mode != .expanded { unread += 1 }
            return
        }
        // Ist die Insel offen, aber auf einem anderen Reiter: für eine Freigabe zum Überblick wechseln.
        if urgent, !notice.small, mode == .expanded, tab != .home { withAnimation(Motion.content) { tab = .home } }
        // Eine offene Freigabe im Kurz-Hinweis wird von anderen Hinweisen nicht verdrängt.
        if mode == .peek, peekAsk != nil, !urgent { return }
        // Wer gerade einen Code scannt, verliert ihn nicht an eine Mail oder „Lädt“. Termine, Karten und Freigaben gehen vor,
        // danach kommt die Zahlung von selbst wieder (`PaymentWatcher`).
        if mode == .peek, peekNotice?.card == Self.payCard, notice.card != Self.payCard, notice.kind != .calendar, !notice.bigCard,
           !asks.contains(where: { $0.sessionID == notice.sessionID }) { return }
        // Ist die Insel gerade offen, geht eine Termin-Erinnerung nicht verloren: Sie erscheint, sobald die Insel zuklappt.
        if peek, mode == .expanded, notice.kind == .calendar || notice.bigCard { waitingPeek = (notice, Date()); return }
        guard peek, mode == .compact || mode == .peek else { return }
        peekWork?.cancel()
        var shown = notice
        if discreet, !urgent {
            // Im Call: zeigen, dass etwas da ist – aber nicht, was drinsteht.
            switch notice.kind {
            case .system: shown.title = L("Neue Mitteilung", "New notification")
            case .calendar: shown.title = L("Termin", "Event")
            case .claude: shown.appName = notice.agent.name
            case .info: break
            }
            // Wann ein Termin beginnt, verrät nichts – nur der Titel bleibt verborgen.
            if notice.kind != .calendar { shown.body = "" }
        }
        if mode == .peek {
            // Ein neuer Hinweis ersetzt den alten nicht an Ort und Stelle: Die Insel zieht sich kurz zusammen
            // und wächst dann zum nächsten wieder auf.
            withAnimation(Motion.size(Self.spring)) { mode = .compact }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in self?.present(shown) }
        } else {
            present(shown)
        }
    }

    private func present(_ shown: Notice) {
        guard mode == .compact || mode == .peek else { return }
        peekHeld = false
        peekWork?.cancel()
        withAnimation(Motion.size(Self.spring)) {
            peekNotice = shown
            mode = .peek
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .peek else { return }
            // Eine offene Freigabe bleibt stehen, bis sie beantwortet ist.
            if self.peekAsk != nil { return }
            withAnimation(Motion.size(Self.spring)) { self.mode = .compact }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (shown.hold ?? (shown.card == "mail" ? 5 : shown.card != nil ? 3.6 : shown.brief ? 2.2 : 6)), execute: work)
    }

    /// Der Ton der Termin-Erinnerung: ein Echolot-Ping (Resources/Termin.wav). Fehlt die Datei, ein Systemton.
    private static let meetingSound: NSSound? = Bundle.main.url(forResource: "Termin", withExtension: "wav")
        .flatMap { NSSound(contentsOf: $0, byReference: true) } ?? NSSound(named: "Tink")
    static func playMeetingSound() {
        meetingSound?.stop()
        meetingSound?.play()
    }

    /// Termin-Erinnerung, die auf das Zuklappen der Insel wartet.
    private var waitingPeek: (notice: Notice, since: Date)?

    /// Die Freigabe, die zum gerade gezeigten Hinweis gehört.
    var peekAsk: PermissionAsk? {
        guard let sid = peekNotice?.sessionID else { return nil }
        return asks.first { $0.sessionID == sid }
    }

    private var peekHeld = false

    /// Solange die Maus auf einem Hinweis liegt, bleibt er stehen; danach verschwindet er nach kurzer Zeit.
    func holdPeek(_ on: Bool) {
        // Beim Scannen liegt die Maus woanders: Die Zahlungskarte schließen nur ihre Knöpfe.
        guard mode == .peek, on != peekHeld, peekNotice?.card != Self.payCard else { return }
        peekHeld = on
        peekWork?.cancel()
        guard !on else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .peek, self.peekAsk == nil else { return }
            withAnimation(Motion.size(Self.spring)) { self.mode = .compact }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func askSettled(_ before: [PermissionAsk]) {
        guard mode == .peek, let sid = peekNotice?.sessionID,
              before.contains(where: { $0.sessionID == sid }), !asks.contains(where: { $0.sessionID == sid }) else { return }
        // Liegt die Maus gerade darauf, schließt `holdPeek(false)` beim Wegbewegen.
        guard !peekHeld else { return }
        dismissPeek()
    }

    func dismissPeek() {
        peekHeld = false
        peekWork?.cancel()
        guard mode == .peek else { return }
        withAnimation(Motion.size(Self.spring)) { mode = .compact }
    }

    /// Alles, was nur für einmal Aufklappen gilt. Wird an genau einer Stelle aufgerufen: wenn die Insel zuklappt,
    /// egal auf welchem Weg (Maus geht, Esc, Dialog, „An Claude“, Datei auf Session). Wer einen neuen solchen Zustand
    /// einführt, setzt ihn hier zurück – sonst bleibt die Insel beim nächsten Mal zu groß oder hält sich selbst offen.
    private func resetTransient() {
        if showWeek { showWeek = false }
        if showForecast { showForecast = false }
        if !cloudOpen.isEmpty { cloudOpen = [] }
        if hintForced { hintForced = false }
        // Per Kürzel offen gehalten: Wird sie anders geschlossen, darf sie nicht über `pinned` gleich wieder aufgehen.
        // Ausnahme: Die Insel ist nur gerade nicht zu sehen (Vollbild-Space) – dann bleibt sie festgehalten und geht beim Zurückkommen wieder auf.
        if pinnedOpen, islandVisible { pinnedOpen = false; releaseKeyboard?() }
        if dropTarget != nil { dropTarget = nil }
        if messageOpen != nil { messageOpen = nil; releaseKeyboard?() }      // der angefangene Text bleibt (`messageDrafts`)
    }

    // MARK: Was die Knöpfe auslösen (dieselben Funktionen nutzt der Testtreiber)

    func selectTab(_ t: Tab) { withAnimation(Motion.content) { tab = t } }

    /// Klick auf die Datums-Kachel: Woche auf oder zu; Woche und Vorhersage schließen einander aus.
    /// Fehlt der Kalender, öffnet und schließt sie stattdessen den Hinweis dazu – eine leere Woche hilft niemandem.
    func toggleWeek() {
        if !showWeek, calendarGap != nil {
            withAnimation(Motion.content) { hintForced.toggle(); showForecast = false }
            return
        }
        withAnimation(Motion.content) { showWeek.toggle(); if showWeek { showForecast = false } }
    }
    /// ✕ in der Wochenansicht.
    func closeWeek() { withAnimation(Motion.content) { showWeek = false } }
    func setWeekRole(_ r: CalRole) { withAnimation(Motion.content) { weekRole = r } }
    /// Klick auf die Wetter-Kachel.
    func toggleForecast() {
        withAnimation(Motion.content) { showForecast.toggle(); if showForecast { showWeek = false } }
    }
    /// Esc schließt zuerst das Nachrichtenfeld. Sonst: solange die Insel per Kürzel offen gehalten wird.
    func pressEscape() { if messageOpen != nil { closeMessage() } else if pinnedOpen { togglePinned() } }
    /// Dateien für eine neue Claude-Session vormerken (Ablage → „An Claude“, ✦ an einer Datei).
    func prepareForClaude(_ urls: [URL]) { withAnimation(Motion.content) { claudeFiles = urls } }
    func cancelForClaude() { withAnimation(Motion.content) { claudeFiles = [] } }

    /// Klick auf eine Option: Die Antwort geht an den wartenden Hook, Claude macht damit weiter.
    func pickOption(_ ask: PermissionAsk, _ option: String) {
        guard let now = asks.first(where: { $0.id == ask.id }), now.live, now.questions.first?.options.contains(option) == true else { return }
        answer?(now, "answer:" + option)
    }
    /// „Später“ an einer Frage: Die Insel klappt zu, Ring und „Frage“ bleiben in der kleinen Insel.
    func askLater(_ ask: PermissionAsk) {
        guard let i = asks.firstIndex(where: { $0.id == ask.id }) else { return }
        if asks[i].live, !asks[i].later { answer?(asks[i], "later") }
        asks[i].later = true
        closeAsk()
    }
    static let passByKey = "pass:key"
    /// „In Claude beantworten“, per Klick oder Kürzel: Der Hook gibt die Frage frei, die Session kommt nach vorn.
    func askInApp(_ ask: PermissionAsk, shortcut: Bool = false) {
        answer?(ask, shortcut ? Self.passByKey : "pass")
        if let s = sessions.first(where: { $0.id == ask.sessionID }) { openSession?(s) }
    }
    private func closeAsk() {
        if mode == .peek { dismissPeek() } else if mode == .expanded {
            hoverWork?.cancel()
            withAnimation(Motion.size(Self.spring)) { mode = .compact }
        }
    }

    /// Wie lange die vom Dock geöffnete Woche auf die Maus wartet.
    var dockWeekTimeout: TimeInterval = 6
    /// Liegt die Maus gerade auf der Insel (für Testtreiber und Selbsttest).
    var isHovering: Bool { hovering }

    /// Woche vom Dock aus öffnen. Die Maus liegt dabei unten am Dock, nicht auf der Insel – kommt sie nicht
    /// hinauf, klappt die Insel nach ein paar Sekunden von selbst wieder zu.
    func openWeekFromDock() {
        withAnimation(Motion.size(Self.spring)) { tab = .home; showWeek = calendarGap == nil; hintForced = !showWeek; showForecast = false; mode = .expanded }
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.hovering, !self.pinned, self.mode == .expanded else { return }
            withAnimation(Motion.size(Self.spring)) { self.mode = .compact }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dockWeekTimeout, execute: work)
    }

    func setHover(_ inside: Bool) {
        guard inside != hovering else { return }
        hovering = inside
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode != .drop else { return }
            self.hoverChanging = true; self.hoverDriven = true
            defer { self.hoverChanging = false }
            withAnimation(Motion.size(Self.hoverMotion)) {
                if inside {
                    self.peekWork?.cancel()
                    if self.mode != .expanded {
                        self.tab = self.stowFiles.isEmpty ? .home : .stow
                        if self.hidden.contains("tab." + self.tab.rawValue) { self.tab = .home }
                    }
                    self.mode = .expanded
                    self.unread = 0
                } else {
                    self.mode = .compact
                }
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? hoverDelay : Self.closeDelay), execute: work)
    }

    func setDragging(_ dragging: Bool) {
        if filesDragging != dragging { filesDragging = dragging }
        if !dragging { dropFrames = [:] }
        if dragging, mode == .compact || mode == .peek {
            peekWork?.cancel()
            withAnimation(Motion.size(Self.spring)) { mode = .drop }
        } else if !dragging, mode == .drop {
            withAnimation(Motion.size(Self.spring)) { mode = stowFiles.isEmpty ? .compact : .expanded }
        }
    }

    /// Losgelassene Dateien wandern in die Ablage. Umgewandelt wird erst auf Wunsch.
    func acceptDrop(_ urls: [URL], open: Bool = true) {
        var list = shelf
        for u in urls where !list.contains(where: { $0.url == u }) { list.insert(ShelfItem(url: u, added: Date()), at: 0) }
        guard open else {
            // Am Dock abgelegt: nur parken, die Insel bleibt zu.
            withAnimation(Motion.content) { shelf = Array(list.prefix(24)) }
            // Nur wenn die Dateien wirklich in der Ablage stehen.
            if urls.contains(where: { u in shelf.contains { $0.url == u } }) {
                land(urls.count == 1 ? L("Datei abgelegt", "File parked") : L("\(urls.count) Dateien abgelegt", "\(urls.count) files parked"), L("in der Ablage", "on the shelf"), at: .shelf)
            }
            return
        }
        withAnimation(Motion.size(Self.spring)) {
            shelf = Array(list.prefix(24))
            stowFiles = []; stowResult = []; stowMessage = ""
            tab = .stow
            mode = .expanded
        }
    }

    /// Beendet das Umwandeln und zeigt wieder die Ablage.
    func closeStow() {
        withAnimation(Motion.content) { stowFiles = []; stowResult = []; stowMessage = "" }
    }

    func runStow(_ job: Stow.Job) {
        let files = stowFiles
        stowBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let out = Stow.run(job, files: files)
            DispatchQueue.main.async {
                guard let self else { return }
                withAnimation(Motion.content) {
                    self.stowBusy = false
                    self.stowResult = out
                    self.stowMessage = out.isEmpty
                        ? L("Das hat nicht geklappt.", "That didn’t work.")
                        : (out.count == 1 ? L("Gespeichert: \(out[0].lastPathComponent)", "Saved: \(out[0].lastPathComponent)") : L("\(out.count) Dateien gespeichert", "\(out.count) files saved"))
                }
            }
        }
    }

    func open(_ notice: Notice) {
        if let sid = notice.sessionID, let s = sessions.first(where: { $0.id == sid }) { openSession?(s) }
        else if let url = notice.url, Guard.canOpen(url) { log("Öffne \(url.scheme ?? "")://\(url.host ?? "")"); NSWorkspace.shared.open(url) }
        // Eine Termin-Erinnerung ohne Beitritts-Link wird nur weggeklickt – die Kalender-App bleibt zu.
        else if notice.kind == .calendar {}
        else if let id = notice.appID { log("Öffne App \(id) (Mitteilung ohne Ziel)"); Apps.activate(id) }
        notices.removeAll { $0.id == notice.id }
    }

    var nextEvent: CalEvent? { events.first { $0.end > now && !$0.spansDays } }

    // MARK: Fokus-Timer

    var focusRunning: Bool { focusEnd != nil }

    func focusRemaining(at date: Date = Date()) -> TimeInterval {
        if let end = focusEnd { return max(0, end.timeIntervalSince(date)) }
        return focusPaused ?? TimeInterval(focusMinutes * 60)
    }

    func focusToggle() {
        focusWork?.cancel()
        if let end = focusEnd {
            focusPaused = max(0, end.timeIntervalSinceNow)
            focusEnd = nil
            return
        }
        let secs = focusPaused ?? TimeInterval(focusMinutes * 60)
        focusPaused = nil
        focusEnd = Date().addingTimeInterval(secs)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.focusEnd = nil
            NSSound(named: "Glass")?.play()
            self.post(Notice(kind: .info, appID: nil, appName: L("Fokus", "Focus"), title: L("Fokuszeit vorbei", "Focus time is up"),
                             body: L("\(self.focusMinutes) Minuten geschafft. Zeit für eine Pause.", "\(self.focusMinutes) minutes done. Time for a break.")))
        }
        focusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: work)
    }

    func focusReset() {
        focusWork?.cancel()
        focusEnd = nil
        focusPaused = nil
    }

    func focusAdjust(_ delta: Int) {
        guard !focusRunning, focusPaused == nil else { return }
        focusMinutes = min(120, max(5, focusMinutes + delta))
    }

    // MARK: Speichern

    private struct Saved: Codable {
        var note = ""
        var focusMinutes = 25
    }

    private static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Lotse/arbeitsplatz.json")

    private func load() {
        guard let data = try? Data(contentsOf: Self.file),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        note = s.note; focusMinutes = s.focusMinutes
    }

    private func save() {
        guard loaded else { return }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Saved(note: note, focusMinutes: focusMinutes)) {
            try? data.write(to: Self.file, options: .atomic)
        }
    }
}

enum Apps {
    static let claude = "com.anthropic.claudefordesktop"
    static let spotify = "com.spotify.client"
    private static var icons: [String: NSImage] = [:]
    private static var names: [String: String] = [:]

    static func url(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    static func icon(_ id: String?) -> NSImage {
        guard let id else { return NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)! }
        if let i = icons[id] { return i }
        let img = url(id).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)!
        icons[id] = img
        return img
    }

    static func name(_ id: String) -> String {
        if let n = names[id] { return n }
        var n = "System"       // Systemdienste ohne eigene App (z. B. Spielmodus)
        if let u = url(id) {
            n = FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
        }
        names[id] = n
        return n
    }

    static func activate(_ id: String) {
        guard let u = url(id) else { return }
        NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
    }
}

enum Fmt {
    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = format; return f
    }
    static let time = make("HH:mm")
    static let day = make(L("EEEE, d. MMMM", "EEEE, d MMMM"))
    static let shortDay = make(L("EE d.", "EE d"))

    static func until(_ date: Date, now: Date) -> String {
        if date <= now { return L("läuft", "now") }
        let mins = Int(ceil(date.timeIntervalSince(now) / 60))
        if mins < 60 { return L("in \(mins) Min", "in \(mins) min") }
        if Calendar.current.isDate(date, inSameDayAs: now) { return time.string(from: date) }
        return L("morgen ", "tomorrow ") + time.string(from: date)
    }

    static func ago(_ date: Date, now: Date) -> String {
        let mins = Int(now.timeIntervalSince(date) / 60)
        if mins < 1 { return L("jetzt", "now") }
        if mins < 60 { return L("vor \(mins) Min", "\(mins) min ago") }
        return L("vor \(mins / 60) Std", "\(mins / 60) hr ago")
    }

    /// Verstrichene Zeit: „4:07", ab einer Stunde „1:04:07".
    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
