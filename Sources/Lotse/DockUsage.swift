import AppKit
import SwiftUI
import Combine

// MARK: - Claude-Nutzung neben dem Dock

/// Texte für das Nutzungs-Widget. Reine Rechnung, damit sie sich prüfen lässt.
enum UsageText {
    /// Kurzer Name des Fensters: „5 Std“, „Woche“, „Fable“ (Wochenlimit nur eines Modells).
    static func short(_ label: String) -> String {
        if label == "5 Stunden" { return L("5 Std", "5 hr") }
        if label.hasPrefix("Woche (nur "), label.hasSuffix(")") { return String(label.dropFirst(11).dropLast()) }
        return label == "Woche" ? L("Woche", "Week") : label
    }

    /// Wann das Fenster wieder frei ist: heute mit Uhrzeit, morgen mit „morgen“, sonst mit Wochentag.
    static func reset(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Lang.locale
        f.timeZone = calendar.timeZone
        f.dateFormat = "H:mm"
        let time = f.string(from: d)
        if d <= now { return L("gleich frei", "resets soon") }
        if calendar.isDate(d, inSameDayAs: now) { return L("frei \(time)", "resets \(time)") }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(d, inSameDayAs: t) { return L("frei morgen \(time)", "resets \(weekday(d, f)) \(time)") }
        return L("frei \(weekday(d, f)) \(time)", "resets \(weekday(d, f)) \(time)")
    }

    /// „Mi“, englisch „Wed“. Englisch steht der Wochentag auch für morgen: „resets tomorrow 20:00“ wäre breiter als die Pille.
    private static func weekday(_ d: Date, _ f: DateFormatter) -> String {
        f.dateFormat = "EE"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    /// Was übrig ist, als ganze Prozent, nie unter 0.
    static func left(_ percent: Double) -> Int { max(0, 100 - Int(percent.rounded())) }

    /// Die drei Plätze des Widgets, immer in dieser Reihenfolge: 5 Stunden, Woche, Woche eines Modells (Fable).
    /// Fehlt ein Wert (noch nicht geladen, Fenster gerade abgelaufen), bleibt der Platz als leerer Ring stehen (`missing`).
    static func slots(_ limits: [UsageLimit]) -> [(limit: UsageLimit, missing: Bool)] {
        let model = limits.first { $0.label.hasPrefix("Woche (nur ") }
        return [("5 Stunden", limits.first { $0.label == "5 Stunden" }),
                ("Woche", limits.first { $0.label == "Woche" }),
                (model?.label ?? "Woche (nur Fable)", model)].map { label, found in
            (found ?? UsageLimit(label: label, percent: 0, resets: nil), found == nil)
        }
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14, minute: 0))!   // Sonntag
        func check(_ got: String, _ want: String) { if got != want { out.append("Nutzung am Dock: erwartet „\(want)“, bekommen „\(got)“") } }
        check(reset(now.addingTimeInterval(4 * 3600 + 40 * 60), now: now, calendar: cal), L("frei 18:40", "resets 18:40"))
        check(reset(now.addingTimeInterval(19 * 3600), now: now, calendar: cal), L("frei morgen 9:00", "resets Mon 9:00"))
        check(reset(now.addingTimeInterval(3 * 86400), now: now, calendar: cal), L("frei Mi 14:00", "resets Wed 14:00"))
        check(reset(now.addingTimeInterval(-5), now: now, calendar: cal), L("gleich frei", "resets soon"))
        check(short("5 Stunden"), L("5 Std", "5 hr"))
        check(short("Woche (nur Fable)"), "Fable")
        check("\(left(23.4))", "77")
        check("\(left(104))", "0")
        let all = [UsageLimit(label: "Woche (nur Fable)", percent: 1, resets: nil), UsageLimit(label: "Woche", percent: 5, resets: nil),
                   UsageLimit(label: "5 Stunden", percent: 8, resets: nil)]
        check(slots(all).map(\.limit.label).joined(separator: ","), "5 Stunden,Woche,Woche (nur Fable)")
        check(slots(all).map { $0.missing ? "-" : "+" }.joined(), "+++")
        // 5-Stunden-Fenster gerade abgelaufen: der Platz bleibt, leer.
        check(slots([all[0], all[1]]).map { $0.missing ? "-" : "+" }.joined(), "-++")
        check(slots([]).map(\.limit.label).joined(separator: ","), "5 Stunden,Woche,Woche (nur Fable)")
        return out
    }
}

/// Was bei dieser Pillenhöhe hineinpasst: Rundum bleiben mindestens `edge` frei, am 70 pt hohen Dock alles in voller Größe.
/// Wird das Dock kleiner, fällt erst „frei …“ weg, dann (schmal) der Name, dann schrumpft der Ring. Schrift nie unter 10 pt.
/// `DockCheck` misst das im Selbsttest im gezeichneten Bild nach.
struct UsageFit: Equatable {
    static let edge: CGFloat = 6
    /// Abstand zweier Spalten: 24, bei knappem Platz bis 12. Schmal mindestens 6. `text`: vom Ring zu seinen Zeilen.
    static let gap: CGFloat = 24, tightGap: CGFloat = 12, narrowGap: CGFloat = 6, text: CGFloat = 8
    /// Schrifthöhe von „5 Std“ bis zur Unterlänge von „frei morgen“ (gemessen).
    static let threeLines: CGFloat = 38
    /// Schmal, Name unter dem Ring: 3 Abstand + 3 Zeilenluft + 7,5 Versalhöhe samt Rundung.
    static let name: CGFloat = 13.5
    /// Luft unter der Grundlinie des Namens (Geist: 0,295 × 10): zählt für die Mitte nicht mit.
    static let nameDescent: CGFloat = 3

    var ring: CGFloat
    /// Breit: Name, „noch … %“ und – wenn hoch genug – „frei …“.
    var reset = true
    /// Schmal: Name unter dem Ring.
    var named = true

    init(height: CGFloat, narrow: Bool) {
        let room = height - 2 * Self.edge
        if narrow {
            let under = min(30, (room - Self.name).rounded(.down))
            named = under >= 26
            ring = named ? under : min(30, room)
        } else {
            reset = room >= Self.threeLines
            ring = min(36, room)
        }
        ring = max(ring, 24)
    }

    /// Ohne Anmeldung zwei Zeilen; darunter bleibt nur die, die sagt, was zu tun ist.
    static let loginHeight: CGFloat = 42

    var line: CGFloat { ring >= 30 ? 4 : ring >= 27 ? 3 : 2.5 }
    /// Schein über dem Ring: höchstens bis zum Rand der Pille, dort endet das Fenster.
    func air(height: CGFloat, narrow: Bool) -> CGFloat { max(0, (height - ring - (narrow && named ? Self.name : 0)) / 2) }
    /// Seitlicher Rand: breit wie über und unter dem Inhalt, höchstens 16.
    /// Mindestens 9, sonst kommt die letzte Zeile unten rechts der runden Ecke näher als 6 pt.
    func inset(height: CGFloat, narrow: Bool) -> CGFloat {
        narrow ? 12 : max(9, min(16, DockSpot.inset(height: height, content: reset ? Self.threeLines : ring)))
    }
}

/// Was die Pille zeigt, als fertige Texte. Daraus folgt ihre Breite: Ansicht, Fenster, Selbsttest und `--dock-probe` rechnen alle hiermit.
struct UsagePlan: Equatable {
    struct Slot: Equatable {
        var label: String, percent: Double, missing: Bool
        var left: String, reset: String?
        var name: String { UsageText.short(label) }
        var title: String { UsageLimit.title(label) }
    }
    var slots: [Slot]
    /// Ohne Anmeldung kein Ring, sondern der Hinweis.
    var login = false

    // Je Text eine eigene Zeile, siehe `L`.
    static let loginTitle = L("Claude-Nutzung", "Claude usage")
    static let loginText = L("Claude Code neu anmelden", "Sign in to Claude Code again")
    static let loginShort = L("Claude neu anmelden", "Sign in to Claude")      // kurz für die schmale Fassung
    /// Symbol vor dem Hinweis: fester Platz und Abstand zum Text.
    static let loginIcon: CGFloat = 23, loginGap: CGFloat = 14
    /// Die längsten Texte. Passen sie mit der kleinsten Lücke neben das Dock, bleibt die Pille breit, egal was gerade darin steht:
    /// So wechselt sie nicht mit jedem Text zwischen breit und schmal.
    static let widest = UsagePlan(slots: ["5 Stunden", "Woche", "Woche (nur Fable)"].map {
        Slot(label: $0, percent: 0, missing: false, left: L("noch 100 %", "100% left"), reset: L("frei morgen 20:00", "resets Wed 20:00")) })

    init(slots: [Slot], login: Bool = false) { self.slots = slots; self.login = login }

    init(_ m: IslandModel) {
        // Ohne Anmeldung der Hinweis. Sonst immer drei Plätze; was fehlt, steht als leerer Ring da.
        login = m.limits.isEmpty && !m.usageHint.isEmpty
        slots = UsageText.slots(m.limits).map { l, missing in
            Slot(label: l.label, percent: l.percent, missing: missing, left: missing ? L("noch – %", "–% left") : L("noch \(UsageText.left(l.percent)) %", "\(UsageText.left(l.percent))% left"),
                 // Fehlt der Wert: so breit wie die spätere Zeile „frei 19:09“ / „frei Fr 21:33“, die Ringe bleiben fast stehen.
                 reset: missing ? (l.label == "5 Stunden" ? L("frei –:––", "resets –:––") : L("frei –– –:––", "resets –– –:––")) : l.resets.map { UsageText.reset($0, now: m.now) })
        }
    }

    /// Breite jeder Spalte: Ring, Abstand, längste Zeile, auf halbe Punkte gerundet (ein Pixel auf Retina).
    func columns(height: CGFloat) -> [CGFloat] {
        let fit = UsageFit(height: height, narrow: false)
        return slots.map { s in
            let text = max(Theme.textWidth(s.name, TypeScale.small, 500), Theme.textWidth(s.left, TypeScale.small, mono: true),
                           fit.reset ? s.reset.map { Theme.textWidth($0, TypeScale.caption) } ?? 0 : 0)
            return fit.ring + UsageFit.text + (text * 2).rounded() / 2
        }
    }

    /// Breite der Pille bei `room` freiem Platz; `columns` nur unterwegs zwischen zwei Texten. Zu wenig Platz: `DockSpot.narrowWidth`.
    func width(height: CGFloat, room: CGFloat, columns: [CGFloat]? = nil) -> CGFloat {
        if login {
            let title = height >= UsageFit.loginHeight ? Theme.textWidth(Self.loginTitle, TypeScale.body, 500) : 0
            let w = 2 * Self.loginInset(height) + Self.loginIcon + Self.loginGap + max(title, Theme.textWidth(Self.loginText, TypeScale.small)).rounded(.up)
            return w <= room ? w : DockSpot.narrowWidth
        }
        let edges = 2 * UsageFit(height: height, narrow: false).inset(height: height, narrow: false)
        guard Self.widest.columns(height: height).reduce(edges, +) + 2 * UsageFit.tightGap <= room else { return DockSpot.narrowWidth }
        let content = (columns ?? self.columns(height: height)).reduce(edges, +)
        return min(room.rounded(.down), (content + 2 * UsageFit.gap).rounded(.up))
    }

    /// Seitlich so viel Rand wie über und unter den zwei Zeilen (26).
    static func loginInset(_ height: CGFloat) -> CGFloat { DockSpot.inset(height: height, content: 26) - 2 }
}

/// Der Weg von einem Text zum nächsten: Die Spalten gleiten, ein längerer Text erscheint erst, wenn seine Spalte Platz hat,
/// ein kürzerer sofort. So wird unterwegs nichts abgeschnitten.
struct UsageGlide {
    struct Step: Equatable {
        var plan: UsagePlan
        var columns: [CGFloat]
        /// Nur beim Wechsel zwischen Ringen und Anmelde-Hinweis: Breite der Pille unterwegs.
        var width: CGFloat?
    }
    var from: Step, to: Step
    /// Breite der Pille vorher und nachher.
    var widths: (from: CGFloat, to: CGFloat)

    /// `k` 0…1, schon auf der Kurve.
    func at(_ k: CGFloat) -> Step {
        guard k < 1 else { return to }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * k }
        guard from.plan.login == to.plan.login, from.columns.count == to.columns.count else {
            var s = widths.to > widths.from ? from : to
            s.width = mix(widths.from, widths.to)
            return s
        }
        var s = to
        for i in s.columns.indices {
            s.columns[i] = mix(from.columns[i], to.columns[i])
            if to.columns[i] > from.columns[i] { s.plan.slots[i].left = from.plan.slots[i].left; s.plan.slots[i].reset = from.plan.slots[i].reset }
        }
        return s
    }
}

/// Stand des Fensters. Die Ansicht liest Texte und Spalten von hier und nicht aus dem Modell, sonst stünde ein neuer Text schon da,
/// bevor das Fenster seine Breite kennt.
final class UsageFlow: ObservableObject {
    @Published var step: UsageGlide.Step
    @Published var hint = ""
    init(_ step: UsageGlide.Step) { self.step = step }
}

/// Das Widget: drei Ringe wie ein iOS-Widget, je mit verbraucht, übrig und wann es wieder frei ist.
struct DockUsageView: View {
    @ObservedObject var flow: UsageFlow

    init(flow: UsageFlow) { self.flow = flow }
    /// Stehendes Bild eines Modells (Probebilder, Selbsttest).
    init(model: IslandModel) {
        let f = UsageFlow(.init(plan: UsagePlan(model), columns: []))
        f.hint = model.usageHint
        flow = f
    }

    var body: some View {
        GeometryReader { g in content(width: g.size.width, height: g.size.height) }
    }

    private func content(width: CGFloat, height: CGFloat) -> some View {
        let plan = flow.step.plan, login = plan.login
        let narrow = width <= DockSpot.narrowWidth
        let fit = UsageFit(height: height, narrow: narrow), inset = fit.inset(height: height, narrow: narrow)
        let columns = flow.step.columns.count == plan.slots.count ? flow.step.columns : plan.columns(height: height)
        // Die Lücke ist das, was die Breite hergibt, höchstens 24. Der eine Punkt fängt das Runden der Breite ab.
        let free = (width - columns.reduce(2 * inset, +)) / 2
        let gap = free > UsageFit.gap - 1 ? UsageFit.gap : max(UsageFit.tightGap, free)
        return HStack(spacing: !login ? 0 : narrow ? 6 : UsagePlan.loginGap) {
            if login {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DockInk.second).frame(width: narrow ? nil : UsagePlan.loginIcon)
                VStack(alignment: .leading, spacing: 4) {
                    if height >= UsageFit.loginHeight { Text(UsagePlan.loginTitle).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(DockInk.primary) }
                    Text(narrow ? UsagePlan.loginShort : UsagePlan.loginText)
                        .font(Theme.font(TypeScale.small)).foregroundStyle(DockInk.second)
                }
                .lineLimit(1).fixedSize()      // kein Spacer dahinter: Er nähme den Abstand der Reihe noch einmal
            } else {
                ForEach(Array(plan.slots.enumerated()), id: \.offset) { i, s in
                    // Schmal: erste Spalte am linken, letzte am rechten Rand. Breit: feste Lücke, die Pille ist so breit wie ihr Inhalt.
                    if i > 0 { if narrow { Spacer(minLength: UsageFit.narrowGap) } else { Color.clear.frame(width: gap, height: 1) } }
                    column(s, fit: fit, narrow: narrow, height: height).frame(width: narrow ? nil : columns[i], alignment: .leading)
                }
            }
        }
        // Breit: seitlich so viel Rand wie über und unter dem Inhalt. Schmal reicht der Platz dafür nicht: dort 12 rundum seitlich.
        .padding(.horizontal, login && !narrow ? UsagePlan.loginInset(height) : inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(DockGlass())
        .help(flow.hint.isEmpty ? L("Claude-Nutzung: verbraucht und übrig", "Claude usage: used and left") : flow.hint)
    }

    private func column(_ s: UsagePlan.Slot, fit: UsageFit, narrow: Bool, height: CGFloat) -> some View {
        let size = fit.ring, full = size >= 30
        let ring = ZStack {
                UsageRing(size: size, percent: s.missing ? nil : s.percent, reach: min(UsageRing.reach, fit.air(height: height, narrow: narrow)), line: fit.line)
                Text(s.missing ? "–" : "\(Int(s.percent.rounded()))").font(Theme.font(full ? TypeScale.small : TypeScale.caption, .semibold)).monospacedDigit()
                    .tracking(full ? 0 : -0.5)            // „100“ bleibt auch im kleinen Ring frei vom Strich
                    .foregroundStyle(DockInk.primary)     // immer neutral: Gewarnt wird nur mit Ring und Schein
                    .fixedSize()
            }
        .frame(width: size, height: size)
        return Group {
            if narrow {
                // Schmal: drei Ringe nebeneinander, darunter nur der kurze Name.
                VStack(spacing: 3) {
                    ring
                    if fit.named {
                        Text(s.name).font(Theme.font(TypeScale.caption, .medium)).foregroundStyle(DockInk.primary).fixedSize()
                            .padding(.bottom, -UsageFit.nameDescent)
                    }
                }
            } else {
                HStack(spacing: UsageFit.text) { ring; details(s, reset: fit.reset) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.missing ? L("\(s.title): kein Wert", "\(s.title): no value")
            : L("\(s.title): \(Int(s.percent.rounded())) Prozent verbraucht, noch \(UsageText.left(s.percent)) Prozent",
                "\(s.title): \(Int(s.percent.rounded())) percent used, \(UsageText.left(s.percent)) percent left"))
    }

    private func details(_ s: UsagePlan.Slot, reset: Bool) -> some View {
        VStack(alignment: .leading, spacing: reset ? 0 : -0.5) {
            Text(s.name).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(DockInk.primary).fixedSize()
            Text(s.left).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(DockInk.second)
            if reset, let r = s.reset {
                // Alt und Neu liegen beim Wechsel übereinander, die Zeile behält ihre Höhe.
                ZStack(alignment: .leading) {
                    Text(r).font(Theme.font(TypeScale.caption)).foregroundStyle(DockInk.third).id(r).transition(Motion.swap)
                }
            }
        }
        .lineLimit(1)
        .padding(.bottom, reset ? 0.6 : 0)     // Luft unter der letzten Zeile ist kleiner als über der ersten: so steht die Schrift mittig
        .fixedSize()     // nie abschneiden – die Breite der Pille richtet sich danach (`UsagePlan.columns`)
    }
}

/// Ein Nutzungs-Ring in der Lichtsprache des Leuchtfeuers (`LightRing`): Am Ende des Bogens sitzt derselbe Lichtpunkt wie am
/// Plan-Ring. Wird es knapp (ab 80 %), leuchtet der Ring ruhig nach außen, innen bleibt es frei für die Zahl. Nichts läuft dauernd.
/// Punkt und Schein ragen über `size` hinaus, ohne Platz zu beanspruchen.
private struct UsageRing: View {
    var size: CGFloat
    /// nil = kein Wert: nur die leere Bahn.
    var percent: Double?
    /// Reichweite des Scheins hier, höchstens `Self.reach`; 0 = kein Platz, kein Schein.
    var reach = Self.reach
    var line: CGFloat = 4

    /// So weit reicht der Schein über den Ring hinaus: bleibt in der Pille (Rand schmal 12, breit 16).
    static let reach: CGFloat = 8
    /// Radien des Lichtpunkts: Kern schmaler als der Strich, damit rundum Farbe stehen bleibt.
    private var core: CGFloat { line * 0.425 }
    private var glow: CGFloat { line * 1.2 }

    var body: some View {
        let share = min(1, max(0.02, (percent ?? 0) / 100))
        let tint = UsageTone.color(percent ?? 0)
        // Schein und Punkt liegen als Hintergrund und Overlay an, damit sie die Größe des Rings nicht verändern.
        ZStack {
            // Ring innerhalb des Rahmens: Die sichtbare Kante liegt genau auf dem Rahmen, nicht 2 pt davor.
            Circle().inset(by: line / 2).stroke(DockInk.raised, lineWidth: line)
            if percent != nil {
                Circle().inset(by: line / 2).trim(from: 0, to: share)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
        .background { halo(tint).opacity(reach > 0 && UsageTone.tight(percent ?? 0) ? 1 : 0) }
        .overlay {
            // Gedreht statt versetzt: So wandert der Punkt mit dem Bogen auf der Bahn. Ist der Ring voll, gibt es kein Ende mehr.
            Canvas { g, sz in spark(g, CGPoint(x: sz.width / 2, y: sz.height / 2), core: core, glow: glow) }
                .frame(width: 2 * glow, height: 2 * glow)
                .offset(y: line / 2 - size / 2)
                .rotationEffect(.degrees(360 * share))
                .opacity(percent != nil && share < 1 ? 1 : 0)
        }
        .animation(Motion.content, value: percent)
    }

    /// Weicher Schein ab der Außenkante, läuft ohne Kante auf null aus; innen ausgespart.
    private func halo(_ tint: Color) -> some View {
        let r = size / 2, end = r + reach, steps = 8
        var stops: [Gradient.Stop] = [.init(color: tint.opacity(0), location: (r - 0.3) / end)]
        for i in 0...steps {
            let k = Double(i) / Double(steps)
            stops.append(.init(color: tint.opacity(0.6 * (1 - k) * (1 - k)), location: (r + reach * k) / end))
        }
        return Circle().fill(RadialGradient(gradient: Gradient(stops: stops), center: .center, startRadius: 0, endRadius: end))
            .frame(width: 2 * end, height: 2 * end)
    }
}

private final class UsagePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class UsageHost: NSHostingView<DockUsageView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Steht rechts neben dem Dock, wo früher die Musik stand. Die Musik kommt jetzt vom rechten Bildschirmrand.
final class DockUsageWindow {
    typealias Place = (dock: CGRect, screen: CGRect, drop: CGFloat)
    private let model: IslandModel
    /// Beispiel-Modell der Bühne, solange eins gezeigt wird: Ansicht und Breite kommen immer aus demselben.
    private var staged: IslandModel?
    private let place: () -> Place?
    private let panel: UsagePanel
    private let flow: UsageFlow
    private var timer: Timer?
    private var shadow: DockShadow!
    private var bag: [Any] = []
    private var lastReason = ""

    /// Weg zum neuen Text. Nur die Spalten laufen nach der Uhr, die Lage kommt in jedem Bild frisch vom Dock:
    /// So klebt die Pille auch dann, wenn sich Text und Dock zugleich ändern.
    private var glide: UsageGlide?
    private var since: CFTimeInterval = 0
    private var link: CADisplayLink?
    private let ticker = Ticker()
    private var height: CGFloat = 0

    private final class Ticker: NSObject {
        var run: () -> Void = {}
        @objc func tick() { run() }
    }

    /// `place`: anderer Platz zum Filmen und Messen (`--ring-film nutzung`).
    init(model: IslandModel, place: (() -> Place?)? = nil) {
        self.model = model
        self.place = place ?? { DockSpot.current() }
        flow = UsageFlow(.init(plan: UsagePlan(model), columns: []))
        panel = UsagePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = UsageHost(rootView: DockUsageView(flow: flow))
        shadow = DockShadow(owner: panel)
        ticker.run = { [weak self] in self?.update() }
        if place == nil {
            Stage.windows.append { [weak self] m in
                self?.staged = m
                self?.panel.ignoresMouseEvents = m != nil
                self?.update()
            }
        }
    }

    var filmWindow: NSWindow { panel }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            bag.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.update() }
            })
        }
        bag.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.update() })
        for p in [model.$dockUsageOn.map { _ in () }.eraseToAnyPublisher(), model.$limits.map { _ in () }.eraseToAnyPublisher(),
                  model.$usageHint.map { _ in () }.eraseToAnyPublisher(), model.$now.map { _ in () }.eraseToAnyPublisher()] {
            bag.append(p.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.update() }
        DockTracker.shared.follow(while: { [weak self] in self?.model.dockUsageOn ?? false }) { [weak self] in self?.update() }
        bag.append(model.$dockUsageOn.receive(on: RunLoop.main).sink { _ in DispatchQueue.main.async { DockTracker.shared.refresh() } })
        update()
    }

    func update() {
        let on = model.dockUsageOn
        let at = on ? place() : nil
        let step = advance(at)
        let spot = at.flatMap { a in
            DockSpot.frame(dock: a.dock, screen: a.screen, drop: a.drop, width: step.width.map { $0.rounded() }
                ?? step.plan.width(height: a.dock.height, room: DockSpot.roomRight(dock: a.dock, screen: a.screen), columns: step.columns))
        }
        if flow.step != step { flow.step = step }
        let hint = (staged ?? model).usageHint
        if flow.hint != hint { flow.hint = hint }
        let seen = DockPill.show(panel, at: spot)
        shadow.sync()
        // Mit automatisch ausgeblendetem Dock zählt der Platz, nicht der Augenblick – sonst schaltete jede Fahrt den Termin um.
        let shown = seen || (spot != nil && DockSpot.autohide)
        let state = !on ? "ausgeblendet (abgeschaltet)" : at == nil ? "ausgeblendet (\(DockSpot.missing))" : spot == nil ? "ausgeblendet (kein Platz rechts neben dem Dock)"
            : DockSpot.autohide ? "fährt mit dem Dock" : seen ? "sichtbar" : "ausgeblendet (Dock weggefahren, z. B. Vollbild)"
        if state != lastReason, !DockTracker.shared.moving { lastReason = state; log("Nutzung am Dock: \(state)") }
        if model.dockUsageShown != shown { model.dockUsageShown = shown }
    }

    /// Stand der Texte und Spalten für dieses Bild; beginnt einen neuen Weg, wenn sich eine Breite geändert hat. Ein Wechsel unterwegs
    /// geht vom aktuellen Stand weiter. Nicht zu sehen, andere Dock-Höhe oder „Bewegung reduzieren“: Die Breite springt.
    private func advance(_ at: Place?) -> UsageGlide.Step {
        let h = at?.dock.height ?? height, plan = UsagePlan(staged ?? model)
        let end = UsageGlide.Step(plan: plan, columns: plan.login ? [] : plan.columns(height: h))
        guard panel.isVisible, let at, h == height, !Motion.reduced else { height = h; stop(); return end }
        let now = CACurrentMediaTime()
        func stand() -> UsageGlide.Step? { glide?.at(UnitCurve.easeInOut.value(at: min(1, (now - since) / Motion.duration))) }
        if (glide?.to ?? flow.step) != end {
            let from = stand() ?? flow.step
            let room = DockSpot.roomRight(dock: at.dock, screen: at.screen), w = panel.frame.width, target = plan.width(height: h, room: room)
            let same = from.plan.login == plan.login && from.columns == end.columns
            guard !same, w > DockSpot.narrowWidth, target > DockSpot.narrowWidth else { stop(); return end }     // schmal ist fest
            // Unterwegs kam ein weiterer Wert: Zeit und Weg beginnen neu, die Spalten stehen dabei still.
            glide = UsageGlide(from: from, to: end, widths: (w, target))
            since = now
            if link == nil {
                link = panel.contentView?.displayLink(target: ticker, selector: #selector(Ticker.tick))
                link?.add(to: .main, forMode: .common)
            }
        }
        if glide != nil, now - since >= Motion.duration { stop(); return end }
        return stand() ?? end
    }

    private func stop() { glide = nil; link?.invalidate(); link = nil }
}
