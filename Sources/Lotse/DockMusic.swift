import AppKit
import ApplicationServices
import SwiftUI
import Combine

// MARK: - Lage der Dock-Widgets

/// Wo das Musik-Widget hinkommt: rechts neben dem Dock, gleich hoch. Reine Rechnung, damit sie sich prüfen lässt.
struct DockSpot {
    static let gap: CGFloat = 8
    static let width: CGFloat = 300
    /// Schmale Fassung, wenn neben dem Dock für die volle Breite kein Platz ist (eingebauter MacBook-Bildschirm).
    static let narrowWidth: CGFloat = 180
    /// Ab dieser Breite zeigt der Termin seine volle Fassung (die Nutzung entscheidet selbst, `UsagePlan`).
    static func isNarrow(_ w: CGFloat) -> Bool { w < (width + narrowWidth) / 2 }

    /// `dock`: gelesene Dock-Leiste (Cocoa-Koordinaten), auch während sie fährt oder unter dem Rand steht – die Pille liegt
    /// immer an ihrer Außenkante. nil, wenn sie sich nicht lesen lässt (Freigabe fehlt) oder kein Platz ist: Eine geratene
    /// Ecke läge bei breitem Dock darüber. Passt die volle Breite nicht, kommt die schmale.
    static func frame(dock: CGRect?, screen: CGRect, drop: CGFloat = defaultDrop, width: CGFloat = width) -> CGRect? {
        place(dock: dock, screen: screen, drop: drop, width: width, leftSide: false)
            ?? place(dock: dock, screen: screen, drop: drop, width: narrowWidth, leftSide: false)
    }

    /// Freier Platz rechts vom Dock, nach dem Abstand.
    static func roomRight(dock d: CGRect, screen: CGRect) -> CGFloat { screen.maxX - d.maxX - gap }

    /// Dasselbe links vom Dock (Ablage), mit eigener Breite.
    static func left(dock: CGRect?, screen: CGRect, drop: CGFloat = defaultDrop, width: CGFloat) -> CGRect? {
        place(dock: dock, screen: screen, drop: drop, width: width, leftSide: true)
    }

    /// Termin links vom Dock: volle Breite, sonst die schmale.
    static func leftFit(dock: CGRect?, screen: CGRect, drop: CGFloat = defaultDrop) -> CGRect? {
        left(dock: dock, screen: screen, drop: drop, width: width) ?? left(dock: dock, screen: screen, drop: drop, width: narrowWidth)
    }

    private static func place(dock: CGRect?, screen: CGRect, drop: CGFloat, width w: CGFloat, leftSide: Bool) -> CGRect? {
        guard let d = dock, d.minX >= screen.minX, d.maxX <= screen.maxX else { return nil }
        let r = CGRect(x: leftSide ? d.minX - gap - w : d.maxX + gap, y: d.minY - drop, width: w, height: d.height)
        return r.minX >= screen.minX && r.maxX <= screen.maxX ? r : nil
    }

    /// Das Glas ist so groß wie die Symbolliste der Bedienungshilfen und liegt etwas tiefer. Am Dock von macOS 26 gemessen
    /// (70 pt hoch, Lichtkante mitgezählt): Liste 10…80, Glas 5…75, freigehaltener Streifen ab 76.
    static let defaultDrop: CGFloat = 5

    /// Am fest stehenden Dock nachgerechnet: Das Glas endet 1 pt unter dem Streifen. Hilft bei anderen Dock-Größen.
    static func learnDrop(dock d: CGRect, screen: CGRect, visible: CGRect) -> CGFloat? {
        guard visible.minY - screen.minY >= minStrip else { return nil }
        let x = d.minY - (visible.minY - 1 - d.height)
        return (0...20).contains(x) ? x : nil
    }

    /// Bildschirm, zu dem die Leiste gehört – auch wenn sie gerade unter seinem Rand steht.
    static func screen(dock d: CGRect, screens: [CGRect]) -> Int? {
        screens.indices.filter { screens[$0].minX <= d.midX && d.midX <= screens[$0].maxX && abs(d.minY - screens[$0].minY) <= d.height + 40 }
            .min { abs(d.minY - screens[$0].minY) < abs(d.minY - screens[$1].minY) }
    }

    /// Ist die Pille zu sehen? `still` (Bewegung reduzieren) oder ein Bildschirm darunter: nur am Ziel, nicht unterwegs –
    /// sonst führe sie über den unteren Bildschirm.
    static func onScreen(_ r: CGRect, screens: [CGRect], still: Bool) -> Bool {
        guard let i = screen(dock: r, screens: screens) else { return false }
        let s = screens[i]
        let below = screens.contains { $0 != s && $0.maxY <= s.minY + 1 && $0.minX < r.maxX && $0.maxX > r.minX }
        return still || below ? r.minY >= s.minY : r.maxY > s.minY
    }

    private static var dockDefaults: UserDefaults? { UserDefaults(suiteName: "com.apple.dock") }
    /// Steht das Dock laut Einstellung unten? Seitlich gibt es keine Pillen.
    static var atBottom: Bool { (dockDefaults?.string(forKey: "orientation") ?? "bottom") == "bottom" }
    /// „Dock automatisch ein- und ausblenden“.
    static var autohide: Bool { dockDefaults?.bool(forKey: "autohide") ?? false }

    /// Was alle drei Pillen brauchen: die Leiste und ihr Bildschirm. nil: seitlich oder nicht lesbar.
    static func current() -> (dock: CGRect, screen: CGRect, drop: CGFloat)? {
        let screens = NSScreen.screens.map(\.frame)
        guard atBottom, let d = DockTracker.shared.frame, let i = screen(dock: d, screens: screens) else { return nil }
        return (d, screens[i], DockTracker.shared.drop)
    }
    static var missing: String {
        !atBottom ? "Dock seitlich" : !AXIsProcessTrusted() ? "Freigabe „Bedienungshilfen“ fehlt" : "Dock-Position nicht lesbar"
    }

    /// Seitlicher Abstand für ein Element der Höhe `content` in einem Widget der Höhe `height`:
    /// so groß wie sein Abstand nach oben und unten, damit der Rand rundum gleich ist.
    static func inset(height: CGFloat, content: CGFloat) -> CGFloat { max(8, ((height - content) / 2).rounded()) }

    /// Eckenradius des Dock-Glases bei dieser Höhe (am Dock von macOS 26 gemessen: 22 pt bei 70 pt).
    static func radius(height h: CGFloat) -> CGFloat { (h * radiusRatio).rounded() }
    static let radiusRatio: CGFloat = 0.31

    /// Mindesthöhe des Dock-Streifens: Ein automatisch ausgeblendetes Dock lässt nur ein paar Punkte frei.
    static let minStrip: CGFloat = 20

    /// Auf welchem Bildschirm steht das Dock? Erst nach dem gelesenen Rahmen, sonst nach dem freigehaltenen Streifen unten.
    /// nil: kein Bildschirm hat das Dock unten (Vollbild, seitlich oder ausgeblendet).
    static func pick(dock: CGRect?, screens: [(frame: CGRect, visible: CGRect)]) -> Int? {
        if let d = dock, let i = screens.firstIndex(where: { $0.frame.contains(CGPoint(x: d.midX, y: d.midY)) }) { return i }
        return screens.firstIndex { $0.visible.minY - $0.frame.minY >= minStrip
            && $0.visible.minX <= $0.frame.minX && $0.visible.maxX >= $0.frame.maxX }
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 76, width: 1512, height: 876)
        func check(_ name: String, _ got: CGRect?, _ want: CGRect?) {
            if got != want { out.append("Dock-Musik \(name): erwartet \(want.map { "\($0)" } ?? "nil"), bekommen \(got.map { "\($0)" } ?? "nil")") }
        }
        // Werte vom MacBook: Symbolliste 10…80, Glas 5…75.
        let mid = CGRect(x: 400, y: 10, width: 700, height: 70), wide = CGRect(x: 256, y: 10, width: 1000, height: 70)
        check("neben dem Dock", frame(dock: mid, screen: screen), CGRect(x: 1108, y: 5, width: 300, height: 70))
        check("nicht lesbar → rechts nichts", frame(dock: nil, screen: screen), nil)
        check("nicht lesbar → links nichts", leftFit(dock: nil, screen: screen), nil)
        check("zu breit", frame(dock: CGRect(x: 300, y: 10, width: 1100, height: 70), screen: screen), nil)
        // MacBook-Bildschirm, Dock 1000 breit: Für 300 kein Platz, die schmale Fassung passt.
        check("schmal rechts", frame(dock: wide, screen: screen), CGRect(x: 1264, y: 5, width: 180, height: 70))
        check("schmal links", leftFit(dock: wide, screen: screen), CGRect(x: 68, y: 5, width: 180, height: 70))
        check("breit links", leftFit(dock: mid, screen: screen), CGRect(x: 92, y: 5, width: 300, height: 70))
        // Mitfahren: gemessene Zwischenstände (24.12.2026). Abstand und Höhe zum Dock bleiben gleich, nie eine Überlappung.
        for y in [10, 9, 1, -5, -13, -21, -30, -39, -48, -56, -62, -67, -69, -70] as [CGFloat] {
            let d = mid.offsetBy(dx: 0, dy: y - 10)
            guard let r = frame(dock: d, screen: screen), let l = leftFit(dock: d, screen: screen) else { out.append("Dock-Fahrt \(y): Pille fehlt"); continue }
            if r.minY != y - 5 || l.minY != y - 5 || r.minX - d.maxX != gap || d.minX - l.maxX != gap { out.append("Dock-Fahrt \(y): Pille nicht am Dock") }
            if onScreen(r, screens: [screen], still: false) != (y > -65) { out.append("Dock-Fahrt \(y): Sichtbarkeit falsch") }
            if onScreen(r, screens: [screen], still: true) != (y >= 5) { out.append("Dock-Fahrt \(y): Bewegung reduzieren falsch") }
            let lower = CGRect(x: 0, y: -900, width: 1512, height: 900)
            if onScreen(r, screens: [screen, lower], still: false) != (y >= 5) { out.append("Dock-Fahrt \(y): Pille auf dem unteren Bildschirm") }
        }
        if learnDrop(dock: mid, screen: screen, visible: visible) != 5 { out.append("Dock-Glas: Lage nicht 5 pt tiefer") }
        if learnDrop(dock: mid, screen: screen, visible: screen) != nil { out.append("Dock-Glas: Lage ohne Streifen gelernt") }
        // Vorausschau: gleichmäßig breiter werdend (2 pt je Bild und Seite) nach außen, beim Hochfahren nie über das Ziel.
        let t0 = Date(timeIntervalSince1970: 0)
        let grow = (0...2).map { i in (at: t0.addingTimeInterval(Double(i) * 0.02), rect: mid.insetBy(dx: -2 * CGFloat(i), dy: 0)) }
        if DockTracker.ahead(grow, limit: 10) != mid.insetBy(dx: -8, dy: 0) { out.append("Dock-Vorausschau: Breite falsch") }
        let rise = [-20, 0] as [CGFloat]
        let up = rise.enumerated().map { (at: t0.addingTimeInterval(Double($0.offset) * 0.02), rect: mid.offsetBy(dx: 0, dy: $0.element - 10)) }
        if DockTracker.ahead(up, limit: 10).minY != 10 { out.append("Dock-Vorausschau: über das Ziel hinaus") }
        if DockTracker.nearEdge(mouse: CGPoint(x: 700, y: 400), screens: [screen]) || !DockTracker.nearEdge(mouse: CGPoint(x: 700, y: 0), screens: [screen]) {
            out.append("Dock-Verfolgung: Rand nicht erkannt")
        }
        if !isNarrow(narrowWidth) || isNarrow(width) { out.append("Dock-Musik: Schwelle schmal/breit falsch") }
        // Ecken wie das Dock-Glas: 70 pt hoch → 22 pt Radius (gemessen).
        if radius(height: 70) != 22 { out.append("Dock-Glas: Radius bei 70 pt nicht 22") }
        // Zweiter Bildschirm rechts daneben, das Dock steht dort.
        let second = (frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), visible: CGRect(x: 1512, y: 70, width: 1920, height: 980))
        let first = (frame: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 952))
        if pick(dock: CGRect(x: 2000, y: 0, width: 600, height: 70), screens: [first, second]) != 1 { out.append("Dock-Musik: Dock auf dem zweiten Bildschirm nicht gefunden") }
        if pick(dock: nil, screens: [first, second]) != 1 { out.append("Dock-Musik: Bildschirm mit Dock-Streifen nicht gefunden") }
        check("links neben dem Dock", left(dock: mid, screen: screen, width: 200), CGRect(x: 192, y: 5, width: 200, height: 70))
        check("links kein Platz", left(dock: CGRect(x: 100, y: 10, width: 1300, height: 70), screen: screen, width: 200), nil)
        if self.screen(dock: CGRect(x: 2000, y: -70, width: 600, height: 70), screens: [first.frame, second.frame]) != 1 { out.append("Dock-Musik: ausgeblendetes Dock auf dem zweiten Bildschirm nicht gefunden") }
        if pick(dock: nil, screens: [first]) != nil { out.append("Dock-Musik: Vollbild sollte keinen Bildschirm liefern") }
        return out
    }
}

/// Liest den Rahmen der Dock-Leiste über die Bedienungshilfen. Nur lesend, am Dock ändert sich nichts.
enum DockReader {
    /// Beide Widgets fragen jede Sekunde; die Bedienungshilfen werden trotzdem höchstens einmal je Sekunde gefragt.
    private static var cached: (at: Date, frame: CGRect?)?

    static func frame() -> CGRect? {
        if let c = cached, Date().timeIntervalSince(c.at) < 0.9 { return c.frame }
        let f = read()
        if f != cached?.frame { log("Dock-Rahmen (Bedienungshilfen): \(f.map { "x \(Int($0.minX)) y \(Int($0.minY)) b \(Int($0.width)) h \(Int($0.height))" } ?? "nicht lesbar")") }
        cached = (Date(), f)
        return f
    }

    private static func read() -> CGRect? {
        guard let l = list(), let h = NSScreen.screens.first?.frame.height else { return nil }
        return rect(l, primaryHeight: h)
    }

    /// Die Symbolliste des Docks. Darf auch neben dem Hauptfaden laufen (`DockTracker`).
    static func list() -> AXUIElement? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &kids) == .success,
              let children = kids as? [AXUIElement] else { return nil }
        // Die Zeitgrenze gilt je Element: Ein hängendes Dock darf die Insel nicht für Sekunden einfrieren.
        children.forEach { AXUIElementSetMessagingTimeout($0, 0.25) }
        return children.first { role($0) == kAXListRole as String }
    }

    static func rect(_ list: AXUIElement, primaryHeight: CGFloat) -> CGRect? {
        var pos = CGPoint.zero, size = CGSize.zero
        var pv: CFTypeRef?, sv: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &pv) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sv) == .success,
              let p = pv, let z = sv else { return nil }
        AXValueGetValue(p as! AXValue, .cgPoint, &pos)
        AXValueGetValue(z as! AXValue, .cgSize, &size)
        guard size.width > 0, size.height > 0 else { return nil }
        // Bedienungshilfen zählen von oben links, Cocoa von unten links.
        return CGRect(x: pos.x, y: primaryHeight - pos.y - size.height, width: size.width, height: size.height)
    }

    private static func role(_ e: AXUIElement) -> String? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &v) == .success ? v as? String : nil
    }
}


// MARK: - Glas wie das Dock

/// Die Widgets neben dem Dock sehen aus wie das Dock-Glas. Am Dock von macOS 26 (Dunkelmodus) auf grauem, weißem,
/// schwarzem und dunkelgrauem Grund gemessen und mit denselben Hintergründen nachgestellt:
/// - Fläche: Dock = 0,72 × Hintergrund + 17. Klares Systemglas gibt 0,72 × Hintergrund + 25, daher 7 Stufen abziehen.
/// - Lichtkante: 1 px rundum, Dock = 0,70 × Hintergrund + 51, also klares Glas + 35 Stufen; die Reihe darunter + 2.
/// - Ecken wie `DockSpot.radius`. Der Schatten liegt in einem eigenen Fenster (`DockShadow`), damit er keine Klicks schluckt.
struct DockGlass: ViewModifier {
    static let darken = 248.0 / 255   // plusDarker: zieht 7 Stufen ab
    static let rim = 35.0 / 255       // plusLighter: äußerste Pixelreihe
    static let rimInner = 2.0 / 255   // plusLighter: zweite Reihe

    func body(content: Content) -> some View {
        GeometryReader { g in
            let shape = RoundedRectangle(cornerRadius: DockSpot.radius(height: g.size.height), style: .continuous)
            content.frame(width: g.size.width, height: g.size.height).background(Self.surface(shape))
        }
    }

    @ViewBuilder static func surface<S: InsettableShape>(_ shape: S) -> some View {
        if LayoutProbe.active {
            shape.fill(LayoutProbe.surface)      // nur zum Ausmessen (Probebilder): Fläche einfarbig
        } else if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: shape)
                .overlay(shape.fill(Color(white: darken)).blendMode(.plusDarker))
                .overlay(shape.strokeBorder(Color(white: rim), lineWidth: 1).blendMode(.plusLighter))
                .overlay(shape.inset(by: 1).strokeBorder(Color(white: rimInner), lineWidth: 1).blendMode(.plusLighter))
        } else {
            Color.clear.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        }
    }
}

/// Der Schatten des Dock-Glases: sehr weich und schwach (auf Weiß 1 Stufe oben, 2 seitlich, 3 unten), leicht nach unten.
/// Eigenes Fenster hinter dem Widget, das keine Mausereignisse annimmt; die Glasfläche selbst bleibt ausgespart.
final class DockShadow {
    static let margin: CGFloat = 28
    static let opacity = 0.02, blur: CGFloat = 14, drop: CGFloat = 4
    private let win: NSPanel
    private weak var owner: NSWindow?
    private var bag: [Any] = []

    init(owner: NSPanel) {
        self.owner = owner
        win = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        win.level = owner.level
        win.collectionBehavior = owner.collectionBehavior
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.hidesOnDeactivate = false
        win.contentView = NSHostingView(rootView: DockShadowView())
        for n in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            bag.append(NotificationCenter.default.addObserver(forName: n, object: owner, queue: .main) { [weak self] _ in self?.sync() })
        }
    }

    deinit { bag.forEach { NotificationCenter.default.removeObserver($0) } }

    /// Nach jedem Zeigen, Verschieben oder Verstecken des Widgets aufrufen.
    func sync() {
        guard let o = owner, o.isVisible else { if win.isVisible { win.orderOut(nil) }; return }
        let r = o.frame.insetBy(dx: -Self.margin, dy: -Self.margin)
        if win.frame != r { win.setFrame(r, display: true) }
        win.alphaValue = 1
        win.order(.below, relativeTo: o.windowNumber)
    }
}

struct DockShadowView: View {
    var body: some View {
        GeometryReader { g in
            let m = DockShadow.margin
            let inner = CGSize(width: max(0, g.size.width - 2 * m), height: max(0, g.size.height - 2 * m))
            let r = DockSpot.radius(height: inner.height)
            RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.black)
                .frame(width: inner.width, height: inner.height)
                .shadow(color: .black.opacity(DockShadow.opacity), radius: DockShadow.blur, y: DockShadow.drop)
                .frame(width: g.size.width, height: g.size.height)
                .mask(DockShadowHole(margin: m, radius: r).fill(style: FillStyle(eoFill: true)))
        }
    }
}

/// Ganze Fläche minus Glas: der Schatten darf nur außen liegen.
struct DockShadowHole: Shape {
    var margin: CGFloat, radius: CGFloat
    func path(in b: CGRect) -> Path {
        var p = Path(b)
        p.addPath(RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: b.insetBy(dx: margin, dy: margin)))
        return p
    }
}

/// Schriftfarben auf dem Dock-Glas: Systemfarben, damit sie in Hell und Dunkel lesbar bleiben.
enum DockInk {
    static let primary = Color.primary
    static let secondary = Color.secondary
    static let faint = Color.primary.opacity(0.45)
    /// Nebentexte der Pillen am Dock. Ihr Glas ist so hell wie das Hintergrundbild, `secondary` und `faint` gehen dort unter
    /// (gemessen 2,4 und 1,8 : 1). Rangfolge: Titel, „noch …“ (`second`), „frei …“ (`third`, dazu kleiner).
    static let second = Color.primary.opacity(0.9)
    static let third = Color.primary.opacity(0.8)
    static let raised = Color.primary.opacity(0.14)
}

/// Tönung und Schriftfarben der offenen Musik-Lippe. Auf dem Glas allein ging die Schrift vor hellen Fenstern unter, deshalb liegt
/// darüber eine ruhige dunkle Tönung: so wenig wie möglich, aber jede Schrift mindestens `LipContrast.least` : 1 vor reinem Weiß.
/// Die geschlossene Lippe bleibt reines Glas. Farbige Schrift gibt es nur, wo sie den Wert erreicht (`accent`).
enum LipInk {
    /// Im hellen Modus ist das Glas selbst heller und braucht mehr.
    static func tint(_ mode: ColorScheme) -> Double { mode == .dark ? 0.57 : 0.64 }
    static let rim = 0.16
    static let title = Color.primary
    static let second = DockInk.second
    /// Auf der helleren Knopffläche (`DockInk.raised`) reicht `primary` nicht.
    static let button = Color.white
    static let lit = Color.white.opacity(0.92)
    /// Akzentfarbe für Schrift, wo sie den Mindestkontrast erreicht (Limette), sonst `neutral` (Aqua hat dort nur 4,2 : 1).
    static func accent(_ tones: Tones = Theme.tones, or neutral: Color) -> Color {
        [ColorScheme.dark, .light].allSatisfy { LipContrast.ratio(tones.accent, on: LipContrast.ground($0)) >= LipContrast.least } ? tones.accent : neutral
    }
}

// MARK: - Musik-Lippe am rechten Bildschirmrand

/// Lage und Verhalten der Musik-Lippe: eine schmale schwarze Lippe senkrecht in der Mitte des rechten Bildschirmrands.
/// Maus darauf → das Musik-Menü fährt heraus, Maus weg → es fährt wieder ein. Reine Rechnung, damit sie sich prüfen lässt.
enum LipSpot {
    static let length: CGFloat = 80
    static let depth: CGFloat = 9
    /// Rand im Menü, rundum gleich. Die Höhe ergibt sich aus dem Inhalt (siehe `coverSize` …); gerade, damit Menü und
    /// Lippe (80) dieselbe Mitte haben und nichts auf halben Punkten liegt.
    static let menuPad: CGFloat = 16
    /// Ohren am Bildschirmrand: Lippe und Menü wachsen mit nach innen gerundeten Übergängen aus dem Rand, wie die Insel aus
    /// dem Notch (`NotchShape.earWidth`). Die Fenster sind oben und unten um `ear` höher als die Fläche.
    static let ear: CGFloat = NotchShape.earWidth
    /// An der schmalen Lippe passen nur kleinere Ohren (Tiefe − Eckradius).
    static let lipEar: CGFloat = 4
    /// Das Lautsprecher-Symbol sitzt im 30-pt-Kreis 5 pt eingerückt (gemessen); so weit nach außen geschoben steht es
    /// bündig mit dem Ende des Fortschritts.
    static let roomsOptical: CGFloat = 5
    /// Senkrechter Aufbau des Menüs (pt): Cover-Zeile, Fortschritt mit Zeiten, Knöpfe.
    static let coverSize: CGFloat = 46
    static let coverToBar: CGFloat = 16
    static let barHeight: CGFloat = 4
    static let barToTimes: CGFloat = 4
    static let timesHeight: CGFloat = 12
    static let timesToKeys: CGFloat = 8
    /// Knöpfe: Im Aufbau zählt nur die Höhe des Zeichens (wie Text ohne Zeilenluft), sonst stünde unter ⏮ ⏯ ⏭
    /// sichtbar 21 statt 14 pt Rand. Klickfläche bleibt `keyHit` im Quadrat.
    static let keySize: CGFloat = 18
    static let keyHit: CGFloat = 30
    static let keySpacing: CGFloat = 16
    /// Lautstärke des Raums unter den Tasten: Name und Prozent (`roomHeight`), darunter die Leiste mit rundem Griff.
    static let keysToRoom: CGFloat = 8
    static let roomHeight: CGFloat = 12
    static let roomToKnob: CGFloat = 4
    static let knobSize: CGFloat = 16
    /// So hoch ist die Greiffläche um den Griff.
    static let knobHit: CGFloat = 28
    /// Ecken im Menü: Cover und Knopf `itemRadius`, das Menü konzentrisch dazu (+ Rand).
    static let itemRadius: CGFloat = 9
    static let menuRadius: CGFloat = itemRadius + menuPad
    static let menuSize = CGSize(width: 250, height: idleHeight + keysToRoom + roomHeight + roomToKnob + knobSize)
    /// Ohne Musik gibt es nichts zu regeln: Das Menü ist um den Regler niedriger. Das Fenster bleibt so groß wie `menuSize`.
    static let idleHeight: CGFloat = coverSize + coverToBar + barHeight + barToTimes + timesHeight + timesToKeys + keySize + 2 * menuPad
    static func menuHeight(music: Bool) -> CGFloat { music ? menuSize.height : idleHeight }
    /// Wie das Dock mit „automatisch ausblenden“: Die Maus muss kurz auf der Lippe ruhen (vorbeistreifen öffnet nichts) …
    /// Zeiten und Bewegung teilt sie mit der Insel (`IslandModel.hoverOpenDelay` …).
    static let openDelay = IslandModel.hoverOpenDelay
    /// … und verlässt sie das Menü samt Puffer-Zone, fährt es sofort ein.
    static let closeDelay = IslandModel.closeDelay
    /// Gleichmäßiges Schieben statt Feder, in beide Richtungen gleich.
    static let motionDuration = IslandModel.hoverMotionDuration
    static let motion = IslandModel.hoverMotion
    /// Mausabfrage (je Sekunde), wie bei der Insel.
    static let pollRate: Double = 15

    /// Offen oder zu nach dieser Abfrage. `held`: wie lange `wants` schon so steht.
    static func decide(open: Bool, wants: Bool, held: TimeInterval) -> Bool {
        open ? (wants || held < closeDelay) : (wants && held >= openDelay)
    }

    /// Auf welchem Bildschirm: dem mit dem Dock, sonst dem Hauptbildschirm (dem ersten, mit der Menüleiste).
    static func screenIndex(dock: CGRect?, screens: [(frame: CGRect, visible: CGRect)]) -> Int? {
        guard !screens.isEmpty else { return nil }
        if let d = dock, let i = screens.firstIndex(where: { $0.frame.contains(CGPoint(x: d.midX, y: d.midY)) }) { return i }
        return DockSpot.pick(dock: nil, screens: screens) ?? 0
    }

    /// Die Lippe: 9 × 80 pt, bündig am rechten Rand, senkrecht mittig.
    static func lip(screen s: CGRect) -> CGRect {
        CGRect(x: s.maxX - depth, y: (s.midY - length / 2).rounded() - ear, width: depth, height: length + 2 * ear)
    }

    /// Das aufgeklappte Menü: ebenfalls bündig rechts und mittig, deckt die Lippe zu.
    static func menu(screen s: CGRect) -> CGRect {
        CGRect(x: s.maxX - menuSize.width, y: (s.midY - menuSize.height / 2).rounded() - ear,
               width: menuSize.width, height: menuSize.height + 2 * ear)
    }

    /// Bleibt das Menü offen? Auf der Lippe geht es auf; danach hält die Maus es, solange sie über dem Menü ist.
    /// Die Maus am äußersten Rand zählt zur Lippe (der Zeiger steht dort auf der letzten Spalte).
    static func wantsOpen(mouse m: CGPoint, lip: CGRect, menu: CGRect, open: Bool) -> Bool {
        if CGRect(x: lip.minX, y: lip.minY, width: lip.width + 1, height: lip.height).contains(m) { return true }
        return open && menu.insetBy(dx: -12, dy: -12).contains(m)
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ name: String, _ ok: Bool) { if !ok { out.append("Musik-Lippe: \(name)") } }
        let s = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let l = lip(screen: s), m = menu(screen: s)
        check("Lippe falsch: \(l)", l == CGRect(x: 1503, y: 444, width: 9, height: 94))
        check("Menü falsch: \(m)", m == CGRect(x: 1262, y: 394, width: 250, height: 194))
        check("Menühöhe ungerade", Int(menuSize.height) % 2 == 0 && Int(idleHeight) % 2 == 0)
        check("Menü ohne Musik nicht mehr 140 hoch", idleHeight == 140 && menuHeight(music: false) == 140)
        check("Greiffläche überdeckt die Tasten", (knobHit - knobSize) / 2 <= roomHeight + roomToKnob)
        check("Menü nicht genau mittig zur Lippe", m.midY == l.midY)
        check("Menü deckt die Lippe nicht", m.contains(l))
        // Öffnen nur auf der Lippe, nicht daneben oder darüber.
        check("öffnet nicht auf der Lippe", wantsOpen(mouse: CGPoint(x: 1507, y: 490), lip: l, menu: m, open: false))
        check("öffnet nicht am äußersten Rand", wantsOpen(mouse: CGPoint(x: 1512, y: 490), lip: l, menu: m, open: false))
        check("öffnet 10 pt neben der Lippe", !wantsOpen(mouse: CGPoint(x: 1493, y: 490), lip: l, menu: m, open: false))
        check("öffnet über der Lippe", !wantsOpen(mouse: CGPoint(x: 1510, y: 540), lip: l, menu: m, open: false))
        check("öffnet unten rechts (alter Ort)", !wantsOpen(mouse: CGPoint(x: 1511, y: 40), lip: l, menu: m, open: false))
        // Offen hält die Maus das Menü; weit weg fährt es ein.
        check("schließt unter der Maus", wantsOpen(mouse: CGPoint(x: 1300, y: 430), lip: l, menu: m, open: true))
        check("bleibt offen ohne Maus", !wantsOpen(mouse: CGPoint(x: 700, y: 400), lip: l, menu: m, open: true))
        // Bildschirmwahl: Dock auf dem zweiten Bildschirm → dort; Dock unbekannt (ausgeblendet, seitlich) → Hauptbildschirm.
        let main = (frame: s, visible: CGRect(x: 0, y: 0, width: 1512, height: 952))
        let second = (frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), visible: CGRect(x: 1512, y: 70, width: 1920, height: 980))
        check("Dock-Bildschirm nicht gewählt", screenIndex(dock: CGRect(x: 2000, y: 0, width: 600, height: 70), screens: [main, second]) == 1)
        check("Dock-Streifen nicht gewählt", screenIndex(dock: nil, screens: [main, second]) == 1)
        check("Hauptbildschirm nicht gewählt", screenIndex(dock: nil, screens: [main, (frame: second.frame, visible: second.frame)]) == 0)
        check("Dock außerhalb → nicht Hauptbildschirm", screenIndex(dock: CGRect(x: 400, y: -80, width: 700, height: 70), screens: [main]) == 0)
        check("ohne Bildschirm", screenIndex(dock: nil, screens: []) == nil)
        // Zweiter Bildschirm: Lippe an dessen rechtem Rand, mittig.
        check("Lippe zweiter Bildschirm", lip(screen: second.frame) == CGRect(x: 3423, y: 500 - ear, width: 9, height: 80 + 2 * ear))
        // Zeiten: Öffnen erst nach kurzem Verweilen, Schließen zügig.
        check("öffnet beim Vorbeistreifen", !decide(open: false, wants: true, held: 0.3))
        check("öffnet nicht nach 0,4 s", decide(open: false, wants: true, held: 0.4))
        check("öffnet ohne Maus", !decide(open: false, wants: false, held: 5))
        check("schließt nicht sofort", !decide(open: true, wants: false, held: 0))
        check("Bewegung nicht 0,35 s", motionDuration == 0.35)
        check("schließt mit Maus darüber", decide(open: true, wants: true, held: 5))
        check("Insel schließt nicht sofort", IslandModel.closeDelay == 0)
        // Regler-Vorgabe: alter Standard 0,2 → 0,4, eigene Werte bleiben, nur einmal.
        if let d = UserDefaults(suiteName: "lotse.selbsttest.\(UUID().uuidString)") {
            check("Vorgabe ohne Wert nicht 0,4", IslandModel.migratedHoverDelay(d) == 0.4)
            d.removeObject(forKey: "hoverDelayDock"); d.set(0.2, forKey: "hoverDelay")
            check("alter Standard 0,2 nicht angehoben", IslandModel.migratedHoverDelay(d) == 0.4)
            d.set(0.2, forKey: "hoverDelay")
            check("nach dem Anheben wieder verändert", IslandModel.migratedHoverDelay(d) == 0.2)
            d.removeObject(forKey: "hoverDelayDock"); d.set(0.6, forKey: "hoverDelay")
            check("eigener Wert verändert", IslandModel.migratedHoverDelay(d) == 0.6)
        }
        check("Abfrage nicht 15/s", pollRate == 15)
        // Fortschritt: läuft mit der Zeit weiter, steht in der Pause, bleibt in 0…1.
        let t0 = Date(timeIntervalSince1970: 0)
        var t = Track(title: "", artist: "", isPlaying: true, position: 60, duration: 240, positionAt: t0)
        check("Fortschritt läuft", t.progress(at: t0.addingTimeInterval(60)) == 0.5)
        t.isPlaying = false
        check("Fortschritt in der Pause", t.progress(at: t0.addingTimeInterval(60)) == 0.25)
        t.isPlaying = true
        check("Fortschritt über das Ende", t.progress(at: t0.addingTimeInterval(1000)) == 1)
        t.duration = nil
        check("Fortschritt ohne Länge", t.progress(at: t0) == nil)
        out += clockTest()
        return out
    }

    /// Lauf des Balkens, 60 Bilder je Sekunde gerechnet: nie rückwärts, kleine Abweichungen weich, Pause steht, Spulen springt.
    private static func clockTest() -> [String] {
        var out: [String] = []
        func check(_ name: String, _ ok: Bool) { if !ok { out.append("Musik-Lippe: " + name) } }
        let t0 = Date(timeIntervalSince1970: 0)
        func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
        for d in [0.8, -0.8, 1.5, -1.5] {
            var t = Track(title: "A", artist: "", isPlaying: true, position: 60, duration: 240, positionAt: t0)
            var c = LipClock(t, now: t0)
            t.position = 62 + d; t.positionAt = at(2)
            var last = 60.0, least = 9.0, most = 0.0
            for i in 1...720 {
                if i == 120 { c.update(t, now: at(2)) }
                let s = c.seconds(at: at(Double(i) / 60)) ?? -1
                least = min(least, s - last); most = max(most, s - last); last = s
            }
            check("Abweichung \(d) s zuckt (\(least * 60) … \(most * 60)-fach)", least * 60 > 0.74 && most * 60 < 1.26 && c.jumps == 0)
            check("Abweichung \(d) s nicht ausgeglichen", abs(last - 72 - d) < 0.001)
        }
        var t = Track(title: "A", artist: "", isPlaying: true, position: 60, duration: 240, positionAt: t0)
        var c = LipClock(t, now: t0)
        t.setPlaying(false, now: at(5)); c.update(t, now: at(5))
        check("Pause hält nicht", t.position == 65 && c.seconds(at: at(5)) == 65 && c.seconds(at: at(50)) == 65)
        t.position = 65.3; t.positionAt = at(5.5); c.update(t, now: at(5.5))
        check("Meldung in der Pause verschiebt", abs((c.seconds(at: at(9)) ?? 0) - 65) < 0.001)
        t.setPlaying(true, now: at(50)); c.update(t, now: at(50))
        check("Weiter springt", abs((c.seconds(at: at(50)) ?? 0) - 65) < 0.001 && c.jumps == 0)
        t.position = 100; t.positionAt = at(60); c.update(t, now: at(60))
        check("Spulen", c.seconds(at: at(60)) == 100 && c.jumps == 1)
        t.title = "B"; t.position = 100; c.update(t, now: at(60))
        check("neuer Titel", c.jumps == 2)
        check("über das Ende", c.seconds(at: at(1000)) == 240)
        return out
    }
}

extension Track {
    /// Anteil des Titels, der gespielt ist (0…1), oder nil, wenn die Länge fehlt (Sonos).
    func progress(at now: Date) -> Double? {
        guard let d = duration, d > 0, let s = seconds(at: now) else { return nil }
        return min(max(s / d, 0), 1)
    }

    /// Gemeldete Stelle, weitergerechnet bis `now` (Sekunden).
    func seconds(at now: Date) -> Double? { position.map { $0 + (isPlaying ? now.timeIntervalSince(positionAt) : 0) } }

    /// Pause oder Weiter, bevor die Quelle antwortet: Die Stelle bleibt, wo sie gerade ist.
    mutating func setPlaying(_ on: Bool, now: Date = Date()) {
        guard on != isPlaying else { return }
        position = seconds(at: now); positionAt = now; isPlaying = on
    }
}

/// Was „Spotify fortsetzen“ tut. Reine Entscheidung, damit sie sich prüfen lässt.
enum ResumePlan: Equatable {
    case sonos          // der gewählte Sonos-Raum ist im Netz: dort weiterspielen
    case playNow        // Spotify läuft: nach vorn holen und weiterspielen
    case launchThenPlay // Spotify läuft nicht: starten, warten bis bereit, weiterspielen

    /// Ein gemerkter Sonos-Raum zählt nur, wenn er gerade gefunden wird – sonst (anderes Netz, Raum aus) Spotify am Mac.
    static func decide(sonosActive: String?, rooms: [String], spotifyRunning: Bool) -> ResumePlan {
        if let id = sonosActive, rooms.contains(id) { return .sonos }
        return spotifyRunning ? .playNow : .launchThenPlay
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ name: String, _ got: ResumePlan, _ want: ResumePlan) { if got != want { out.append("Spotify fortsetzen \(name): \(got) statt \(want)") } }
        check("Sonos-Raum da", decide(sonosActive: "R1", rooms: ["R1"], spotifyRunning: false), .sonos)
        check("Sonos-Raum gemerkt, aber nicht im Netz", decide(sonosActive: "R1", rooms: [], spotifyRunning: false), .launchThenPlay)
        check("Sonos-Raum weg, Spotify läuft", decide(sonosActive: "R1", rooms: ["R2"], spotifyRunning: true), .playNow)
        check("Spotify läuft", decide(sonosActive: nil, rooms: [], spotifyRunning: true), .playNow)
        check("Spotify aus", decide(sonosActive: nil, rooms: [], spotifyRunning: false), .launchThenPlay)
        return out
    }
}

extension IslandModel {
    /// „Spotify fortsetzen“: spielt weiter, wo Spotify (oder der gewählte Sonos-Raum) stehen geblieben ist.
    /// Spotify kommt dabei sichtbar nach vorn; läuft es nicht, startet es, und Lotse wartet, bis es bereit ist.
    func resumeMusic() {
        musicHint = nil
        musicStarting = true
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Apps.spotify).isEmpty
        let plan = ResumePlan.decide(sonosActive: sonosActive, rooms: sonosRooms.map(\.id), spotifyRunning: running)
        log("Musik-Lippe: Spotify fortsetzen (\(plan))")
        switch plan {
        case .sonos:
            musicAction?("play")
            // Sonos meldet sich über die Abfrage; spätestens dann steht der Knopf wieder normal da.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.musicStarting = false }
        case .playNow:
            Apps.activate(Apps.spotify)
            spotifyPlay(tries: 1)
        case .launchThenPlay:
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Apps.spotify) else {
                musicStarting = false; musicHint = "Spotify ist auf diesem Mac nicht installiert."; log("Musik-Lippe: Spotify nicht installiert"); return
            }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
                DispatchQueue.main.async {
                    if let err { self?.musicStarting = false; self?.musicHint = "Spotify ließ sich nicht starten."; log("Musik-Lippe: Start fehlgeschlagen – \(err.localizedDescription)"); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.spotifyPlay(tries: 6) }
                }
            }
        }
    }

    static let spotifyLocked = L("Lotse darf Spotify nicht steuern. Hier klicken und Spotify einschalten.", "Lotse isn’t allowed to control Spotify. Click here and turn on Spotify.")
    /// Schickt Spotify „play“ und prüft, ob es spielt. Frisch gestartet ist Spotify oft noch nicht bereit – dann nochmal.
    /// Fehlt die Freigabe unter Automation, sagt das Menü es, statt still nichts zu tun.
    private func spotifyPlay(tries: Int) {
        // Läuft die Musik auf dem Mac, gehört sie nicht mehr dem gemerkten Sonos-Raum.
        sonosActive = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var err: NSDictionary?
            let state = NSAppleScript(source: "tell application \"Spotify\"\nplay\ndelay 0.4\nreturn player state as string\nend tell")?
                .executeAndReturnError(&err).stringValue
            let code = err?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async {
                guard let self else { return }
                // Erst wenn alle Versuche durch sind (oder es spielt), nimmt der Knopf „Spielt gleich …“ zurück.
                if code == -1743 || state == "playing" || tries <= 1 { self.musicStarting = false }
                if code == -1743 {
                    self.musicHint = Self.spotifyLocked
                    log("Musik-Lippe: Automation-Freigabe für Spotify fehlt")
                } else if state == "playing" {
                    log("Musik-Lippe: Spotify spielt")
                } else if tries > 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.spotifyPlay(tries: tries - 1) }
                } else {
                    log("Musik-Lippe: Spotify spielt nicht (\(state ?? "–"), Fehler \(code.map(String.init) ?? "–"))")
                }
            }
        }
    }
}

/// Haut von Lippe und Menü: dasselbe Glas wie das Dock (`DockGlass.surface`), nur links gerundet, rechts liegt der
/// Bildschirmrand. Die Fläche reicht 2 pt über den Fensterrand hinaus, damit dort keine Lichtkante steht.
private struct LipSkin: ViewModifier {
    var radius: CGFloat
    var ear: CGFloat
    /// Das Glas reicht so weit über den Bildschirmrand, dass seine Randbrechung dort nicht mehr zu sehen ist.
    static let overhang: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(DockGlass.surface(LipShape(radius: radius, ear: ear, overhang: Self.overhang))
                .padding(.trailing, -Self.overhang))
            .clipShape(LipShape(radius: radius, ear: ear, overhang: 0))
    }
}

/// Die Tönung der offenen Lippe, über dem Glas und unter dem Inhalt (`LipInk`).
private struct LipShade: View {
    var radius: CGFloat
    var ear: CGFloat
    @Environment(\.colorScheme) private var mode
    var body: some View {
        let shape = LipShape(radius: radius, ear: ear, overhang: LipSkin.overhang)
        if !LayoutProbe.active {
            shape.fill(Color.black.opacity(LipInk.tint(mode)))
                .overlay(shape.strokeBorder(Color.white.opacity(LipInk.rim), lineWidth: 1))
                .padding(.trailing, -LipSkin.overhang)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Form von Lippe und Menü: links gerundet, rechts am Bildschirmrand oben und unten mit nach innen gerundeten Ohren,
/// damit die Fläche aus dem Rand wächst statt davor zu schweben. `overhang`: so viel liegt rechts hinter dem Rand.
struct LipShape: InsettableShape {
    var radius: CGFloat
    var ear: CGFloat
    var overhang: CGFloat
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, ear) }
        set { radius = newValue.first; ear = newValue.second }
    }

    func inset(by amount: CGFloat) -> LipShape { var c = self; c.inset += amount; return c }

    func path(in rect: CGRect) -> Path {
        let edge = rect.maxX - overhang                       // Bildschirmrand
        let e = max(0, ear), top = rect.minY + e + inset, bottom = rect.maxY - e - inset
        let left = rect.minX + inset, right = rect.maxX - inset
        let r = max(0, min(radius - inset, (bottom - top) / 2, edge - e - left))
        var p = Path()
        p.move(to: CGPoint(x: right, y: rect.minY + inset))
        p.addLine(to: CGPoint(x: edge, y: rect.minY + inset))
        if e > 0 {   // oberes Ohr: Viertelkreis um (Rand − e, oben), nach innen gewölbt
            p.addArc(center: CGPoint(x: edge - e, y: rect.minY + inset), radius: e,
                     startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        }
        p.addLine(to: CGPoint(x: left + r, y: top))
        p.addArc(center: CGPoint(x: left + r, y: top + r), radius: r, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: left, y: bottom - r))
        p.addArc(center: CGPoint(x: left + r, y: bottom - r), radius: r, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: edge - e, y: bottom))
        if e > 0 {   // unteres Ohr
            p.addArc(center: CGPoint(x: edge - e, y: rect.maxY - inset), radius: e,
                     startAngle: .degrees(270), endAngle: .degrees(360), clockwise: false)
        }
        p.addLine(to: CGPoint(x: right, y: rect.maxY - inset))
        p.closeSubpath()
        return p
    }
}

/// Das ▶ in der Lippe: gedämpft grau ohne Musik, blau, wenn Musik läuft.
fileprivate struct LipGlyph: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        let playing = model.track?.isPlaying == true
        Image(systemName: "play.fill")
            .font(.system(size: 5.5, weight: .bold))
            .foregroundStyle(playing ? Theme.accent : DockInk.faint)
            .shadow(color: playing ? Theme.accent.opacity(0.6) : .clear, radius: 1.5)
            .frame(width: LipSpot.depth, height: LipSpot.length)
            .accessibilityLabel(playing ? L("Musik läuft", "Music playing") : L("Musik", "Music"))
    }
}

/// Die eingeklappte Lippe.
struct MusicLipView: View {
    @ObservedObject var model: IslandModel
    var glyph = true
    var body: some View {
        LipGlyph(model: model).opacity(glyph ? 1 : 0).accessibilityHidden(!glyph).padding(.vertical, LipSpot.lipEar)
            .modifier(LipSkin(radius: LipSpot.depth / 2, ear: LipSpot.lipEar))
            .frame(height: LipSpot.length + 2 * LipSpot.ear)
    }
}

/// Lippe und Menü als eine Fläche: Beim Öffnen wächst die Lippe gleichmäßig wie das Dock (Kurve wie `LipSpot.motion`) zum Menü auf,
/// der Inhalt taucht kurz danach weich auf; beim Schließen umgekehrt. Glas und Menü stehen dabei schon in Endgröße, nur der Ausschnitt
/// wandert, und den bewegt der Fensterserver: Die App rechnet im Hintergrund auf den Sparkernen und schaffte nicht jedes Bild,
/// solange sie Glas, Zuschnitt und Inhalt je Bild neu auslegte.
final class LipMorphView: NSView {
    /// Das Menü gibt es nur, solange es zu sehen ist: Sonst liefe sein Fortschritt weiter.
    final class Mount: ObservableObject { @Published var on = false }
    struct Surface: View {
        @ObservedObject var model: IslandModel
        var body: some View {
            DockGlass.surface(LipShape(radius: LipSpot.menuRadius, ear: LipSpot.ear, overhang: LipSkin.overhang))
                .padding(.trailing, -LipSkin.overhang)
                .frame(height: LipSpot.menuHeight(music: model.track != nil) + 2 * LipSpot.ear)
                .clipShape(LipShape(radius: LipSpot.menuRadius, ear: LipSpot.ear, overhang: 0))
                .animation(Motion.content, value: model.track != nil)
        }
    }
    /// Tönung in Endgröße wie das Glas darunter; ihre Deckkraft läuft mit der Form (`move`).
    struct Shade: View {
        @ObservedObject var model: IslandModel
        var body: some View {
            ZStack { LipShade(radius: LipSpot.menuRadius, ear: LipSpot.ear) }
                .frame(width: LipSpot.menuSize.width, height: LipSpot.menuHeight(music: model.track != nil) + 2 * LipSpot.ear)
                .clipShape(LipShape(radius: LipSpot.menuRadius, ear: LipSpot.ear, overhang: 0))
                .animation(Motion.content, value: model.track != nil)
        }
    }
    struct Content: View {
        @ObservedObject var model: IslandModel
        @ObservedObject var mount: Mount
        var body: some View {
            ZStack { Color.clear; if mount.on { MusicLipMenu(model: model) } }
                .animation(Motion.content, value: model.track != nil)
        }
    }

    private(set) var open = false
    private let stage = NSView(), shape = CAShapeLayer(), rim = CAShapeLayer(), rimInner = CAShapeLayer(), edges = NSView()
    private let glass: NSHostingView<Surface>, shade: NSHostingView<Shade>, card: LipHost<Content>, glyph: NSHostingView<AnyView>
    /// Die stehende Lippe. Mit `apart` gehört sie in ein eigenes Fenster: Ihr Glas nimmt den Ton seiner Umgebung im Fenster an und wäre
    /// im großen des Menüs heller.
    let lip: NSHostingView<MusicLipView>
    private let apart: Bool
    private let mount = Mount()
    private var music: Bool, turn = 0, watch: AnyCancellable?

    init(model: IslandModel, apart: Bool = false) {
        self.apart = apart
        glass = NSHostingView(rootView: Surface(model: model))
        shade = NSHostingView(rootView: Shade(model: model))
        card = LipHost(rootView: Content(model: model, mount: mount))
        lip = NSHostingView(rootView: MusicLipView(model: model, glyph: false))
        glyph = NSHostingView(rootView: Self.mark(model))
        music = model.track != nil
        super.init(frame: CGRect(x: 0, y: 0, width: LipSpot.menuSize.width, height: LipSpot.menuSize.height + 2 * LipSpot.ear))
        wantsLayer = true; stage.wantsLayer = true; edges.wantsLayer = true
        addSubview(stage)
        lip.wantsLayer = true
        if !apart { stage.addSubview(lip) }
        for v in [glass, shade, edges, glyph, card] as [NSView] { v.wantsLayer = true; stage.addSubview(v) }
        glass.sizingOptions = []; shade.sizingOptions = []; card.sizingOptions = []; lip.sizingOptions = []; glyph.sizingOptions = []
        glass.safeAreaRegions = []; shade.safeAreaRegions = []; card.safeAreaRegions = []; lip.safeAreaRegions = []; glyph.safeAreaRegions = []
        for (l, a) in [(rim, DockGlass.rim), (rimInner, DockGlass.rimInner)] {
            l.fillColor = nil; l.lineWidth = 1; l.strokeColor = CGColor(gray: 1, alpha: a); edges.layer?.addSublayer(l)
        }
        frames(); rest(); follow(model)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Das ▶ in der Bewegung. VoiceOver liest nur das der stehenden Lippe.
    private static func mark(_ m: IslandModel) -> AnyView { AnyView(LipGlyph(model: m).accessibilityHidden(true)) }

    /// Anderes Modell zeigen (Testbühne).
    func show(_ m: IslandModel) {
        glass.rootView = Surface(model: m); shade.rootView = Shade(model: m); card.rootView = Content(model: m, mount: mount); lip.rootView = MusicLipView(model: m, glyph: false); glyph.rootView = Self.mark(m)
        follow(m)
    }

    private func follow(_ m: IslandModel) {
        watch = m.$track.map { $0 != nil }.removeDuplicates().sink { [weak self] on in
            guard let self, on != self.music else { return }
            self.music = on
            self.paths()     // Menü mit und ohne Regler: andere Höhe; die Fläche selbst wandert in `Surface`
        }
    }

    override func layout() { super.layout(); frames() }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for l in [shape, rim, rimInner] { l.contentsScale = window?.backingScaleFactor ?? 2 }
    }
    private func frames() {
        stage.frame = bounds; glass.frame = bounds; shade.frame = bounds; card.frame = bounds; edges.frame = bounds
        let small = CGRect(x: bounds.maxX - LipSpot.depth, y: bounds.midY - LipSpot.length / 2 - LipSpot.ear, width: LipSpot.depth, height: LipSpot.length + 2 * LipSpot.ear)
        if !apart { lip.frame = small }
        glyph.frame = small.insetBy(dx: 0, dy: LipSpot.ear)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [shape, rim, rimInner] { l.frame = bounds }
        CATransaction.commit()
        if shape.animation(forKey: "move") == nil { paths() }
    }

    private func path(_ inset: CGFloat) -> CGPath {
        let ear = open ? LipSpot.ear : LipSpot.lipEar
        let size = open ? CGSize(width: LipSpot.menuSize.width, height: LipSpot.menuHeight(music: music)) : CGSize(width: LipSpot.depth, height: LipSpot.length)
        let r = CGRect(x: bounds.maxX - size.width, y: bounds.midY - size.height / 2 - ear, width: size.width + LipSkin.overhang, height: size.height + 2 * ear)
        return LipShape(radius: open ? LipSpot.menuRadius : LipSpot.depth / 2, ear: ear, overhang: LipSkin.overhang, inset: inset).path(in: r).cgPath
    }
    private func paths() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = path(open ? 0 : -1);      // zu 1 pt weiter: Die Lippe beschneidet sich selbst, doppelt würden ihre Ecken dünner
        rim.path = path(0.5); rimInner.path = path(1.5)
        CATransaction.commit()
    }
    /// Unsichtbares Glas in eigenem Fenster: nie ganz 0, sonst gibt das System seinen Hintergrund auf und es kommt schwarz zurück.
    private var asleep: CGFloat { apart ? Self.hush : 0 }
    private static let hush = CGFloat(0.004)
    /// Deckkräfte in Ruhe. Zu: nur die echte Lippe, offen: Glas in Endgröße mit eigener Kante; die wandernde Kante gibt es nur unterwegs.
    private func rest() {
        glass.alphaValue = open ? 1 : asleep; shade.alphaValue = open ? 1 : 0; card.alphaValue = open ? 1 : 0; lip.alphaValue = open ? asleep : 1; glyph.alphaValue = open ? 0 : 1; edges.alphaValue = 0
    }

    /// Form von da, wo sie gerade steht, zum neuen Ziel.
    private func move(_ seconds: Double) {
        // Der Ausschnitt gilt nur unterwegs: In Ruhe beschneidet sich jede Fläche selbst, zweimal beschnitten würden die Rundungen dünner.
        let mine = turn
        stage.layer?.mask = seconds > 0 ? shape : nil
        if seconds > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.turn == mine { self?.stage.layer?.mask = nil } } }
        let layers = [shape, rim, rimInner], from = layers.map { $0.presentation()?.path ?? $0.path }
        paths()
        guard seconds > 0 else { layers.forEach { $0.removeAnimation(forKey: "move") }; return }
        for (l, f) in zip(layers, from) {
            let a = CABasicAnimation(keyPath: "path")
            a.fromValue = f; a.toValue = l.path; a.duration = seconds; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            l.add(a, forKey: "move")
        }
        let k = CAKeyframeAnimation(keyPath: "opacity")
        // Aus der Lippe heraus steht die Kante sofort, zu ihr zurück bis zuletzt; am offenen Menü geht sie in die Kante des Glases über.
        k.values = open ? [1, 1, 0] : [edges.layer?.presentation()?.opacity ?? 0, 1, 1]; k.keyTimes = open ? [0, 0.85, 1] : [0, 0.15, 1]; k.duration = open ? seconds : seconds - Self.early
        edges.layer?.add(k, forKey: "move")
        // Die Tönung läuft mit der Form: gleiche Kurve, gleiche Dauer, beim Abbruch vom aktuellen Stand aus. Zu ist sie ganz weg.
        let s = CABasicAnimation(keyPath: "opacity")
        s.fromValue = shade.layer?.presentation()?.opacity ?? Float(shade.alphaValue); s.toValue = open ? 1 : 0
        s.duration = seconds; s.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shade.alphaValue = open ? 1 : 0
        shade.layer?.add(s, forKey: "move")
    }
    private func fade(_ v: NSView, _ to: CGFloat, _ seconds: Double, after: Double = 0) {
        guard let l = v.layer else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = l.presentation()?.opacity ?? Float(v.alphaValue); a.toValue = to
        a.duration = seconds; a.timingFunction = CAMediaTimingFunction(name: .easeOut); a.beginTime = CACurrentMediaTime() + after; a.fillMode = .backwards
        v.alphaValue = to
        l.add(a, forKey: "fade")
    }

    /// Bleibt für die Dauer der Bewegung bei `value` und nimmt danach ohne Blende den Ruhewert `to` an: Die Fläche ist nie durchscheinend.
    private func hold(_ v: NSView, _ value: CGFloat, _ seconds: Double, then to: CGFloat) {
        v.alphaValue = to; v.layer?.removeAnimation(forKey: "fade")
        guard value != to else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = value; a.toValue = value; a.duration = seconds
        v.layer?.add(a, forKey: "fade")
    }

    /// Beim Öffnen steht die Lippe im eigenen Fenster so lange weiter: Zwei Fenster schalten nicht sicher im selben Bild, sonst fehlte sie eines lang.
    /// Beim Schließen übernimmt die stehende Lippe so kurz vor dem Ende: Die Form ist dann noch 1 bis 2 pt breiter, der Tonwechsel fällt in
    /// ihren letzten Schritt. Überblenden hilft nicht, Glas auf Glas zeichnet die Lippe in der größeren Fläche ab.
    private static let early = 0.025

    func setOpen(_ on: Bool, animated: Bool = true) {
        guard on != open else { return }
        open = on; turn += 1
        let mine = turn
        if !animated || Motion.reduced {
            // „Bewegung reduzieren“: Lippe und Menü wechseln ohne Wachsen, die Fläche blendet nur ein.
            mount.on = on; move(0)
            for v in [glass, shade, card, lip, glyph, edges] as [NSView] { v.layer?.removeAllAnimations() }
            rest()
            if animated {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 0; a.toValue = 1; a.duration = Motion.duration; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                stage.layer?.add(a, forKey: "fade")
                if !on, apart { lip.layer?.add(a, forKey: "fade") }
            }
            return
        }
        let t = LipSpot.motionDuration
        // Beim Abbruch mitten im Schließen ist die Lippe noch nicht zu sehen; stünde sie hier trotzdem auf, blitzte sie durch die Tönung.
        let standing: CGFloat = apart && (lip.layer?.presentation()?.opacity ?? Float(lip.alphaValue)) > 0.5 ? 1 : asleep
        move(t)
        if on { hold(glass, 1, t, then: 1); hold(lip, standing, Self.early, then: asleep); fade(glyph, 0, 0.06); fade(card, 1, 0.22, after: 0.16) }
        else { hold(glass, 1, t - Self.early, then: asleep); hold(lip, asleep, t - Self.early, then: 1); fade(glyph, 1, 0.15, after: 0.2); fade(card, 0, 0.09) }
        CATransaction.flush()        // erst die Bewegung losschicken, dann das Menü aufbauen
        if on { DispatchQueue.main.async { [weak self] in if self?.open == true { self?.mount.on = true } } }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in if self?.turn == mine { self?.mount.on = false } } }
    }
}

/// Die Form zwischen Lippe (0) und Menü (1): Breite, Höhe und Ecken wandern gemeinsam (für Probebilder; am Bildschirm: `LipMorphView`).
private struct LipForm: ViewModifier, Animatable {
    var progress: CGFloat
    /// Höhe des offenen Menüs: mit Musik um den Regler höher.
    var height: CGFloat = LipSpot.menuSize.height
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, height) }
        set { progress = newValue.first; height = newValue.second }
    }
    func body(content: Content) -> some View {
        let p = progress
        let e = LipSpot.lipEar + (LipSpot.ear - LipSpot.lipEar) * p
        content
            .frame(width: LipSpot.depth + (LipSpot.menuSize.width - LipSpot.depth) * p,
                   height: LipSpot.length + (height - LipSpot.length) * p, alignment: .trailing)
            .padding(.vertical, e)
            .background(LipShade(radius: LipSpot.depth / 2 + (LipSpot.menuRadius - LipSpot.depth / 2) * p, ear: e).opacity(p))
            .modifier(LipSkin(radius: LipSpot.depth / 2 + (LipSpot.menuRadius - LipSpot.depth / 2) * p, ear: e))
    }
}

/// Ein Einzelbild der Bewegung (Probebilder): Form bei `progress`, Inhalt und ▶ mit eigener Deckkraft.
struct MusicLipShape: View {
    @ObservedObject var model: IslandModel
    var progress: Double
    var menuOpacity: Double
    var glyphOpacity: Double
    var body: some View {
        ZStack(alignment: .trailing) {
            Color.clear
            ZStack(alignment: .trailing) {
                MusicLipMenu(model: model).opacity(menuOpacity)
                LipGlyph(model: model).opacity(glyphOpacity)
            }
            .modifier(LipForm(progress: progress, height: LipSpot.menuHeight(music: model.track != nil)))
        }
        .frame(width: LipSpot.menuSize.width, height: LipSpot.menuSize.height + 2 * LipSpot.ear)
    }
}

/// Wo der Balken gerade steht. Rechnet aus Startstelle und verstrichener Zeit, nicht aus gerundeten Sekunden. Meldet die Quelle
/// eine etwas andere Stelle (bis `soft`), läuft er so lange ein Viertel schneller oder langsamer, bis es passt – nie rückwärts.
/// Größere Sprünge (gespult, neuer Titel) gelten sofort. In der Pause steht er genau dort, wo er war.
struct LipClock: Equatable {
    static let soft = 1.5, rate = 0.25

    private(set) var song: String
    private(set) var duration: Double?
    private(set) var playing: Bool
    /// Zählt die Sprünge: Dort blendet der Balken über, statt zu wandern.
    private(set) var jumps = 0
    private var base: Double?          // gemeldete Stelle zum Zeitpunkt `at`
    private var at: Date
    private var offset = 0.0           // so weit steht der Balken noch vor (+) oder hinter (−) der gemeldeten Stelle

    init(_ t: Track, now: Date = Date()) {
        song = t.title + "\n" + t.artist; duration = t.duration; playing = t.isPlaying
        base = t.seconds(at: now); at = now
    }

    mutating func update(_ t: Track, now: Date = Date()) {
        var next = LipClock(t, now: now)
        next.jumps = jumps
        if next.song == song, let old = seconds(at: now), let new = next.base, abs(old - new) <= Self.soft { next.offset = old - new }
        else { next.jumps += 1 }
        self = next
    }

    /// Angezeigte Stelle in Sekunden, nil ohne gemeldete Stelle (Sonos).
    func seconds(at now: Date) -> Double? {
        guard let base else { return nil }
        let dt = playing ? max(0, now.timeIntervalSince(at)) : 0
        let rest = max(0, abs(offset) - Self.rate * dt) * (offset < 0 ? -1 : 1)
        return min(max(base + dt + rest, 0), duration ?? .infinity)
    }

    func progress(at now: Date) -> Double? {
        guard let d = duration, d > 0, let s = seconds(at: now) else { return nil }
        return s / d
    }
}

/// Fortschritt und Zeiten der Musik-Lippe. Läuft nur, solange das Menü offen ist (sonst gibt es die Ansicht nicht) und Musik
/// spielt; der Balken wandert dabei höchstens 2 pt je Sekunde, rund `fps` Bilder im gleichmäßigen Takt des Bildschirms reichen für einen ruhigen Lauf.
struct LipTimeline: View {
    var track: Track
    @State private var clock: LipClock
    @State private var start = Date()
    static let fps = 20.0

    init(track: Track) { self.track = track; _clock = State(initialValue: LipClock(track)) }

    private struct Key: Equatable { var title, artist: String; var playing: Bool; var position, duration: Double?; var at: Date }

    var body: some View {
        Group {
            if Motion.reduced {     // ein ruhiger Schritt je Sekunde; `.animation` hielte so lange Abstände nicht ein
                TimelineView(.periodic(from: start, by: 1)) { ctx in content(ctx.date) }
            } else {
                TimelineView(.animation(minimumInterval: Motion.evenInterval(Self.fps), paused: !clock.playing)) { ctx in content(ctx.date) }
            }
        }
        .onChange(of: Key(title: track.title, artist: track.artist, playing: track.isPlaying, position: track.position,
                          duration: track.duration, at: track.positionAt)) { _, _ in
            var next = clock
            next.update(track)
            if next.jumps == clock.jumps { clock = next } else { withAnimation(Motion.fade) { clock = next } }
        }
    }

    private func content(_ now: Date) -> some View {
        VStack(spacing: LipSpot.barToTimes) {
            LipProgress(progress: clock.progress(at: now), playing: clock.playing)
                .id(clock.jumps).transition(.opacity)
            LipTimes(played: clock.seconds(at: now).map { Int($0.rounded()) }, total: clock.duration.map { Int($0.rounded()) })
                .transaction { $0.animation = nil }
        }
    }
}

/// Gespielt und übrig. Eigene Ansicht mit ganzen Sekunden: Sie zeichnet nur neu, wenn sich eine Zahl ändert, und beide
/// Zeiten wechseln im selben Augenblick.
private struct LipTimes: View {
    var played: Int?, total: Int?
    var body: some View {
        HStack {
            Text(MusicLipMenu.clock(total == nil ? nil : played.map(Double.init)))
            Spacer(minLength: 0)
            Text(MusicLipMenu.clock(played.flatMap { p in total.map { Double(max(0, $0 - p)) } }, minus: true))
        }
        .font(Theme.font(TypeScale.caption, .medium)).monospacedDigit().foregroundStyle(LipInk.second)
        .frame(height: LipSpot.timesHeight)
    }
}

/// Fortschritt des Titels in der Lichtsprache der Nutzungs-Ringe: Am Ende des gefüllten Teils sitzt derselbe Lichtpunkt (`spark`)
/// in einem weichen Schein. Kein Griff: Der Kern ist schmaler als der Balken, ohne Rand und Schatten. Er wandert nur mit dem
/// Fortschritt; in der Pause wird er blasser. Punkt und Schein ragen über den Balken hinaus, ohne Platz zu beanspruchen.
/// Gezeichnet statt angeordnet: Rahmen und Versatz rundet SwiftUI auf ganze Pixel, das Ende würde dann in Rucken wandern.
struct LipProgress: View {
    /// nil = Länge unbekannt (Sonos): blasse, leere Bahn ohne Licht.
    var progress: Double?
    var playing: Bool

    /// Radien: Kern (Balken 4 hoch), Hof wie am Ring, Schein. Der Schein bleibt weit im 16-pt-Rand der Lippe.
    static let core = 1.7, glow = 4.8, reach = 9.0
    static let paused = 0.4

    var body: some View {
        let h = LipSpot.barHeight
        // Nie kürzer als hoch: Sonst wäre das Ende kein Halbkreis, und das Licht stünde neben dem Balken.
        func end(_ width: CGFloat) -> CGFloat { max(h, width * (progress ?? 0)) }
        return Capsule().fill(DockInk.raised)
            .overlay {
                if progress != nil {
                    Canvas { c, sz in
                        c.fill(Capsule().path(in: CGRect(x: 0, y: 0, width: end(sz.width), height: h)), with: .color(Theme.accent))
                    }
                }
            }
            .overlay {
                if progress != nil {
                    Canvas { c, sz in
                        let m = CGPoint(x: Self.reach + end(sz.width - 2 * Self.reach) - h / 2, y: sz.height / 2)
                        let halo = Gradient(stops: [.init(color: Theme.accent.opacity(0.55), location: 0), .init(color: Theme.accent.opacity(0.28), location: 0.4),
                                                    .init(color: Theme.accent.opacity(0.08), location: 0.72), .init(color: Theme.accent.opacity(0), location: 1)])
                        c.fill(Path(ellipseIn: CGRect(x: m.x - Self.reach, y: m.y - Self.reach, width: 2 * Self.reach, height: 2 * Self.reach)),
                               with: .radialGradient(halo, center: m, startRadius: 0, endRadius: Self.reach))
                        spark(c, m, core: Self.core, glow: Self.glow)
                    }
                    .padding(.horizontal, -Self.reach).padding(.vertical, h / 2 - Self.reach)
                    .opacity(playing ? 1 : Self.paused)
                    .animation(Motion.fade, value: playing)
                    .allowsHitTesting(false)
                }
            }
            .frame(height: h)
            .opacity(progress == nil ? 0.4 : 1)
            .accessibilityHidden(true)      // die Zeiten darunter sagen dasselbe
    }
}

/// Das herausgefahrene Musik-Menü: Cover, Titel, Raumwahl, ⏮ ⏯ ⏭, Fortschritt. Ohne Musik „Nichts läuft“.
struct MusicLipMenu: View {
    @ObservedObject var model: IslandModel
    @State private var hovered: String?

    var body: some View {
        Group {
            if let t = model.track { playing(t) } else { idle }
        }
        .modifier(LandedOverlay(model: model, place: .lip, dock: true))
        .padding(LipSpot.menuPad)
        .frame(width: LipSpot.menuSize.width, height: LipSpot.menuHeight(music: model.track != nil))
        .environment(\.colorScheme, .dark)      // die Tönung ist in beiden Modi dunkel, also immer helle Schrift
    }

    /// Wie „Jetzt läuft“ im Kontrollzentrum: oben Cover, Titel und Raumwahl, darunter der Fortschritt mit Zeiten,
    /// darunter mittig ⏮ ⏯ ⏭. Alles eine Gruppe auf denselben Kanten (Rand `LipSpot.menuPad`).
    private func playing(_ t: Track) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { Apps.activate(Apps.spotify) } label: {
                    HStack(spacing: 8) {
                        Cover(image: t.artwork, size: LipSpot.coverSize, radius: LipSpot.itemRadius)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.discreet ? (t.isPlaying ? L("Musik läuft", "Music playing") : L("Pausiert", "Paused")) : t.title)
                                .font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(LipInk.title)
                            if !model.discreet { Text(t.artist).font(Theme.font(TypeScale.small)).foregroundStyle(LipInk.second) }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press).help(L("Spotify öffnen", "Open Spotify"))
                rooms.padding(.trailing, -LipSpot.roomsOptical)
            }
            .frame(height: LipSpot.coverSize)
            Spacer().frame(height: LipSpot.coverToBar)
            LipTimeline(track: t)
            .frame(height: LipSpot.barHeight + LipSpot.barToTimes + LipSpot.timesHeight)
            Spacer().frame(height: LipSpot.timesToKeys)
            HStack(spacing: LipSpot.keySpacing) {
                key("backward.fill", L("Zurück", "Previous"), 13) { model.musicCommand("previous track") }
                key(t.isPlaying ? "pause.fill" : "play.fill", t.isPlaying ? "Pause" : L("Abspielen", "Play"), 18) { model.musicCommand("playpause") }
                key("forward.fill", L("Weiter", "Next"), 13) { model.musicCommand("next track") }
            }
            .frame(maxWidth: .infinity).frame(height: LipSpot.keySize)
            Spacer().frame(height: LipSpot.keysToRoom)
            RoomVolumeRow(model: model, room: model.room)
        }
    }

    /// Minuten:Sekunden; ohne Wert Striche, damit die Zeile ihre Breite behält.
    static func clock(_ seconds: Double?, minus: Bool = false) -> String {
        guard let s = seconds, s.isFinite, s >= 0 else { return minus ? "−–:––" : "–:––" }
        let n = Int(s.rounded())
        return (minus ? "−" : "") + String(format: "%d:%02d", n / 60, n % 60)
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Cover(image: nil, size: LipSpot.coverSize, radius: LipSpot.itemRadius).opacity(0.5)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Nichts läuft", "Nothing playing")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(LipInk.title)
                    Text(L("Spotify ist gerade still", "Spotify is quiet right now")).font(Theme.font(TypeScale.small)).foregroundStyle(LipInk.second)
                    if let h = model.musicHint {
                        let line = Text(h).font(Theme.font(TypeScale.caption)).foregroundStyle(LipInk.accent(or: LipInk.title)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if h == IslandModel.spotifyLocked {
                            Button { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) } label: { line }
                                .buttonStyle(.press).help(L("Systemeinstellungen → Automation öffnen", "Open System Settings → Automation"))
                        } else { line }
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 10)
            Button(action: model.resumeMusic) {
                HStack(spacing: 8) {
                    // Sofort quittieren: Nach dem Klick steht schon „Spielt gleich …“, bis Spotify spielt oder aufgibt.
                    Image(systemName: model.musicStarting ? "pause.fill" : "play.fill").font(.system(size: 11, weight: .bold))
                    Text(model.musicStarting ? L("Spielt gleich …", "Starting …") : L("Spotify fortsetzen", "Resume Spotify")).font(Theme.font(TypeScale.body, .medium))
                }
                .foregroundStyle(hovered == "resume" ? Theme.onIce : LipInk.button)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: LipSpot.itemRadius, style: .continuous)
                    .fill(hovered == "resume" ? LipInk.lit : DockInk.raised))
                .contentShape(Rectangle())
            }
            .buttonStyle(.press).disabled(model.musicStarting)
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? "resume" : nil } }
        }
    }

    /// Raumwahl über Spotify Connect und Sonos: Ein Klick zeigt die Geräte und schickt die Musik dorthin.
    private var rooms: some View {
        let on = hovered == "rooms"
        let elsewhere = model.sonosActive != nil || model.spotifyRemote != nil || model.spotifyDevices.contains { $0.active && $0.type.lowercased() != "computer" }
        // Nur, was Spotify anbietet: Ein eigener Sonos-Weg daneben kam der Spotify-Wiedergabe in die Quere.
        let devices = model.spotifyDevices
        return Menu {
            if !model.spotifyConnected {
                Button(L("Mit Spotify verbinden …", "Connect to Spotify …")) { model.openSettings?() }
            } else {
                if !devices.isEmpty {
                    Section("Spotify Connect") {
                        ForEach(devices) { d in
                            Button { Task { await SpotifyConnect.shared.play(on: d) } } label: {
                                Label(d.name, systemImage: d.active ? "checkmark" : d.symbol)
                            }
                        }
                    }
                }
                if devices.isEmpty { Text(L("Keine Räume gefunden", "No rooms found")) }
            }
        } label: {
            Image(systemName: elsewhere ? "hifispeaker.2.fill" : "hifispeaker.fill").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? Theme.onIce : elsewhere ? Theme.accent : DockInk.primary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(on ? Color.white.opacity(0.92) : .clear))
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(L("Raum wählen", "Choose a room")).accessibilityLabel(L("Raum wählen", "Choose a room"))
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovered = h ? "rooms" : (hovered == "rooms" ? nil : hovered) }
            if h, model.spotifyConnected {
                Task { await SpotifyConnect.shared.refreshDevices() }
                Task { await SpotifyConnect.shared.refreshRooms() }
            }
        }
    }

    private func key(_ symbol: String, _ label: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        let on = hovered == symbol
        return Button(action: action) {
            // Wie im Kontrollzentrum ohne Kreis: Beim Überfahren wird das Zeichen hell und etwas größer.
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .foregroundStyle(on ? Color.white : DockInk.primary)
                .frame(width: LipSpot.keyHit, height: LipSpot.keySize)
                .scaleEffect(on ? 1.12 : 1)
                .contentShape(Rectangle().inset(by: -(LipSpot.keyHit - LipSpot.keySize) / 2))
        }
        .buttonStyle(.press).help(label).accessibilityLabel(label)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? symbol : (hovered == symbol ? nil : hovered) } }
    }
}

/// Ein randloses Fenster, das nie aktiv wird: Klicks auf die Knöpfe nehmen der vorderen App nicht den Fokus.
private final class LipPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Der erste Klick zählt sofort, auch wenn Lotse nicht vorne ist.
fileprivate final class LipHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Die Klickfläche der stehenden Lippe: zeichnet nichts, sagt VoiceOver aber, was dort ist.
private struct LipTouch: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        Color.clear.contentShape(Rectangle()).accessibilityElement().accessibilityLabel(model.track?.isPlaying == true ? L("Musik läuft", "Music playing") : L("Musik", "Music"))
    }
}

/// Lippe und Menü am rechten Rand. Die Lippe steht immer (Schalter in Einstellungen → Dock), nur nicht in Vollbild-Spaces:
/// Wie die Insel tritt sie allen Spaces bei, aber nicht den Vollbild-Spaces. Das Menü nimmt nur offen Klicks
/// an; die Lippe selbst ist genau 9 pt breit.
final class DockMusicWindow {
    private let model: IslandModel
    private let lipPanel: LipPanel
    private let menuPanel: LipPanel
    /// Zeichnet die stehende Lippe (`LipMorphView.lip`), nimmt nie Klicks an.
    private let lookPanel: LipPanel
    private var panels: [LipPanel] { [lipPanel, lookPanel, menuPanel] }      // von unten nach oben
    private var timer: Timer?
    private var hover: Timer?
    private var bag: [Any] = []
    private var lastState = ""
    private var lipFrame: CGRect?
    private var menuFrame: CGRect?
    private var open = false
    private var since: Date?
    /// Ein Aufklappmenü (Raumwahl) ist offen: Es reicht oft über den Rand des Menüs hinaus, also nicht einfahren.
    private var menuTracking = false
    private let morph: LipMorphView

    /// Nur für den Prüfstand (`--ring-film lippe-tausch`): dieses Rechteck gilt als Bildschirm, umgeschaltet wird mit `film`.
    private let probe: CGRect?
    var filmWindows: [NSWindow] { [lipPanel, menuPanel, lookPanel] }
    func film(_ on: Bool) { setOpen(on) }

    init(model: IslandModel, probe: CGRect? = nil) {
        self.model = model; self.probe = probe
        func panel() -> LipPanel {
            let p = LipPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            return p
        }
        lipPanel = panel()
        menuPanel = panel()
        lookPanel = panel()
        lipPanel.contentView = LipHost(rootView: LipTouch(model: model))
        lipPanel.ignoresMouseEvents = false      // ausdrücklich: Das Fenster ist durchsichtig und bekäme sonst keinen Klick
        menuPanel.ignoresMouseEvents = true
        morph = LipMorphView(model: model, apart: true)
        menuPanel.contentView = morph
        lookPanel.contentView = morph.lip
        lookPanel.ignoresMouseEvents = true
        Stage.windows.append { [weak self] m in
            guard let self else { return }
            (self.lipPanel.contentView as? LipHost<LipTouch>)?.rootView = LipTouch(model: m ?? model)
            self.morph.show(m ?? model)
            self.lipPanel.ignoresMouseEvents = m != nil
        }
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            bag.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.update() }
            })
        }
        bag.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.update() })
        bag.append(NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in self?.menuTracking = true })
        bag.append(NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuTracking = false; self?.since = nil
        })
        bag.append(model.$dockMusicOn.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        update()
    }

    /// Rechnet die Lage neu und blendet die Lippe ein oder aus.
    func update() {
        let on = model.dockMusicOn
        if model.dockMusicHint != on { model.dockMusicHint = on }   // oben in der Pille bleibt dann nur das Cover
        let screens = NSScreen.screens
        guard on, !screens.isEmpty else {
            timer?.invalidate(); timer = nil; hover?.invalidate(); hover = nil
            setOpen(false); panels.forEach { $0.orderOut(nil) }; lipFrame = nil
            report(on ? "kein Bildschirm" : "abgeschaltet")
            return
        }
        if probe == nil, timer == nil { timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.update() } }
        if probe == nil, hover == nil { hover = Timer.scheduledTimer(withTimeInterval: 1 / LipSpot.pollRate, repeats: true) { [weak self] _ in self?.trackMouse() } }
        let list = probe.map { [(frame: $0, visible: $0)] } ?? screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
        let dock = probe == nil ? DockReader.frame() : nil
        let i = LipSpot.screenIndex(dock: dock, screens: list) ?? 0
        let l = LipSpot.lip(screen: list[i].frame), m = LipSpot.menu(screen: list[i].frame)
        if lipFrame != l { lipPanel.setFrame(l.insetBy(dx: 0, dy: LipSpot.ear), display: true); lookPanel.setFrame(l, display: true) }      // Klickfläche ohne die leeren Streifen neben den Ohren
        if menuPanel.frame != m { menuPanel.setFrame(m, display: true) }
        lipFrame = l; menuFrame = m
        if panels.contains(where: { !$0.isVisible }) { panels.forEach { $0.orderFrontRegardless() } }
        report(lipPanel.isOnActiveSpace ? "Lippe am rechten Rand (Bildschirm \(i + 1))" : "ausgeblendet (Vollbild)")
    }

    private func report(_ s: String) {
        guard s != lastState else { return }
        lastState = s
        log("Musik-Lippe: \(s)")
    }

    /// Maus auf die Lippe (kurz verweilen): Das Menü wächst heraus. Verlässt die Maus es, schrumpft es nach kurzer Zeit.
    private func trackMouse() {
        guard let l = lipFrame, let m = menuFrame else { return }
        // In Vollbild-Spaces ist die Lippe nicht zu sehen – dann holt auch der Rand nichts heraus.
        guard lipPanel.isOnActiveSpace else { since = nil; setOpen(false); return }
        if menuTracking { since = nil; return }
        if let on = Stage.lip { since = nil; setOpen(on); menuPanel.ignoresMouseEvents = true; return }   // Testbühne
        // Griff des Lautstärkereglers in der Hand: Das Menü bleibt, auch wenn die Maus beim Ziehen herausrutscht.
        if model.room.held {
            if NSEvent.pressedMouseButtons & 1 != 0 { since = nil; return }
            model.room.release()   // das Loslassen kam nicht an (z. B. Wechsel des Schreibtischs)
        }
        // Zum Nachmessen am echten Bildschirm: `defaults write local.lotse.app lipHoldOpen -bool true` hält das Menü offen.
        if UserDefaults.standard.bool(forKey: "lipHoldOpen") { since = nil; setOpen(true); return }
        let spare = (LipSpot.menuSize.height - LipSpot.menuHeight(music: model.track != nil)) / 2
        let wants = LipSpot.wantsOpen(mouse: NSEvent.mouseLocation, lip: l, menu: m.insetBy(dx: 0, dy: spare), open: open)
        // `since` zählt, wie lange der Zustand schon vom jetzigen abweicht (zu + Maus da, oder offen + Maus weg).
        if wants == open { since = nil; return }
        let now = Date()
        if since == nil { since = now }
        let next = LipSpot.decide(open: open, wants: wants, held: now.timeIntervalSince(since!))
        if next != open { since = nil; setOpen(next) }
    }

    /// Alle Fenster bleiben immer stehen, geschaltet wird nur ihre Deckkraft: Neu eingeblendet baut sich Systemglas sichtbar neu auf.
    /// Klicks nimmt es nur offen; sonst fängt sie `lipPanel` darunter, das genau so groß ist wie die Lippe und nichts zeichnet.
    private func setOpen(_ on: Bool) {
        guard on != open else { return }
        open = on
        if model.dockMusicShown != on { model.dockMusicShown = on }
        menuPanel.ignoresMouseEvents = !on     // beim Schrumpfen nimmt die leere Fläche keine Klicks mehr weg
        if on {
            log("Musik-Lippe: Menü auf")
            DispatchQueue.main.async { [weak self] in if self?.open == true { self?.morph.setOpen(true) } }
        } else {
            morph.setOpen(false)
        }
    }

    deinit {
        timer?.invalidate(); hover?.invalidate()
        bag.forEach { if !($0 is AnyCancellable) { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) } }
    }
}
