import AppKit
import SwiftUI

/// Prüft die Abstände in den echten Ansichten, nicht nur die Zahlen im Code: Jede Insel-Ansicht wird gezeichnet
/// (Maßstab 1, 1 Pixel = 1 pt) und ausgemessen. Links, rechts, unten und diagonal in den unteren Ecken muss der
/// Inhalt `Raster.edge` vom Rand der Fläche halten. Diagonal zählt, weil zu kleine oder zu große Radien genau dort
/// auffallen: Karten- und Inselecken müssen konzentrisch sein. Teil von `--selftest`.
@MainActor enum LayoutCheck {
    static let modes = ["multi", "work", "week", "forecast", "mix", "stow", "transcript", "rec", "home-ask"]

    static func selfTest() -> [String] {
        var out: [String] = []
        for mode in modes {
            let (m, _) = Demo.build(mode: mode, notch: true)
            guard let img = render(m) else { out.append("Abstände \(mode): kein Bild"); continue }
            out += measure(img, mode: mode)
        }
        out += probeTest()
        // Wo nicht gezeichnet werden kann (Systemglas, Musik-Menü): die Radien müssen konzentrisch sein.
        if Raster.islandRadius != Raster.cardRadius + Raster.edge { out.append("Abstände: Inselecken nicht konzentrisch zu den Karten") }
        if LipSpot.menuRadius != LipSpot.itemRadius + LipSpot.menuPad { out.append("Abstände: Musik-Menü nicht konzentrisch") }
        if DockSpot.radius(height: 70) - DockShelfLayout.padding != DockShelfLayout.tileRadius {
            out.append("Abstände: Ablage-Kacheln nicht konzentrisch zum Dock-Glas")
        }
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
        func content(_ x: Int, _ y: Int) -> Bool { island(x, y) && lum(x, y) > 30 }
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
            if let c = (e + 2..<r).first(where: { p.content($0, y) }) { left.append(c - e) }
            if let c = stride(from: r - 2, to: e, by: -1).first(where: { p.content($0, y) }) { right.append(r - c) }
        }
        for x in stride(from: mid - 280, to: mid + 280, by: 5) {
            guard let b = (0..<p.h).last(where: { p.island(x, $0) }) else { continue }
            if let c = stride(from: b - 2, to: top, by: -1).first(where: { p.content(x, $0) }) { under.append(b - c) }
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
                    if let s = edge, t > s + 2, p.content(x, y) { hit = t; break }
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
        ("ask", ["oben", "unten", "rechts"]), ("question", ["oben", "unten", "rechts"]), ("card", ["oben", "unten", "links"]),
        ("mail", ["oben", "unten", "links"]), ("done", ["oben", "unten"]),
        ("away", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("leave", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("leave-ask", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]), ("drop", ["oben", "unten", "links", "rechts", "Ecke unten rechts"]),
        ("drop-session", ["oben", "unten", "links", "rechts", "Ecke unten links"]), ("to-claude", ["oben", "unten", "links", "rechts", "Ecke unten links", "Ecke unten rechts"]),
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
        for x in stride(from: l0 + 30, to: r0 - 30, by: 2) {
            guard let b = (top..<p.h).last(where: { !magenta(x, $0) }) else { continue }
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
