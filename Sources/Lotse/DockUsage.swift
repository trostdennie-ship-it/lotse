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

    /// Die beiden Fenster, die das Widget zeigt: 5 Stunden und Woche; fehlt eines, das nächste vorhandene.
    static func pick(_ limits: [UsageLimit]) -> [UsageLimit] {
        let main = ["5 Stunden", "Woche"].compactMap { l in limits.first { $0.label == l } }
        return Array((main + limits.filter { !main.map(\.label).contains($0.label) }).prefix(2))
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
        check(pick(all).map(\.label).joined(separator: ","), "5 Stunden,Woche")
        check(pick([all[0]]).map(\.label).joined(separator: ","), "Woche (nur Fable)")
        return out
    }
}

/// Das Widget: zwei Ringe wie ein iOS-Widget, je mit verbraucht, übrig und wann es wieder frei ist.
struct DockUsageView: View {
    @ObservedObject var model: IslandModel
    var narrow = false

    var body: some View {
        GeometryReader { g in content(narrow: narrow || DockSpot.isNarrow(g.size.width), height: g.size.height) }
    }

    private func content(narrow: Bool, height: CGFloat) -> some View {
        let shown = UsageText.pick(model.limits)
        // Lädt noch: die Ringe als Platzhalter in Endgröße, damit beim Nachladen nichts springt.
        let loading = shown.isEmpty && model.usageHint.isEmpty
        return HStack(spacing: narrow ? 6 : 14) {
            if loading {
                ForEach(Array(UsageLimit.pending.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Spacer(minLength: narrow ? 6 : 14) }
                    column(l, narrow: narrow, pending: true)
                }
            } else if shown.isEmpty {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DockInk.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Claude-Nutzung").font(Theme.font(TypeScale.body, .medium)).foregroundStyle(DockInk.primary)
                    Text(model.usageHint.isEmpty ? "wird geladen …" : "Claude Code neu anmelden")
                        .font(Theme.font(TypeScale.small)).foregroundStyle(DockInk.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            } else {
                // Erste Spalte an den linken, letzte an den rechten Rand: So ist rechts so viel Luft wie links,
                // egal wie lang „frei …" gerade ist.
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Spacer(minLength: narrow ? 6 : 14) }
                    column(l, narrow: narrow)
                }
            }
        }
        // Breit: seitlich so viel Rand wie über und unter dem Inhalt (Ringe mit Textspalte 38 – gemessen –, ohne Ringe die zwei Zeilen 26 –
        // das Symbol davor hat selbst 2 pt Luft). Schmal reicht der Platz dafür nicht: dort 12 rundum seitlich.
        .padding(.horizontal, narrow ? 12 : shown.isEmpty && !loading ? DockSpot.inset(height: height, content: 26) - 2 : DockSpot.inset(height: height, content: 38))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(DockGlass())
        .help(model.usageHint.isEmpty ? "Claude-Nutzung: verbraucht und übrig" : model.usageHint)
    }

    private func column(_ l: UsageLimit, narrow: Bool, pending: Bool = false) -> some View {
        let high = !pending && UsageTone.tight(l.percent)
        let tint = UsageTone.color(l.percent)
        return HStack(spacing: narrow ? 5 : 8) {
            ZStack {
                // Ring innerhalb des Rahmens (inset 2): Die sichtbare Kante liegt genau auf dem Rahmen, nicht 2 pt davor.
                Circle().inset(by: 2).stroke(DockInk.raised, lineWidth: 4)
                if !pending {
                    Circle().inset(by: 2).trim(from: 0, to: min(1, max(0.02, l.percent / 100)))
                        .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(pending ? "–" : "\(Int(l.percent.rounded()))").font(Theme.font(TypeScale.small, .semibold)).monospacedDigit()
                    .foregroundStyle(high ? UsageTone.textColor(l.percent) : DockInk.primary)
            }
            .frame(width: narrow ? 30 : 36, height: narrow ? 30 : 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(UsageText.short(l.label)).font(Theme.font(narrow ? 11 : 12, .medium)).foregroundStyle(DockInk.primary).fixedSize()
                if !narrow {
                    Text(pending ? "noch – %" : "noch \(UsageText.left(l.percent)) %").font(Theme.font(TypeScale.small)).monospacedDigit()
                        .foregroundStyle(high ? UsageTone.textColor(l.percent) : DockInk.secondary)
                    if pending {
                        // So breit wie die spätere Zeile „frei 19:09“ / „frei Fr 21:33“: Die Ringe bleiben stehen.
                        Text(l.label == "5 Stunden" ? "frei –:––" : "frei –– –:––").font(Theme.font(TypeScale.caption)).foregroundStyle(DockInk.faint)
                    } else if let r = l.resets {
                        Text(UsageText.reset(r, now: model.now)).font(Theme.font(TypeScale.caption)).foregroundStyle(DockInk.faint)
                    }
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pending ? "\(l.label): wird geladen" : "\(l.label): \(Int(l.percent.rounded())) Prozent verbraucht, noch \(UsageText.left(l.percent)) Prozent")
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
        update()
    }

    func update() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let on = model.dockUsageOn
        let normal = DockMusicWindow.dockNormallyBottom
        let dock = on && normal ? DockReader.frame() : nil
        let index = normal ? DockSpot.pick(dock: dock, screens: screens.map { ($0.frame, $0.visibleFrame) }) : nil
        let spot = on ? index.flatMap { DockSpot.frame(dock: dock, screen: screens[$0].frame, visible: screens[$0].visibleFrame) } : nil
        let reason = !on ? "abgeschaltet" : !normal ? "Dock seitlich oder ausgeblendet"
            : index == nil ? "kein Dock zu sehen (Vollbild, gesperrt oder Bildschirm aus)" : spot == nil ? "kein Platz rechts neben dem Dock" : ""
        if let r = spot {
            if panel.frame != r { panel.setFrame(r, display: true) }
            if !panel.isVisible {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
            }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
        shadow.sync()
        let state = spot != nil ? "sichtbar" : "ausgeblendet (\(reason))"
        if state != lastReason { lastReason = state; log("Nutzung am Dock: \(state)") }
        if model.dockUsageShown != (spot != nil) { model.dockUsageShown = spot != nil }
    }
}
