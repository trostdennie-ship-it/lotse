import SwiftUI
import AppKit

/// Lotses Leuchtfeuer: eine Lichtscheibe, davor eine dunkle Scheibe. Allein deren Lage erzählt, was Claude gerade tut:
/// ruht = leicht versetzter Ring · arbeitet = Ring, ein heller Punkt läuft um · braucht dich = der Ring wird golden
/// und atmet · fertig = ein Funke am Ring, genau einmal. Mit Plan schließt sich der Ring Schritt für Schritt,
/// ein Schimmer läuft über das erledigte Stück. Jeder Wechsel ist dieselbe Form in Bewegung (`Motion.morph`), nie ein Bildtausch,
/// und kehrt jederzeit vom aktuellen Stand um. Mit „Bewegung reduzieren“ blendet Standbild auf Standbild (`Motion.fade`).
/// Der Ring bleibt immer ein Ring, auch mitten im Wechsel. Bewusst keine Mondsichel: Die steht am Mac schon für „Nicht stören“.
struct Mascot: View {
    enum State: Equatable { case working, waiting, idle, done(since: Date) }
    struct Plan: Equatable {
        var done, total: Int
        /// Anteil erledigter Schritte (0…1).
        var share: Double { min(1, max(0, Double(done) / Double(max(total, 1)))) }
    }
    var size: CGFloat = 44
    var state: State = .idle
    /// nil = kein Plan.
    var plan: Plan? = nil
    /// Für den Aufbau einer Karte: Anteil des schon gezeichneten Rings.
    var printing: Double = 1
    var building = false
    /// VoiceOver liest den Zustand vor. Aus, wo der Text daneben dasselbe sagt.
    var spoken = false
    /// Der Date-Wert, dessen Schlussmoment schon gelaufen ist.
    @SwiftUI.State private var settled: Date?
    /// Der letzte Schlussmoment und wann er abgebrochen wurde: So klingt er beim Wechsel aus, statt zu verschwinden.
    @SwiftUI.State private var lastDone: Date?
    @SwiftUI.State private var leftDone: Date?
    /// Ein abgebrochener Schlussmoment braucht noch Bilder, bis er ausgeklungen ist.
    @SwiftUI.State private var coasting = false
    @ObservedObject private var sight = RingSight.shared
    @Environment(\.sea) private var sea
    @Environment(\.agent) private var agent

    /// Dauer des Schlussmoments bei „fertig“.
    static let doneDuration: TimeInterval = 1.9
    /// Etwas länger als das Ausklingen in `flash`.
    private static let coastDuration: TimeInterval = 0.5

    static func plan(_ s: ClaudeSession?) -> Plan? {
        guard let s, s.status == .working, s.planTotal > 0 else { return nil }
        return Plan(done: s.planDone, total: s.planTotal)
    }

    private var doneSince: Date? { if case .done(let since) = state { return since } else { return nil } }
    /// Nur der Schlussmoment braucht je Bild neue Werte. Alles, was dauerhaft läuft, bewegt der Fensterserver (`RingLayers`).
    private var flashing: Bool {
        if Theme.calm || Probe.time != nil || !sight.visible { return false }
        if coasting { return true }
        guard let since = doneSince else { return false }
        return settled != since && Date().timeIntervalSince(since) < Self.doneDuration
    }

    var body: some View {
        Group { if Theme.calm { still } else { live } }
            .frame(width: size, height: size)
            .onChange(of: state) { old, _ in
                if case .done(let since) = old { leftDone = Date(); coasting = settled != since && !Theme.calm } else { coasting = false }
            }
            .task(id: state) {
                var left = Self.coastDuration
                if let since = doneSince {
                    lastDone = since; leftDone = nil
                    left = Self.doneDuration - Date().timeIntervalSince(since)
                }
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
                guard !Task.isCancelled else { return }
                if let since = doneSince { settled = since }
                coasting = false
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(label + (sea == 0 ? "" : sea == 1 ? L(", über 80 Prozent des 5-Stunden-Limits verbraucht", ", more than 80 percent of the 5-hour limit used") : L(", über 95 Prozent des 5-Stunden-Limits verbraucht", ", more than 95 percent of the 5-hour limit used")))
            .accessibilityHidden(!spoken)
    }

    private var live: some View {
        TimelineView(.animation(paused: !flashing)) { ctx in
            let f = flash(ctx.date)
            ring(time: Probe.time ?? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000), flash: f.at, strength: f.strength)
        }
        .animation(Motion.morph, value: state)
        .animation(Motion.morph, value: plan)
        .animation(Motion.morph, value: sea)
        .animation(Motion.build, value: printing)
    }

    /// „Bewegung reduzieren“: je Zustand ein Standbild, das alte blendet ins neue. „Fertig“ zeigt den Funken so lange, wie er sonst dauert.
    private var still: some View {
        let sparks = doneSince.map { settled != $0 && (Probe.time ?? Date().timeIntervalSince($0)) < Self.doneDuration } ?? false
        let look = Look(state: state, plan: plan, sea: sea, sparks: sparks)
        return ZStack {
            ring(time: 0.8, flash: sparks ? 0.27 : 0, glint: 0).id(look).transition(.opacity)
        }
        .animation(Motion.fade, value: look)
    }

    private struct Look: Hashable {
        var kind: Int, done, total, sea: Int, sparks: Bool
        init(state: State, plan: Plan?, sea: Int, sparks: Bool) {
            switch state { case .working: kind = 1; case .waiting: kind = 2; default: kind = 0 }
            done = plan?.done ?? -1; total = plan?.total ?? -1
            self.sea = sea; self.sparks = sparks
        }
    }

    private func ring(time: Double, flash: Double, strength: Double = 1, glint: Double = 1) -> LightRing {
        LightRing(size: size, time: time, flash: flash, strength: strength, glint: glint,
                  work: state == .working ? 1 : 0, wait: state == .waiting ? 1 : 0, sea: Double(sea),
                  plan: plan?.share ?? 0, planned: plan == nil ? 0 : 1, printing: printing, building: building, running: sight.visible)
    }

    /// Fortschritt des Schlussmoments (0…1, 0 = keiner) und seine Stärke: Bricht ihn ein neuer Zustand ab, klingt er in 0,4 s aus.
    private func flash(_ now: Date) -> (at: Double, strength: Double) {
        guard let since = doneSince ?? lastDone, settled != since else { return (0, 1) }
        let k = (Probe.time ?? now.timeIntervalSince(since)) / Self.doneDuration
        let strength = doneSince != nil ? 1 : 1 - smooth(0, 0.4, now.timeIntervalSince(leftDone ?? now))
        return (k > 0 && k < 1 ? k : 0, strength)
    }

    private var label: String {
        switch state {
        case .working:
            guard let plan else { return L("\(agent.name) arbeitet", "\(agent.name) is working") }
            return L("\(agent.name) arbeitet, Schritt \(min(plan.done + 1, plan.total)) von \(plan.total)", "\(agent.name) is working, step \(min(plan.done + 1, plan.total)) of \(plan.total)")
        case .waiting: return agent.needsYou
        case .idle: return L("\(agent.name) ist bereit", "\(agent.name) is ready")
        case .done: return agent.finished
        }
    }
}

/// Ob das Insel-Fenster gerade zu sehen ist (nicht in Vollbild-Spaces, bei gesperrtem oder schlafendem Bildschirm).
/// Sonst stehen alle Leuchtfeuer: Was niemand sieht, wird nicht gezeichnet.
final class RingSight: ObservableObject {
    static let shared = RingSight()
    @Published private(set) var visible = true
    private var observer: NSObjectProtocol?

    func watch(_ window: NSWindow) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self, weak window] _ in
            guard let self, let window else { return }
            let now = window.occlusionState.contains(.visible)
            if now != self.visible { self.visible = now }
        }
    }
}

/// Der Aufbau im Hinweis: Der Ring zeichnet sich in einem Zug und gleich in seiner Farbe, dann geht er ohne Halt in seinen Zustand über.
struct StagedMascot: View {
    var size: CGFloat
    /// Der Zustand; bekommt den Zeitpunkt, zu dem der Aufbau fertig ist.
    var then: (Date) -> Mascot.State
    @State private var start = Date()
    @State private var drawn = false
    /// Für Probebilder: sofort fertig zeigen.
    static var instant = false

    var body: some View {
        let ready = Theme.calm || Self.instant
        Mascot(size: size, state: then(ready ? start : start.addingTimeInterval(Motion.drawDelay + Motion.draw)),
               printing: ready || drawn || LightRing.live ? 1 : 0, building: !ready && LightRing.live)
            .onAppear { drawn = true }
    }
}

// MARK: - Zeichnung

struct RGB {
    var r, g, b: Double
    static let cream = RGB(r: 1, g: 0.975, b: 0.93), gold = RGB(r: 0.95, g: 0.80, b: 0.60)
    static let yellow = RGB(r: 1, g: 0.80, b: 0.25), red = RGB(r: 1, g: 0.36, b: 0.28)
    static var accent: RGB {
        let c = NSColor(Theme.accent).usingColorSpace(.sRGB) ?? .white
        return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
    func mix(_ o: RGB, _ k: Double) -> RGB {
        let k = min(1, max(0, k))
        return RGB(r: r + (o.r - r) * k, g: g + (o.g - g) * k, b: b + (o.b - b) * k)
    }
    func cg(_ a: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: min(1, max(0, a))) }
    func color(_ a: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: min(1, max(0, a))) }
}

/// Graustufen für Verläufe und Masken. Mit festen Typen, weil ältere Swift-6-Compiler sie in `colors = […].map { CGColor(…) }` nicht herleiten.
func grays(_ alphas: [Double], white: Double = 0) -> [CGColor] { alphas.map { CGColor(gray: white, alpha: $0) } }
func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
func bump(_ x: Double, _ a: Double, _ b: Double, _ c: Double) -> Double { smooth(a, b, x) * (1 - smooth(b, c, x)) }

/// Der Lichtpunkt am Ende eines Bogens (Plan-Ring, Nutzungs-Ringe am Dock) und der Funke bei „fertig“:
/// cremefarbener Kern, weicher Hof. `core` und `glow` sind Radien.
func spark(_ g: GraphicsContext, _ p: CGPoint, core: Double, glow: Double, alpha: Double = 1) {
    let s = Gradient(stops: [.init(color: RGB.cream.color(alpha), location: 0), .init(color: RGB.cream.color(alpha), location: core / glow * 0.7),
                             .init(color: RGB.cream.color(alpha * 0.25), location: min(0.95, core / glow * 1.3)), .init(color: RGB.cream.color(0), location: 1)])
    g.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: 2 * glow, height: 2 * glow)),
           with: .radialGradient(s, center: p, startRadius: 0, endRadius: glow))
}

/// Maße und Farben des Rings aus seinen Reglern: eine Rechnung für den gemalten (`LightRing`) und den lebenden Ring (`RingLayers`).
struct RingLook {
    let u: Double, small: Bool
    let wait: Double, sea: Double, high: Double
    /// Beim Aufbau kommt alles Licht mit dem Ring (0…1).
    let here: Double
    /// Schlussmoment: rundum heller Ring.
    let d1: Double
    let warn: RGB, storm: Double, tone: RGB, shade: RGB, power: Double
    /// Radius des Lichts, Dicke des Rings, dunkle Scheibe (Radius und Versatz).
    let rd: Double, thick: Double, inner: Double, hole: CGPoint
    /// `busy`: Punkt, Schweif und Plan. `sweep`: Anteil des umlaufenden Schweifs, `planMix`: der des Plans, `bead`: Deckkraft des Punkts.
    let busy: Double, sweep: Double, planMix: Double, bead: Double
    /// Lichthof: Grundstärke und wie viel der volle Ring bei „braucht dich“ dazugibt.
    let haloLow: Double, haloSwing: Double

    /// Umlauf im Uhrzeigersinn, Bogenmaß je Sekunde (2,7 s je Runde).
    static let turnSpeed = 2.3
    /// Weiches Ende beim Aufbau, Anteil des Umfangs.
    static let tip = 0.08
    static let rim: [(Double, Double)] = [(0, 0.20), (0.125, 0.80), (0.25, 0.20), (0.5, 0.18), (0.625, 0.95), (0.75, 0.20), (1, 0.20)]
    /// Stützstellen rundum für den Schweif: Helligkeit 0…1, am hellsten bei 0.
    static let places: [NSNumber] = (0...60).map { NSNumber(value: Double($0) / 60) }
    static let turns: [Double] = (0...60).map { 0.5 + 0.5 * cos(Double($0) / 60 * 2 * .pi) }

    init(_ r: LightRing) {
        u = Double(r.size) / 2; small = r.size < LightRing.lensFrom
        wait = r.wait; sea = r.sea; high = min(1, max(0, r.sea - 1))
        here = smooth(0, 1, r.printing)
        d1 = smooth(0, 0.16, r.flash) * (1 - smooth(0.62, 1, r.flash)) * r.strength
        // „Braucht dich“ hat Vorrang: Die Korona tritt zurück, sonst überstrahlt sie den Atem.
        warn = RGB.yellow.mix(.red, r.sea - 1); storm = min(1, max(0, r.sea)) * (1 - 0.7 * r.wait) * here
        let gold = max(r.wait, smooth(0, 0.1, r.flash) * (1 - smooth(0.8, 1, r.flash)) * r.strength)
        tone = RGB.accent.mix(.gold, gold)
        power = (0.55 + 0.25 * r.work + 0.75 * r.wait + bump(r.flash, 0, 0.3, 1) * 0.9 * r.strength) * here

        rd = Self.radius(small, r.wait) * u
        busy = max(r.work, d1) * (1 - r.wait)
        let ringed = min(1, max(r.work, d1) + r.wait)                            // rundum gleich dick
        thick = Self.thickness(small, rd, u, r.wait)
        inner = mix(rd * LightRing.restInner, rd - thick, ringed)
        let away = mix(LightRing.restOffset, 0, ringed) * rd
        hole = CGPoint(x: 0.74 * away, y: -0.67 * away)
        shade = RGB.cream.mix(tone, mix(mix(0.42, 0.30, ringed), 0.55, r.wait)).mix(warn, storm * 0.10)
        sweep = r.work * (1 - r.wait) * (1 - d1)
        bead = sweep * here
        planMix = r.planned * busy
        haloLow = mix(0.34 * (1 - r.work * 0.4), 0.16, r.wait) * here
        haloSwing = 0.44 * r.wait * here
    }

    private static func radius(_ small: Bool, _ wait: Double) -> Double { mix(small ? 0.66 : 0.44, small ? 0.70 : 0.52, wait) }
    private static func thickness(_ small: Bool, _ rd: Double, _ u: Double, _ wait: Double) -> Double {
        mix(max((small ? 0.24 : 0.17) * rd, 0.8), max((small ? 0.21 : 0.125) * u, 0.8), wait)
    }
    /// Maße am Ziel: Atem und Korona laufen mit festen Wegen.
    private func settled(_ wait: Double) -> (rd: Double, thick: Double, room: Double) {
        let rd = Self.radius(small, wait) * u
        return (rd, Self.thickness(small, rd, u, wait), min(0.34, (small ? 0.93 : 0.73) - rd / u) * u)
    }
    var settledWait: (rd: Double, thick: Double, room: Double) { settled(1) }
    var settledRest: (rd: Double, thick: Double, room: Double) { settled(0) }

    func haloStops(_ halo: Double) -> [(color: RGB, alpha: Double, at: Double)] {
        let falloff = small ? 5.0 : 7.0, glow = tone.mix(warn, storm)            // sonst säumt das Blau des Lichthofs die Korona
        return [(tone, 0, rd * 0.5 / u), (tone, halo * 0.55, rd / u)] + (1...6).map { i in
            let x = rd / u + (1 - rd / u) * Double(i) / 6
            return (glow, halo * exp(-(x - rd / u) * falloff) * (1 - smooth(0.75, 1, x)), x)
        }
    }
}

/// Alle Zustände als stufenlose Regler: SwiftUI führt sie beim Wechsel weich an ihr Ziel.
struct LightRing: View, Animatable {
    var size: CGFloat
    var time: Double = 0
    var flash: Double = 0
    /// Stärke des Schlussmoments (klingt aus, wenn ihn ein neuer Zustand abbricht).
    var strength: Double = 1
    /// Schimmer auf dem Plan-Ring; 0 im Standbild, dann steht bei „braucht dich“ der volle Ring.
    var glint: Double = 1
    var work: Double = 0
    var wait: Double = 0
    var sea: Double = 0
    var plan: Double = 0
    var planned: Double = 0
    /// Aufbau: Anteil des schon gezeichneten Rings. Lichthof, Linse und Punkt kommen mit ihm.
    var printing: Double = 1
    /// Neu im Fenster baut sich der Ring auf. Das führen die Lagen selbst (`RingLayerView.addBuild`), `printing` ist dabei schon 1.
    var building = false
    /// Aus, wo niemand die Insel sieht.
    var running = true
    /// Im Fenster läuft der Ring als Lagen (`RingLayers`). Probebilder und „Bewegung reduzieren“ malen ihn, denn dort steht er.
    nonisolated(unsafe) static var live = false

    typealias Pair = AnimatablePair
    var animatableData: Pair<Pair<Pair<Double, Double>, Pair<Double, Double>>, Pair<Double, Double>> {
        get { .init(.init(.init(work, wait), .init(sea, plan)), .init(planned, printing)) }
        set {
            work = newValue.first.first.first; wait = newValue.first.first.second
            sea = newValue.first.second.first; plan = newValue.first.second.second
            planned = newValue.second.first; printing = newValue.second.second
        }
    }

    /// Ab dieser Größe sitzt das Licht in einer Glaslinse; darunter bleibt nur das Licht.
    static let lensFrom: CGFloat = 42
    /// Lage und Größe der dunklen Scheibe in Ruhe, in Anteilen des Rings (auch für die Menüleiste). Die schmalste Stelle bleibt bei 14 %,
    /// in der Menüleiste 1 pt: rundum ein Ring, keine Sichel.
    static let restOffset = 0.09, restInner = 0.77
    /// Abstand zweier Atemzüge bei „braucht dich“. Ein Zug dauert länger (ein 1,0 · halten 0,15 · aus 1,5 s): Der nächste beginnt,
    /// bevor der alte verlischt, so ist der Ring nie ganz dunkel.
    static let breathPeriod = 2.1, breathIn = 1.0, breathHold = 0.15, breathOut = 1.5

    var body: some View {
        Group {
            if Self.live && !Theme.calm { RingLayers(ring: self, running: running).allowsHitTesting(false) } else { Canvas { ctx, sz in draw(ctx, sz) } }
        }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func circle(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func draw(_ base: GraphicsContext, _ sz: CGSize) {
        let look = RingLook(self), u = look.u, c = CGPoint(x: sz.width / 2, y: sz.height / 2)
        let small = look.small, d1 = look.d1, warn = look.warn, storm = look.storm, tone = look.tone, power = look.power
        let rd = look.rd, busy = look.busy, thick = look.thick, inner = look.inner
        let hole = CGPoint(x: c.x + look.hole.x, y: c.y + look.hole.y)
        let turn = time * RingLook.turnSpeed

        if !small { Self.glass(base, c, u, tone, power) }

        // Lichthof: hört am Rand der Zeichenfläche auf, damit er nie abgeschnitten wirkt.
        let swing = look.haloSwing * (glint > 0 ? Self.breathLight(time) : 1)      // im Takt des Atems
        let halo = look.haloLow + swing
        if halo > 0.01 {
            let stops = look.haloStops(halo).map { Gradient.Stop(color: $0.color.color($0.alpha), location: $0.at) }
            base.fill(circle(c, u), with: .radialGradient(Gradient(stops: stops), center: c, startRadius: 0, endRadius: u))
        }
        if storm > 0.01 { corona(base, c, u, rd, warn, small, storm) }

        // Das Licht selbst, die dunkle Scheibe stanzt es aus.
        let steps = 60
        let shade = look.shade
        let stops: [Gradient.Stop] = (0...steps).map { i in
            let at = Double(i) / Double(steps)
            var l = mix(1, 0.46 + 0.70 * pow(0.5 + 0.5 * cos(at * 2 * .pi - turn), 2.5), work * (1 - wait) * (1 - d1))
            // Mit Plan leuchtet der Ring bis zum erledigten Schritt. Ein Schimmer läuft im selben Takt darüber, auf dem Rest nur schwach
            // (ohne erledigten Schritt etwas stärker): So lebt „arbeitet“ auch, wenn erst wenig geschafft ist.
            let done = min(1, plan * 60) * (1 - smooth(plan, plan + 1 / Double(steps), at))
            let shine = pow(0.5 + 0.5 * cos(at * 2 * .pi - turn), 5) * glint
            let rest = 0.20 + mix(0.32, 0.12, smooth(0, 0.2, plan)) * shine
            l = mix(l, mix(rest, 1 - 0.32 * glint + 0.32 * shine, done), planned * busy)
            return .init(color: shade.color(l * (1 - smooth(printing, printing + 0.02, at))), location: at)
        }
        // „Braucht dich“: Statt des stehenden Rings atmen zwei versetzte Züge. Im Standbild steht der volle Ring.
        let breathing = glint > 0 ? wait : 0
        var standing = base
        standing.opacity = 1 - breathing
        if breathing < 1 { standing.drawLayer { g in
            g.fill(circle(c, rd), with: .conicGradient(Gradient(stops: stops), center: c, angle: .degrees(-90)))
            g.blendMode = .destinationOut
            g.fill(circle(hole, inner), with: .color(.black))
        } }
        if breathing > 0.01 {
            let end = look.settledWait, fit = rd / end.rd      // wie die Lagen: Maße am Ziel, im Wechsel mitgeschrumpft
            for i in 0...1 {
                let b = Self.breathRing(i, time, rd: end.rd, thick: end.thick)
                if b.alpha > 0 { base.stroke(circle(c, b.r * fit), with: .color(shade.color(b.alpha * Self.breathShare(breathing))), lineWidth: b.width * fit) }
            }
        }

        // Der laufende Punkt; mit Plan steht er am Ende des erledigten Stücks. Beide blenden ineinander, keiner springt.
        let bead = look.bead
        for (a, on) in [(turn, 1 - planned), (plan * 2 * .pi, planned * (1 - smooth(0.985, 1, plan)))] where bead * on > 0.01 {
            let r = rd - thick / 2
            spark(base, CGPoint(x: c.x + sin(a) * r, y: c.y - cos(a) * r), core: max(thick * 0.75, 1), glow: max(thick * 1.9, 2.5), alpha: bead * on)
        }

        // Fertig: ein Funke wie beim Diamantring einer Finsternis, dazu läuft ein Lichtkreis aus.
        guard flash > 0 else { return }
        let f = bump(flash, 0.10, 0.27, 0.62) * strength
        if f > 0.01 {
            let p = CGPoint(x: c.x + 0.72 * rd * 0.96, y: c.y - 0.70 * rd * 0.96)
            spark(base, p, core: u * 0.07, glow: u * 0.26, alpha: f)
            for flat in [true, false] {
                let l = u * 0.42 * f, w = max(u * 0.022, 0.5)
                let box = CGRect(x: p.x - (flat ? l : w), y: p.y - (flat ? w : l), width: 2 * (flat ? l : w), height: 2 * (flat ? w : l))
                base.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(colors: [RGB.cream.color(f), RGB.cream.color(0)]), center: p, startRadius: 0, endRadius: l))
            }
        }
        let k = smooth(0.12, 0.95, flash), ripple = bump(flash, 0.12, 0.3, 0.95) * 0.35 * (1 - k) * strength
        if ripple > 0.01 { base.stroke(circle(c, mix(rd, u * 0.97, k)), with: .color(tone.color(ripple)), lineWidth: max(1, u * 0.05)) }
    }

    /// Glaslinse mit doppelter Kante, oben links und unten rechts am hellsten. `LensIcon` fasst damit auch Mail und Kopfhörer.
    static func glass(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ tone: RGB, _ power: Double) {
        let r = 0.74 * u
        func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        func rim(_ a: Double) -> GraphicsContext.Shading {
            return .conicGradient(Gradient(stops: RingLook.rim.map { .init(color: RGB.cream.color($0.1 * a), location: $0.0) }), center: c)
        }
        g.fill(ring(r), with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.03), location: 0), .init(color: .white.opacity(0.05), location: 0.7),
                                                                    .init(color: tone.color(0.10 + 0.08 * power), location: 1)]), center: c, startRadius: 0, endRadius: r))
        g.stroke(ring(r - 0.5), with: rim(0.85), lineWidth: max(0.75, u * 0.022))
        g.stroke(ring(r - u * 0.075), with: rim(0.22), lineWidth: max(0.5, u * 0.025))
    }

    /// Ein Atemzug nach seinem Alter in Sekunden. Ein: Am Innenrand entsteht ein feiner Ring und wächst nach außen. Aus: Der Innenrand
    /// zieht nach, der Ring wird am Außenrand dünn und verlischt. `inner` und `outer` sind Anteile der Ringdicke.
    static func breath(_ age: Double) -> (inner: Double, outer: Double, alpha: Double) {
        func ease(_ x: Double) -> Double { 0.5 - 0.5 * cos(.pi * min(1, max(0, x))) }
        guard age >= 0, age <= breathIn + breathHold + breathOut else { return (1, 1, 0) }
        let out = (age - breathIn - breathHold) / breathOut
        return (ease(out), ease(age / breathIn), smooth(0, 0.55, age / breathIn) * (1 - smooth(0.45, 1, out)))
    }
    /// Zug `i` (0 oder 1) zur Zeit `time`. Bei 0 steht Zug 0 genau als voller Ring: Dort übernimmt der Atem den stehenden Ring ohne Sprung.
    private static func breath(_ i: Int, _ time: Double) -> (inner: Double, outer: Double, alpha: Double) {
        let both = 2 * breathPeriod, age = (time + breathIn - Double(i) * breathPeriod).truncatingRemainder(dividingBy: both)
        return breath(age < 0 ? age + both : age)
    }
    /// Zug `i` als Strich: Radius seiner Mitte, Breite, Deckkraft. Dünner als 0,8 pt wird er nicht, nur blasser.
    static func breathRing(_ i: Int, _ time: Double, rd: Double, thick: Double) -> (r: Double, width: Double, alpha: Double) {
        let b = breath(i, time)
        return (rd - thick + thick * (b.inner + b.outer) / 2, max(thick * (b.outer - b.inner), 0.8), b.alpha)
    }
    /// Deckkraft des Atems, während der stehende Ring mit 1 − `wait` darunterliegt. Der Atem weicht später als der andere kommt:
    /// Zwei halbe Deckkräfte übereinander ergäben nur drei Viertel des Lichts.
    static func breathShare(_ wait: Double) -> Double { smooth(0, 0.4, wait) }
    /// Wie viel Licht gerade im Ring steht (0…1), für den Lichthof.
    static func breathLight(_ time: Double) -> Double {
        min(1, (0...1).reduce(0) { sum, i in let b = breath(i, time); return sum + (b.outer - b.inner) * b.alpha })
    }

    /// Umriss der Korona rundum (0…1). Alle Bewegungen gehen in 5π Sekunden auf, damit sich der Lauf ohne Sprung wiederholt.
    static func coronaHeights(time: Double, high: Double) -> [Double] {
        (0..<72).map { i in
            let a = Double(i) / 72 * 2 * .pi
            let calm = 0.92 + 0.08 * sin(3 * a + time * 0.8)
            // Ungleich hohe, ungleich breite Zungen: gleichmäßige läsen sich als Blume oder Zahnrad.
            let lick = pow(0.5 + 0.5 * sin(8 * a + 1.2 * sin(2 * a - time * 0.8) + 0.7 * sin(3 * a + time * 1.2) + time * 0.8), 1.8)
            let swell = 0.74 + 0.16 * sin(2 * a + time * 1.6) + 0.10 * sin(5 * a - time * 2.4)
            return mix(calm, 0.30 + 0.70 * lick * swell, high)
        }
    }

    /// Korona ab 80 % des Limits (`\.sea` 1): ein weiches, ruhiges Leuchten rundum; ab 95 % (2) Flammenzungen.
    /// Mehrere Lagen, jede niedriger als die vorige: Am Ring ist das Leuchten am dichtesten, nach außen verliert es sich ohne Kante.
    /// Nach innen ist es ausgestanzt, damit Ring, Punkt und Plan lesbar bleiben. In der Linse bleibt es innerhalb des Glases.
    private func corona(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ rd: Double, _ tone: RGB, _ small: Bool, _ storm: Double) {
        let high = min(1, max(0, sea - 1)), room = min(0.34, (small ? 0.93 : 0.73) - rd / u) * u, layers = 6
        let heights = Self.coronaHeights(time: time, high: high)
        g.drawLayer { l in
            l.drawLayer { b in
                b.addFilter(.blur(radius: u * mix(0.045, 0.055, high)))
                for layer in 1...layers {
                    let k = Double(layer) / Double(layers)
                    var p = Path()
                    for (i, h) in heights.enumerated() {
                        let a = Double(i) / Double(heights.count) * 2 * .pi, q = rd + room * h * k * storm
                        let at = CGPoint(x: c.x + cos(a) * q, y: c.y + sin(a) * q)
                        if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
                    }
                    p.closeSubpath()
                    b.fill(p, with: .color(tone.color(mix(0.30, 0.36, high) * (1.25 - k) * storm)))
                }
            }
            l.blendMode = .destinationOut
            l.fill(circle(c, rd), with: .color(.black))
        }
    }
}

// MARK: - Plan

/// Planschritte als Leiste: ein Abschnitt je Schritt, erledigte leuchten, der laufende glimmt.
/// Wird es zu eng für einzelne Abschnitte, bleibt eine durchgehende Leiste.
struct PlanTrack: View {
    var done: Int
    var total: Int
    var thickness: CGFloat = 3

    var body: some View {
        PlanBar(progress: Double(min(max(done, 0), max(total, 1))), total: max(total, 1), thickness: thickness)
            .animation(Motion.content, value: done)
            .frame(height: thickness)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Schritt \(min(done + 1, max(total, 1))) von \(total)", "Step \(min(done + 1, max(total, 1))) of \(total)"))
    }
}

private struct PlanBar: View, Animatable {
    var progress: Double
    var total: Int
    var thickness: CGFloat
    var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        Canvas { g, sz in
            let split = sz.width / CGFloat(total) >= 6
            let n = split ? total : 1, gap: CGFloat = split ? 2 : 0
            let w = (sz.width - gap * CGFloat(n - 1)) / CGFloat(n)
            let p = split ? progress : progress / Double(total)
            func bar(_ x: CGFloat, _ w: CGFloat, _ c: Color) {
                guard w > 0.2 else { return }
                g.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: sz.height), cornerRadius: min(w, sz.height) / 2), with: .color(c))
            }
            for i in 0..<n {
                let x = CGFloat(i) * (w + gap), full = min(1, max(0, p - Double(i)))
                let current = split && Double(i) <= p && p < Double(i + 1)
                bar(x, w, current ? Theme.accent.opacity(0.42) : Color.white.opacity(0.18))
                if !split, progress < Double(total) { bar(x, w * CGFloat((progress + 1) / Double(total)), Theme.accent.opacity(0.42)) }
                bar(x, w * CGFloat(full), Theme.accent)
            }
        }
    }
}

// MARK: - Symbole

enum LotseSymbol {
    /// Der ruhende Ring für die Menüleiste, einfarbig: macOS färbt ihn je nach heller oder dunkler Leiste.
    static func menuBar() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { box in
            let r: CGFloat = 7, c = NSPoint(x: box.midX, y: box.midY)
            let inner = r * CGFloat(LightRing.restInner), off = r * CGFloat(LightRing.restOffset)
            let path = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            path.appendOval(in: NSRect(x: c.x + 0.74 * off - inner, y: c.y + 0.67 * off - inner, width: 2 * inner, height: 2 * inner))
            path.windingRule = .evenOdd
            NSColor.black.setFill()
            path.fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Lotse"
        return img
    }

    /// Kontaktbogen (Probebild `ring-sheet`): oben alle Zustände, darunter die vier Dauerzustände bei 80 % und 95 % des Limits,
    /// je in 54, 25 (vierfach vergrößert) und 25 pt; ganz unten das Menüleisten-Symbol in 18 pt auf hell und dunkel.
    struct Sheet: View {
        private struct Cell { var name: String; var ring: (CGFloat) -> LightRing }
        private var cells: [Cell] {
            [Cell(name: "ruht") { LightRing(size: $0) },
             Cell(name: L("arbeitet", "working")) { LightRing(size: $0, time: 2, work: 1) },
             Cell(name: "Plan 0/5") { LightRing(size: $0, time: 2, work: 1, planned: 1) },
             Cell(name: "Plan 2/5") { LightRing(size: $0, time: 0.6, work: 1, plan: 0.4, planned: 1) },
             Cell(name: "braucht dich") { LightRing(size: $0, wait: 1) },
             Cell(name: "Übergang") { LightRing(size: $0, time: 2, work: 0.6, wait: 0.4) },
             Cell(name: "fertig 0,5 s") { LightRing(size: $0, time: 2, flash: 0.27) },
             Cell(name: "fertig 1,3 s") { LightRing(size: $0, time: 2, flash: 0.68) }]
        }
        private func storm(_ sea: Double, _ name: String) -> [Cell] {
            [Cell(name: "ruht · \(name)") { LightRing(size: $0, time: 2, sea: sea) },
             Cell(name: "arbeitet · \(name)") { LightRing(size: $0, time: 2, work: 1, sea: sea) },
             Cell(name: "Plan 2/5 · \(name)") { LightRing(size: $0, time: 0.6, work: 1, sea: sea, plan: 0.4, planned: 1) },
             Cell(name: "braucht dich · \(name)") { LightRing(size: $0, wait: 1, sea: sea) }]
        }
        private func row(_ list: [Cell]) -> some View {
            HStack(spacing: 8) {
                ForEach(list.indices, id: \.self) { i in
                    VStack(spacing: 12) {
                        list[i].ring(54)
                        list[i].ring(25).scaleEffect(4).frame(width: 110, height: 100)
                        list[i].ring(25)
                        Text(list[i].name).font(.system(size: 11)).foregroundStyle(.white)
                    }
                }
            }
        }
        var body: some View {
            VStack(spacing: 24) {
                row(cells)
                row(storm(1, "80 %") + storm(2, "95 %"))
                HStack(spacing: 0) {
                    ForEach([true, false], id: \.self) { light in
                        HStack(spacing: 24) {
                            Image(nsImage: LotseSymbol.menuBar()).renderingMode(.template)
                            Image(nsImage: LotseSymbol.menuBar()).renderingMode(.template).resizable().frame(width: 72, height: 72)
                        }
                        .foregroundStyle(light ? Color.black : Color.white)
                        .padding(16).background(light ? Color(white: 0.93) : Color(white: 0.13))
                    }
                }
            }
            .padding(16).background(Color.black)
        }
    }
}
