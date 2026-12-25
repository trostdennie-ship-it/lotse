import SwiftUI
import AppKit

/// Lotses Leuchtfeuer: eine Lichtscheibe, davor eine dunkle Scheibe. Allein deren Lage erzählt, was Claude gerade tut:
/// ruht = leicht versetzter Ring · arbeitet = Ring, ein heller Punkt läuft um · braucht dich = die Scheibe gibt das Licht
/// frei, zwei Strahlen kreisen · fertig = ein Funke am Ring, genau einmal. Mit Plan schließt sich der Ring Schritt für Schritt.
/// Jeder Wechsel ist dieselbe Form in Bewegung (`Motion.morph`), nie ein Bildtausch, und kehrt jederzeit vom aktuellen Stand um.
/// Bewusst keine Mondsichel: Die steht am Mac schon für „Nicht stören“.
struct Mascot: View {
    enum State: Equatable { case working, waiting, idle, done(since: Date) }
    var size: CGFloat = 44
    var state: State = .idle
    /// Anteil erledigter Planschritte (0…1); nil = kein Plan.
    var plan: Double? = nil
    /// Für den Aufbau einer Karte: Anteil des schon gezeichneten Rings.
    var printing: Double = 1
    /// Solange nicht „an“, ist der Ring gedämpft grau.
    var lit = true
    /// Der Date-Wert, dessen Schlussmoment schon gelaufen ist.
    @SwiftUI.State private var settled: Date?
    @Environment(\.sea) private var sea

    /// Dauer des Schlussmoments bei „fertig“.
    static let doneDuration: TimeInterval = 1.9
    /// Bilder pro Sekunde (`defaults write local.lotse.app mascotFPS 20`).
    private static let fps: Double = { let v = UserDefaults.standard.double(forKey: "mascotFPS"); return v >= 2 ? min(v, 60) : 30 }()

    static func plan(_ s: ClaudeSession?) -> Double? {
        guard let s, s.status == .working, s.planTotal > 0 else { return nil }
        return min(1, max(0, Double(s.planDone) / Double(s.planTotal)))
    }

    private var doneSince: Date? { if case .done(let since) = state { return since } else { return nil } }
    /// In Ruhe steht alles still, dann wird auch nichts neu gezeichnet.
    private var moving: Bool {
        if Theme.calm || Probe.time != nil { return false }
        switch state {
        case .working, .waiting: return true
        case .idle: return false
        case .done(let since): return settled != since && Date().timeIntervalSince(since) < Self.doneDuration
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / Self.fps, paused: !moving)) { ctx in
            let t = Probe.time ?? (Theme.calm ? 0.8 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000))
            LightRing(size: size, time: t, flash: flash(ctx.date),
                      work: state == .working ? 1 : 0, wait: state == .waiting ? 1 : 0, sea: Double(sea),
                      plan: plan ?? 0, planned: plan == nil ? 0 : 1, lit: lit ? 1 : 0, printing: printing)
        }
        .animation(Motion.morph, value: state)
        .animation(Motion.morph, value: plan)
        .animation(Motion.morph, value: sea)
        .animation(Motion.morph, value: lit)
        .frame(width: size, height: size)
        .task(id: state) {
            guard let since = doneSince else { return }
            let left = Self.doneDuration - Date().timeIntervalSince(since)
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
            if !Task.isCancelled { settled = since }
        }
    }

    /// Fortschritt des Schlussmoments (0…1), 0 = keiner.
    private func flash(_ now: Date) -> Double {
        guard let since = doneSince, !Theme.calm, settled != since else { return 0 }
        let k = (Probe.time ?? now.timeIntervalSince(since)) / Self.doneDuration
        return k > 0 && k < 1 ? k : 0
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
        let ready = built || Theme.calm || Self.instant
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: ready)) { ctx in
            let t = ctx.date.timeIntervalSince(start) - 0.28            // erst, wenn die Form fast steht
            Mascot(size: size, state: ready ? then(start.addingTimeInterval(1.0)) : .idle,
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
    /// Lage und Größe der dunklen Scheibe in Ruhe, in Anteilen des Rings (auch für die Menüleiste).
    static let restOffset = 0.17, restInner = 0.77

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
        let d1 = smooth(0, 0.16, flash) * (1 - smooth(0.62, 1, flash))
        let warn = RGB.yellow.mix(.red, sea - 1), storm = min(1, max(0, sea))
        let gold = max(wait, smooth(0, 0.1, flash) * (1 - smooth(0.8, 1, flash)))
        let tone = RGB.accent.mix(.gold, gold).mix(warn, storm * (1 - wait * 0.6))
        let power = (0.55 + 0.25 * work + 0.75 * wait + bump(flash, 0, 0.3, 1) * 0.9) * lit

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
        if storm > 0.01 { corona(base, c, u, rd, tone, storm, sea) }
        if wait > 0.01 { beams(base, c, u, rd, tone.mix(.cream, 0.45), small) }

        // Das Licht selbst, die dunkle Scheibe stanzt es aus.
        let steps = 60
        let core = RGB.cream.mix(tone, mix(0.42, 0.30, ringed) * (1 - wait * 0.6)).mix(warn, storm * 0.75)
        let shade = RGB.grey.mix(core, lit)
        let stops: [Gradient.Stop] = (0...steps).map { i in
            let at = Double(i) / Double(steps)
            var l = mix(1, 0.46 + 0.70 * pow(0.5 + 0.5 * cos(at * 2 * .pi - turn), 2.5), work * (1 - wait) * (1 - d1))
            // Mit Plan leuchtet der Ring bis zum erledigten Schritt.
            l = mix(l, at <= plan + 0.0001 && plan > 0 ? 1 : 0.20, planned * ringed)
            return .init(color: shade.color(at <= printing ? l : 0), location: at)
        }
        base.drawLayer { g in
            g.fill(circle(c, rd), with: .conicGradient(Gradient(stops: stops), center: c, angle: .degrees(-90)))
            g.blendMode = .destinationOut
            g.fill(circle(hole, inner), with: .color(.black))
        }

        // Der laufende Punkt; mit Plan steht er am Ende des erledigten Stücks.
        let bead = work * (1 - wait) * (1 - d1) * lit * (planned > 0.5 && plan >= 1 ? 0 : 1)
        if bead > 0.01 {
            let a = (planned > 0.5 ? plan * 2 * .pi : turn) - .pi / 2, r = rd - thick / 2
            spark(base, CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r), core: max(thick * 0.75, 1), glow: max(thick * 1.9, 2.5), alpha: bead)
        }

        // Fertig: ein Funke wie beim Diamantring einer Finsternis, dazu läuft ein Lichtkreis aus.
        guard flash > 0 else { return }
        let f = bump(flash, 0.10, 0.27, 0.62)
        if f > 0.01 {
            let p = CGPoint(x: c.x + 0.72 * rd * 0.96, y: c.y - 0.70 * rd * 0.96)
            spark(base, p, core: u * 0.07, glow: u * 0.26, alpha: f)
            for flat in [true, false] {
                let l = u * 0.42 * f, w = max(u * 0.022, 0.5)
                let box = CGRect(x: p.x - (flat ? l : w), y: p.y - (flat ? w : l), width: 2 * (flat ? l : w), height: 2 * (flat ? w : l))
                base.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(colors: [RGB.cream.color(f), RGB.cream.color(0)]), center: p, startRadius: 0, endRadius: l))
            }
        }
        let k = smooth(0.12, 0.95, flash), wave = bump(flash, 0.12, 0.3, 0.95) * 0.35 * (1 - k)
        if wave > 0.01 { base.stroke(circle(c, mix(rd, u * 0.97, k)), with: .color(tone.color(wave)), lineWidth: max(1, u * 0.05)) }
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

    /// Zwei Kegel kreisen, wie ein Leuchtfeuer von oben gesehen. Drei Lagen ergeben weiche Kanten.
    private func beams(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ rd: Double, _ tone: RGB, _ small: Bool) {
        let a0 = time * 1.15
        for layer in 0..<4 {
            let k = 1 - Double(layer) * 0.24
            let fade = Gradient(stops: [.init(color: tone.color(0), location: rd * 0.8 / u), .init(color: tone.color(0.34 * wait), location: min(0.9, rd * 1.2 / u)),
                                        .init(color: tone.color((small ? 0.22 : 0.13) * wait), location: 0.76), .init(color: tone.color(0), location: 1)])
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

    /// Unruhige Korona ab 80 % des Limits (`\.sea` 1), ab 95 % (2) höher.
    private func corona(_ g: GraphicsContext, _ c: CGPoint, _ u: Double, _ rd: Double, _ tone: RGB, _ storm: Double, _ sea: Double) {
        let room = u - rd
        for layer in 0..<3 {
            let k = 1 - Double(layer) * 0.28
            var p = Path()
            for i in 0..<72 {
                let a = Double(i) / 72 * 2 * .pi, s = Double(layer)
                let n = 0.5 + 0.24 * sin(3 * a + time * 1.5 + s) + 0.16 * sin(5 * a - time * 2.1 + s * 2) + 0.10 * sin(8 * a + time * 2.7)
                let r = rd * 0.97 + room * min(0.98, (0.30 + 0.70 * n) * (0.45 + 0.27 * sea)) * k * storm
                let q = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            p.addPath(circle(c, rd * 0.94))
            g.fill(p, with: .radialGradient(Gradient(colors: [tone.color(0.42 * storm), tone.color(0.02)]), center: c, startRadius: rd, endRadius: u),
                   style: FillStyle(eoFill: true))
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
                LightRing(size: 860, time: 0, flash: 0.27)
            }
            .frame(width: 824, height: 824)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 2))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 12)
            .frame(width: 1024, height: 1024)
        }
    }

    /// Kontaktbogen aller Zustände und Größen (Probebild `ring-sheet`): Spalten = Zustände, Zeilen = 60, 25 (vierfach vergrößert) und 25 pt.
    struct Sheet: View {
        private struct Cell { var name: String; var ring: (CGFloat) -> LightRing }
        private var cells: [Cell] {
            [Cell(name: "ruht") { LightRing(size: $0) },
             Cell(name: "halb") { LightRing(size: $0, time: 2, work: 0.5) },
             Cell(name: "arbeitet") { LightRing(size: $0, time: 2, work: 1) },
             Cell(name: "Plan 2/5") { LightRing(size: $0, time: 2, work: 1, plan: 0.4, planned: 1) },
             Cell(name: "Übergang") { LightRing(size: $0, time: 2, work: 0.6, wait: 0.4) },
             Cell(name: "braucht dich") { LightRing(size: $0, time: 2.3, wait: 1) },
             Cell(name: "fertig 0,5 s") { LightRing(size: $0, time: 2, flash: 0.27) },
             Cell(name: "fertig 1,3 s") { LightRing(size: $0, time: 2, flash: 0.68) },
             Cell(name: "80 %") { LightRing(size: $0, time: 2, work: 1, sea: 1) },
             Cell(name: "95 %") { LightRing(size: $0, time: 2, work: 1, sea: 2) },
             Cell(name: "Aufbau") { LightRing(size: $0, lit: 0, printing: 0.6) }]
        }
        var body: some View {
            HStack(spacing: 8) {
                ForEach(cells.indices, id: \.self) { i in
                    VStack(spacing: 12) {
                        cells[i].ring(60)
                        cells[i].ring(25).scaleEffect(4).frame(width: 100, height: 100)
                        cells[i].ring(25)
                        Text(cells[i].name).font(.system(size: 11)).foregroundStyle(.white)
                    }
                }
            }
            .padding(16).background(Color.black)
        }
    }
}
