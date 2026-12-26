import AppKit
import SwiftUI

/// Prüfstand für den Fortschritt der Musik-Lippe: `Lotse --lip-run <ordner>` zeigt nur das Musik-Menü in einem kleinen
/// Fenster oben links (kein Klick, kein Fokus), spielt neue Spotify-Werte, Pause, Weiter, Spulen und Titelwechsel durch
/// und schreibt je Bild Zeit und Lage des Lichtpunkts nach `lauf.csv`. `Lotse --lip-load <sekunden>` misst nur die
/// Prozessorlast des laufenden Menüs. Die Lippe der echten App bleibt unberührt.
@MainActor final class LipRun {
    static let duration = 147.0      // kurzer Titel: der Balken läuft schnell, rund 1,5 pt/s
    static let script: [(at: Double, what: String)] = [(6, "+0,8 s"), (12, "-0,8 s"), (18, "Pause"), (20, "Weiter"), (23, "Spulen +30 s"), (26, "Titelwechsel"), (29, "Ende")]

    private let model: IslandModel, window: NSWindow, view: NSView, dir: URL?
    private var start = Date(), step = 0, rows = ["zeit;x;ereignis"], timer: Timer?

    init(dir: URL?) {
        self.dir = dir
        model = Demo.build(mode: "compact", notch: false).0
        model.room.demo(.init(level: 0.35, muted: false))
        model.track = Self.track("Lied A", at: 40)
        let size = LipSpot.menuSize
        view = NSHostingView(rootView: MusicLipMenu(model: model).frame(width: size.width, height: size.height)
            .background(Color(white: 0.16)).environment(\.colorScheme, .dark))
        let top = NSScreen.main?.visibleFrame ?? .zero
        window = NSWindow(contentRect: CGRect(x: top.minX + 20, y: top.maxY - size.height - 20, width: size.width, height: size.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.ignoresMouseEvents = true
        window.level = .floating
        window.orderFrontRegardless()
    }

    static func track(_ title: String, at p: Double) -> Track {
        Track(title: title, artist: "Probe", isPlaying: true, position: p, duration: duration, positionAt: Date())
    }

    func run() {
        start = Date()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    private func tick() {
        let t = Date().timeIntervalSince(start)
        var event = ""
        if step < Self.script.count, t >= Self.script[step].at {
            event = Self.script[step].what
            step += 1
            // Was die Quelle meldet: die wahre Stelle, dazu die Abweichung.
            let now = model.track.flatMap { k in k.position.map { $0 + (k.isPlaying ? Date().timeIntervalSince(k.positionAt) : 0) } } ?? 0
            switch event {
            case "+0,8 s": model.track = Self.track("Lied A", at: now + 0.8)
            case "-0,8 s": model.track = Self.track("Lied A", at: now - 0.8)
            case "Pause", "Weiter": model.musicCommand("playpause")
            case "Spulen +30 s": model.track = Self.track("Lied A", at: now + 30)
            case "Titelwechsel": model.track = Self.track("Lied B", at: 0)
            default:
                try? rows.joined(separator: "\n").write(to: dir!.appendingPathComponent("lauf.csv"), atomically: true, encoding: .utf8)
                exit(0)
            }
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        rows.append(String(format: "%.4f;%.4f;%@", t, Self.light(rep, width: view.bounds.width), event))
        if rows.count % 60 == 2 || !event.isEmpty, let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: dir!.appendingPathComponent(String(format: "%05.2f.png", t)))
        }
    }

    /// Schwerpunkt des Scheins in den Reihen knapp über dem Balken (pt): dort liegt nur das Licht.
    static func light(_ rep: NSBitmapImageRep, width: CGFloat) -> Double {
        let s = Double(rep.pixelsWide) / Double(width), bar = Double(LipSpot.menuPad + LipSpot.coverSize + LipSpot.coverToBar)
        var sum = 0.0, mass = 0.0
        for y in Int((bar - 5) * s)..<Int((bar - 1) * s) {
            func g(_ x: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.greenComponent ?? 0) }
            let ground = g(1)
            for x in Int(5 * s)..<Int(245 * s) {
                let v = g(x) - ground
                if v > 0.02 { sum += v * (Double(x) + 0.5) / s; mass += v }
            }
        }
        return mass > 0 ? sum / mass : -1
    }

    /// Prozessorlast des Prozesses über `seconds`, ohne Aufnahme.
    func load(_ seconds: Double) {
        func cpu() -> Double {
            var r = rusage(); getrusage(RUSAGE_SELF, &r)
            return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
        }
        for (name, playing) in [("läuft", true), ("Pause", false)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (playing ? 3 : seconds + 5)) { [self] in
                if model.track?.isPlaying != playing { model.musicCommand("playpause") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let c = cpu(), t = Date()
                    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                        print(String(format: "Last %@: %.2f %% eines Kerns", name, (cpu() - c) / Date().timeIntervalSince(t) * 100))
                        if !playing { exit(0) }
                    }
                }
            }
        }
    }
}
