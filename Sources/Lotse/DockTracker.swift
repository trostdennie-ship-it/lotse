import AppKit
import ApplicationServices

/// Verfolgt die Dock-Leiste laufend, damit die Pillen mit ihr hoch- und herunterfahren.
/// macOS meldet Bewegungen des Docks nicht (AXMoved/AXResized gibt es dort nicht), also wird abgefragt: 60-mal je Sekunde,
/// solange das Dock sich bewegt oder die Maus unten am Rand ist, sonst 5-mal. Gelesen wird neben dem Hauptfaden –
/// eine Abfrage kostet rund 0,1 ms, in Ausreißern aber 30 ms, und die dürfen die Insel nicht anhalten.
final class DockTracker {
    static let shared = DockTracker()
    static let fast = 1.0 / 60, idle = 0.2
    /// So lange nach der letzten Änderung gilt das Dock noch als bewegt.
    static let settle = 0.3
    /// Maus so nah am unteren Rand: Das Dock kann gleich kommen.
    static let edge: CGFloat = 100

    /// Zuletzt gelesene Leiste (Cocoa-Koordinaten), auch unter dem Bildschirmrand. nil: nicht lesbar. Nur im Hauptfaden.
    private(set) var frame: CGRect?
    private(set) var moving = false
    /// Abstand zwischen Unterkante der Symbolliste und Unterkante des Glases; am fest stehenden Dock nachgemessen (`learn`).
    private(set) var drop = DockSpot.defaultDrop

    private var followers: [(on: () -> Bool, move: () -> Void)] = []
    private var logged: CGRect?
    private var observer: Any?

    // Nur auf `queue`:
    private let queue = DispatchQueue(label: "lotse.dock", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var list: AXUIElement?
    private var last: CGRect?
    private var lastChange = Date.distantPast
    private var settled = true
    private var isFast = false
    private var screens: [CGRect] = []

    /// `move` läuft im Hauptfaden nach jeder Änderung, in der Reihenfolge der Anmeldung (die Ablage richtet sich nach dem Termin).
    func follow(while on: @escaping () -> Bool, _ move: @escaping () -> Void) {
        followers.append((on, move))
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    /// Abfragen, solange mindestens ein Widget eingeschaltet ist.
    func refresh() {
        let on = followers.contains { $0.on() }
        let frames = NSScreen.screens.map(\.frame)
        queue.async { [self] in
            screens = frames
            if on, timer == nil {
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.setEventHandler { [weak self] in self?.tick() }
                timer = t
                isFast = false
                t.schedule(deadline: .now(), repeating: Self.idle, leeway: .milliseconds(40))
                t.resume()
            } else if !on, let t = timer { t.cancel(); timer = nil; last = nil; list = nil }
        }
    }

    private func tick() {
        let now = Date()
        let f = read()
        if f != last {
            last = f; lastChange = now; settled = false
            DispatchQueue.main.async { [self] in frame = f; moving = true; followers.forEach { if $0.on() { $0.move() } } }
        } else if !settled, now.timeIntervalSince(lastChange) > Self.settle {
            settled = true
            DispatchQueue.main.async { [self] in moving = false; learn(); followers.forEach { if $0.on() { $0.move() } } }
        }
        let want = !settled || Self.nearEdge(mouse: mouse(), screens: screens)
        guard want != isFast, let t = timer else { return }
        isFast = want
        let step = want ? Self.fast : Self.idle
        t.schedule(deadline: .now() + step, repeating: step, leeway: .milliseconds(want ? 1 : 40))
    }

    static func nearEdge(mouse m: CGPoint?, screens: [CGRect]) -> Bool {
        guard let m else { return false }
        return screens.contains { m.x >= $0.minX && m.x <= $0.maxX && m.y >= $0.minY - 1 && m.y <= $0.minY + edge }
    }

    private func mouse() -> CGPoint? {
        guard let p = CGEvent(source: nil)?.location, let h = screens.first?.height else { return nil }
        return CGPoint(x: p.x, y: h - p.y)
    }

    private func learn() {
        guard let d = frame else { if logged != nil { logged = nil; log("Dock-Verfolgung: nicht lesbar") }; return }
        guard let s = DockSpot.screen(dock: d, screens: NSScreen.screens.map(\.frame)).map({ NSScreen.screens[$0] }), d.minY >= s.frame.minY else { return }
        if !DockSpot.autohide, let x = DockSpot.learnDrop(dock: d, screen: s.frame, visible: s.visibleFrame) { drop = x }
        if logged != d { logged = d; log("Dock-Verfolgung: x \(Int(d.minX)) y \(Int(d.minY)) b \(Int(d.width)) h \(Int(d.height)), Glas \(Int(drop)) tiefer") }
    }

    private func read() -> CGRect? {
        if let l = list, let r = rect(l) { return r }
        list = DockReader.list()
        return list.flatMap(rect)
    }

    private func rect(_ l: AXUIElement) -> CGRect? {
        guard let h = screens.first?.height else { return nil }
        return DockReader.rect(l, primaryHeight: h)
    }
}

/// Zeigt eine Pille an ihrem Platz oder nimmt sie weg – für Nutzung, Termin und Ablage gleich.
enum DockPill {
    /// `r`: Platz neben dem Dock, auch unter dem Bildschirmrand (Dock ausgeblendet). Liefert, ob die Pille zu sehen ist.
    @discardableResult
    static func show(_ panel: NSPanel, at r: CGRect?, animateResize: Bool = false) -> Bool {
        let screens = NSScreen.screens.map(\.frame)
        guard let r, DockSpot.onScreen(r, screens: screens, still: Motion.reduced) else {
            if panel.isVisible { panel.orderOut(nil) }
            return false
        }
        // Weich in der Breite wachsen nur am stehenden Dock: `animate` hält sonst mitten in der Fahrt an.
        let resize = animateResize && panel.isVisible && !DockTracker.shared.moving && panel.frame.minY == r.minY
        if panel.frame != r { panel.setFrame(r, display: true, animate: resize) }
        if !panel.isVisible {
            // Kommt sie mit dem Dock von unten, braucht sie keine Blende; sonst (neuer Termin, Datei gezogen) blendet sie ein.
            let rising = r.minY < (screens.first { $0.minX <= r.midX && r.midX <= $0.maxX && r.intersects($0) }?.minY ?? r.minY)
            panel.alphaValue = rising ? 1 : 0
            panel.orderFrontRegardless()
            if !rising { NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 } }
        }
        return true
    }
}
