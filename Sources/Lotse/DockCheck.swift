import AppKit
import SwiftUI

/// Misst die Pillen am Dock im gezeichneten Bild nach: Hält der Inhalt bei jeder Dock-Höhe Abstand zum Rand, steht er mittig?
/// Gezeichnet wird die echte Ansicht auf einfarbiger Fläche (`LayoutProbe`). Das Probebild schneidet am Pillenrand nicht ab,
/// deshalb sieht die Messung auch, was am Bildschirm abgeschnitten wäre. Teil von `--selftest`, Tabelle mit `--dock-report`.
@MainActor enum DockCheck {
    static let heights: [CGFloat] = [36, 40, 46, 52, 60, 70, 80]
    /// Mindestabstand von Ringen, Lichtpunkten und Schrift zum Rand der Pille.
    static let edge = 6.0
    private static let pad: CGFloat = 40, scale: CGFloat = 4

    /// Abstände zum Rand der Pille in pt; negativ = steht über.
    struct Gaps {
        var left, right, top, bottom: Double
        var least: Double { min(left, right, top, bottom) }
        var text: String { [left, right, top, bottom].map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") }.joined(separator: " / ") }
    }

    /// Fester Zeitpunkt (heute Mittag), damit das Ergebnis nicht von der Uhrzeit abhängt.
    /// `day` 1 = „frei morgen 20:00“ (breiteste Zeile in Geist), 3 = „frei Mo 20:00“ o. ä. (ohne Unterlänge).
    static func usage(_ percent: [Double], day: Int = 1, missing: Bool = false, login: Bool = false) -> IslandModel {
        let m = IslandModel(persist: false), cal = Calendar.current
        m.now = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let reset = cal.date(bySettingHour: 20, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: m.now)!)!
        m.limits = missing || login ? [] : zip(["5 Stunden", "Woche", "Woche (nur Fable)"], percent).map { UsageLimit(label: $0, percent: $1, resets: reset) }
        m.usageHint = login ? "neu anmelden" : ""
        return m
    }

    /// Dieselbe Rechnung wie das Fenster. `room`: freier Platz neben dem Dock.
    static func width(_ m: IslandModel, height: CGFloat, narrow: Bool = false, room: CGFloat = .infinity) -> CGFloat {
        UsagePlan(m).width(height: height, room: narrow ? 0 : room)
    }

    static func draw<V: View>(_ v: V, width: CGFloat, height: CGFloat) -> LayoutCheck.Pixels? {
        let before = LayoutProbe.active
        LayoutProbe.active = true
        defer { LayoutProbe.active = before }
        let r = ImageRenderer(content: v.frame(width: width, height: height).padding(pad).background(LayoutProbe.surface).environment(\.colorScheme, .dark))
        r.scale = scale
        return r.cgImage.flatMap { LayoutCheck.Pixels($0) }
    }

    /// Wie weit ein Pixel vom Blau der Fläche abweicht (0…255).
    private static func ink(_ p: LayoutCheck.Pixels, _ x: Int, _ y: Int) -> Int { let (r, g, _) = p.rgb(x, y); return max(r, g) }

    /// Kante des Inhalts ab Stärke `min` in den Spalten `cols` (Pixel), als Abstand zum Pillenrand.
    static func gaps(_ p: LayoutCheck.Pixels, width: CGFloat, height: CGFloat, min level: Int, cols: Range<Int>? = nil, rows: Range<Int>? = nil) -> Gaps? {
        var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
        for y in rows ?? 0..<p.h { for x in cols ?? 0..<p.w where ink(p, x, y) >= level {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        } }
        guard x1 >= 0 else { return nil }
        func pt(_ v: Int) -> Double { Double(v) / Double(scale) }
        return Gaps(left: pt(x0) - pad, right: pad + width - pt(x1 + 1), top: pt(y0) - pad, bottom: pad + height - pt(y1 + 1))
    }

    /// Kleinster Abstand des Inhalts zur Form der Pille samt runden Ecken: Um so viel lässt sie sich verkleinern, ohne ihn zu schneiden.
    /// Das Rechteck allein sieht nicht, wenn eine Zeile unten in die Rundung läuft. −1 = steht über.
    static func inside(_ p: LayoutCheck.Pixels, width: CGFloat, height: CGFloat, min level: Int) -> Double {
        var pts: [CGPoint] = []
        for y in 0..<p.h {      // je Zeile zählen nur die äußersten Punkte
            guard let a = (0..<p.w).first(where: { ink(p, $0, y) >= level }), let b = (0..<p.w).last(where: { ink(p, $0, y) >= level }) else { continue }
            pts += [a, b].map { CGPoint(x: (CGFloat($0) + 0.5) / scale - pad, y: (CGFloat(y) + 0.5) / scale - pad) }
        }
        let shape = RoundedRectangle(cornerRadius: DockSpot.radius(height: height), style: .continuous), box = CGRect(x: 0, y: 0, width: width, height: height)
        func fits(_ d: Double) -> Bool { let c = shape.inset(by: d).path(in: box).cgPath; return pts.allSatisfy { c.contains($0) } }
        guard fits(0) else { return -1 }
        return stride(from: 0.25, through: Double(height) / 2 - 1, by: 0.25).prefix { fits($0) }.last ?? 0
    }

    /// Zusammenhängende Stücke mit Inhalt; Lücken unter `gap` pt zählen als verbunden (Wortabstände).
    private static func runs(_ n: Int, gap: CGFloat, _ hit: (Int) -> Bool) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for i in 0..<n where hit(i) {
            if let l = out.last, CGFloat(i - l.upperBound) < gap * scale { out[out.count - 1] = l.lowerBound..<i + 1 } else { out.append(i..<i + 1) }
        }
        return out
    }
    static func columns(_ p: LayoutCheck.Pixels, gap: CGFloat) -> [Range<Int>] {
        runs(p.w, gap: gap) { x in (0..<p.h).contains { ink(p, x, $0) >= 30 } }
    }
    static func lines(_ p: LayoutCheck.Pixels, cols: Range<Int>) -> [Range<Int>] {
        runs(p.h, gap: 0.5) { y in cols.contains { ink(p, $0, y) >= 60 } }
    }

    struct Result {
        var solid: Gaps            // Ringe, Punkte und Schrift zusammen
        var ring: Gaps, dot: Gaps, glow: Gaps
        var text: [Gaps]           // Zeilen von oben nach unten
        var center: Double         // Mitte des Inhalts gegen die Mitte der Pille, + = zu tief
        var shape: Double, glowShape: Double   // Abstand zur gerundeten Form: Ringe und Schrift, Schein
        var between: Double        // kleinster Abstand zweier Spalten
    }

    static func measure(height h: CGFloat, narrow: Bool, percent: [Double], day: Int = 1) -> Result? {
        // Breite des ruhigen Bilds: Knappe Werte (100 %) haben andere Texte, aber dieselbe längste Zeile.
        let w = width(usage([42, 42, 42], day: day), height: h, narrow: narrow)
        func shot(_ m: IslandModel) -> LayoutCheck.Pixels? { draw(DockUsageView(model: m), width: width(m, height: h, narrow: narrow), height: h) }
        // Der Schein liegt nur bei knappen Werten an: Die Kanten von Ring und Schrift kommen deshalb aus einem ruhigen Bild
        // (42 %: Der Hof des Lichtpunkts bleibt dort innerhalb der Ringkante; er zählt wie der Schein, der Kern wie der Ring).
        guard let still = shot(usage([42, 42, 42], day: day)), let full = shot(usage(percent, day: day)),
              let all = gaps(still, width: w, height: h, min: 30) else { return nil }
        let cols = columns(still, gap: narrow ? 4 : 5)
        let rings = narrow ? cols : stride(from: 0, to: cols.count, by: 2).map { cols[$0] }
        let texts = narrow ? cols : stride(from: 1, to: cols.count, by: 2).map { cols[$0] }
        guard let first = rings.first, let last = rings.last, let t0 = texts.first, let t1 = texts.last else { return nil }
        // Schmal liegt der Name unter dem Ring: am ersten senkrechten Einschnitt trennen.
        let parts = runs(still.h, gap: 0.5) { y in first.contains { ink(still, $0, y) >= 30 } }
        guard let ringRows = parts.first else { return nil }
        let ring = gaps(still, width: w, height: h, min: 30, cols: first.lowerBound..<last.upperBound, rows: ringRows)
        // Lichtpunkt: der helle Kern, an allen vier Stellen der Bahn.
        var dots: [Gaps] = []
        for v in [2.0, 25, 50, 75] {
            guard let p = shot(usage([v, v, v], day: day)) else { continue }
            for c in rings {
                let r = max(0, c.lowerBound - 12)..<min(p.w, c.upperBound + 12)
                if let g = cream(p, width: w, height: h, cols: r, rows: ringRows) { dots.append(g) }
            }
        }
        var text: [Gaps] = []
        let rows = narrow ? Array(parts.dropFirst()) : lines(still, cols: t0)
        for r in rows { if let g = gaps(still, width: w, height: h, min: 60, cols: t0.lowerBound..<t1.upperBound, rows: r) { text.append(g) } }
        guard let ring, let dot = join(dots), let glow = gaps(full, width: w, height: h, min: 5) else { return nil }
        let gapsBetween = zip(narrow ? cols : texts, narrow ? Array(cols.dropFirst()) : Array(rings.dropFirst())).map { Double($1.lowerBound - $0.upperBound) / Double(scale) }
        return Result(solid: join([all, dot])!, ring: ring, dot: dot, glow: glow, text: text, center: (all.top - all.bottom) / 2,
                      shape: inside(still, width: w, height: h, min: 30), glowShape: inside(full, width: w, height: h, min: 5), between: gapsBetween.min() ?? 0)
    }

    private static func join(_ g: [Gaps]) -> Gaps? {
        guard var a = g.first else { return nil }
        for b in g.dropFirst() { a = Gaps(left: min(a.left, b.left), right: min(a.right, b.right), top: min(a.top, b.top), bottom: min(a.bottom, b.bottom)) }
        return a
    }

    /// Der cremefarbene Kern des Lichtpunkts: hell in Rot und Grün, in den Zeilen des Rings.
    private static func cream(_ p: LayoutCheck.Pixels, width: CGFloat, height: CGFloat, cols: Range<Int>, rows: Range<Int>) -> Gaps? {
        var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
        for y in rows { for x in cols { let (r, g, _) = p.rgb(x, y); if r >= 215, g >= 205 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
        guard x1 >= 0 else { return nil }
        func pt(_ v: Int) -> Double { Double(v) / Double(scale) }
        return Gaps(left: pt(x0) - pad, right: pad + width - pt(x1 + 1), top: pt(y0) - pad, bottom: pad + height - pt(y1 + 1))
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        for narrow in [false, true] { for h in heights {
            let name = "Nutzung am Dock \(Int(h)) pt \(narrow ? "schmal" : "breit")"
            guard let r = measure(height: h, narrow: narrow, percent: [100, 100, 100]) else { out.append("\(name): nicht messbar"); continue }
            if r.solid.least < edge { out.append("\(name): Abstand links / rechts / oben / unten \(r.solid.text) pt, mindestens \(Int(edge))") }
            if r.shape < edge { out.append("\(name): \(r.shape) pt bis zur runden Ecke, mindestens \(Int(edge))") }
            if r.glowShape < 0 { out.append("\(name): Schein ragt über die runde Ecke") }
            if r.glow.least < 0 { out.append("\(name): Schein abgeschnitten, \(r.glow.text) pt") }
            if r.between < edge { out.append("\(name): Spalten nur \(r.between) pt auseinander") }
            // Mitte an Zeilen ohne Unterlänge („frei Mo 20:00“): von der Versalhöhe bis zur Grundlinie.
            if let c = measure(height: h, narrow: narrow, percent: [42, 42, 42], day: 3), abs(c.center) > 0.5 {
                out.append("\(name): Inhalt \(c.center) pt außer der Mitte")
            }
            let login = usage([], login: true), lw = width(login, height: h, narrow: narrow)
            if let p = draw(DockUsageView(model: login), width: lw, height: h),
               let g = gaps(p, width: lw, height: h, min: 60), g.least < edge || (!narrow && abs(g.left - g.right) > 3) {
                out.append("\(name), Anmelden: Abstand \(g.text) pt, mindestens \(Int(edge)) und breit links wie rechts")
            }
        } }
        return out + spacingTest() + glideTest() + shelfTest() + eventTest() + lipTest()
    }

    /// Textfälle der Nutzung: Tage bis zum Ende je Fenster, 0 = heute, nil = Wert fehlt.
    static let cases: [(name: String, days: [Int?])] = [("kurz", [0, 0, 0]), ("gemischt", [0, 3, 1]), ("längste", [longest, longest, longest]), ("Wert fehlt", [nil, 3, 3])]

    /// Tag mit der breitesten Zeile: „frei morgen 20:00“. Englisch steht immer der Wochentag, am breitesten ist einer davon („resets Wed 20:00“).
    static let longest = Lang.english ? (1...7).max { firstColumn($0) < firstColumn($1) }! : 1
    private static func firstColumn(_ day: Int) -> CGFloat { UsagePlan(usage([42, 42, 42], day: day)).columns(height: 70)[0] }

    static func usage(days: [Int?], percent: Double = 42) -> IslandModel {
        let m = usage([percent, percent, percent], day: 0), one = m.limits[0].resets!
        m.limits = zip(m.limits, days).compactMap { l, d in
            d.map { UsageLimit(label: l.label, percent: percent, resets: Calendar.current.date(byAdding: .day, value: $0, to: one)) } }
        return m
    }

    /// Ränder links und rechts und die sichtbaren Lücken: vom Ende eines Textes bis zum nächsten Ring.
    static func spacing(_ m: IslandModel, height h: CGFloat, room: CGFloat = .infinity) -> (left: Double, right: Double, between: [Double])? {
        let w = width(m, height: h, room: room)
        guard let p = draw(DockUsageView(model: m), width: w, height: h), let g = gaps(p, width: w, height: h, min: 30) else { return nil }
        let c = columns(p, gap: 5)
        guard c.count == 6 else { return nil }     // Ring, Text, Ring, Text, Ring, Text
        return (g.left, g.right, [1, 3].map { Double(c[$0 + 1].lowerBound - c[$0].upperBound) / Double(scale) })
    }

    static func spacingTest() -> [String] {
        var out: [String] = []
        let near = 0.5
        for h in heights { for c in cases {
            let name = "Nutzung am Dock \(Int(h)) pt, \(c.name)", m = usage(days: c.days)
            guard let s = spacing(m, height: h) else { out.append("\(name): Lücken nicht messbar"); continue }
            let side = Double(UsageFit(height: h, narrow: false).inset(height: h, narrow: false))
            if s.between.contains(where: { abs($0 - Double(UsageFit.gap)) > near }) { out.append("\(name): Lücken \(s.between) statt \(UsageFit.gap) pt") }
            if abs(s.left - side) > near || s.right < side - near || s.right > side + 1 { out.append("\(name): Rand \(s.left) / \(s.right) statt \(side) pt") }
        } }
        // Knapper Platz: erst schrumpfen die Lücken bis 12, dann kommt die schmale Fassung. Ob breit oder schmal, hängt nur am Platz.
        let long = usage(days: [longest, longest, longest]), full = width(long, height: 70), least = full - 2 * (UsageFit.gap - UsageFit.tightGap)
        for room in stride(from: least, through: full, by: 4) {
            let w = width(long, height: 70, room: room)
            guard w == min(room, full), let s = spacing(long, height: 70, room: room) else { out.append("Nutzung am Dock, \(room) pt Platz: Breite \(w)"); continue }
            if s.between.min()! < Double(UsageFit.tightGap) - near { out.append("Nutzung am Dock, \(room) pt Platz: Lücke \(s.between)") }
        }
        for c in cases {
            let m = usage(days: c.days)
            if width(m, height: 70, room: least - 1) != DockSpot.narrowWidth || width(m, height: 70, room: least) <= DockSpot.narrowWidth {
                out.append("Nutzung am Dock, \(c.name): Wechsel zwischen breit und schmal hängt am Text")
            }
        }
        return out
    }

    /// Fünf Kacheln aus Programmen und Bildern, dazu `more` weitere. nil: Ein Bestandteil von macOS fehlt.
    static func shelf(more: Int = 0) -> IslandModel? {
        let m = IslandModel(persist: false), solid = "/System/Library/Desktop Pictures/Solid Colors/"
        var paths = ["/System/Applications/Calendar.app", solid + "Teal.png", "/System/Applications/Notes.app", "/System/Applications/Reminders.app", solid + "Silver.png"]
        guard paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) else { return nil }
        paths += (0..<more).map { "/weitere/\($0)" }
        m.shelf = paths.map { ShelfItem(url: URL(fileURLWithPath: $0), added: Date()) }
        return m
    }

    /// Ablage: Rand rundum und die Lücken zwischen allem, was darin steht. Dunkle Symbole zählen mit (`veil`), ihr weicher Schatten nicht.
    static func shelfSpacing(_ m: IslandModel, height h: CGFloat) -> (edge: Gaps, between: [Double])? {
        let w = DockShelfLayout.width(count: m.shelf.count, height: h)
        func veil(_ p: LayoutCheck.Pixels, _ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return max(r, g, 255 - b) >= 120 }
        guard let p = draw(DockShelfView(model: m), width: w, height: h) else { return nil }
        let c = runs(p.w, gap: 3) { x in (0..<p.h).contains { veil(p, x, $0) } }
        guard let l = c.first, let r = c.last, let top = (0..<p.h).first(where: { y in (0..<p.w).contains { veil(p, $0, y) } }),
              let low = (0..<p.h).last(where: { y in (0..<p.w).contains { veil(p, $0, y) } }) else { return nil }
        func pt(_ v: Int) -> Double { Double(v) / Double(scale) }
        return (Gaps(left: pt(l.lowerBound) - pad, right: pad + w - pt(r.upperBound), top: pt(top) - pad, bottom: pad + h - pt(low + 1)),
                zip(c, c.dropFirst()).map { pt($1.lowerBound - $0.upperBound) })
    }

    static func shelfTest() -> [String] {
        var out: [String] = []
        for h in heights { for more in [0, 2, 12] {
            guard let m = shelf(more: more) else { break }
            let name = "Ablage am Dock \(Int(h)) pt\(more > 0 ? ", +\(more)" : "")", side = Double(DockShelfLayout.padding(h))
            guard let s = shelfSpacing(m, height: h) else { out.append("\(name): nicht messbar"); continue }
            if [s.edge.left, s.edge.right, s.edge.top, s.edge.bottom].contains(where: { abs($0 - side) > 1 }) { out.append("\(name): Rand \(s.edge.text) statt \(side) pt") }
            if s.between.count != (more > 0 ? 5 : 4) || s.between.contains(where: { abs($0 - Double(DockShelfLayout.spacing)) > 1 }) { out.append("\(name): Lücken \(s.between) statt \(DockShelfLayout.spacing) pt") }
        } }
        return out
    }

    /// Termin am Dock an einem festen Tag, damit Wochentag und Ziffern nicht vom Datum des Tests abhängen.
    static func event(day: Int, title: String?) -> IslandModel {
        let m = usage([42, 42, 42])
        m.now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: day, hour: 12))!
        m.events = title.map { [CalEvent(id: "1", title: $0, start: m.now.addingTimeInterval(120), end: m.now.addingTimeInterval(4200), color: .orange, joinURL: URL(string: "https://zoom.us/j/1"))] } ?? []
        return m
    }

    /// Ränder der Pille und die Lage des Datumsblocks (Wochentag und Zahl) darin.
    static func eventSpacing(_ m: IslandModel, height h: CGFloat, narrow: Bool) -> (edge: Gaps, day: Gaps)? {
        let w = narrow ? DockSpot.narrowWidth : DockSpot.width
        guard let p = draw(DockEventView(model: m, narrow: narrow), width: w, height: h), let g = gaps(p, width: w, height: h, min: 60),
              let first = columns(p, gap: 5).first, let day = gaps(p, width: w, height: h, min: 60, cols: first) else { return nil }
        return (g, day)
    }

    static func eventTest() -> [String] {
        var out: [String] = []
        for narrow in [false, true] { for h in heights { for day in [4, 11, 26] { for title in ["Abstimmung", nil] {     // MO 4, MO 11, DI 26
            let name = "Termin am Dock \(Int(h)) pt \(narrow ? "schmal" : "breit"), Tag \(day)\(title == nil ? ", leer" : "")"
            guard let s = eventSpacing(event(day: day, title: title), height: h, narrow: narrow) else { out.append("\(name): nicht messbar"); continue }
            if abs(s.day.top - s.day.bottom) > 1 { out.append("\(name): Datum oben \(s.day.top), unten \(s.day.bottom) pt") }
            let left = narrow ? 12 : Double(DockSpot.inset(height: h, content: 34)), right = narrow ? 12 : Double(DockSpot.inset(height: h, content: 28))
            // Ziffern haben links bis 2 pt eigene Luft („11“).
            if s.edge.left < left - 0.5 || s.edge.left > left + 2.5 { out.append("\(name): Rand links \(s.edge.left) statt \(left) pt") }
            if title != nil, abs(s.edge.right - right) > 0.5 { out.append("\(name): Rand rechts \(s.edge.right) statt \(right) pt") }
        } } } }
        return out
    }

    /// Unterwegs zwischen zwei Texten: nichts ragt über den Rand, die Breite läuft in eine Richtung und endet genau am Ziel.
    static func glideTest() -> [String] {
        var out: [String] = []
        func step(_ m: IslandModel) -> UsageGlide.Step { let p = UsagePlan(m); return .init(plan: p, columns: p.login ? [] : p.columns(height: 70)) }
        let short = usage(days: [0, 0, 0]), long = usage(days: [1, 1, 1]), mixed = usage(days: [1, 0, 3]), login = usage([], login: true)
        for (name, a, b) in [("kurz → lang", short, long), ("lang → kurz", long, short), ("gemischt", mixed, long), ("Anmelden → Werte", login, long), ("Werte → Anmelden", long, login)] {
            let wa = width(a, height: 70), wb = width(b, height: 70), g = UsageGlide(from: step(a), to: step(b), widths: (wa, wb))
            var last = wa
            for k in stride(from: 0.0, through: 1, by: 0.125) {
                let s = g.at(k), w = s.width?.rounded() ?? s.plan.width(height: 70, room: .infinity, columns: s.columns)
                if (w - last) * (wb - wa) < 0 { out.append("Nutzung am Dock, \(name): Breite läuft bei \(k) zurück") }
                last = w
                guard let p = draw(DockUsageView(flow: UsageFlow(s)), width: w, height: 70), let e = gaps(p, width: w, height: 70, min: 60) else { continue }
                if min(e.left, e.right) < 15 { out.append("Nutzung am Dock, \(name) bei \(k): Rand \(e.left) / \(e.right) pt") }
            }
            if last != wb { out.append("Nutzung am Dock, \(name): endet bei \(last) statt \(wb) pt") }
        }
        return out
    }

    /// Licht am Fortschritt der Musik-Lippe: Kern innerhalb des Balkens, Schein innerhalb der Lippe. Abstände des Kerns zum Balken,
    /// des Scheins zum Rand des Menüs (oben und unten: zum Balken).
    static func lip(_ share: Double, playing: Bool = true) -> (core: Gaps, glow: Gaps)? {
        let w = LipSpot.menuSize.width - 2 * LipSpot.menuPad, h = LipSpot.barHeight
        guard let p = draw(LipProgress(progress: share, playing: playing), width: w, height: h),
              let core = cream(p, width: w, height: h, cols: 0..<p.w, rows: 0..<p.h), var glow = gaps(p, width: w, height: h, min: 3) else { return nil }
        glow.left += LipSpot.menuPad; glow.right += LipSpot.menuPad
        return (core, glow)
    }

    static func lipTest() -> [String] {
        var out: [String] = []
        for v in [0, 0.02, 0.5, 0.98, 1] {
            let name = "Musik-Lippe, Licht bei \(Int(v * 100)) %"
            guard let r = lip(v) else { out.append("\(name): fehlt"); continue }
            if r.core.least < 0 { out.append("\(name): Kern ragt über den Balken, \(r.core.text) pt") }
            if min(r.glow.left, r.glow.right) < 6 { out.append("\(name): Schein zu nah am Rand der Lippe, \(r.glow.text) pt") }
            // Seitlich symmetrisch um den Kern, auch an den Balkenenden: sonst wäre der Schein abgeschnitten.
            if min(r.glow.top, r.glow.bottom) > -4 || abs(r.glow.top - r.glow.bottom) > 0.5 { out.append("\(name): Schein abgeschnitten, \(r.glow.text) pt") }
        }
        return out
    }

    /// `--dock-report`: Tabelle links / rechts / oben / unten je Teil.
    static func report() {
        for (label, percent) in [("normal", [16.0, 28, 2]), ("knapp", [100.0, 97, 85])] { for narrow in [false, true] { for h in heights {
            guard let r = measure(height: h, narrow: narrow, percent: percent) else { print("\(label) \(Int(h)): nicht messbar"); continue }
            let c = measure(height: h, narrow: narrow, percent: percent, day: 3)?.center ?? .nan
            print("\(label) \(narrow ? "schmal" : "breit") \(Int(h))\talles \(r.solid.text)\tRing \(r.ring.text)\tPunkt \(r.dot.text)\tSchein \(r.glow.text)\t"
                + r.text.enumerated().map { "Zeile\($0.offset + 1) \($0.element.text)" }.joined(separator: "\t") + "\tForm \(r.shape) Schein \(r.glowShape)\tMitte \(c)\tSpalten \(r.between)")
        } } }
        for narrow in [false, true] { for h in heights {
            let login = usage([], login: true), lw = width(login, height: h, narrow: narrow)
            if let p = draw(DockUsageView(model: login), width: lw, height: h),
               let g = gaps(p, width: lw, height: h, min: 60) { print("Anmelden \(narrow ? "schmal" : "breit") \(Int(h))\talles \(g.text)") }
        } }
        for h in heights { for c in cases {
            let m = usage(days: c.days)
            if let s = spacing(m, height: h) { print("Lücken \(c.name) \(Int(h))\tBreite \(width(m, height: h))\tLücken \(s.between)\tRand \(s.left) / \(s.right)") }
        } }
        for narrow in [false, true] { for h in heights { for day in [4, 11, 26] {
            if let s = eventSpacing(event(day: day, title: "Abstimmung"), height: h, narrow: narrow) {
                print("Datum \(day) \(narrow ? "schmal" : "breit") \(Int(h))\tPille \(s.edge.text)\tDatum oben \(s.day.top) unten \(s.day.bottom)")
            }
        } } }
        for h in heights { for more in [0, 2, 12] {
            if let m = shelf(more: more), let s = shelfSpacing(m, height: h) { print("Ablage +\(more) \(Int(h))\tRand \(s.edge.text)\tLücken \(s.between)") }
        } }
        for v in [0, 0.02, 0.5, 0.98, 1] {
            if let r = lip(v) { print("Lippe \(Int(v * 100)) %\tKern zum Balken \(r.core.text)\tSchein zum Menürand \(r.glow.text)") }
        }
        // Termin links vom Dock: nur messen.
        for narrow in [false, true] { for h in heights {
            let m = usage([42, 42, 42]), w = narrow ? DockSpot.narrowWidth : DockSpot.width
            m.events = [CalEvent(id: "1", title: "Abstimmung Kampagnenplanung Frühjahr", start: m.now.addingTimeInterval(600), end: m.now.addingTimeInterval(4200),
                                 color: .orange, joinURL: URL(string: "https://zoom.us/j/1"))]
            if let p = draw(DockEventView(model: m, narrow: narrow), width: w, height: h), let g = gaps(p, width: w, height: h, min: 60) {
                print("Termin \(narrow ? "schmal" : "breit") \(Int(h))\talles \(g.text)\tMitte \((g.top - g.bottom) / 2)")
            }
        } }
    }
}
