import AppKit
import Combine
import SwiftUI

// MARK: - Ablage neben dem Dock

/// Glasfeld links neben dem Dock mit den zuletzt geparkten Dateien. Nur sichtbar, wenn etwas in der Ablage liegt
/// oder gerade eine Datei gezogen wird. Es ist dieselbe Ablage wie im Reiter oben.
enum DockShelfLayout {
    static let spacing: CGFloat = 6
    /// Maße zur Dock-Höhe `h`, bei 70 pt: Rand 13, Kachel 44, Radius 9.
    /// Rand seitlich wie oben und unten.
    static func padding(_ h: CGFloat) -> CGFloat { (h * 13 / 70).rounded() }
    static func tile(_ h: CGFloat) -> CGFloat { max(0, h - 2 * padding(h)) }
    /// Glasradius − Rand: Kachelecken konzentrisch zum Glas.
    static func tileRadius(_ h: CGFloat) -> CGFloat { max(0, DockSpot.radius(height: h) - padding(h)) }
    static let shown = 5
    /// „+N“ rechts neben den Kacheln, so breit wie sein Text: davor derselbe Abstand wie zwischen den Kacheln, dahinter der Rand.
    static func moreWidth(_ count: Int) -> CGFloat { Theme.textWidth("+\(count - shown)", TypeScale.small, 500, mono: true).rounded(.up) }

    @MainActor static func selfTest() -> [String] {
        var out: [String] = []
        if padding(70) != 13 || tile(70) != 44 || tileRadius(70) != 9 {
            out.append("Ablage am Dock: bei 70 pt Rand \(padding(70)), Kachel \(tile(70)), Radius \(tileRadius(70)) statt 13, 44, 9")
        }
        for h in DockCheck.heights {
            if 2 * padding(h) + tile(h) != h { out.append("Ablage am Dock (\(Int(h)) pt): Rand und Kachel ergeben nicht die Höhe") }
            if tile(h) < 20 { out.append("Ablage am Dock (\(Int(h)) pt): Kachel nur \(tile(h)) pt") }
            if tileRadius(h) < 3 { out.append("Ablage am Dock (\(Int(h)) pt): Kachelradius nur \(tileRadius(h)) pt") }
            if width(count: 3, height: h) != 2 * padding(h) + 3 * tile(h) + 2 * spacing { out.append("Ablage am Dock (\(Int(h)) pt): Breite für 3 Kacheln stimmt nicht") }
        }
        let url = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Solid Colors/Teal.png")
        if FileManager.default.fileExists(atPath: url.path), picture(url) !== picture(url) { out.append("Ablage am Dock: Vorschau wird jedes Mal neu gelesen") }
        return out
    }

    /// Vorschau oder Symbol, einmal gelesen und gemerkt: Das Feld steht oft stundenlang da und wird ständig neu gezeichnet.
    private static let pictures = NSCache<NSString, NSImage>()
    static func picture(_ url: URL) -> NSImage {
        if let hit = pictures.object(forKey: url.path as NSString) { return hit }
        let img = (Stow.isImage(url) ? Stow.thumbnail(url, size: 120) : nil) ?? NSWorkspace.shared.icon(forFile: url.path)
        pictures.setObject(img, forKey: url.path as NSString)
        return img
    }

    /// Sichtbarer Teil eines Symbols (0…1, von oben links): Programme tragen rundum rund ein Zehntel Luft, Dokumente andere Ränder.
    /// Der weiche Schatten zählt nicht mit.
    private static var boxes: [String: CGRect] = [:]
    static func visible(_ url: URL) -> CGRect {
        if let hit = boxes[url.path] { return hit }
        let n = 128
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let all = CGRect(x: 0, y: 0, width: 1, height: 1)
        var rect = CGRect(x: 0, y: 0, width: n, height: n)
        guard let img = picture(url).cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return all }
        c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
        var x0 = n, x1 = -1, y0 = n, y1 = -1
        for y in 0..<n { for x in 0..<n where px[(y * n + x) * 4 + 3] >= 128 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 - x0 >= n / 4, y1 - y0 >= n / 4 else { return all }
        let s = CGFloat(n), box = CGRect(x: CGFloat(x0) / s, y: CGFloat(y0) / s, width: CGFloat(x1 + 1 - x0) / s, height: CGFloat(y1 + 1 - y0) / s)
        if boxes.count > 200 { boxes = [:] }
        boxes[url.path] = box
        return box
    }

    static func width(count: Int, height h: CGFloat) -> CGFloat {
        guard count > 0 else { return 170 }
        let n = CGFloat(min(count, shown))
        let more: CGFloat = count > shown ? spacing + moreWidth(count) : 0
        return padding(h) * 2 + n * tile(h) + (n - 1) * spacing + more
    }
}

struct DockShelfView: View {
    @ObservedObject var model: IslandModel
    @State private var hovered: String?

    var body: some View {
        GeometryReader { g in content(height: g.size.height) }
    }

    private func content(height h: CGFloat) -> some View {
        let items = Array(model.shelf.prefix(DockShelfLayout.shown))
        return HStack(spacing: DockShelfLayout.spacing) {
            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(L("Hier ablegen", "Drop here")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(DockInk.primary)
                }
                .frame(maxWidth: .infinity)
            } else {
                ForEach(items) { tile($0, size: DockShelfLayout.tile(h), radius: DockShelfLayout.tileRadius(h)) }
                if model.shelf.count > DockShelfLayout.shown {
                    Text("+\(model.shelf.count - DockShelfLayout.shown)").font(Theme.font(TypeScale.small, .medium)).monospacedDigit()
                        .foregroundStyle(DockInk.second).fixedSize().frame(width: DockShelfLayout.moreWidth(model.shelf.count), alignment: .leading)
                }
            }
        }
        .padding(.horizontal, DockShelfLayout.padding(h))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(LandedOverlay(model: model, place: .shelf, dock: true))
        .modifier(DockGlass())
        .overlay(GeometryReader { g in
            RoundedRectangle(cornerRadius: DockSpot.radius(height: g.size.height), style: .continuous)
                .strokeBorder(Theme.accent.opacity(model.filesDragging ? 0.7 : 0), lineWidth: 1.5)
        })
        .animation(.easeOut(duration: 0.2), value: model.filesDragging)
    }

    private func tile(_ item: ShelfItem, size: CGFloat, radius: CGFloat) -> some View {
        let on = hovered == item.id
        return ZStack {
            Group {
                if Stow.isImage(item.url) {
                    Image(nsImage: DockShelfLayout.picture(item.url)).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                } else {
                    // So groß, dass der sichtbare Teil die Kachel füllt und mittig steht, wie die Bilder daneben.
                    let box = DockShelfLayout.visible(item.url), side = size / max(box.width, box.height)
                    Image(nsImage: DockShelfLayout.picture(item.url)).resizable().interpolation(.high)
                        .frame(width: side, height: side)
                        .offset(x: (0.5 - box.midX) * side, y: (0.5 - box.midY) * side)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(on ? 1.06 : 1)
            if on {
                badge("xmark", L("\(item.url.lastPathComponent) aus der Ablage nehmen", "Remove \(item.url.lastPathComponent) from the shelf")) {
                    withAnimation(Motion.content) { model.shelf.removeAll { $0.id == item.id } }
                }
                .offset(x: size / 2 - 3, y: -size / 2 + 3)
                badge("sparkle", L("\(item.url.lastPathComponent) an Claude geben", "Give \(item.url.lastPathComponent) to Claude")) {
                    withAnimation(Motion.size(IslandModel.spring)) { model.claudeFiles = [item.url]; model.tab = .stow; model.mode = .expanded }
                }
                .offset(x: size / 2 - 3, y: size / 2 - 3)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovered = h ? item.id : (hovered == item.id ? nil : hovered) } }
        // Herausziehen in jede App; ein Doppelklick öffnet die Datei.
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .help(item.url.lastPathComponent)
    }

    private func badge(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.onIce)
                .frame(width: 16, height: 16).background(Circle().fill(Theme.ice))
        }
        .buttonStyle(.press).help(label).accessibilityLabel(label)
    }
}

/// Nimmt gezogene Dateien an und legt sie in die Ablage, ohne die Insel aufzuklappen.
private final class DockShelfHost: NSHostingView<DockShelfView> {
    weak var model: IslandModel?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func files(_ sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { files(sender).isEmpty ? [] : .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { files(sender).isEmpty ? [] : .copy }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        guard !urls.isEmpty else { return false }
        model?.acceptDrop(urls, open: false)
        log("Ablage am Dock: \(urls.count) Datei(en) abgelegt")
        return true
    }
}

private final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class DockShelfWindow {
    private let model: IslandModel
    private let panel: ShelfPanel
    private var timer: Timer?
    private var shadow: DockShadow!
    private var bag: [Any] = []
    private var lastState = ""

    init(model: IslandModel) {
        self.model = model
        panel = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        let host = DockShelfHost(rootView: DockShelfView(model: model))
        host.model = model
        host.registerForDraggedTypes([.fileURL])
        panel.contentView = host
        shadow = DockShadow(owner: panel)
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            bag.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.update() }
            })
        }
        bag.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.update() })
        bag.append(model.$shelf.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        bag.append(model.$filesDragging.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        bag.append(model.$dockShelfOn.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.update() } })
        DockTracker.shared.follow(while: { [weak self] in
            guard let m = self?.model else { return false }
            return m.dockShelfOn && (!m.shelf.isEmpty || m.filesDragging)
        }) { [weak self] in self?.update() }
        for p in [model.$dockShelfOn.map { _ in () }.eraseToAnyPublisher(), model.$shelf.map { _ in () }.eraseToAnyPublisher(),
                  model.$filesDragging.map { _ in () }.eraseToAnyPublisher()] {
            bag.append(p.receive(on: RunLoop.main).sink { DispatchQueue.main.async { DockTracker.shared.refresh() } })
        }
        update()
    }

    func update() {
        // Beim Ziehen über die volle Ablage bleibt das Feld so, wie es ist; leer zeigt es „Hier ablegen“.
        let active = model.dockShelfOn && (!model.shelf.isEmpty || model.filesDragging)
        if active, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        } else if !active { timer?.invalidate(); timer = nil }

        var spot: CGRect?
        var covers = false
        let at = active ? DockSpot.current() : nil
        if let (d, screen, drop) = at {
            let w = DockShelfLayout.width(count: model.shelf.count, height: d.height)
            // Steht links schon der Termin, setzt sich die Ablage außen daneben. Reicht der Platz nicht,
            // liegt sie solange an seiner Stelle.
            if let ev = DockEventWindow.current,
               let outer = DockSpot.left(dock: CGRect(x: ev.minX, y: d.minY, width: d.maxX - ev.minX, height: d.height),
                                         screen: screen, drop: drop, width: w) {
                spot = outer
            } else {
                spot = DockSpot.left(dock: d, screen: screen, drop: drop, width: w)
                covers = DockEventWindow.current != nil && spot != nil
            }
        }
        if model.dockShelfCovers != covers { model.dockShelfCovers = covers }
        let seen = DockPill.show(panel, at: spot, animateResize: true)
        shadow.sync()
        let state = !active ? "ausgeblendet" : at == nil ? "ausgeblendet (\(DockSpot.missing))" : spot == nil ? "ausgeblendet (kein Platz)"
            : DockSpot.autohide ? "fährt mit dem Dock" : seen ? "sichtbar" : "ausgeblendet (Dock weggefahren, z. B. Vollbild)"
        if state != lastState, !DockTracker.shared.moving { lastState = state; log("Ablage am Dock: \(state)") }
    }

    deinit {
        timer?.invalidate()
        bag.forEach { if !($0 is AnyCancellable) { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) } }
    }
}
