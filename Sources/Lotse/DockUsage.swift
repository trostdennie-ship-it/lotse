import AppKit
import SwiftUI
import Combine

// MARK: - Claude-Nutzung neben dem Dock

/// Texte für das Nutzungs-Widget. Reine Rechnung, damit sie sich prüfen lässt.
enum UsageText {
    /// Kurzer Name des Fensters: „5 Std“, „Woche“, „Fable“ (Wochenlimit nur eines Modells).
    static func short(_ label: String) -> String {
        if label == "5 Stunden" { return "5 Std" }
        if label.hasPrefix("Woche (nur "), label.hasSuffix(")") { return String(label.dropFirst(11).dropLast()) }
        return label
    }

    /// Wann das Fenster wieder frei ist: heute mit Uhrzeit, morgen mit „morgen“, sonst mit Wochentag.
    static func reset(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = calendar.timeZone
        f.dateFormat = "H:mm"
        let time = f.string(from: d)
        if d <= now { return "gleich frei" }
        if calendar.isDate(d, inSameDayAs: now) { return "frei \(time)" }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(d, inSameDayAs: t) { return "frei morgen \(time)" }
        f.dateFormat = "EE"
        return "frei \(f.string(from: d).replacingOccurrences(of: ".", with: "")) \(time)"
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
        check(reset(now.addingTimeInterval(4 * 3600 + 40 * 60), now: now, calendar: cal), "frei 18:40")
        check(reset(now.addingTimeInterval(19 * 3600), now: now, calendar: cal), "frei morgen 9:00")
        check(reset(now.addingTimeInterval(3 * 86400), now: now, calendar: cal), "frei Mi 14:00")
        check(reset(now.addingTimeInterval(-5), now: now, calendar: cal), "gleich frei")
        check(short("5 Stunden"), "5 Std")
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

/// Das Widget: zwei Ringe wie ein iOS-Widget, je mit verbraucht, übrig und wann es wieder frei ist.
struct DockUsageView: View {
    @ObservedObject var model: IslandModel
    var narrow = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in content(narrow: narrow || DockSpot.isNarrow(g.size.width), height: g.size.height) }
    }

    private func content(narrow: Bool, height: CGFloat) -> some View {
        let slots = UsageText.slots(model.limits)
        // Ohne Anmeldung kein Ring, sondern der Hinweis. Sonst immer drei Plätze; was fehlt, steht als leerer Ring da.
        let login = model.limits.isEmpty && !model.usageHint.isEmpty
        return HStack(spacing: narrow ? 6 : 14) {
            if login {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DockInk.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Claude-Nutzung").font(Theme.font(TypeScale.body, .medium)).foregroundStyle(DockInk.primary)
                    Text("Claude Code neu anmelden")
                        .font(Theme.font(TypeScale.small)).foregroundStyle(DockInk.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            } else {
                // Erste Spalte an den linken, letzte an den rechten Rand: So ist rechts so viel Luft wie links,
                // egal wie lang „frei …" gerade ist.
                ForEach(Array(slots.enumerated()), id: \.offset) { i, s in
                    if i > 0 { Spacer(minLength: narrow ? 6 : 12) }
                    column(s.limit, narrow: narrow, height: height, pending: s.missing)
                }
            }
        }
        // Breit: seitlich so viel Rand wie über und unter dem Inhalt (Ringe mit Textspalte 38 – gemessen –, ohne Ringe die zwei Zeilen 26 –
        // das Symbol davor hat selbst 2 pt Luft). Schmal reicht der Platz dafür nicht: dort 12 rundum seitlich.
        .padding(.horizontal, narrow ? 12 : login ? DockSpot.inset(height: height, content: 26) - 2 : DockSpot.inset(height: height, content: 38))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(DockGlass())
        .help(model.usageHint.isEmpty ? "Claude-Nutzung: verbraucht und übrig" : model.usageHint)
    }

    private func column(_ l: UsageLimit, narrow: Bool, height: CGFloat, pending: Bool = false) -> some View {
        let high = !pending && UsageTone.tight(l.percent)
        let size: CGFloat = narrow ? 30 : 36
        // Luft über dem Ring: Das Fenster endet an der Pille, ein weiterer Schein wäre dort hart abgeschnitten (kleines Dock).
        // Schmal steht der Name darunter: Ring und Name zusammen 46.
        let air = (height - (narrow ? 46 : size)) / 2
        let ring = ZStack {
                UsageRing(size: size, percent: pending ? nil : l.percent, reach: min(UsageRing.reach, max(0, air)))
                Text(pending ? "–" : "\(Int(l.percent.rounded()))").font(Theme.font(TypeScale.small, .semibold)).monospacedDigit()
                    .foregroundStyle(high ? UsageTone.dockTextColor(l.percent, scheme) : DockInk.primary)
            }
        .frame(width: size, height: size)
        return Group {
            if narrow {
                // Schmal: drei Ringe nebeneinander, darunter nur der kurze Name.
                VStack(spacing: 3) {
                    ring
                    Text(UsageText.short(l.label)).font(Theme.font(TypeScale.caption, .medium)).foregroundStyle(DockInk.primary).fixedSize()
                }
            } else {
                HStack(spacing: 8) { ring; details(l, pending: pending, high: high) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pending ? "\(l.label): kein Wert" : "\(l.label): \(Int(l.percent.rounded())) Prozent verbraucht, noch \(UsageText.left(l.percent)) Prozent")
    }

    private func details(_ l: UsageLimit, pending: Bool, high: Bool) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(UsageText.short(l.label)).font(Theme.font(12, .medium)).foregroundStyle(DockInk.primary).fixedSize()
                Group {
                    Text(pending ? "noch – %" : "noch \(UsageText.left(l.percent)) %").font(Theme.font(TypeScale.small)).monospacedDigit()
                        .foregroundStyle(high ? UsageTone.dockTextColor(l.percent, scheme) : DockInk.secondary)
                    if pending {
                        // So breit wie die spätere Zeile „frei 19:09“ / „frei Fr 21:33“: Die Ringe bleiben stehen.
                        Text(l.label == "5 Stunden" ? "frei –:––" : "frei –– –:––").font(Theme.font(TypeScale.caption)).foregroundStyle(DockInk.faint)
                    } else if let r = l.resets {
                        Text(UsageText.reset(r, now: model.now)).font(Theme.font(TypeScale.caption)).foregroundStyle(DockInk.faint)
                    }
                }
            }
            .lineLimit(1)
            .fixedSize()     // nie abschneiden – die Breite des Widgets ist danach bemessen (`DockSpot.usageWidth`)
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

    static let line: CGFloat = 4
    /// So weit reicht der Schein über den Ring hinaus: bleibt in der Pille (Rand schmal 12, breit 16).
    static let reach: CGFloat = 8
    /// Radien des Lichtpunkts: Kern schmaler als der Strich, damit rundum Farbe stehen bleibt.
    static let core = 1.7, glow = 4.8

    var body: some View {
        let share = min(1, max(0.02, (percent ?? 0) / 100))
        let tint = UsageTone.color(percent ?? 0)
        // Schein und Punkt liegen als Hintergrund und Overlay an, damit sie die Größe des Rings nicht verändern.
        ZStack {
            // Ring innerhalb des Rahmens: Die sichtbare Kante liegt genau auf dem Rahmen, nicht 2 pt davor.
            Circle().inset(by: Self.line / 2).stroke(DockInk.raised, lineWidth: Self.line)
            if percent != nil {
                Circle().inset(by: Self.line / 2).trim(from: 0, to: share)
                    .stroke(tint, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
        .background { halo(tint).opacity(reach > 0 && UsageTone.tight(percent ?? 0) ? 1 : 0) }
        .overlay {
            // Gedreht statt versetzt: So wandert der Punkt mit dem Bogen auf der Bahn. Ist der Ring voll, gibt es kein Ende mehr.
            Canvas { g, sz in spark(g, CGPoint(x: sz.width / 2, y: sz.height / 2), core: Self.core, glow: Self.glow) }
                .frame(width: 2 * Self.glow, height: 2 * Self.glow)
                .offset(y: Self.line / 2 - size / 2)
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
    private let model: IslandModel
    private let panel: UsagePanel
    private var timer: Timer?
    private var shadow: DockShadow!
    private var bag: [Any] = []
    private var lastReason = ""

    init(model: IslandModel) {
        self.model = model
        panel = UsagePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = UsageHost(rootView: DockUsageView(model: model))
        shadow = DockShadow(owner: panel)
    }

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
                  model.$usageHint.map { _ in () }.eraseToAnyPublisher()] {
            bag.append(p.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.update() }
        DockTracker.shared.follow(while: { [weak self] in self?.model.dockUsageOn ?? false }) { [weak self] in self?.update() }
        bag.append(model.$dockUsageOn.receive(on: RunLoop.main).sink { _ in DispatchQueue.main.async { DockTracker.shared.refresh() } })
        update()
    }

    func update() {
        let on = model.dockUsageOn
        let at = on ? DockSpot.current() : nil
        let spot = at.flatMap { DockSpot.frame(dock: $0.dock, screen: $0.screen, drop: $0.drop, width: DockSpot.usageWidth) }
        let seen = DockPill.show(panel, at: spot)
        shadow.sync()
        // Mit automatisch ausgeblendetem Dock zählt der Platz, nicht der Augenblick – sonst schaltete jede Fahrt den Termin um.
        let shown = seen || (spot != nil && DockSpot.autohide)
        let state = !on ? "ausgeblendet (abgeschaltet)" : at == nil ? "ausgeblendet (\(DockSpot.missing))" : spot == nil ? "ausgeblendet (kein Platz rechts neben dem Dock)"
            : DockSpot.autohide ? "fährt mit dem Dock" : seen ? "sichtbar" : "ausgeblendet (Dock weggefahren, z. B. Vollbild)"
        if state != lastReason, !DockTracker.shared.moving { lastReason = state; log("Nutzung am Dock: \(state)") }
        if model.dockUsageShown != shown { model.dockUsageShown = shown }
    }
}
