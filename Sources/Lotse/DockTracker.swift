import AppKit
import ApplicationServices

/// Verfolgt die Dock-Leiste laufend, damit die Pillen mit ihr hoch- und herunterfahren.
/// macOS meldet Bewegungen des Docks nicht (AXMoved/AXResized gibt es dort nicht), also wird abgefragt: 60-mal je Sekunde,
/// solange das Dock sich bewegt oder die Maus unten am Rand ist, sonst 5-mal. Ein neues Symbol meldet macOS sofort
/// (AXCreated, noch bevor das Dock wächst) – das weckt die schnelle Abfrage, sonst lägen die Pillen bis zu 0,2 s darüber. Gelesen wird neben dem Hauptfaden –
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
    private var notifier: AXObserver?

    /// `move` läuft im Hauptfaden nach jeder Änderung, in der Reihenfolge der Anmeldung (die Ablage richtet sich nach dem Termin).
    func follow(while on: @escaping () -> Bool, _ move: @escaping () -> Void) {
        followers.append((on, move))
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
            for n in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.wake() }
            }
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

    /// Gleich bewegt sich das Dock: sofort lesen und schnell weiterfragen.
    private func wake() {
        queue.async { [self] in
            guard timer != nil else { return }
            lastChange = Date(); settled = false
            tick()
        }
    }

    /// Meldet sich beim Dock für neue und entfernte Symbole an. Nach einem Neustart des Docks gibt es eine neue Liste, also neu.
    private func listen(_ l: AXUIElement) {
        var pid: pid_t = 0
        var o: AXObserver?
        guard AXUIElementGetPid(l, &pid) == .success,
              AXObserverCreate(pid, { _, _, _, _ in DockTracker.shared.wake() }, &o) == .success, let o else { return }
        for n in [kAXCreatedNotification, kAXUIElementDestroyedNotification, kAXSelectedChildrenChangedNotification] {
            AXObserverAddNotification(o, l, n as CFString, nil)
        }
        if let old = notifier { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old), .commonModes) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        notifier = o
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
        if let l = list { listen(l) }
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

/// `Lotse --dock-probe [Läufe]`: stellt mehrmals kurz ein eigenes Symbol ins echte Dock und misst, wie nah unsichtbare
/// Pillen ihm dabei kommen. Klickt nichts an, ändert keine Einstellung. Braucht „Bedienungshilfen“ für das aufrufende Programm.
enum DockProbe {
    /// Kindprozess: nur ein Dock-Symbol, kein Fenster.
    static func icon() -> Never {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.finishLaunching()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.3))
        exit(0)
    }

    static func run(_ runs: Int) -> Never {
        _ = NSApplication.shared
        func panel() -> NSPanel {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
            return p
        }
        let left = panel(), right = panel()
        DockTracker.shared.follow(while: { true }) {
            guard let c = DockSpot.current() else { return }
            if let r = DockSpot.leftFit(dock: c.dock, screen: c.screen, drop: c.drop) { left.setFrame(r, display: true) }
            if let r = DockSpot.frame(dock: c.dock, screen: c.screen, drop: c.drop, width: DockSpot.usageWidth) { right.setFrame(r, display: true) }
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        guard let h = NSScreen.screens.first?.frame.height, let list = DockReader.list(), DockTracker.shared.frame != nil, right.frame.width > 0, left.frame.width > 0 else {
            print("Dock nicht lesbar oder kein Platz daneben"); exit(2)
        }
        var bad = false
        for n in 1...max(1, runs) {
            var gapL = CGFloat.infinity, gapR = CGFloat.infinity, narrow = CGFloat.infinity, wide: CGFloat = 0, over = 0.0
            let p = Process()
            p.executableURL = Bundle.main.executableURL; p.arguments = ["--dock-icon"]
            RunLoop.current.run(until: Date(timeIntervalSinceNow: Double.random(in: 0...DockTracker.idle)))   // Takt der Abfrage nicht immer gleich treffen
            try? p.run()
            let end = Date(timeIntervalSinceNow: 2.6)
            var before = Date()
            while Date() < end {
                if let d = DockReader.rect(list, primaryHeight: h) {
                    let l = d.minX - left.frame.maxX, r = right.frame.minX - d.maxX
                    gapL = min(gapL, l); gapR = min(gapR, r); narrow = min(narrow, d.width); wide = max(wide, d.width)
                    if min(l, r) < 0 { over += Date().timeIntervalSince(before) }
                }
                before = Date()
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.004))
            }
            if gapL < 0 || gapR < 0 || wide == narrow { bad = true }
            print("Lauf \(n): Dock \(Int(narrow))…\(Int(wide)) pt, kleinster Abstand links \(gapL), rechts \(gapR) pt, Überlappung \(Int(over * 1000)) ms")
        }
        print(bad ? "NICHT in Ordnung" : "In Ordnung: keine Überlappung")
        exit(bad ? 1 : 0)
    }
}
