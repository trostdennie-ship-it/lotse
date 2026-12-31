import AppKit
import SwiftUI

/// Prüft die Abstände in den echten Ansichten, nicht nur die Zahlen im Code: Jede Insel-Ansicht wird gezeichnet
/// (Maßstab 1, 1 Pixel = 1 pt) und ausgemessen. Links, rechts, unten und diagonal in den unteren Ecken muss der
/// Inhalt `Raster.edge` vom Rand der Fläche halten. Diagonal zählt, weil zu kleine oder zu große Radien genau dort
/// auffallen: Karten- und Inselecken müssen konzentrisch sein. Teil von `--selftest`.
@MainActor enum LayoutCheck {
    static let modes = ["multi", "cloud", "cloud-offen", "work", "week", "forecast", "mix", "stow", "transcript", "rec", "home-ask", "hint-calendar", "hint-accessibility"]

    static func selfTest() -> [String] {
        var out: [String] = []
        for mode in modes {
            let (m, _) = Demo.build(mode: mode, notch: true)
            guard let img = render(m) else { out.append("Abstände \(mode): kein Bild"); continue }
            out += measure(img, mode: mode)
        }
        out += probeTest()
        out += cornerTest()
        out += edgeTest()
        out += lensTest()
        out += LensOrbit.selfTest()
        out += textTest()
        out += setupTest()
        out += liveHintTest()
        // Wo nicht gezeichnet werden kann (Systemglas, Musik-Menü): die Radien müssen konzentrisch sein.
        if Raster.islandRadius != Raster.cardRadius + Raster.edge { out.append("Abstände: Inselecken nicht konzentrisch zu den Karten") }
        // Am Notch endet die Insel mit der Menüleiste (MacBook: 38 pt Aussparung, 39 pt Menüleiste), sonst scheint dazwischen das Hintergrundbild durch.
        for (notch, menu, want) in [(CGFloat(38), CGFloat(39), CGFloat(39)), (38, 38, 38), (38, 0, 38), (32, 60, 32)]
        where IslandController.stripHeight(notch: notch, menu: menu) != want { out.append("Kopfzeile: Streifen bei \(notch)/\(menu) nicht \(want) pt hoch") }
        if LipSpot.menuRadius != LipSpot.itemRadius + LipSpot.menuPad { out.append("Abstände: Musik-Menü nicht konzentrisch") }
        if DockSpot.radius(height: 70) - DockShelfLayout.padding(70) != DockShelfLayout.tileRadius(70) {
            out.append("Abstände: Ablage-Kacheln nicht konzentrisch zum Dock-Glas")
        }
        return out
    }

    /// Die unteren Ecken der Inselform sind Kreisbögen, auf 0,1 pt genau. Die Bilder oben (Maßstab 1) sehen
    /// die 2 pt einer quadratischen Kurve nicht.
    static func cornerTest() -> [String] {
        var out: [String] = []
        let r = CGRect(x: 0, y: 0, width: 400, height: 300)
        for radius: CGFloat in [11, 13, 29, Raster.islandRadius] {
            let path = NotchShape(bottomRadius: radius).path(in: r).cgPath   // `Path.contains` rundet auf ganze Punkte
            let inset = NotchShape.earWidth + radius
            for (name, cx, dx) in [("links", r.minX + inset, CGFloat(-1)), ("rechts", r.maxX - inset, CGFloat(1))] {
                let round = stride(from: 0.0, through: 90, by: 5).allSatisfy { deg in
                    let a = deg * .pi / 180
                    func inside(_ d: CGFloat) -> Bool { path.contains(CGPoint(x: cx + dx * d * cos(a), y: r.maxY - radius + d * sin(a))) }
                    return inside(radius - 0.1) && !inside(radius + 0.1)
                }
                if !round { out.append("Inselecke \(name) (Radius \(Int(radius))) ist kein Kreisbogen") }
            }
        }
        return out
    }

    /// Kein Text der Kopfzeile wird gekürzt, solange die Insel noch breiter werden dürfte (520 pt). Am 26.12.2026 fehlten der kleinen
    /// Insel 8 pt, weil rechts ein leerer Platzhalter seinen Abstand behielt.
    static func textTest() -> [String] {
        var out: [String] = []
        var measured = [false: 0, true: 0]
        func check(_ name: String, demo: String? = nil, notch: Bool, _ change: (IslandModel) -> Void = { _ in }) {
            let (m, _) = Demo.build(mode: demo ?? "compact", notch: notch)
            if demo == nil { m.unread = 0; m.track = nil; m.events = []; m.asks = [] }
            change(m)
            var got: [String: CGFloat] = [:]
            TextFit.probe = { got[$0] = $1 }
            _ = render(m)
            TextFit.probe = nil
            measured[notch, default: 0] += got.count
            if got.isEmpty, !notch, !TopRow.status(for: m).text.isEmpty {   // am Notch steht der volle Text, wenn er in den Flügel passt
                out.append("Text \(name): nichts gemessen") }
            let full = m.mode == .compact && !notch && IslandView.compactWidth(m) >= 520
            for (text, width) in got where !full {
                let need = (text as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width
                if width < need - 0.5 { out.append("Text \(name) \(notch ? "mit" : "ohne") Notch gekürzt: „\(text)“ hat \(Int(width)) statt \(Int(ceil(need))) pt") }
            }
        }
        let ask = { (question: Bool) in Demo.build(mode: question ? "question" : "ask", notch: false).0.asks }
        for notch in [false, true] {
            for project in ["Lotse", "Retail Media Dashboard"] {
                func one(_ status: ClaudeSession.Status, plan: Bool = true, clock: Bool = true) -> (IslandModel) -> Void {
                    { m in
                        var s = m.sessions[0]; s.project = project; s.status = status
                        if !plan { s.planTotal = 0; s.planStep = ""; s.detail = "" }
                        if !clock { s.startedAt = nil }
                        m.sessions = [s]
                    }
                }
                check("braucht dich, \(project)", notch: notch, one(.waiting))
                check("fertig, \(project)", notch: notch, one(.done))
                check("zwei Sessions, eine wartet, \(project)", notch: notch) { m in one(.waiting)(m); m.sessions.append(ClaudeSession(id: "zwei", project: "Video", status: .working, message: "", updated: Date())) }
                check("arbeitet mit Plan, \(project)", notch: notch, one(.working))
                check("arbeitet ohne Plan, \(project)", notch: notch, one(.working, plan: false))
                check("arbeitet ohne Uhr, \(project)", notch: notch, one(.working, plan: false, clock: false))
                check("arbeitet, 2 Mitteilungen, \(project)", notch: notch) { m in one(.working)(m); m.unread = 2 }
                check("braucht dich, 12 Mitteilungen, \(project)", notch: notch) { m in one(.waiting)(m); m.unread = 12 }
                check("braucht dich, Besprechung, \(project)", notch: notch) { m in one(.waiting)(m); m.inCall = true }
                for q in [false, true] {
                    check(q ? "Frage, \(project)" : "wartet auf OK, \(project)", notch: notch) { m in
                        one(.waiting)(m); m.asks = ask(q); for i in m.asks.indices { m.asks[i].project = project }
                    }
                }
                for a in Agent.others {
                    check("\(a.name) arbeitet, \(project)", notch: notch) { m in one(.working, plan: false)(m); m.sessions[0].agent = a }
                    check("\(a.name) braucht dich, \(project)", notch: notch) { m in one(.waiting)(m); m.sessions[0].agent = a }
                    check("\(a.name) wartet auf OK, \(project)", notch: notch) { m in
                        one(.waiting)(m); m.sessions[0].agent = a
                        m.asks = ask(false); for i in m.asks.indices { m.asks[i].project = project; m.asks[i].agent = a }
                    }
                }
                check("zwei Sessions, \(project)", notch: notch) { m in one(.working)(m); m.sessions.append(ClaudeSession(id: "zwei", project: "Video", status: .working, message: "", updated: Date())) }
            }
            check("Musik", notch: notch) { $0.sessions = []; $0.track = Track(title: "Weightless", artist: "Marconi Union", isPlaying: true) }
            for mode in ["peek", "peek-system", "peek-cal", "peek-cal-long", "ask", "ask-risk", "ask-long", "question", "question-one", "question-one-long", "question-released", "question-later", "done", "done-plain", "done-app", "mail", "brief", "leave", "pay", "pay-many"] {
                check("Hinweis \(mode)", demo: mode, notch: notch)
            }
        }
        for notch in [false, true] where measured[notch, default: 0] < 20 {
            out.append("Text \(notch ? "mit" : "ohne") Notch: nur \(measured[notch, default: 0]) Texte gemessen")
        }
        if CommandLine.arguments.contains("--text-report") { print("Texte gemessen: ohne Notch \(measured[false]!), mit Notch \(measured[true]!)") }
        return out
    }

    /// Die Zeichen für Mail und Kopfhörer stehen genau in der Mitte ihrer Linse und halten rundum Abstand zur inneren Glaskante.
    /// Bei 8-facher Auflösung zählt der Umriss (0,07 pt). Bei 1x und 2x, wie auf dem Bildschirm, zählt der Schwerpunkt der Helligkeit
    /// (0,2 Pixel): Eine feste Schwelle übersieht halbe Pixel. Wie weit er von der Mitte des Umrisses liegt, sagt das 8-fache Bild
    /// (die Muscheln der Kopfhörer ziehen ihn nach unten).
    static func lensTest() -> [String] {
        var out: [String] = []
        for (symbol, size) in [("envelope", LensIcon.large), ("headphones", LensIcon.large), ("envelope", 24), ("headphones", 24)] {
            let mid = Double(size) / 2, name = "Linse \(symbol) \(Int(size)) pt"
            /// Schwerpunkt, Mitte des Umrisses und fernster Punkt, alles in pt ab der Mitte der Linse.
            func measure(_ k: Double) -> (light: CGPoint, box: CGPoint, far: Double)? {
                let r = ImageRenderer(content: LensGlyph(symbol: symbol, size: size).background(Color.black))
                r.scale = CGFloat(k)
                guard let p = r.cgImage.flatMap({ Pixels($0) }) else { return nil }
                var x0 = p.w, x1 = -1, y0 = p.h, y1 = -1, far = 0.0, sum = 0.0, sx = 0.0, sy = 0.0
                for y in 0..<p.h {
                    for x in 0..<p.w {
                        let v = p.rgb(x, y).0, dx = (Double(x) + 0.5) / k - mid, dy = (Double(y) + 0.5) / k - mid
                        sum += Double(v); sx += Double(v) * dx; sy += Double(v) * dy
                        guard v > 127 else { continue }
                        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y); far = max(far, hypot(dx, dy))
                    }
                }
                guard x1 >= 0 else { return nil }
                return (CGPoint(x: sx / sum, y: sy / sum), CGPoint(x: Double(x0 + x1 + 1) / 2 / k - mid, y: Double(y0 + y1 + 1) / 2 / k - mid), far)
            }
            guard let fine = measure(8) else { out.append("\(name): kein Zeichen"); continue }
            let room = mid * (1 - 0.075 / 0.74) - fine.far        // bis zur inneren Glaskante, siehe `LightRing.glass`
            var text = String(format: "8x: %.2f pt nach rechts, %.2f pt nach unten, %.1f pt Luft", fine.box.x, fine.box.y, room)
            var bad = abs(fine.box.x) > 0.07 || abs(fine.box.y) > 0.07 || room < 2       // gemessen wird in Schritten von 1/16 pt
            for k in [1.0, 2] {
                guard let m = measure(k) else { bad = true; text += "; \(Int(k))x: kein Zeichen"; continue }
                let dx = (m.light.x - fine.light.x + fine.box.x) * k, dy = (m.light.y - fine.light.y + fine.box.y) * k
                text += String(format: "; %.0fx: %.2f Pixel nach rechts, %.2f nach unten", k, dx, dy)
                if abs(dx) > 0.2 || abs(dy) > 0.2 { bad = true }
            }
            if CommandLine.arguments.contains("--text-report") { print("\(name): \(text)") }
            if bad { out.append("\(name): Zeichen nicht mittig oder zu groß (\(text))") }
        }
        return out
    }

    /// Karte und Sprechblase der Einrichtung: keine Zeile gekürzt, und das Claude-Limit färbt den Ring der Karte nicht.
    static func setupTest() -> [String] {
        var out: [String] = [], lines = 0, seen = Set<String>()
        func fits(_ name: String, _ draw: () -> Void) -> Bool {
            var short: [String: (CGFloat, CGFloat)] = [:]
            seen = []
            FitLine.probe = { lines += 1; seen.insert($0); if $1 < $2 - 0.5 { short[$0] = ($1, $2) } }
            draw()
            FitLine.probe = nil
            for (text, w) in short where !name.isEmpty { out.append("Text \(name) gekürzt: „\(text)“ hat \(Int(w.0)) statt \(Int(ceil(w.1))) pt") }
            return short.isEmpty
        }
        // Gegenprobe: Eine zu lange Zeile muss auffallen, sonst misst der Test nichts.
        if fits("", { _ = ImageRenderer(content: FitLine("Diese Zeile ist zu lang").frame(width: 40)).cgImage }) { out.append("Text Einrichtung: Gegenprobe schlägt nicht an") }
        for notch in [false, true] {
            for relearn in [false, true] {
                for g in SetupGap.allCases {
                    for done in [false, true] {
                        let (m, _) = Demo.build(mode: "hint-\(g.rawValue)", notch: notch)
                        m.setupRelearn = relearn; m.gapsDone = done ? [g] : []
                        _ = fits("Sprechblase \(g.rawValue)\(done ? ", erledigt" : "")\(relearn ? ", neue Signatur" : "") \(notch ? "mit" : "ohne") Notch") { _ = render(m) }
                        // Datums-Kachel und Sprechblase dürfen sich nicht widersprechen: „fehlt“ steht da genau so lange, wie etwas fehlt.
                        if g.isCalendar, seen.contains(L("Kalender fehlt", "No calendar")) == done { out.append("Datums-Kachel \(g.rawValue)\(done ? ", erledigt" : ""): „Kalender fehlt“ steht \(done ? "noch" : "nicht") da") }
                    }
                }
            }
            for g in SetupGap.allCases {
                for done in [false, true] {
                    let (m, _) = Demo.build(mode: "setup", notch: notch)
                    m.gaps = [g]; m.gapsDone = done ? [g] : []
                    _ = fits("Karte mit \(g.rawValue)\(done ? ", erledigt" : "") \(notch ? "mit" : "ohne") Notch") { _ = render(m) }
                    if seen.contains(g.solved) != done { out.append("Karte \(g.rawValue): „\(g.solved)“ \(done ? "fehlt neben dem Haken" : "steht da, obwohl der Punkt offen ist")") }
                }
            }
            for kind in SetupGap.allCases where kind.isCalendar {
                let (m, _) = Demo.build(mode: "setup", notch: notch)
                m.gaps = [.accessibility, kind, .notices, .hooks]
                _ = fits("Karte mit \(kind.rawValue) \(notch ? "mit" : "ohne") Notch") { _ = render(m) }
                m.gaps = [kind, .hooks]
                _ = fits("Karte mit \(kind.rawValue) und Claude \(notch ? "mit" : "ohne") Notch") { _ = render(m) }
            }
        }
        if lines < 200 { out.append("Text Einrichtung: nur \(lines) Zeilen gemessen") }

        // Unter der Kopfzeile (dort darf der kleine Ring warnen) sieht die Karte bei 10 und bei 97 % gleich aus.
        let cards = [10.0, 97.0].map { p -> Pixels? in
            let (m, _) = Demo.build(mode: "setup", notch: true)
            for i in m.limits.indices where m.limits[i].label == "5 Stunden" { m.limits[i].percent = p }
            return render(m).flatMap(Pixels.init)
        }
        if let a = cards[0], let b = cards[1], a.w == b.w {
            let from = 60 * a.w * 4
            if a.data[from...] != b.data[from...] { out.append("Karte der Einrichtung: Das Claude-Limit färbt den Ring") }
        } else { out.append("Karte der Einrichtung: kein Bild") }
        return out
    }

    /// Die Sprechblase in einem lebenden Fenster (es kommt nie auf den Schirm). Einzelbilder reichen hier nicht: Sie bauen die Ansicht neu
    /// auf und zeigen immer den richtigen Punkt. Am 26.12.2026 blieb nach „Später“ der alte stehen, obwohl das Modell schon weiter war.
    static func liveHintTest() -> [String] {
        func live(_ gaps: [SetupGap]) -> (IslandModel, NSWindow) {
            let (m, _) = Demo.build(mode: "hint-calendar", notch: false)
            m.gaps = gaps; m.gapsTest = true
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 720, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.backgroundColor = .black
            w.contentView = NSHostingView(rootView: HomeView(model: m).frame(width: 720, height: 600, alignment: .top))
            return (m, w)
        }
        /// Nur die Reihe der Sprechblase unter der 92 pt hohen Kachelleiste: Weiter unten bewegt sich der Ring.
        func hint(_ w: NSWindow) -> [UInt8] {
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            guard let v = w.contentView else { return [] }
            v.layoutSubtreeIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return [] }
            v.cacheDisplay(in: v.bounds, to: rep)
            guard let p = rep.cgImage.flatMap(Pixels.init) else { return [] }
            let k = max(1, p.w / 720)
            return Array(p.data[(102 * k * p.w * 4)..<(156 * k * p.w * 4)])
        }
        func apart(_ a: [UInt8], _ b: [UInt8]) -> Double {
            guard a.count == b.count, !a.isEmpty else { return .infinity }
            return Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count)
        }
        let (m, w) = live([.accessibility, .calendar])
        let first = hint(w)
        m.hintLater(.accessibility)
        let then = hint(w)
        let (m2, w2) = live([.accessibility, .calendar])
        m2.setupLater = [SetupGap.accessibility.topic]
        let want = hint(w2)
        let off = apart(then, want), base = apart(first, want)
        if CommandLine.arguments.contains("--text-report") { print("Sprechblase: vorher/Soll \(base), nach „Später“/Soll \(off)") }
        var out: [String] = []
        if base.isInfinite || base < 0.5 { out.append("Sprechblase im Fenster: Gegenprobe schlägt nicht an (\(base))") }
        if off > base / 10 { out.append("Sprechblase im Fenster: zeigt nach „Später“ nicht den nächsten Punkt (Abweichung \(off), vorher \(base))") }
        return out
    }

    static func render(_ m: IslandModel) -> CGImage? {
        let view = IslandView(model: m)
            .environment(\.displayScale, 1)
            .frame(width: 900, height: 1300)
            .background(Color(red: 1, green: 0, blue: 1))
        let r = ImageRenderer(content: view)
        r.scale = 1
        return r.cgImage
    }

    struct Pixels {
        let w: Int, h: Int, data: [UInt8]
        init?(_ img: CGImage) {
            w = img.width; h = img.height
            var d = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            data = d
        }
        func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) { let i = (y * w + x) * 4; return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2])) }
        /// Zur Insel gehört, was grau ist (der Hintergrund ist magenta, auch im Schatten).
        func island(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = rgb(x, y); return abs(r - g) < 25 && abs(b - g) < 25 }
        func lum(_ x: Int, _ y: Int) -> Int { let (r, g, b) = rgb(x, y); return (r + g + b) / 3 }
        /// Karten sind nur wenig heller als die Fläche (rund 9 bis 15 Stufen): verglichen wird mit der Fläche daneben (`base`).
        func content(_ x: Int, _ y: Int, over base: Int) -> Bool { island(x, y) && lum(x, y) > base + 6 }
    }

    static func mostCommon(_ v: [Int]) -> Int? { Dictionary(grouping: v, by: { $0 }).max { $0.value.count < $1.value.count }?.key }

    /// Erlaubt: genau `edge` oder 1 pt mehr (Kantenglättung am Inselrand).
    private static func ok(_ v: Int) -> Bool { v >= Int(Raster.edge) && v <= Int(Raster.edge) + 1 }

    /// Messwerte einer Ansicht in pt (häufigster Wert je Seite, Ecken diagonal).
    struct Values { var left: Int?, right: Int?, bottom: Int?, cornerL: Double?, cornerR: Double?, width: Int, height: Int }

    /// Für `--layout-report`: misst alle Insel-Ansichten und gibt die Werte aus, ohne zu bewerten.
    static func report(_ modes: [String]) {
        for mode in modes {
            let (m, _) = Demo.build(mode: mode, notch: true)
            guard let img = render(m) else { print("\(mode): kein Bild"); continue }
            var v = Values(left: nil, right: nil, bottom: nil, cornerL: nil, cornerR: nil, width: 0, height: 0)
            _ = measure(img, mode: mode, into: &v)
            func f(_ i: Int?) -> String { i.map(String.init) ?? "–" }
            func g(_ d: Double?) -> String { d.map { String(format: "%.1f", $0) } ?? "–" }
            print("\(mode)\tFläche \(v.width)×\(v.height)\tlinks \(f(v.left))\trechts \(f(v.right))\tunten \(f(v.bottom))\tEcke l \(g(v.cornerL))\tEcke r \(g(v.cornerR))")
        }
    }

    static func measure(_ img: CGImage, mode: String) -> [String] {
        var v = Values(left: nil, right: nil, bottom: nil, cornerL: nil, cornerR: nil, width: 0, height: 0)
        return measure(img, mode: mode, into: &v)
    }

    static func measure(_ img: CGImage, mode: String, into v: inout Values) -> [String] {
        guard let p = Pixels(img) else { return ["Abstände \(mode): Bild nicht lesbar"] }
        let mid = p.w / 2
        guard let bottom = (0..<p.h).last(where: { p.island(mid, $0) }), let top = (0..<p.h).first(where: { p.island(mid, $0) }) else {
            return ["Abstände \(mode): keine Insel"]
        }
        var left: [Int] = [], right: [Int] = [], under: [Int] = []
        for y in stride(from: top + 45, to: bottom - 20, by: 2) {
            guard let e = (0..<p.w).first(where: { p.island($0, y) }), let r = (0..<p.w).last(where: { p.island($0, y) }) else { continue }
            let base = p.lum(e + 6, y)
            if let c = (e + 2..<r).first(where: { p.content($0, y, over: base) }) { left.append(c - e) }
            if let c = stride(from: r - 2, to: e, by: -1).first(where: { p.content($0, y, over: base) }) { right.append(r - c) }
        }
        for x in stride(from: mid - 280, to: mid + 280, by: 5) {
            guard let b = (0..<p.h).last(where: { p.island(x, $0) }) else { continue }
            if let c = stride(from: b - 2, to: top, by: -1).first(where: { p.content(x, $0, over: p.lum(x, b - 6)) }) { under.append(b - c) }
        }
        var out: [String] = []
        v.left = mostCommon(left); v.right = mostCommon(right); v.bottom = mostCommon(under)
        v.height = bottom - top + 1
        for (name, vals) in [("links", left), ("rechts", right), ("unten", under)] {
            if let m = mostCommon(vals), !ok(m) { out.append("Abstände \(mode): \(name) \(m) pt statt \(Int(Raster.edge))") }
        }
        // Diagonal in den unteren Ecken: von der Ecke der Fläche im 45°-Winkel hinein bis zur ersten Karte.
        let y0 = bottom - 80
        if let e = (0..<p.w).first(where: { p.island($0, y0) }), let r = (0..<p.w).last(where: { p.island($0, y0) }) {
            v.width = r - e + 1
            for (name, sx, dx) in [("unten links", e, 1), ("unten rechts", r, -1)] {
                var edge: Int?, hit: Int?
                for t in 0..<60 {
                    let x = sx + dx * t, y = bottom - t
                    if edge == nil, p.island(x, y) { edge = t; continue }
                    if let s = edge, t > s + 2, p.content(x, y, over: p.lum(sx + dx * (s + 5), bottom - s - 5)) { hit = t; break }
                }
                guard let s = edge, let h = hit else { continue }        // keine Karte in der Ecke: nichts zu prüfen
                let gap = Double(h - s) * 2.0.squareRoot()
                if dx == 1 { v.cornerL = gap } else { v.cornerR = gap }
                if abs(gap - Double(Raster.edge)) > 2.5 {
                    out.append("Abstände \(mode): Ecke \(name) \(String(format: "%.1f", gap)) pt statt \(Int(Raster.edge)) – Radien nicht konzentrisch")
                }
            }
        }
        return out
    }

    // MARK: Alle vier Seiten, auch Hinweise und Karten

    /// Welche Seiten je Ansicht `edge` halten müssen. Oben und unten immer; seitlich nur, wo Inhalt die Breite füllt
    /// (Hinweise mit Maskottchen sind bewusst links eingerückt und schmaler als die Fläche).
    static let probeModes: [(mode: String, sides: Set<String>)] = [
        ("peek", ["oben", "unten"]), ("peek-system", ["oben", "unten", "links"]), ("peek-cal", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("ask", ["oben", "unten", "rechts"]), ("question", ["oben", "unten", "rechts"]),
        ("question-one", ["oben", "unten"]), ("question-one-long", ["oben", "unten"]), ("question-released", ["oben", "unten", "rechts"]), ("home-question", ["oben", "unten", "links", "rechts"]), ("card", ["oben", "unten", "links", "Ecke unten links"]),
        ("mail", ["oben", "unten", "links", "Ecke unten links"]), ("done", ["oben", "unten"]), ("message-ruhe", ["oben", "unten", "links", "rechts"]), ("message-text", ["oben", "unten", "links", "rechts"]), ("message-verloren", ["oben", "unten", "links", "rechts"]), ("message-text-bahn", ["oben", "unten", "links", "rechts"]),
        ("away", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("leave", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("setup", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("setup-one", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("pay", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("hint-calendar", ["oben", "unten", "links", "rechts"]),
        ("leave-ask", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("drop", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("drop-session", ["oben", "unten", "links", "rechts", "Ecke unten links"]),
        ("drop-session-three", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("to-claude", ["oben", "unten", "links", "rechts", "Ecke unten links", "Ecke unten rechts"]),
        ("cloud", ["oben", "unten", "links", "rechts"]), ("cloud-offen", ["oben", "unten", "links", "rechts"]),
        ("multi", ["oben", "unten", "links", "rechts"]), ("work", ["oben", "unten", "links", "rechts"]),
        ("week", ["oben", "unten", "links", "rechts"]), ("mix", ["oben", "unten", "links", "rechts"]),
        ("stow", ["oben", "unten", "links", "rechts"]), ("home-ask", ["oben", "unten", "links", "rechts"]),
    ]

    /// Zeichnet die Fläche einfarbig (`LayoutProbe`) und misst den Abstand des Inhalts zu allen vier Seiten.
    /// Oben zählt ab dem Notch-Streifen, gemessen wird die oberste bzw. unterste Kante des Inhalts (Schrift ohne Zeilenluft).
    static func probeTest() -> [String] {
        var out: [String] = []
        let before = LayoutProbe.active
        LayoutProbe.active = true
        defer { LayoutProbe.active = before }
        for (mode, sides) in probeModes {
            let (m, _) = Demo.build(mode: mode, notch: true)
            guard let img = render(m), let p = Pixels(img), let s = probeSides(p) else { out.append("Abstände \(mode): Probebild nicht messbar"); continue }
            for (corner, dx) in [("Ecke unten links", 1), ("Ecke unten rechts", -1)] where sides.contains(corner) {
                guard let g = probeCorner(p, dx: dx) else { out.append("Abstände \(mode): \(corner) nichts gefunden"); continue }
                if abs(g - Double(Raster.edge)) > 2.5 {
                    out.append("Abstände \(mode): \(corner) \(String(format: "%.1f", g)) pt statt \(Int(Raster.edge)) – Radien nicht konzentrisch")
                }
            }
            for side in sides.sorted() where !side.hasPrefix("Ecke") {
                guard let v = s[side] else { out.append("Abstände \(mode): \(side) kein Inhalt gefunden"); continue }
                // ±1 pt: Kantenglättung und Schriftkanten.
                if abs(v - Int(Raster.edge)) > 1 { out.append("Abstände \(mode): \(side) \(v) pt statt \(Int(Raster.edge))") }
            }
        }
        return out
    }

    /// Die Seitenkanten laufen vom Ohr bis zur unteren Ecke senkrecht durch, in jedem Reiter, Hinweis und bei jeder Karte: Bis zum 27.12.2026
    /// war der Inhalt in „Apps“ und „Ablage“ schmaler, die Kopfzeile stand dort bis zu 110 pt über. Ränder und Ecken stimmten trotzdem,
    /// deshalb fiel es keiner anderen Prüfung auf. Alle Reiter sind außerdem gleich breit, sonst springt der Rand beim Wechsel.
    static func edgeTest() -> [String] {
        var out: [String] = [], tabs: [String: Int] = [:]
        let before = LayoutProbe.active
        LayoutProbe.active = true
        defer { LayoutProbe.active = before }
        for mode in Set(probeModes.map(\.0) + modes + ["home-idle", "shelf", "to-claude-multi"]).sorted() {
            let (m, _) = Demo.build(mode: mode, notch: true)
            guard let img = render(m), let p = Pixels(img) else { out.append("Kanten \(mode): kein Bild"); continue }
            func back(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return r > 200 && g < 60 && b > 200 }
            let mid = p.w / 2, top = Int(NotchShape.earWidth) + 1
            guard let bottom = (0..<p.h).last(where: { !back(mid, $0) }), bottom > Int(m.topInset) + 40 else { out.append("Kanten \(mode): keine Fläche"); continue }
            let rows = Array(top..<(bottom - Int(Raster.islandRadius)))
            let left = rows.map { y in (0..<p.w).first { !back($0, y) } ?? -1 }, right = rows.map { y in (0..<p.w).last { !back($0, y) } ?? -1 }
            for (name, v) in [("links", left), ("rechts", right)] {
                if let lo = v.min(), let hi = v.max(), hi - lo > 1 { out.append("Kanten \(mode): \(name) springt um \(hi - lo) pt") }
            }
            if m.mode == .expanded, let l = left.first, let r = right.first { tabs[mode] = r - l }
        }
        if Set(tabs.values).count > 1 { out.append("Kanten: Reiter verschieden breit \(tabs)") }
        if tabs.count < 5 { out.append("Kanten: nur \(tabs.count) Reiter gemessen") }
        return out
    }

    /// Diagonal (45°) aus der unteren Ecke der Fläche bis zum ersten Inhalt – nur dort sinnvoll, wo eine Form
    /// (Karte, Knopf) in der Ecke sitzt. Konzentrische Radien ergeben `edge`, zu kleine Innenradien mehr.
    static func probeCorner(_ p: Pixels, dx: Int) -> Double? {
        func blue(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return r < 12 && g < 12 && b > 243 }
        func magenta(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return r > 200 && g < 60 && b > 200 }
        let mid = p.w / 2
        guard let bottom = (0..<p.h).last(where: { !magenta(mid, $0) }) else { return nil }
        let row = bottom - 60
        guard let sx = dx == 1 ? (0..<p.w).first(where: { blue($0, row) }) : (0..<p.w).last(where: { blue($0, row) }) else { return nil }
        var edge: Int?
        for t in 0..<90 {
            let x = sx + dx * t, y = bottom - t
            guard x >= 0, x < p.w, y >= 0 else { return nil }
            if edge == nil { if !magenta(x, y) { edge = t }; continue }
            // Ein Schritt Kantenglättung am Rand, dann der erste Punkt, der weder Fläche noch Hintergrund ist.
            if let e = edge, t > e + 1, !blue(x, y), !magenta(x, y) { return Double(t - e - 1) * 2.0.squareRoot() }
        }
        return nil
    }

    static func probeSides(_ p: Pixels) -> [String: Int]? {
        func blue(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return r < 12 && g < 12 && b > 243 }
        func magenta(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return r > 200 && g < 60 && b > 200 }
        func black(_ x: Int, _ y: Int) -> Bool { let (r, g, b) = p.rgb(x, y); return max(r, g, b) < 8 }
        func content(_ x: Int, _ y: Int) -> Bool { !blue(x, y) && !magenta(x, y) }
        let mid = p.w / 2
        guard let bottom = (0..<p.h).last(where: { !magenta(mid, $0) }) else { return nil }
        let yb = bottom - 3
        guard let l0 = (0..<p.w).first(where: { blue($0, yb) }), let r0 = (0..<p.w).last(where: { blue($0, yb) }) else { return nil }
        // Unterkante des Notch-Streifens: letzte schwarze Zeile am linken Rand der Fläche.
        guard let band = (0..<bottom).last(where: { black(l0 + 2, $0) && black(r0 - 2, $0) }) else { return nil }
        let top = band + 1
        var left: [Int] = [], right: [Int] = [], tops: [Int] = [], bottoms: [Int] = []
        for y in (top + 1)..<(bottom - 1) {
            guard let e = (0..<p.w).first(where: { blue($0, y) || (content($0, y) && !black($0, y)) }),
                  let r = (0..<p.w).last(where: { blue($0, y) || (content($0, y) && !black($0, y)) }) else { continue }
            if let c = (e + 2..<r - 1).first(where: { content($0, y) }) { left.append(c - e) }
            if let c = stride(from: r - 2, to: e + 1, by: -1).first(where: { content($0, y) }) { right.append(r - c) }
        }
        // Nur Spalten über dem geraden Boden: In der Rundung läge die Unterkante höher. Ein fester Abstand zu `l0` würde bei runden Ecken
        // Inhalt am Rand überspringen (bei Radius 33 begann die Suche erst neben der Linse).
        for x in stride(from: l0, through: r0, by: 2) {
            guard let b = (top..<p.h).last(where: { !magenta(x, $0) }), b == bottom else { continue }
            if let c = stride(from: b - 2, to: top, by: -1).first(where: { content(x, $0) }) { bottoms.append(b - c) }
            if let c = (top..<b - 1).first(where: { content(x, $0) }) { tops.append(c - top) }
        }
        var s: [String: Int] = [:]
        // Seitlich zählt die äußerste Inhaltskante, sofern sie über mehrere Zeilen geht (Knopfreihe, Kartenkante);
        // einzelne Zeilen in den Schultern der Notch-Form zählen nicht. Sonst der häufigste Wert.
        func edge(_ v: [Int]) -> Int? {
            guard let m = v.min() else { return nil }
            return v.filter { $0 <= m + 1 }.count >= 8 ? m : mostCommon(v)
        }
        s["links"] = edge(left); s["rechts"] = edge(right)
        s["oben"] = tops.min(); s["unten"] = bottoms.min()
        return s
    }
}
