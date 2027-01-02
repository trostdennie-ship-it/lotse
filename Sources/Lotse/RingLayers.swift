import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Der lebende Ring aus Core-Animation-Lagen. Was von selbst läuft (Umlauf, Atem, Lichthof, Korona), bewegt der
/// Fensterserver in der vollen Bildrate des Bildschirms, ohne dass Lotse ein Bild zeichnet. Was sich beim Wechsel oder beim Aufbau
/// ändert, führt SwiftUI an sein Ziel (`LightRing.animatableData`) und setzt es hier je Bild an denselben Lagen. So gibt es keine
/// Übergabe zwischen zwei Zeichnungen. Maße und Farben kommen aus `RingLook` wie beim gemalten Ring.
struct RingLayers: NSViewRepresentable {
    var ring: LightRing
    /// Aus, wo niemand die Insel sieht (`RingSight`).
    var running: Bool

    func makeNSView(context: Context) -> RingLayerView { RingLayerView() }
    func updateNSView(_ v: RingLayerView, context: Context) { v.show(ring, running: running) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RingLayerView, context: Context) -> CGSize? { CGSize(width: ring.size, height: ring.size) }
}

final class RingLayerView: NSView {
    private let root = CALayer()
    private let lens = CALayer(), lensTone = CAGradientLayer()
    private let halo = CAGradientLayer(), pulse = CAGradientLayer()
    private let coronas: [Corona]
    private let breathHost = CALayer(), breathLayers = [CAShapeLayer(), CAShapeLayer()]
    /// Aufdeckung beim Aufbau → Ringform → Helligkeiten.
    private let reveal = CALayer(), revealMask = CAGradientLayer()
    private let body = CALayer(), bodyMask = CAShapeLayer()
    private let flat = CALayer(), sweep = CAGradientLayer()
    private let planHost = CALayer(), planBase = CAGradientLayer(), shineHost = CALayer(), shineMask = CAGradientLayer(), shine = CAGradientLayer()
    private let orbit = CALayer(), bead = CAGradientLayer(), planPin = CALayer(), planBead = CAGradientLayer()
    private let ripple = CAShapeLayer(), star = CAGradientLayer(), rays = [CAGradientLayer(), CAGradientLayer()]

    private var ring: LightRing?
    private var running = true
    private var breathing = false, turning = false
    /// Der Wechsel kehrte um, bevor der Atem übernahm: Dann bleibt es beim stehenden Ring.
    private var turnedBack = false
    /// Wann der Atem den stehenden Ring übernimmt.
    private(set) var breathStart = 0.0
    /// Beginn des Aufbaus, sobald der Ring das erste Mal erscheint.
    private var buildStart: Double?
    private var buildEnd: Double { (buildStart ?? -.infinity) + Motion.draw }

    override init(frame: NSRect) {
        coronas = [Corona(high: false, wait: false), Corona(high: true, wait: false), Corona(high: false, wait: true), Corona(high: true, wait: true)]
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(root)
        for g in [lensTone, halo, pulse, bead, planBead, star] + rays { g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1) }
        for g in [revealMask, sweep, planBase, shineMask, shine] { g.type = .conic; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 0.5, y: 0) }
        for b in breathLayers { b.fillColor = nil; b.opacity = 0; breathHost.addSublayer(b) }
        ripple.fillColor = nil
        bodyMask.fillRule = .evenOdd
        shineHost.mask = shineMask; shineHost.addSublayer(shine)
        planHost.addSublayer(planBase); planHost.addSublayer(shineHost)
        body.mask = bodyMask
        [flat, sweep, planHost].forEach(body.addSublayer)
        reveal.mask = revealMask; reveal.addSublayer(body)
        orbit.addSublayer(bead); planPin.addSublayer(planBead)
        ([lens, lensTone, halo, pulse] + coronas.map(\.layer) + [breathHost, reveal, orbit, planPin, ripple, star] + rays).forEach(root.addSublayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); restart() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); restart() }

    /// Neues Fenster oder neue Auflösung: Endlosläufe neu anmelden, alles neu setzen.
    private func restart() {
        guard let scale = window?.backingScaleFactor else { return }
        rescale(scale)
    }
    private var scale: CGFloat = 2
    private func rescale(_ scale: CGFloat) {
        self.scale = scale
        func set(_ l: CALayer) { l.contentsScale = scale; l.mask.map(set); l.sublayers?.forEach(set) }
        set(root)
        lens.rasterizationScale = scale
        stopTurn(); stopBreath(); coronas.forEach { $0.forget() }
        if let ring { self.ring = nil; show(ring, running: running) }
    }

    func show(_ r: LightRing, running on: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let first = ring == nil || ring?.size != r.size, before = ring?.wait ?? 0
        if r.building, buildStart == nil { buildStart = CACurrentMediaTime() + Motion.drawDelay }
        let building = CACurrentMediaTime() < buildEnd
        ring = r
        let k = RingLook(r), side = 2 * k.u, box = CGRect(x: 0, y: 0, width: side, height: side), mid = CGPoint(x: k.u, y: k.u)
        if first {
            for l in [root, lens, halo, pulse, breathHost, reveal, revealMask, body, bodyMask, flat, sweep, planHost, planBase, shineHost, shineMask, shine, orbit, planPin, ripple] + coronas.map(\.layer) {
                l.bounds = box; l.position = mid
            }
            breathLayers.forEach { $0.bounds = box; $0.position = mid }
            coronas.forEach { $0.build(k) }
            if !k.small { buildLens(k.u) }
            sweep.colors = nil
        }

        if !k.small {
            lensTone.colors = [k.tone.cg(0), k.tone.cg(0.10 + 0.08 * k.power)]
        }

        // Lichthof: ruhiger Anteil und der Anteil, der mit dem Ring atmet.
        halo.isHidden = k.haloLow < 0.005; pulse.isHidden = k.haloSwing < 0.005
        if !halo.isHidden { paint(halo, k, k.haloLow) }
        if !pulse.isHidden { paint(pulse, k, k.haloSwing) }

        for c in coronas { c.show(k, moving: on && (r.work > 0.01 || r.wait > 0.01)) }

        // Ringform: Kreis minus dunkle Scheibe.
        let shape = CGMutablePath()
        shape.addEllipse(in: CGRect(x: k.u - k.rd, y: k.u - k.rd, width: 2 * k.rd, height: 2 * k.rd))
        shape.addEllipse(in: CGRect(x: k.u + k.hole.x - k.inner, y: k.u + k.hole.y - k.inner, width: 2 * k.inner, height: 2 * k.inner))
        bodyMask.path = shape

        // Helligkeit rundum: Schweif über gleichmäßigem Licht, darüber der Plan. Deckkraft übereinander ergibt genau die Mischung.
        let color = k.shade.cg(1)
        flat.backgroundColor = color
        let q = k.planMix, share = q >= 1 ? 0 : (1 - q) / (1 - 0.6 * q)
        flat.opacity = Float((1 - k.sweep) * share)
        sweep.isHidden = k.sweep < 0.005 || share < 0.005
        if !sweep.isHidden {
            sweep.colors = RingLook.turns.map { k.shade.cg(min(1, 0.46 + 0.70 * pow($0, 2.5))) }
            sweep.locations = RingLook.places
            sweep.opacity = Float(share)
        }
        planHost.isHidden = q < 0.005
        if !planHost.isHidden {
            planHost.opacity = Float(q)
            let done = min(1, r.plan * 60), p = min(1, r.plan), edge = min(1, r.plan + 1 / 60.0)
            let rest = mix(0.32, 0.12, smooth(0, 0.2, r.plan)) / 0.8, low = 0.20, high = mix(low, 0.68, done)
            let at = [0, p, edge, 1].map { NSNumber(value: $0) }
            planBase.locations = at; shineMask.locations = at
            let end = p >= 1 ? high : low, endShine = p >= 1 ? 1 : rest
            planBase.colors = [k.shade.cg(high), k.shade.cg(high), k.shade.cg(end), k.shade.cg(end)]
            shineMask.colors = grays([mix(rest, 1, done), mix(rest, 1, done), endShine, endShine])
            shine.colors = RingLook.turns.map { k.shade.cg(pow($0, 5)) }
            shine.locations = RingLook.places
        }

        // Aufbau: Das Licht zieht mit weichem Ende einmal herum, stufenlos.
        if r.printing < 1 {
            let tip = RingLook.tip, end = r.printing * (1 + tip), from = max(0, end - tip)
            func a(_ x: Double) -> Double { min(1, max(0, (end - x) / tip)) }
            revealMask.colors = grays([a(0), a(from), a(min(1, end)), a(1)])
            revealMask.locations = [0, from, min(1, end), 1].map { NSNumber(value: $0) }
            if reveal.mask == nil { reveal.mask = revealMask }
        } else if building {
            if reveal.mask == nil { reveal.mask = revealMask }
            revealMask.colors = Self.stops.map { _ in CGColor(gray: 0, alpha: 1) }
            revealMask.locations = Self.stops.map { NSNumber(value: $0) }
        } else if reveal.mask != nil { reveal.mask = nil }

        // Punkte: einer läuft um, der andere steht am Ende des Plans.
        let glow = max(k.thick * 1.9, 2.5), core = max(k.thick * 0.75, 1), spot = CGPoint(x: k.u, y: k.u - (k.rd - k.thick / 2))
        for (b, a) in [(bead, k.bead * (1 - r.planned)), (planBead, k.bead * r.planned * (1 - smooth(0.985, 1, r.plan)))] {
            b.isHidden = a < 0.005
            if !b.isHidden { Self.spark(b, spot, core: core, glow: glow); b.opacity = Float(a) }
        }
        planPin.setAffineTransform(CGAffineTransform(rotationAngle: r.plan * 2 * .pi))

        flash(k, r, mid)

        breathHost.opacity = Float(LightRing.breathShare(r.wait))
        // Der Atem läuft in den Maßen am Ziel; beim Verlassen schrumpft er mit dem stehenden Ring, sonst stünden zwei Ringe nebeneinander.
        let fit = k.rd / k.settledWait.rd
        breathHost.setAffineTransform(CGAffineTransform(scaleX: fit, y: fit))
        breathLayers.forEach { $0.strokeColor = color }
        let turn = on && k.bead + k.sweep + q > 0.005 && r.work > 0.001
        if turn != turning { turn ? startTurn() : stopTurn() }
        // Der Atem übernimmt erst, wenn der Ring seine Maße hat (Ende von `Motion.morph` oder des Aufbaus).
        if r.wait > before || r.wait <= 0.001 { turnedBack = false }
        else if breathing, r.wait < before, CACurrentMediaTime() < breathStart { turnedBack = true }
        let breathe = on && r.wait > 0.001 && !turnedBack
        if breathe != breathing { breathe ? startBreath(k, after: building ? buildEnd - CACurrentMediaTime() : r.printing < 1 ? Motion.drawDelay + Motion.draw : 0.75) : stopBreath() }
        body.opacity = breathing ? Float(1 - r.wait) : 1
        running = on
        if first, building { addBuild(r) }
    }

    /// Der Aufbau als Bewegung im Fensterserver: Von SwiftUI je Bild geführt, blieb der Ring in fast jedem Lauf für ein Bild stehen.
    /// Dieselbe Rechnung wie sonst, an 80 Stellen der Kurve abgetastet.
    private func addBuild(_ r: LightRing) {
        let n = 80, tip = RingLook.tip
        let looks = (0...n).map { i -> (p: Double, k: RingLook) in
            var s = r; s.printing = Self.eased(Double(i) / Double(n)); return (s.printing, RingLook(s))
        }
        func run(_ l: CALayer, _ key: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.duration = Motion.draw; a.beginTime = buildStart ?? 0; a.fillMode = .backwards
            l.add(a, forKey: "build." + key)
        }
        // Feste Stützstellen rundum, nur ihre Deckkraft wandert: Bewegte `locations` stehen in einer Maske still.
        run(revealMask, "colors", looks.map { x in grays(Self.stops.map { min(1, max(0, (x.p * (1 + tip) - $0) / tip)) }) })
        for (l, part) in [(halo, \RingLook.haloLow), (pulse, \RingLook.haloSwing)] as [(CAGradientLayer, KeyPath<RingLook, Double>)] {
            run(l, "colors", looks.map { x in x.k.haloStops(x.k[keyPath: part]).map { $0.color.cg($0.alpha) } })
        }
        if !looks[n].k.small { run(lensTone, "colors", looks.map { [$0.k.tone.cg(0), $0.k.tone.cg((0.10 + 0.08 * looks[n].k.power) * $0.k.here)] }) }
        for l in coronas.map(\.layer) + [bead, planBead] where !l.isHidden { run(l, "opacity", looks.map { Double(l.opacity) * $0.k.here }) }
    }

    private static let stops = (0...90).map { Double($0) / 90 }

    /// `easeInOut` wie `Motion.build`: Bézier (0,42 · 0) (0,58 · 1), nach der Zeit aufgelöst.
    static func eased(_ x: Double) -> Double {
        func b(_ a: Double, _ c: Double, _ t: Double) -> Double { 3 * a * t * (1 - t) * (1 - t) + 3 * c * t * t * (1 - t) + t * t * t }
        var lo = 0.0, hi = 1.0
        for _ in 0..<30 { let m = (lo + hi) / 2; if b(0.42, 0.58, m) < x { lo = m } else { hi = m } }
        return b(0, 1, (lo + hi) / 2)
    }

    // MARK: Teile

    private func paint(_ g: CAGradientLayer, _ k: RingLook, _ strength: Double) {
        let s = k.haloStops(strength)
        // Radialer Verlauf bis zum Rand der Fläche: Halbachse = halbe Kantenlänge.
        g.colors = s.map { $0.color.cg($0.alpha) }
        g.locations = s.map { NSNumber(value: $0.at) }
    }

    private func buildLens(_ u: Double) {
        lens.sublayers?.forEach { $0.removeFromSuperlayer() }
        let r = 0.74 * u, disc = CGRect(x: u - r, y: u - r, width: 2 * r, height: 2 * r)
        let glass = CAGradientLayer()
        glass.type = .radial; glass.startPoint = CGPoint(x: 0.5, y: 0.5); glass.endPoint = CGPoint(x: 1, y: 1)
        glass.frame = disc; glass.cornerRadius = r; glass.masksToBounds = true
        glass.colors = grays([0.03, 0.05, 0], white: 1); glass.locations = [0, 0.7, 1]
        lens.addSublayer(glass)
        for (inset, a, w) in [(0.5, 0.85, max(0.75, u * 0.022)), (u * 0.075, 0.22, max(0.5, u * 0.025))] {
            let rim = CAGradientLayer(), line = CAShapeLayer()
            rim.type = .conic; rim.startPoint = CGPoint(x: 0.5, y: 0.5); rim.endPoint = CGPoint(x: 1, y: 0.5)
            rim.frame = CGRect(x: 0, y: 0, width: 2 * u, height: 2 * u)
            rim.colors = RingLook.rim.map { RGB.cream.cg($0.1 * a) }; rim.locations = RingLook.rim.map { NSNumber(value: $0.0) }
            line.frame = rim.bounds; line.fillColor = nil; line.strokeColor = .black; line.lineWidth = w
            line.path = CGPath(ellipseIn: disc.insetBy(dx: inset, dy: inset), transform: nil)
            rim.mask = line
            lens.addSublayer(rim)
        }
        lens.shouldRasterize = true
        lensTone.frame = disc; lensTone.cornerRadius = r; lensTone.masksToBounds = true
        lensTone.locations = [0.7, 1]
        lens.rasterizationScale = scale
        func set(_ l: CALayer) { l.contentsScale = scale; l.mask.map(set); l.sublayers?.forEach(set) }
        set(lens)
    }

    static func spark(_ g: CAGradientLayer, _ p: CGPoint, core: Double, glow: Double) {
        g.bounds = CGRect(x: 0, y: 0, width: 2 * glow, height: 2 * glow); g.position = p
        g.colors = [1, 1, 0.25, 0].map { RGB.cream.cg($0) }
        g.locations = [0, core / glow * 0.7, min(0.95, core / glow * 1.3), 1].map { NSNumber(value: $0) }
    }

    /// „Fertig“: Funke, Strahlen und auslaufender Lichtkreis.
    private func flash(_ k: RingLook, _ r: LightRing, _ mid: CGPoint) {
        let f = r.flash > 0 ? bump(r.flash, 0.10, 0.27, 0.62) * r.strength : 0
        let p = CGPoint(x: k.u + 0.72 * k.rd * 0.96, y: k.u - 0.70 * k.rd * 0.96)
        star.isHidden = f < 0.005; rays.forEach { $0.isHidden = f < 0.005 }
        if f >= 0.005 {
            Self.spark(star, p, core: k.u * 0.07, glow: k.u * 0.26); star.opacity = Float(f)
            for (i, ray) in rays.enumerated() {
                let l = k.u * 0.42 * f, w = max(k.u * 0.022, 0.5)
                ray.bounds = CGRect(x: 0, y: 0, width: 2 * (i == 0 ? l : w), height: 2 * (i == 0 ? w : l)); ray.position = p
                ray.cornerRadius = w; ray.masksToBounds = true
                ray.colors = [RGB.cream.cg(1), RGB.cream.cg(0)]; ray.opacity = Float(f)
            }
        }
        let g = smooth(0.12, 0.95, r.flash), a = r.flash > 0 ? bump(r.flash, 0.12, 0.3, 0.95) * 0.35 * (1 - g) * r.strength : 0
        ripple.isHidden = a < 0.003
        if !ripple.isHidden {
            let q = mix(k.rd, k.u * 0.97, g)
            ripple.path = CGPath(ellipseIn: CGRect(x: k.u - q, y: k.u - q, width: 2 * q, height: 2 * q), transform: nil)
            ripple.strokeColor = k.tone.cg(a); ripple.lineWidth = max(1, k.u * 0.05)
        }
    }

    // MARK: Endlosläufe

    private static func loop(_ a: CAPropertyAnimation, _ period: Double, begin: Double) {
        a.duration = period; a.repeatCount = .infinity; a.beginTime = begin; a.isRemovedOnCompletion = false
    }

    /// Umlauf im Uhrzeigersinn, 2,7 s. Alle Ringe laufen nach derselben Uhr.
    private func startTurn() {
        turning = true
        let period = 2 * Double.pi / RingLook.turnSpeed, now = CACurrentMediaTime()
        for l in [sweep, shine, orbit] as [CALayer] {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0; a.toValue = 2 * Double.pi
            Self.loop(a, period, begin: now - now.truncatingRemainder(dividingBy: period))
            l.add(a, forKey: "turn")
        }
    }
    private func stopTurn() { turning = false; for l in [sweep, shine, orbit] as [CALayer] { l.removeAnimation(forKey: "turn") } }

    /// Bis `breathStart` steht der volle Ring, dann übernimmt ihn der erste Zug im selben Bild und in derselben Form. Beim Verlassen
    /// blendet der stehende Ring ein (`body.opacity`), während der Atem ausblendet.
    private func startBreath(_ k: RingLook, after delay: Double) {
        breathing = true
        breathStart = CACurrentMediaTime() + delay
        let period = LightRing.breathPeriod, n = 96, end = k.settledWait
        for (i, l) in breathLayers.enumerated() {
            let steps = (0...n).map { LightRing.breathRing(i, Double($0) / Double(n) * 2 * period, rd: end.rd, thick: end.thick) }
            let path = CAKeyframeAnimation(keyPath: "path"), width = CAKeyframeAnimation(keyPath: "lineWidth"), alpha = CAKeyframeAnimation(keyPath: "opacity")
            path.values = steps.map { CGPath(ellipseIn: CGRect(x: k.u - $0.r, y: k.u - $0.r, width: 2 * $0.r, height: 2 * $0.r), transform: nil) }
            width.values = steps.map(\.width); alpha.values = steps.map(\.alpha)
            for a in [path, width, alpha] { Self.loop(a, 2 * period, begin: breathStart); l.add(a, forKey: a.keyPath) }
        }
        let light = CAKeyframeAnimation(keyPath: "opacity")
        light.values = (0...n / 2).map { LightRing.breathLight(Double($0) / Double(n / 2) * period) }
        Self.loop(light, period, begin: breathStart)
        pulse.add(light, forKey: "breath")
        let stand = CABasicAnimation(keyPath: "opacity")
        stand.fromValue = 1; stand.toValue = 1; stand.duration = 0.001; stand.beginTime = breathStart; stand.fillMode = .backwards
        body.add(stand, forKey: "stand")
    }
    private func stopBreath() {
        breathing = false
        breathLayers.forEach { $0.removeAllAnimations() }
        pulse.removeAnimation(forKey: "breath")
        body.removeAnimation(forKey: "stand")
    }
}

/// Korona als Stapel dünner Lagen: Jede ist niedriger als die vorige, zusammen laufen sie ohne Kante aus. Ab 80 % ein ruhiger Kranz, der
/// sich langsam dreht; ab 95 % Zungen, deren Umriss von Stützstelle zu Stützstelle gleitet. In Ruhe steht sie.
private final class Corona {
    let layer = CALayer()
    private let high: Bool, wait: Bool
    private var parts: [CAShapeLayer] = []
    private var look: RingLook?
    private var animated = false, paused = false
    private static let layers = 18, keys = 80, period = 5 * Double.pi

    init(high: Bool, wait: Bool) { self.high = high; self.wait = wait; layer.isHidden = true }

    func build(_ k: RingLook) { look = k; parts.forEach { $0.removeFromSuperlayer() }; parts = []; animated = false }

    func forget() {
        paused = false; layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
        layer.removeAnimation(forKey: "drift"); parts.forEach { $0.removeAllAnimations() }; animated = false
    }

    func show(_ k: RingLook, moving: Bool) {
        let w = min(1, max(0, k.sea)) * (high ? k.high : 1 - k.high) * (wait ? k.wait : 1 - k.wait) * k.here
        layer.isHidden = w < 0.005
        guard !layer.isHidden else { if animated { forget() }; return }
        if parts.isEmpty { draw(k) }
        layer.opacity = Float(w)
        if moving && !animated { animate(k) }
        if animated { moving ? resume() : pause() }
    }

    private func path(_ k: RingLook, _ level: Double, _ time: Double) -> CGPath {
        let end = wait ? k.settledWait : k.settledRest, storm = wait ? 0.3 : 1.0
        let p = CGMutablePath()
        let raw = LightRing.coronaHeights(time: time, high: high ? 1 : 0), n = raw.count
        let pts = raw.indices.map { i in
            // Über die Nachbarn gemittelt: Der gemalte Ring rundet die Spitzen mit seinem Weichzeichner.
            let h = zip(-2...2, [1.0, 2, 3, 2, 1]).reduce(0) { $0 + raw[(i + $1.0 + n) % n] * $1.1 } / 9
            let a = Double(i) / 72 * 2 * .pi, q = end.rd + end.room * h * level * storm
            return CGPoint(x: k.u + cos(a) * q, y: k.u + sin(a) * q)
        }
        p.addLines(between: pts); p.closeSubpath()
        p.addEllipse(in: CGRect(x: k.u - end.rd, y: k.u - end.rd, width: 2 * end.rd, height: 2 * end.rd))
        return p
    }

    private func draw(_ k: RingLook) {
        let n = Self.layers, tone = high ? RGB.red : .yellow, storm = wait ? 0.3 : 1.0
        for i in 1...n {
            let level = Double(i) / Double(n), l = CAShapeLayer()
            // Dreimal so viele Lagen wie im gemalten Ring, jede entsprechend dünner: Das ersetzt dessen Weichzeichner.
            let a = 1 - pow(1 - (high ? 0.36 : 0.30) * (1.25 - level) * storm, 6 / Double(n))
            l.bounds = layer.bounds; l.position = CGPoint(x: k.u, y: k.u); l.contentsScale = layer.contentsScale
            l.fillRule = .evenOdd; l.fillColor = tone.cg(a); l.path = path(k, level, 0)
            layer.addSublayer(l); parts.append(l)
        }
    }

    private func animate(_ k: RingLook) {
        animated = true
        let now = CACurrentMediaTime()
        if high {
            for (i, l) in parts.enumerated() {
                let a = CAKeyframeAnimation(keyPath: "path")
                a.values = (0...Self.keys).map { path(k, Double(i + 1) / Double(parts.count), Double($0) / Double(Self.keys) * Self.period) }
                a.duration = Self.period; a.repeatCount = .infinity; a.isRemovedOnCompletion = false; a.beginTime = now
                l.add(a, forKey: "path")
            }
        } else {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0; a.toValue = -2 * Double.pi
            a.duration = 2 * .pi * 3 / 0.7; a.repeatCount = .infinity; a.isRemovedOnCompletion = false; a.beginTime = now
            layer.add(a, forKey: "drift")
        }
    }

    private func pause() {
        guard !paused else { return }
        paused = true
        let t = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.speed = 0; layer.timeOffset = t
    }
    private func resume() {
        guard paused else { return }
        paused = false
        let t = layer.timeOffset
        layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
        layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - t
    }
}

/// Rechnet Lagen samt ihren Bewegungen zu einem beliebigen Zeitpunkt aus, ohne Fenster und Bildschirm (`CARenderer`).
enum LayerPicture {
    static func take(_ layer: CALayer, _ size: CGSize, at time: Double, scale: CGFloat) -> CGImage? {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { return nil }
        let w = Int(size.width * scale), h = Int(size.height * scale), row = w * 4
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard let t = gpu.makeTexture(descriptor: d) else { return nil }
        let host = CALayer()
        host.backgroundColor = .black; host.isGeometryFlipped = true
        host.bounds = CGRect(x: 0, y: 0, width: w, height: h); host.position = CGPoint(x: w / 2, y: h / 2)
        layer.removeFromSuperlayer()
        layer.position = CGPoint(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        layer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        host.addSublayer(layer)
        let r = CARenderer(mtlTexture: t, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = host; r.bounds = host.bounds
        CATransaction.flush()
        r.beginFrame(atTime: time, timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame()
        queue.makeCommandBuffer().map { $0.commit(); $0.waitUntilCompleted() }
        var up = [UInt8](repeating: 0, count: row * h), bytes = up
        t.getBytes(&up, bytesPerRow: row, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for y in 0..<h { bytes.replaceSubrange(y * row..<(y + 1) * row, with: up[(h - 1 - y) * row..<(h - y) * row]) }     // die Textur beginnt unten
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}

extension RingLayerView {
    /// Bild der Lagen zu einem Zeitpunkt, auf Schwarz.
    func picture(at time: Double, scale: CGFloat) -> CGImage? {
        guard let size = ring?.size else { return nil }
        rescale(scale)
        return LayerPicture.take(root, CGSize(width: size, height: size), at: time, scale: scale)
    }

    /// `--ring-compare <ordner>`: je Zustand gemalter Ring (oben) und Lagen (unten), in 92, 46 und 25 pt, doppelte Auflösung.
    @MainActor static func compare(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cells: [(name: String, ring: LightRing, after: Double)] = ([
            // Zwei Augenblicke mitten im Atem; alle anderen Zustände nach drei Sekunden.
            ("ausatmen", LightRing(size: 1, wait: 1), 1.55), ("tal", LightRing(size: 1, wait: 1), 2.05)] + [
            ("ruht", LightRing(size: 1)), ("arbeitet", LightRing(size: 1, work: 1)), ("plan", LightRing(size: 1, work: 1, plan: 0.4, planned: 1)),
            ("plan0", LightRing(size: 1, work: 1, planned: 1)), ("braucht", LightRing(size: 1, wait: 1)), ("wechsel", LightRing(size: 1, work: 0.6, wait: 0.4)),
            ("planwechsel", LightRing(size: 1, work: 0.5, wait: 0.5, plan: 0.4, planned: 0.5)), ("fertig", LightRing(size: 1, flash: 0.27)),
            ("aufbau", LightRing(size: 1, wait: 1, printing: 0.6)), ("ruht80", LightRing(size: 1, sea: 1)), ("arbeitet80", LightRing(size: 1, work: 1, sea: 1)),
            ("arbeitet95", LightRing(size: 1, work: 1, sea: 2)), ("braucht95", LightRing(size: 1, wait: 1, sea: 2))].map { ($0.0, $0.1, 3) })
        for size in [92, 46, 25] as [CGFloat] {
            let px = Int(size * 2)
            guard let g = CGContext(data: nil, width: px * cells.count, height: px * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            for (i, (name, cell, after)) in cells.enumerated() {
                var r = cell; r.size = size
                let v = RingLayerView(frame: .zero)
                v.ring = r
                let at = CACurrentMediaTime() + after
                guard let live = v.picture(at: at, scale: 2) else { print("kein Bild"); return }
                r.time = v.breathing ? at - v.breathStart : at.truncatingRemainder(dividingBy: 2 * .pi / RingLook.turnSpeed)
                let p = ImageRenderer(content: r.background(Color.black)); p.scale = 2
                guard let drawn = p.cgImage else { return }
                g.draw(drawn, in: CGRect(x: i * px, y: px, width: px, height: px)); g.draw(live, in: CGRect(x: i * px, y: 0, width: px, height: px))
                let (a, b) = (LayoutCheck.Pixels(drawn), LayoutCheck.Pixels(live))
                var sum = 0, most = 0
                if let a, let b { for y in 0..<px { for x in 0..<px {
                    let (p, q) = (a.rgb(x, y), b.rgb(x, y)), e = max(abs(p.0 - q.0), abs(p.1 - q.1), abs(p.2 - q.2)); sum += e; most = max(most, e)
                } } }
                print(String(format: "%3.0f pt  %@  Mittel %.2f  größte %d (von 255)", size, name.padding(toLength: 12, withPad: " ", startingAt: 0), Double(sum) / Double(px * px), most))
            }
            if let image = g.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("vergleich-\(Int(size)).png")) }
        }
    }

    /// Selbsttest: Die Lagen sehen aus wie der gemalte Ring, und der Aufbau wächst stetig in eine Richtung.
    @MainActor static func selfTest() -> [String] {
        guard MTLCreateSystemDefaultDevice() != nil else { return [] }
        var bad: [String] = []
        func pixels(_ r: LightRing) -> (LayoutCheck.Pixels, Double, Bool)? {
            let v = RingLayerView(frame: .zero), at = CACurrentMediaTime() + 3
            v.ring = r
            guard let p = v.picture(at: at, scale: 2).flatMap(LayoutCheck.Pixels.init) else { return nil }
            return (p, v.breathing ? at - v.breathStart : at.truncatingRemainder(dividingBy: 2 * .pi / RingLook.turnSpeed), v.breathing)
        }
        for (name, ring) in [("ruht", LightRing(size: 46)), ("arbeitet", LightRing(size: 46, work: 1)), ("Plan", LightRing(size: 46, work: 1, plan: 0.4, planned: 1)),
                             ("braucht dich", LightRing(size: 46, wait: 1)), ("klein", LightRing(size: 25, work: 1))] {
            guard let (live, time, _) = pixels(ring) else { bad.append("Ring: Lagen „\(name)“ ergeben kein Bild"); continue }
            var r = ring; r.time = time
            let p = ImageRenderer(content: r.background(Color.black)); p.scale = 2
            guard let drawn = p.cgImage.flatMap(LayoutCheck.Pixels.init) else { continue }
            var sum = 0
            for y in 0..<live.h { for x in 0..<live.w { sum += abs(live.lum(x, y) - drawn.lum(x, y)) } }
            let mean = Double(sum) / Double(live.w * live.h)
            if mean > 3 { bad.append("Ring: Lagen „\(name)“ weichen vom gemalten Ring ab (Mittel \(String(format: "%.1f", mean)) Stufen)") }
        }
        // „Braucht dich“ bleibt in jedem Augenblick zu sehen, und der Atem beginnt als voller Ring.
        let dimmest = (0..<420).map { t in (0...1).map { LightRing.breathRing($0, Double(t) / 100, rd: 1, thick: 0.24).alpha }.max() ?? 0 }.min() ?? 0
        if dimmest < 0.3 { bad.append("Ring: „braucht dich“ wird beim Atmen zu dunkel (\(String(format: "%.2f", dimmest)))") }
        if LightRing.breathLight(0) < 0.999 { bad.append("Ring: Der Atem beginnt nicht als voller Ring") }
        // Helligkeit auf dem Ring, aufgebaut in 20 Schritten: nie weniger, nie mehr als ein Zehntel auf einmal.
        var light: [Double] = []
        for i in 0...20 {
            guard let (p, _, _) = pixels(LightRing(size: 92, wait: 0, printing: Double(i) / 20)) else { return bad }
            let r = 0.40 * 92.0, sum = (0..<180).reduce(0) { s, k in
                let a = Double(k) / 180 * 2 * .pi
                return s + p.lum(Int(92 + sin(a) * r), Int(92 - cos(a) * r))
            }
            light.append(Double(sum))
        }
        let span = light[20] - light[0], steps = zip(light.dropFirst(), light).map { ($0 - $1) / max(span, 1) }
        if span < 1000 || steps.contains(where: { $0 < -0.005 || $0 > 0.1 }) { bad.append("Ring: Aufbau wächst nicht stetig (\(steps.map { String(format: "%.2f", $0) }.joined(separator: " ")))") }
        return bad
    }
}
