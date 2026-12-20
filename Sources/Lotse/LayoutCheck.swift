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
        // Wo nicht gezeichnet werden kann (Systemglas, Musik-Menü): die Radien müssen konzentrisch sein.
        if Raster.islandRadius != Raster.cardRadius + Raster.edge { out.append("Abstände: Inselecken nicht konzentrisch zu den Karten") }
        if LipSpot.menuRadius != LipSpot.itemRadius + LipSpot.menuPad { out.append("Abstände: Musik-Menü nicht konzentrisch") }
        if DockSpot.radius(height: 70) - DockShelfLayout.padding != DockShelfLayout.tileRadius {
            out.append("Abstände: Ablage-Kacheln nicht konzentrisch zum Dock-Glas")
        }
        return out
    }

    private static func render(_ m: IslandModel) -> CGImage? {
        let view = IslandView(model: m)
            .environment(\.displayScale, 1)
            .frame(width: 900, height: 1300)
            .background(Color(red: 1, green: 0, blue: 1))
        let r = ImageRenderer(content: view)
        r.scale = 1
        return r.cgImage
    }

    private struct Pixels {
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

    private static func mostCommon(_ v: [Int]) -> Int? { Dictionary(grouping: v, by: { $0 }).max { $0.value.count < $1.value.count }?.key }

    /// Erlaubt: genau `edge` oder 1 pt mehr (Kantenglättung am Inselrand).
    private static func ok(_ v: Int) -> Bool { v >= Int(Raster.edge) && v <= Int(Raster.edge) + 1 }

    static func measure(_ img: CGImage, mode: String) -> [String] {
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
        for (name, v) in [("links", left), ("rechts", right), ("unten", under)] {
            if let m = mostCommon(v), !ok(m) { out.append("Abstände \(mode): \(name) \(m) pt statt \(Int(Raster.edge))") }
        }
        // Diagonal in den unteren Ecken: von der Ecke der Fläche im 45°-Winkel hinein bis zur ersten Karte.
        let y0 = bottom - 80
        if let e = (0..<p.w).first(where: { p.island($0, y0) }), let r = (0..<p.w).last(where: { p.island($0, y0) }) {
            for (name, sx, dx) in [("unten links", e, 1), ("unten rechts", r, -1)] {
                var edge: Int?, hit: Int?
                for t in 0..<60 {
                    let x = sx + dx * t, y = bottom - t
                    if edge == nil, p.island(x, y) { edge = t; continue }
                    if let s = edge, t > s + 2, p.content(x, y) { hit = t; break }
                }
                guard let s = edge, let h = hit else { continue }        // keine Karte in der Ecke: nichts zu prüfen
                let gap = Double(h - s) * 2.0.squareRoot()
                if abs(gap - Double(Raster.edge)) > 2.5 {
                    out.append("Abstände \(mode): Ecke \(name) \(String(format: "%.1f", gap)) pt statt \(Int(Raster.edge)) – Radien nicht konzentrisch")
                }
            }
        }
        return out
    }
}
