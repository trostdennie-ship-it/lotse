import SwiftUI
import AppKit

/// Lotses Leuchtfeuer: eine Lichtscheibe, davor eine dunkle Scheibe. Allein deren Lage erzählt, was Claude gerade tut:
/// ruht = leicht versetzter Ring · arbeitet = Ring, ein heller Punkt läuft um · braucht dich = die Scheibe gibt das Licht
/// frei, zwei Strahlen kreisen · fertig = ein Funke am Ring, genau einmal. Mit Plan schließt sich der Ring Schritt für Schritt,
/// ein Schimmer läuft über das erledigte Stück. Jeder Wechsel ist dieselbe Form in Bewegung (`Motion.morph`), nie ein Bildtausch,
/// und kehrt jederzeit vom aktuellen Stand um. Mit „Bewegung reduzieren“ blendet Standbild auf Standbild (`Motion.fade`).
/// Bewusst keine Mondsichel: Die steht am Mac schon für „Nicht stören“.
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
    /// Solange nicht „an“, ist der Ring gedämpft grau.
    var lit = true
    /// VoiceOver liest den Zustand vor. Aus, wo der Text daneben dasselbe sagt.
    var spoken = false
    /// Der Date-Wert, dessen Schlussmoment schon gelaufen ist.
    @SwiftUI.State private var settled: Date?
    /// Der letzte Schlussmoment und wann er abgebrochen wurde: So klingt er beim Wechsel aus, statt zu verschwinden.
    @SwiftUI.State private var lastDone: Date?
    @SwiftUI.State private var leftDone: Date?
    /// Nach einem Wechsel läuft die Zeit weiter, bis die Form angekommen ist – sonst bliebe der Punkt mitten im Ausblenden stehen.
    @SwiftUI.State private var coasting = false
    @ObservedObject private var sight = RingSight.shared
    @Environment(\.sea) private var sea

    /// Dauer des Schlussmoments bei „fertig“.
    static let doneDuration: TimeInterval = 1.9
    /// Etwas länger als `Motion.morph`.
    private static let coastDuration: TimeInterval = 0.8
    /// Bilder pro Sekunde (`defaults write local.lotse.app mascotFPS 20`).
    private static let fps: Double = { let v = UserDefaults.standard.double(forKey: "mascotFPS"); return v >= 2 ? min(v, 60) : 30 }()

    static func plan(_ s: ClaudeSession?) -> Plan? {
        guard let s, s.status == .working, s.planTotal > 0 else { return nil }
        return Plan(done: s.planDone, total: s.planTotal)
    }

    private var doneSince: Date? { if case .done(let since) = state { return since } else { return nil } }
    /// In Ruhe steht alles still, dann wird auch nichts neu gezeichnet. Ebenso, solange niemand die Insel sehen kann.
    private var moving: Bool {
        if Theme.calm || Probe.time != nil || !sight.visible { return false }
        if coasting { return true }
        switch state {
        case .working, .waiting: return true
        case .idle: return false
        case .done(let since): return settled != since && Date().timeIntervalSince(since) < Self.doneDuration
        }
    }

    var body: some View {
        Group { if Theme.calm { still } else { live } }
            .frame(width: size, height: size)
            .onChange(of: state) { old, _ in
                coasting = old != .idle && !Theme.calm
                if case .done = old { leftDone = Date() }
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
            .accessibilityLabel(label)
            .accessibilityHidden(!spoken)
    }

    private var live: some View {
        TimelineView(.animation(minimumInterval: 1 / Self.fps, paused: !moving)) { ctx in
            let f = flash(ctx.date)
            ring(time: Probe.time ?? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000), flash: f.at, strength: f.strength)
        }
        .animation(Motion.morph, value: state)
        .animation(Motion.morph, value: plan)
        .animation(Motion.morph, value: sea)
        .animation(Motion.morph, value: lit)
    }

    /// „Bewegung reduzieren“: je Zustand ein Standbild, das alte blendet ins neue. „Fertig“ zeigt den Funken so lange, wie er sonst dauert.
    private var still: some View {
        let sparks = doneSince.map { settled != $0 && (Probe.time ?? Date().timeIntervalSince($0)) < Self.doneDuration } ?? false
        let look = Look(state: state, plan: plan, sea: sea, lit: lit, sparks: sparks)
        return ZStack {
            ring(time: 0.8, flash: sparks ? 0.27 : 0, glint: 0).id(look).transition(.opacity)
        }
        .animation(Motion.fade, value: look)
    }

    private struct Look: Hashable {
        var kind: Int, done, total, sea: Int, lit, sparks: Bool
        init(state: State, plan: Plan?, sea: Int, lit: Bool, sparks: Bool) {
            switch state { case .working: kind = 1; case .waiting: kind = 2; default: kind = 0 }
            done = plan?.done ?? -1; total = plan?.total ?? -1
            self.sea = sea; self.lit = lit; self.sparks = sparks
        }
    }

    private func ring(time: Double, flash: Double, strength: Double = 1, glint: Double = 1) -> LightRing {
        LightRing(size: size, time: time, flash: flash, strength: strength, glint: glint,
                  work: state == .working ? 1 : 0, wait: state == .waiting ? 1 : 0, sea: Double(sea),
                  plan: plan?.share ?? 0, planned: plan == nil ? 0 : 1, lit: lit ? 1 : 0, printing: printing)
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
            guard let plan else { return "Claude arbeitet" }
            return "Claude arbeitet, Schritt \(min(plan.done + 1, plan.total)) von \(plan.total)"
        case .waiting: return "Claude braucht dich"
        case .idle: return "Claude ist bereit"
        case .done: return "Claude ist fertig"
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

/// Der Aufbau im Hinweis: Der Ring zeichnet sich einmal herum, dann leuchtet er auf und geht in seinen Zustand über.
struct StagedMascot: View {
    var size: CGFloat
    /// Der Zustand nach dem Aufbau; bekommt den Zeitpunkt, zu dem der Aufbau fertig ist.
    var then: (Date) -> Mascot.State
    @State private var start = Date()
    @State private var built = false
    /// Für Probebilder: sofort fertig zeigen.
    static var instant = false

    var body: some View {
        let calm = Theme.calm, ready = built || calm || Self.instant
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ready)) { ctx in
            let t = ctx.date.timeIntervalSince(start) - 0.28            // erst, wenn die Form fast steht
            Mascot(size: size, state: ready ? then(calm ? start : start.addingTimeInterval(1.0)) : .idle,
                   printing: ready ? 1 : min(1, max(0, t / 0.4)), lit: ready || t >= 0.5)
        }
        .onAppear { start = Date() }
        .task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { built = true }
        }
    }
}

// MARK: - Zeichnung

private struct RGB {
    var r, g, b: Double
    static let cream = RGB(r: 1, g: 0.975, b: 0.93), gold = RGB(r: 0.95, g: 0.80, b: 0.60)
    static let yellow = RGB(r: 1, g: 0.80, b: 0.25), red = RGB(r: 1, g: 0.36, b: 0.28)
    static let grey = RGB(r: 0.42, g: 0.42, b: 0.42)
    static var accent: RGB {
        let c = NSColor(Theme.accent).usingColorSpace(.sRGB) ?? .white
        return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
    func mix(_ o: RGB, _ k: Double) -> RGB {
        let k = min(1, max(0, k))
        return RGB(r: r + (o.r - r) * k, g: g + (o.g - g) * k, b: b + (o.b - b) * k)
    }
    func color(_ a: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: min(1, max(0, a))) }
}

private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
private func bump(_ x: Double, _ a: Double, _ b: Double, _ c: Double) -> Double { smooth(a, b, x) * (1 - smooth(b, c, x)) }

/// Alle Zustände als stufenlose Regler: SwiftUI führt sie beim Wechsel weich an ihr Ziel.
struct LightRing: View, Animatable {
    var size: CGFloat
    var time: Double = 0
    var flash: Double = 0
    /// Stärke des Schlussmoments (klingt aus, wenn ihn ein neuer Zustand abbricht).
    var strength: Double = 1
    /// Der auslaufende Lichtkreis des Schlussmoments; aus im App-Symbol, dort stünde er als zweiter Ring.
    var wave = true
    /// Schimmer auf dem Plan-Ring; 0 im Standbild.
    var glint: Double = 1
    var work: Double = 0
    var wait: Double = 0
    var sea: Double = 0
    var plan: Double = 0
    var planned: Double = 0
    var lit: Double = 1
    var printing: Double = 1

    typealias Pair = AnimatablePair
    var animatableData: Pair<Pair<Pair<Double, Double>, Pair<Double, Double>>, Pair<Double, Double>> {
        get { .init(.init(.init(work, wait), .init(sea, plan)), .init(planned, lit)) }
        set {
            work = newValue.first.first.first; wait = newValue.first.first.second
            sea = newValue.first.second.first; plan = newValue.first.second.second
            planned = newValue.second.first; lit = newValue.second.second
        }
    }

    /// Ab dieser Größe sitzt das Licht in einer Glaslinse; darunter bleibt nur das Licht.
    static let lensFrom: CGFloat = 42
    /// Lage und Größe der dunklen Scheibe in Ruhe, in Anteilen des Rings (auch für die Menüleiste). Die schmalste Stelle bleibt bei 14 %,
    /// in der Menüleiste 1 pt: rundum ein Ring, keine Sichel.
    static let restOffset = 0.09, restInner = 0.77

    var body: some View {
        Canvas { ctx, sz in draw(ctx, sz) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func circle(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func draw(_ base: GraphicsContext, _ sz: CGSize) {
        let u = Double(min(sz.width, sz.height)) / 2
        let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
        let small = size < Self.lensFrom
        let d1 = smooth(0, 0.16, flash) * (1 - smooth(0.62, 1, flash)) * strength
        let warn = RGB.yellow.mix(.red, sea - 1), storm = min(1, max(0, sea))
        let gold = max(wait, smooth(0, 0.1, flash) * (1 - smooth(0.8, 1, flash)) * strength)
        let tone = RGB.accent.mix(.gold, gold)
        let power = (0.55 + 0.25 * work + 0.75 * wait + bump(flash, 0, 0.3, 1) * 0.9 * strength) * lit

        let rd = mix(small ? 0.66 : 0.36, small ? 0.40 : 0.25, wait) * u        // Radius des Lichts
        let ringed = max(work, d1) * (1 - wait)
        let thick = max((small ? 0.24 : 0.13) * rd, 0.8)
        let inner = mix(mix(rd * Self.restInner, rd * 0.92, wait), rd - thick, ringed)
        let away = mix(mix(Self.restOffset, 0, max(work, d1)), 2.3, wait) * rd
        let hole = CGPoint(x: c.x + 0.74 * away, y: c.y - 0.67 * away)
        let turn = time * 2.3                                                    // Umlauf im Uhrzeigersinn, 2,7 s

        if !small { lens(base, c, u, tone, power) }

        // Lichthof: hört am Rand der Zeichenfläche auf, damit er nie abgeschnitten wirkt.
        let halo = (0.34 * (1 - work * 0.4) + 0.5 * wait) * lit
        if halo > 0.01 {
            let falloff = small ? 5.0 : 7.0
            var stops: [Gradient.Stop] = [.init(color: tone.color(0), location: rd * 0.5 / u), .init(color: tone.color(halo * 0.55), location: rd / u)]
            for i in 1...6 {
                let x = rd / u + (1 - rd / u) * Double(i) / 6
                stops.append(.init(color: tone.color(halo * exp(-(x - rd / u) * falloff) * (1 - smooth(0.75, 1, x))), location: x))
            }
            base.fill(circle(c, u), with: .radialGradient(Gradient(stops: stops), center: c, startRadius: 0, endRadius: u))
        }
        if storm > 0.01 { corona(base, c, u, rd, warn, small, storm) }
        if wait > 0.01 { beams(base, c, u, rd, tone.mix(.cream, 0.45), small) }

        // Das Licht selbst, die dunkle Scheibe stanzt es aus.
        let steps = 60
        let core = RGB.cream.mix(tone, mix(0.42, 0.30, ringed) * (1 - wait * 0.6)).mix(warn, storm * 0.10)
        let shade = RGB.grey.mix(core, lit)
        let stops: [Gradient.Stop] = (0...steps).map { i in
            let at = Double(i) / Double(steps)
            var l = mix(1, 0.46 + 0.70 * pow(0.5 + 0.5 * cos(at * 2 * .pi - turn), 2.5), work * (1 - wait) * (1 - d1))
            // Mit Plan leuchtet der Ring bis zum erledigten Schritt. Ein Schimmer läuft im selben Takt darüber, auf dem Rest nur schwach
            // (ohne erledigten Schritt etwas stärker): So lebt „arbeitet“ auch, wenn erst wenig geschafft ist.
            let done = min(1, plan * 60) * (1 - smooth(plan, plan + 1 / Double(steps), at))
            let shine = pow(0.5 + 0.5 * cos(at * 2 * .pi - turn), 5) * glint
            let rest = 0.20 + mix(0.32, 0.12, smooth(0, 0.2, plan)) * shine
            l = mix(l, mix(rest, 1 - 0.32 * glint + 0.32 * shine, done), planned * ringed)
            return .init(color: shade.color(at <= printing ? l : 0), location: at)
        }
        base.drawLayer { g in
            g.fill(circle(c, rd), with: .conicGradient(Gradient(stops: stops), center: c, angle: .degrees(-90)))
            g.blendMode = .destinationOut
            g.fill(circle(hole, inner), with: .color(.black))
        }

        // Der laufende Punkt; mit Plan steht er am Ende des erledigten Stücks. Beide blenden ineinander, keiner springt.
        let bead = work * (1 - wait) * (1 - d1) * lit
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
        let k = smooth(0.12, 0.95, flash), ripple = wave ? bump(flash, 0.12, 0.3, 0.95) * 0.35 * (1 - k) * strength : 0
        if ripple > 0.01 { base.stroke(circle(c, mix(rd, u * 0.97, k)), with: .color(tone.color(ripple)), lineWidth: max(1, u * 0.05)) }
    }

    private func spark(_ g: GraphicsContext, _ p: CGPoint, core: Double, glow: Double, alpha: Double) {
        let s = Gradient(stops: [.init(color: RGB.cream.color(alpha), location: 0), .init(color: RGB.cream.color(alpha), location: core / glow * 0.7),
                                 .init(color: RGB.cream.color(alpha * 0.25), location: min(0.95, core / glow * 1.3)), .init(color: RGB.cream.color(0), location: 1)])
        g.fill(circle(p, glow), with: .radialGradient(s, center: p, startRadius: 0, endRadius: glow))
    }

    /// Glaslinse mit doppelter Kante, oben links und unten rechts am hellsten.
    private func lens(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ tone: RGB, _ power: Double) {
        let r = 0.74 * u
        func rim(_ a: Double) -> GraphicsContext.Shading {
            let s: [(Double, Double)] = [(0, 0.20), (0.125, 0.80), (0.25, 0.20), (0.5, 0.18), (0.625, 0.95), (0.75, 0.20), (1, 0.20)]
            return .conicGradient(Gradient(stops: s.map { .init(color: RGB.cream.color($0.1 * a), location: $0.0) }), center: c)
        }
        g.fill(circle(c, r), with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.03), location: 0), .init(color: .white.opacity(0.05), location: 0.7),
                                                                    .init(color: tone.color(0.10 + 0.08 * power), location: 1)]), center: c, startRadius: 0, endRadius: r))
        g.stroke(circle(c, r - 0.5), with: rim(0.85), lineWidth: max(0.75, u * 0.022))
        g.stroke(circle(c, r - u * 0.075), with: rim(0.22), lineWidth: max(0.5, u * 0.025))
    }

    /// Zwei Kegel kreisen, wie ein Leuchtfeuer von oben gesehen. Mehrere Lagen ergeben weiche Kanten.
    private func beams(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ rd: Double, _ tone: RGB, _ small: Bool) {
        let a0 = time * 1.15
        for layer in 0..<7 {
            let k = 1 - Double(layer) * 0.135
            // Läuft weich aus und ist am Rand der Zeichenfläche ganz weg, damit nirgends eine Schnittkante steht.
            let from = min(0.9, rd * 1.2 / u), peak = small ? 0.24 : 0.19
            var stops: [Gradient.Stop] = [.init(color: tone.color(0), location: rd * 0.8 / u)]
            for i in 0...6 {
                let x = Double(i) / 6
                stops.append(.init(color: tone.color(peak * wait * pow(1 - x, 1.4)), location: from + (0.98 - from) * x))
            }
            let fade = Gradient(stops: stops)
            for side in 0..<2 {
                let a = a0 + Double(side) * .pi, x = cos(a), y = sin(a), near = 0.05 * u * k, far = 0.20 * u * k
                var p = Path()
                p.move(to: CGPoint(x: c.x - y * near, y: c.y + x * near))
                p.addLine(to: CGPoint(x: c.x + x * u - y * far, y: c.y + y * u + x * far))
                p.addLine(to: CGPoint(x: c.x + x * u + y * far, y: c.y + y * u - x * far))
                p.addLine(to: CGPoint(x: c.x + y * near, y: c.y - x * near))
                p.closeSubpath()
                g.fill(p, with: .radialGradient(fade, center: c, startRadius: 0, endRadius: u))
            }
        }
    }

    /// Korona ab 80 % des Limits (`\.sea` 1): ein flaches, ruhiges Band; ab 95 % (2) hohe Zungen.
    /// Sie liegt mit einem dunklen Spalt außerhalb des Lichts, damit Ring, Punkt und Plan darunter lesbar bleiben.
    private func corona(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ rd: Double, _ tone: RGB, _ small: Bool, _ storm: Double) {
        let r0 = rd + (small ? 0.06 : 0.05) * u, high = min(1, max(0, sea - 1))
        let room = (small ? 0.26 : 0.30) * u
        for layer in 0..<2 {
            let s = Double(layer), k = 1 - s * 0.4
            var p = Path()
            for i in 0..<96 {
                let a = Double(i) / 96 * 2 * .pi
                let calm = 0.5 + 0.5 * sin(3 * a + time * 0.7 + s)
                let wild = 0.5 + 0.28 * sin(7 * a + time * 1.5 + s) + 0.22 * sin(4 * a - time * 2.1 + s * 2)
                let r = r0 + room * mix(0.34 + 0.10 * calm, 0.40 + 0.60 * wild, high) * k * storm
                let q = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            // Das Loch macht der Verlauf: Ein Pfad mit ausgestanztem Kreis verlor beim Zeichnen stellenweise die Kantenglättung.
            let end = r0 + room, edge = 0.35 / end
            let fade = Gradient(stops: [.init(color: tone.color(0), location: r0 / end - edge), .init(color: tone.color(0.55 * storm), location: r0 / end + edge),
                                        .init(color: tone.color(0.12 * storm), location: 1)])
            g.fill(p, with: .radialGradient(fade, center: c, startRadius: 0, endRadius: end))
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
            .accessibilityLabel("Schritt \(min(done + 1, max(total, 1))) von \(total)")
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

    /// Das App-Symbol (1024 pt): der Ring mit Funke in der Glaslinse über dunklen Falten. `scripts/make-icon.sh` schreibt daraus `Lotse.icns`.
    struct AppIconArt: View {
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
            ZStack {
                Canvas { g, sz in
                    g.fill(Path(CGRect(origin: .zero, size: sz)), with: .linearGradient(Gradient(colors: [Color(white: 0.09), Color(white: 0.03)]),
                                                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: sz.height)))
                    let w = Double(sz.width), h = Double(sz.height)
                    for i in 0..<4 {
                        let f = Double(i)
                        var line = Path()
                        for s in 0...100 {
                            let x = Double(s) / 100, y = 0.16 + 0.23 * f + 0.12 * sin(x * (2.3 + 0.6 * f) + f * 2.1) - (x - 0.5) * (0.42 - 0.24 * f)
                            let p = CGPoint(x: x * w, y: y * h)
                            if s == 0 { line.move(to: p) } else { line.addLine(to: p) }
                        }
                        var area = line
                        area.addLine(to: CGPoint(x: w, y: h * 1.4)); area.addLine(to: CGPoint(x: 0, y: h * 1.4)); area.closeSubpath()
                        let top = Double(area.boundingRect.minY)
                        g.fill(area, with: .linearGradient(Gradient(colors: [Color(red: 0.44, green: 0.38, blue: 0.32), Color(red: 0.13, green: 0.115, blue: 0.10), Color(white: 0.035)]),
                                                           startPoint: CGPoint(x: w * 0.6, y: top), endPoint: CGPoint(x: w * 0.4, y: top + h * 0.62)))
                        g.stroke(line, with: .color(Color(red: 0.95, green: 0.86, blue: 0.74).opacity(0.35)), lineWidth: 2)
                    }
                }
                LightRing(size: 860, time: 0, flash: 0.27, wave: false)
            }
            .frame(width: 824, height: 824)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 2))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 12)
            .frame(width: 1024, height: 1024)
        }
    }

    /// Kontaktbogen (Probebild `ring-sheet`): oben alle Zustände, darunter die vier Dauerzustände bei 80 % und 95 % des Limits,
    /// je in 54, 25 (vierfach vergrößert) und 25 pt; ganz unten das Menüleisten-Symbol in 18 pt auf hell und dunkel.
    struct Sheet: View {
        private struct Cell { var name: String; var ring: (CGFloat) -> LightRing }
        private var cells: [Cell] {
            [Cell(name: "ruht") { LightRing(size: $0) },
             Cell(name: "arbeitet") { LightRing(size: $0, time: 2, work: 1) },
             Cell(name: "Plan 0/5") { LightRing(size: $0, time: 2, work: 1, planned: 1) },
             Cell(name: "Plan 2/5") { LightRing(size: $0, time: 0.6, work: 1, plan: 0.4, planned: 1) },
             Cell(name: "braucht dich") { LightRing(size: $0, time: 2.3, wait: 1) },
             Cell(name: "Übergang") { LightRing(size: $0, time: 2, work: 0.6, wait: 0.4) },
             Cell(name: "fertig 0,5 s") { LightRing(size: $0, time: 2, flash: 0.27) },
             Cell(name: "fertig 1,3 s") { LightRing(size: $0, time: 2, flash: 0.68) }]
        }
        private func storm(_ sea: Double, _ name: String) -> [Cell] {
            [Cell(name: "ruht · \(name)") { LightRing(size: $0, time: 2, sea: sea) },
             Cell(name: "arbeitet · \(name)") { LightRing(size: $0, time: 2, work: 1, sea: sea) },
             Cell(name: "Plan 2/5 · \(name)") { LightRing(size: $0, time: 0.6, work: 1, sea: sea, plan: 0.4, planned: 1) },
             Cell(name: "braucht dich · \(name)") { LightRing(size: $0, time: 2.3, wait: 1, sea: sea) }]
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
