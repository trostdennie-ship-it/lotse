import AppKit
import Combine
import SwiftUI

// MARK: - Nächster Termin neben dem Dock

/// Was das Termin-Widget links neben dem Dock zeigt. Reine Rechnung, damit sie sich prüfen lässt.
enum DockEvent {
    /// Der Termin, um den es geht: der nächste, der noch nicht vorbei ist, ohne ganztägige, höchstens 24 Stunden voraus.
    /// Einträge über ganze Tage (Abwesenheit) nur, wenn sonst kein Termin ansteht – echte Termine gehen vor.
    static func pick(_ events: [CalEvent], now: Date) -> CalEvent? {
        let near = events.filter { !$0.allDay && $0.end > now && $0.start.timeIntervalSince(now) < 24 * 3600 }
        return near.filter { !$0.spansDays }.min { $0.start < $1.start } ?? near.min { $0.start < $1.start }
    }

    private static let dayMonth: DateFormatter = {
        let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = L("d. MMM", "d MMM"); return f
    }()

    /// Letzter Tag eines Eintrags: Endet er um Mitternacht, ist es der Tag davor („bis einschließlich“).
    static func until(_ e: CalEvent) -> String {
        let cal = Calendar.current
        let midnight = cal.startOfDay(for: e.end) == e.end
        let last = midnight ? e.end.addingTimeInterval(-1) : e.end
        return L("bis \(dayMonth.string(from: last))", "until \(dayMonth.string(from: last))") + (midnight ? "" : ", \(Fmt.time.string(from: e.end))")
    }

    /// Ob das Widget stehen soll: ein Termin in den nächsten acht Stunden, oder rechts läuft Musik
    /// (dann steht links „Heute nichts mehr“, damit das Dock nicht schief wirkt).
    static func wanted(_ e: CalEvent?, now: Date, musicShown: Bool) -> Bool {
        if let e, e.start.timeIntervalSince(now) < 8 * 3600 { return true }
        return musicShown
    }

    /// Die Zeile unter dem Titel und ob sie drängt (weniger als eine Stunde oder läuft schon).
    static func line(_ e: CalEvent, now: Date) -> (text: String, urgent: Bool) {
        let start = Fmt.time.string(from: e.start), end = Fmt.time.string(from: e.end)
        if e.spansDays {
            // Über Tage: kein Countdown, nicht dringend; nur, ab wann und bis wann.
            if e.start <= now { return (until(e), false) }
            let cal = Calendar.current
            let from = cal.isDate(e.start, inSameDayAs: now) ? L("ab \(start)", "from \(start)")
                : cal.startOfDay(for: e.start) == e.start ? L("ab morgen", "from tomorrow") : L("ab morgen \(start)", "from tomorrow \(start)")
            return ("\(from) \(until(e))", false)
        }
        if e.start <= now { return (L("läuft · bis \(end)", "now · until \(end)"), true) }
        let mins = Int(ceil(e.start.timeIntervalSince(now) / 60))
        if mins < 60 { return (L("in \(mins) Min · \(start)", "in \(mins) min · \(start)"), true) }
        if !Calendar.current.isDate(e.start, inSameDayAs: now) { return (L("morgen · \(start) – \(end)", "tomorrow · \(start) – \(end)"), false) }
        return ("\(start) – \(end)", false)
    }

    /// Schmale Fassung: bei Einträgen über Tage nur das Ende, kurz vorher nur „in 13 Min“ (die Uhrzeit passt nicht mehr).
    static func narrowLine(_ e: CalEvent, _ text: String) -> String {
        if e.spansDays { return until(e) }
        if text.hasPrefix("in "), let r = text.range(of: " · ") { return String(text[..<r.lowerBound]) }
        return text
    }

    static func selfTest() -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Termin am Dock: \(what)") } }
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 13, minute: 35))!
        func ev(_ id: String, _ from: Double, _ len: Double = 60, allDay: Bool = false) -> CalEvent {
            CalEvent(id: id, title: id, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval((from + len) * 60),
                     color: .blue, joinURL: nil, allDay: allDay)
        }
        check(pick([ev("ganztags", -600, 1440, allDay: true), ev("vorbei", -120), ev("später", 200), ev("gleich", 25)], now: now)?.id == "gleich",
              "nimmt nicht den nächsten Termin")
        check(pick([ev("übermorgen", 30 * 60)], now: now) == nil, "Termin in mehr als 24 Stunden")
        check(line(ev("x", 25), now: now) == (L("in 25 Min · 14:00", "in 25 min · 14:00"), true), "Zeile kurz vorher: \(line(ev("x", 25), now: now))")
        check(line(ev("x", -10, 40), now: now) == (L("läuft · bis 14:05", "now · until 14:05"), true), "Zeile läuft: \(line(ev("x", -10, 40), now: now))")
        check(line(ev("x", 145), now: now) == ("16:00 – 17:00", false), "Zeile später: \(line(ev("x", 145), now: now))")
        check(line(ev("x", 20 * 60), now: now).text.hasPrefix(L("morgen", "tomorrow")), "Zeile morgen")
        // Abwesenheit über Tage: echte Termine gehen vor, die Zeile nennt den letzten Tag einschließlich.
        let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let ooo = CalEvent(id: "OOO", title: "OOO", start: midnight, end: cal.date(byAdding: .day, value: 9, to: midnight)!, color: .blue, joinURL: nil)
        check(ooo.spansDays, "Abwesenheit wird nicht erkannt")
        check(pick([ooo, ev("später", 200)], now: now)?.id == "später", "Abwesenheit verdrängt einen echten Termin")
        check(pick([ooo], now: now)?.id == "OOO", "Abwesenheit allein wird nicht gezeigt")
        check(line(ooo, now: now) == (L("ab morgen bis 5. Dez.", "from tomorrow until 5 Dec"), false), "Zeile Abwesenheit: \(line(ooo, now: now))")
        check(line(ooo, now: midnight.addingTimeInterval(3600)) == (L("bis 5. Dez.", "until 5 Dec"), false), "Zeile Abwesenheit läuft: \(line(ooo, now: midnight.addingTimeInterval(3600)))")
        check(!Leave.isCandidate(ooo, now: now), "Abwesenheit als Losgehen-Termin")
        check(wanted(ev("x", 145), now: now, musicShown: false), "Termin heute soll stehen")
        check(!wanted(ev("x", 10 * 60), now: now, musicShown: false), "Termin in zehn Stunden ohne Musik soll nicht stehen")
        check(wanted(nil, now: now, musicShown: true), "mit Musik soll links etwas stehen")
        check(!wanted(nil, now: now, musicShown: false), "ohne Termin und Musik soll nichts stehen")
        return bad
    }
}

struct DockEventView: View {
    @ObservedObject var model: IslandModel
    @State private var hovered: String?

    private var event: CalEvent? { DockEvent.pick(model.events, now: model.now) }

    /// Schmale Fassung (MacBook-Bildschirm): Titel gekürzt, Knopf rechts nur als Symbol.
    var narrow = false

    var body: some View {
        GeometryReader { g in content(narrow: narrow || DockSpot.isNarrow(g.size.width), height: g.size.height) }
    }

    private func content(narrow: Bool, height: CGFloat) -> some View {
        HStack(spacing: narrow ? 6 : 10) {
            Button { openWeek() } label: {
                HStack(spacing: narrow ? 7 : 10) {
                    dayBlock
                    if let e = event {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(e.color).frame(width: 3, height: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            e.marked(discreet: model.discreet).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(DockInk.primary)
                            let l = DockEvent.line(e, now: model.now)
                            // Schmal reicht bei Einträgen über Tage das Ende („bis 3. Jan.“).
                            Text(narrow ? DockEvent.narrowLine(e, l.text) : l.text).font(Theme.font(TypeScale.small)).monospacedDigit()
                                // Gleich so weit: kräftiger statt farbig, die Akzentfarbe ist auf dem Glas nicht lesbar (3,7 : 1, vor Hellem 1,6 : 1).
                                .fontWeight(l.urgent ? .semibold : .regular).foregroundStyle(l.urgent ? DockInk.primary : DockInk.second)
                        }
                        .lineLimit(1)
                    } else {
                        Text(model.calendarDenied ? L("Kein Kalenderzugriff", "No calendar access") : L("Heute nichts mehr", "Nothing more today"))
                            .font(Theme.font(TypeScale.small)).foregroundStyle(DockInk.second)
                    }
                }
                .opacity(hovered == "body" ? 1 : 0.92)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press).help(L("Termine der Woche zeigen", "Show this week’s events"))
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? "body" : (hovered == "body" ? nil : hovered) } }
            Spacer(minLength: narrow ? 0 : 4)
            if let e = event { action(e, narrow: narrow) }
        }
        // Breit: links so viel Rand wie über und unter dem Farbstrich (34 pt), rechts wie über und unter dem Knopf (28 pt).
        // Schmal reicht der Platz dafür nicht: dort 12 auf beiden Seiten.
        .padding(.leading, narrow ? 12 : DockSpot.inset(height: height, content: 34))
        .padding(.trailing, narrow ? 12 : DockSpot.inset(height: height, content: 28))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(DockGlass())
    }

    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = "EE"; return f
    }()

    private var dayBlock: some View {
        VStack(spacing: -3) {
            Text(Self.weekday.string(from: model.now).uppercased().replacingOccurrences(of: ".", with: ""))
                .font(Theme.font(TypeScale.caption, .medium)).foregroundStyle(DockInk.second)
            Text("\(Calendar.current.component(.day, from: model.now))")
                .font(Theme.font(TypeScale.display, .light)).monospacedDigit().foregroundStyle(DockInk.primary)
        }
        // Unter der Grundlinie bleibt in Geist 0,295 der Schriftgröße frei, über den Versalien ebenso: unter der Zahl (20) also doppelt so viel
        // wie über dem Wochentag (10). Der Unterschied kommt unten weg, sonst steht der Block 1,5 pt zu hoch.
        .padding(.bottom, -0.295 * (TypeScale.display - TypeScale.caption))
        .fixedSize()      // so breit wie die Ziffern: Der Rand links misst bis zur Schrift, nicht bis zu einem leeren Kasten
    }

    /// Rechts ein Knopf, wenn es etwas zu tun gibt: losgehen (Route) oder beitreten (Link). Sonst nichts.
    @ViewBuilder private func action(_ e: CalEvent, narrow: Bool) -> some View {
        let soon = e.start.timeIntervalSince(model.now)
        if let c = model.leave, c.event.id == e.id, soon > -60 {
            let late = c.plan.leaveAt <= model.now
            chip(c.plan.mode.symbol, narrow ? "" : late ? L("Los!", "Go!") : L("Los ", "Go ") + Fmt.time.string(from: c.plan.leaveAt), key: "leave", strong: late,
                 help: L("Route in Google Maps öffnen", "Open route in Google Maps")) {
                if let u = Leave.mapsURL(address: c.place.address, mode: c.plan.mode) { NSWorkspace.shared.open(u) }
            }
        } else if let url = e.joinURL, soon < 15 * 60, e.end > model.now {
            chip("video.fill", narrow ? "" : L("Beitreten", "Join"), key: "join", strong: soon < 5 * 60, help: L("Dem Termin beitreten", "Join the meeting")) { NSWorkspace.shared.open(url) }
        }
    }

    private func chip(_ symbol: String, _ title: String, key: String, strong: Bool, help: String, _ run: @escaping () -> Void) -> some View {
        let on = hovered == key || strong
        return Button(action: run) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                if !title.isEmpty { Text(title).font(Theme.font(TypeScale.small, .medium)).monospacedDigit() }
            }
            .foregroundStyle(on ? Theme.onIce : DockInk.primary)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, title.isEmpty ? 0 : 10).frame(minWidth: 28).frame(height: 28)
            .background(Capsule().fill(on ? Color.white.opacity(0.92) : DockInk.raised))
            .scaleEffect(hovered == key ? 1.05 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.press).help(help).accessibilityLabel(title.isEmpty ? help : title)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? key : (hovered == key ? nil : hovered) } }
    }

    private func openWeek() {
        model.openWeekFromDock()
    }
}

private final class EventPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class EventHost: NSHostingView<DockEventView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class DockEventWindow {
    /// Der Platz des Widgets am Dock, auch unter dem Bildschirmrand – die Ablage setzt sich links daneben.
    static var current: CGRect?

    private let model: IslandModel
    private let panel: EventPanel
    private var timer: Timer?
    private var shadow: DockShadow!
    private var bag: [Any] = []
    private var lastState = ""

    init(model: IslandModel) {
        self.model = model
        panel = EventPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = EventHost(rootView: DockEventView(model: model))
        shadow = DockShadow(owner: panel)
        Stage.windows.append { [weak panel] m in
            (panel?.contentView as? EventHost)?.rootView = DockEventView(model: m ?? model)
            panel?.ignoresMouseEvents = m != nil
        }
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
        for p in [model.$dockEventOn.map { _ in () }.eraseToAnyPublisher(), model.$dockUsageShown.map { _ in () }.eraseToAnyPublisher(),
                  model.$dockShelfCovers.map { _ in () }.eraseToAnyPublisher(), model.$events.map { _ in () }.eraseToAnyPublisher()] {
            bag.append(p.receive(on: RunLoop.main).sink { [weak self] in DispatchQueue.main.async { self?.update() } })
        }
        DockTracker.shared.follow(while: { [weak self] in self?.model.dockEventOn ?? false }) { [weak self] in self?.update() }
        bag.append(model.$dockEventOn.receive(on: RunLoop.main).sink { _ in DispatchQueue.main.async { DockTracker.shared.refresh() } })
        update()
    }

    func update() {
        if model.dockEventOn, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        } else if !model.dockEventOn { timer?.invalidate(); timer = nil }

        let now = Date()
        let wanted = model.dockEventOn && DockEvent.wanted(DockEvent.pick(model.events, now: now), now: now, musicShown: model.dockUsageShown)
        let at = wanted ? DockSpot.current() : nil
        let spot = at.flatMap { DockSpot.leftFit(dock: $0.dock, screen: $0.screen, drop: $0.drop) }
        Self.current = spot
        let seen = DockPill.show(panel, at: model.dockShelfCovers ? nil : spot)
        shadow.sync()
        // Steht der Termin dauerhaft unten, gehört er nicht mehr in die Laufschrift – auch wenn die Ablage ihn kurz verdeckt.
        // Fährt das Dock automatisch weg, bleibt er oben, sonst wäre er meistens nirgends zu sehen.
        let hint = !DockSpot.autohide && (seen || (model.dockShelfCovers && spot != nil))
        if model.dockEventHint != hint { model.dockEventHint = hint }
        // Warum nichts steht, genau benennen – „kein Platz“ allein hilft bei der Fehlersuche nicht.
        let state = !model.dockEventOn ? "ausgeblendet (abgeschaltet)" : !wanted ? "ausgeblendet (nichts anstehend)"
            : at == nil ? "ausgeblendet (\(DockSpot.missing))" : spot == nil ? "ausgeblendet (kein Platz links neben dem Dock)"
            : model.dockShelfCovers ? "ausgeblendet (Ablage liegt davor)" : DockSpot.autohide ? "fährt mit dem Dock"
            : seen ? "sichtbar" : "ausgeblendet (Dock weggefahren, z. B. Vollbild)"
        if state != lastState, !DockTracker.shared.moving { lastState = state; log("Termin am Dock: \(state)") }
    }

    deinit {
        timer?.invalidate()
        bag.forEach { if !($0 is AnyCancellable) { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) } }
    }
}
