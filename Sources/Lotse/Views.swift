import SwiftUI
import AppKit

// MARK: - Gestaltung: dunkler Schiefer, ruhige Typo, ein einziger eisblauer Akzent.

enum Theme {
    static let tile = Color.white.opacity(0.075)
    static let raised = Color.white.opacity(0.16)                       // Felder, ruhende Knöpfe
    static let line = Color.white.opacity(0.12)
    static let text = Color.white
    static let soft = Color.white.opacity(0.82)
    static let muted = Color.white.opacity(0.68)
    static let faint = Color.white.opacity(0.60)
    /// Das gewählte Farbschema (Einstellungen → Aussehen). Alle Farbtöne unten richten sich danach.
    static var palette = Palette(rawValue: UserDefaults.standard.string(forKey: "palette") ?? "") ?? .ice
    static var tones: Tones { palette.tones }
    static var accent: Color { tones.accent }                            // Punkt, Balken, Countdown
    static var ice: Color { tones.light }                                // helle Fläche gewählter Knöpfe
    static let gold = Color(red: 0.95, green: 0.80, blue: 0.60)          // „braucht dich“, in jedem Farbschema (wie `RGB.gold` im Ring)
    static let cream = Color(red: 1, green: 0.975, blue: 0.93)           // Licht selbst: Lichtpunkt, Sonne
    static var warn: Color { tones.warn }                                // Warnung: fast volles Limit, riskanter Befehl
    /// macOS-Einstellung „Bewegung reduzieren": dann stehen Leuchtfeuer und Punkte still.
    static var calm: Bool { Motion.reduced }
    static let onGold = Color(red: 0.16, green: 0.11, blue: 0.04)        // dunkle Schrift auf goldenen Knöpfen
    static var onIce: Color { tones.onLight }                            // dunkle Schrift auf hellen Knöpfen

    /// Exakt die Schrift der Menüleiste („Datei, Bearbeiten …“): Systemschrift, 13 pt, normal.
    static let bar = Font(NSFont.menuBarFont(ofSize: 0))
    /// Schrift der Insel: Geist (OFL, liegt im App-Paket). Fehlt sie, bleibt es bei der Systemschrift.
    /// Die Flügel neben der Notch nutzen bewusst die Menüleistenschrift (`bar`, `system`).
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        geistLoaded ? Font.custom("Geist", size: size).weight(weight) : system(size, weight)
    }
    /// Breite einer Zeile bis zur letzten sichtbaren Kante, für Flächen, die sich nach ihrem Text richten. `weight` wie in der
    /// Schriftdatei: 400 = `.regular`, 500 = `.medium`. Dieselbe Schrift wie `font`, der Selbsttest vergleicht mit dem Bild.
    static func textWidth(_ text: String, _ size: CGFloat, _ weight: CGFloat = 400, mono: Bool = false) -> CGFloat {
        let key = "\(text)|\(size)|\(weight)|\(mono)"
        if let hit = widths[key] { return hit }
        var d = geistLoaded ? NSFontDescriptor(fontAttributes: [.family: "Geist", .variation: [0x77676874: weight]])      // Achse „wght“
            : NSFont.systemFont(ofSize: size, weight: weight > 400 ? .medium : .regular).fontDescriptor
        if mono { d = d.addingAttributes([.featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                                                              NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]]]) }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont(descriptor: d, size: size) ?? .systemFont(ofSize: size)]))
        let w = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).maxX
        if widths.count > 300 { widths = [:] }      // Uhrzeiten wechseln, der Rest nicht
        widths[key] = w
        return w
    }
    private static var widths: [String: CGFloat] = [:]
    static func system(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    private static let geistLoaded: Bool = {
        let url = Bundle.main.url(forResource: "Geist", withExtension: "woff2")
            ?? URL(fileURLWithPath: "Resources/Geist.woff2")   // Probebilder aus .build heraus
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return NSFont(name: "Geist", size: 12) != nil || NSFontManager.shared.availableMembers(ofFontFamily: "Geist") != nil
    }()
    static func mono(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .monospaced) }
}

/// Farbschema: kühles Eisblau auf Schiefer oder warmer Bernstein auf Graphit.
enum Palette: String, CaseIterable {
    case ice, amber, deep, lime, aqua
    var title: String {
        switch self {
        case .ice: return L("Eisblau auf Schiefer", "Ice blue on slate")
        case .amber: return L("Bernstein auf Graphit", "Amber on graphite")
        case .deep: return L("Aqua Splash auf Tiefsee", "Aqua Splash on deep sea")
        case .lime: return L("Limette auf Kohle", "Lime on charcoal")
        case .aqua: return L("Aqua Splash auf Kohle", "Aqua Splash on charcoal")
        }
    }
    var tones: Tones {
        switch self {
        case .ice: return .ice
        case .amber: return .amber
        case .deep: return .deep
        case .lime: return .lime
        case .aqua: return .aqua
        }
    }
}

/// Alle Farbtöne eines Schemas an einem Ort.
struct Tones {
    var accent: Color
    var light: Color
    var onLight: Color
    var warn: Color
    var button: [Color]          // Hauptknopf
    var surface: [Color]         // dunkle Fläche der Insel
    var tint: Color
    var cover: [Color]           // Platzhalter ohne Albumbild
    var wave: [Color]            // Arbeitsanzeige
    var chosen: [Color]          // gewählte Fläche (Hover-Kacheln der Ablage)

    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    static let ice = Tones(
        accent: c(0.66, 0.82, 1.0), light: c(0.80, 0.89, 0.99), onLight: c(0.10, 0.16, 0.26), warn: c(1.0, 0.80, 0.52),
        button: [c(0.90, 0.95, 1.0), c(0.70, 0.83, 0.98)],
        surface: [c(0.02, 0.025, 0.035), c(0.075, 0.09, 0.125)], tint: c(0.07, 0.085, 0.12),
        cover: [c(0.30, 0.47, 0.68), c(0.18, 0.28, 0.44)],
        wave: [c(0.66, 0.82, 1.0), c(0.70, 0.62, 1.0), c(1.0, 0.66, 0.84), c(0.66, 0.82, 1.0)],
        chosen: [c(0.32, 0.44, 0.62), c(0.25, 0.36, 0.53)])

    /// Abgegriffen vom warmen Lichtstreifen eines dunklen Beton-Hintergrunds: ein einziger Akzent, neutrale Flächen.
    static let amber = Tones(
        accent: c(1.0, 0.72, 0.42), light: c(1.0, 0.87, 0.68), onLight: c(0.22, 0.14, 0.06), warn: c(1.0, 0.50, 0.44),
        button: [c(1.0, 0.93, 0.80), c(0.98, 0.79, 0.54)],
        surface: [c(0.028, 0.025, 0.022), c(0.10, 0.09, 0.08)], tint: c(0.10, 0.09, 0.08),
        cover: [c(0.62, 0.43, 0.24), c(0.36, 0.24, 0.13)],
        wave: [c(1.0, 0.72, 0.42), c(1.0, 0.88, 0.66), c(0.94, 0.55, 0.26), c(1.0, 0.72, 0.42)],
        chosen: [c(0.60, 0.43, 0.24), c(0.50, 0.35, 0.19)])

    /// Die Farben des App-Symbols: Nachtblau bis Petrol, Aqua Splash (#85CED1, wie `UsageTone.aqua`) als Akzent,
    /// ein warmer Ton nur für Warnungen. Bis 21.12.2026 war der Akzent Türkis #66E6D6.
    static let deep = Tones(
        accent: c(0.52, 0.81, 0.82), light: c(0.78, 0.92, 0.93), onLight: c(0.03, 0.17, 0.22), warn: c(1.0, 0.70, 0.40),
        button: [c(0.86, 0.96, 0.96), c(0.56, 0.82, 0.83)],
        surface: [c(0.012, 0.022, 0.05), c(0.04, 0.085, 0.14)], tint: c(0.035, 0.075, 0.13),
        cover: [c(0.20, 0.47, 0.53), c(0.10, 0.22, 0.45)],
        wave: [c(0.52, 0.81, 0.82), c(0.42, 0.66, 1.0), c(0.62, 0.52, 1.0), c(0.52, 0.81, 0.82)],
        chosen: [c(0.14, 0.44, 0.52), c(0.11, 0.34, 0.44)])

    /// Flächen wie „Limette auf Kohle“ (fast schwarz, neutral), Akzent Aqua Splash (#85CED1, wie `UsageTone.aqua`).
    static let aqua = Tones(
        accent: c(0.52, 0.81, 0.82), light: c(0.78, 0.92, 0.93), onLight: c(0.03, 0.15, 0.17), warn: c(1.0, 0.55, 0.36),
        button: [c(0.86, 0.96, 0.96), c(0.56, 0.82, 0.83)],
        surface: [c(0.02, 0.022, 0.02), c(0.075, 0.08, 0.072)], tint: c(0.07, 0.075, 0.068),
        cover: [c(0.22, 0.44, 0.46), c(0.10, 0.20, 0.22)],
        wave: [c(0.52, 0.81, 0.82), c(0.80, 0.94, 0.95), c(0.40, 0.66, 0.86), c(0.52, 0.81, 0.82)],
        chosen: [c(0.22, 0.42, 0.44), c(0.17, 0.34, 0.36)])

    /// Fast schwarze, neutrale Flächen und ein einziger greller Akzent.
    static let lime = Tones(
        accent: c(0.78, 0.96, 0.36), light: c(0.88, 0.98, 0.62), onLight: c(0.09, 0.13, 0.02), warn: c(1.0, 0.55, 0.36),
        button: [c(0.93, 1.0, 0.72), c(0.76, 0.94, 0.36)],
        surface: [c(0.02, 0.022, 0.02), c(0.075, 0.08, 0.072)], tint: c(0.07, 0.075, 0.068),
        cover: [c(0.42, 0.56, 0.18), c(0.20, 0.28, 0.10)],
        wave: [c(0.78, 0.96, 0.36), c(0.94, 1.0, 0.70), c(0.36, 0.86, 0.56), c(0.78, 0.96, 0.36)],
        chosen: [c(0.40, 0.52, 0.18), c(0.32, 0.42, 0.14)])
}

private struct GlassKey: EnvironmentKey { static let defaultValue = GlassStyle.solid }
extension EnvironmentValues {
    var glass: GlassStyle {
        get { self[GlassKey.self] }
        set { self[GlassKey.self] = newValue }
    }
}

/// Unruhe der Korona: 0 = ruhig, 1 = gelb (5-Stunden-Limit ab 80 %), 2 = rot und höher (ab 95 %) – dieselben Schwellen wie die Farben (`UsageTone`).
enum Probe {
    static let frame: Int? = ProcessInfo.processInfo.environment["LOTSE_FRAME"].flatMap { Int($0) }
    static let time: Double? = ProcessInfo.processInfo.environment["LOTSE_T"].flatMap { Double($0) }
    /// Startseite des Einrichtungsassistenten (nur für Probebilder).
    nonisolated(unsafe) static var setupStep = 0
}

private struct TrailWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct SeaKey: EnvironmentKey { static let defaultValue = 0 }
extension EnvironmentValues {
    var sea: Int {
        get { self[SeaKey.self] }
        set { self[SeaKey.self] = newValue }
    }
}

/// Ein eigenständiges Stück Glas (Kachel, Reiterleiste, Uhr). Inhalt darin ist nie selbst Glas.
struct GlassPiece<S: InsettableShape>: ViewModifier {
    @Environment(\.glass) private var style
    var shape: S
    var dim: Double = 0.0       // zusätzliche Abdunklung hinter klarem Glas, damit weiße Schrift lesbar bleibt

    func body(content: Content) -> some View {
        if LayoutProbe.active {
            content.background(shape.fill(LayoutProbe.card))   // Messbild: Karten einfarbig grün
        } else if style == .liquid {
            // Kaum heller als die Insel, dafür eine feine Lichtkante. Farbe bekommt eine Karte nur vom Ring darin (`RingLight`).
            content
                .backgroundPreferenceValue(RingLight.Key.self) { RingGlow(light: $0, shape: shape, part: .hof(0.20, reach: 250)) }
                .background(shape.fill(LinearGradient(colors: [Color.white.opacity(0.062), Color.white.opacity(0.038)],
                                                      startPoint: .top, endPoint: .bottom)))
                .overlayPreferenceValue(RingLight.Key.self) { light in
                    let on = light?.on == true
                    ZStack {
                        CardEdge(shape: shape, bright: 0.25, far: 0.15).opacity(on ? 0 : 1)
                        CardEdge(shape: shape, bright: 0.34, far: 0.22).opacity(on ? 1 : 0)
                        RingGlow(light: light, shape: shape, part: .edge)
                    }
                    .animation(Motion.morph ?? Motion.fade, value: on)
                }
                .transformPreference(RingLight.Key.self) { $0 = nil }      // das Licht bleibt auf dieser Karte
        } else {
            content
                .background(shape.fill(LinearGradient(colors: [Color.white.opacity(0.11), Color.white.opacity(0.05)],
                                                      startPoint: .top, endPoint: .bottom)))
                .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.03)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
    }
}

/// Messmodus für Probebilder (`LOTSE_PROBE=1`): Inselfläche einfarbig, damit sich Abstände pixelgenau ablesen lassen.
enum LayoutProbe {
    static var active = ProcessInfo.processInfo.environment["LOTSE_PROBE"] == "1"
    static let surface = Color(red: 0, green: 0, blue: 1)
    static let card = Color(red: 0, green: 1, blue: 0)
}

/// Einheitliche Abstände in der Insel (gemessen und vereinheitlicht): Inhalt hält zu jedem Rand der Fläche
/// `edge` Abstand – links, rechts und unten gleich –, Karten untereinander `gap`.
/// Seitlich kommt die Breite der „Ohren“ der Notch-Form hinzu: Die Fläche ist dort um `NotchShape.earWidth` schmaler als das Fenster.
enum Raster {
    /// 8-pt-Raster: Rand 16, Abstand zwischen Karten 8, kleine Abstände 4/8.
    static let edge: CGFloat = 16
    static let gap: CGFloat = 8
    /// Innenrand der Karten (halber Schritt des Rasters, 4 × 3).
    static let cardPad: CGFloat = 12
    /// Beginnt eine Karte mit einer Überschrift, fängt sie um die Zeilenluft (3 pt) früher an.
    static let cardTextTop: CGFloat = cardPad - 3
    /// Beginnt der Inhalt mit einer Textzeile, liegt deren Schrift rund 3 pt unter der Zeilenoberkante (gemessen bei 12–13 pt).
    /// Damit der sichtbare Abstand zum Notch-Streifen `edge` ist, fängt solcher Inhalt um so viel früher an.
    static let textTop: CGFloat = edge - 3
    /// Endet der Inhalt mit einer Textzeile, liegt deren Unterlänge rund 2 pt über der Zeilenunterkante.
    static let textBottom: CGFloat = edge - 2
    /// Ecken der Karten.
    static let cardRadius: CGFloat = 17
    /// Ecken der Insel, wenn Karten darin liegen: konzentrisch zu den Karten (Kartenradius + Rand),
    /// sonst wäre der Abstand in den Rundungen größer als an den geraden Kanten.
    static let islandRadius: CGFloat = cardRadius + edge
    /// Seitlicher Innenabstand, gemessen vom Fensterrand (Ohr + Rand).
    static var side: CGFloat { NotchShape.earWidth + edge }
}

/// Schriftgrößen-Leiter der Oberfläche (Text, nicht SF-Symbole): fünf Stufen plus große Ziffern.
/// Einstellungen und Assistent bleiben bei den Systemgrößen der Formulare.
enum TypeScale {
    static let caption: CGFloat = 10   // Kleinstes: Überschriften in Versalien, Fußzeilen
    static let small: CGFloat = 11     // Nebentext, Knöpfe, Chips
    static let body: CGFloat = 13      // Haupttext, Kartentitel
    static let title: CGFloat = 15     // Titel eines Hinweises
    static let display: CGFloat = 20   // große Titel, Datum
    static let figureS: CGFloat = 26   // große Ziffern
    static let figure: CGFloat = 30
    static let figureL: CGFloat = 34
}

/// Notch-Form: oben bündig mit kleinen Ohren, unten weich abgerundet. Die unteren Ecken sind echte Kreisbögen: Nur damit gilt
/// „außen = innen + Rand“ (`Raster.islandRadius`). Mit einer quadratischen Kurve waren es in der Diagonale 18 statt 16 pt.
struct NotchShape: Shape {
    static let earWidth: CGFloat = 7
    var bottomRadius: CGFloat
    var ear: CGFloat = NotchShape.earWidth

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let br = min(bottomRadius, r.height / 2)
        let left = r.minX + ear, right = r.maxX - ear
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + ear), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - br))
        p.addArc(tangent1End: CGPoint(x: left, y: r.maxY), tangent2End: CGPoint(x: left + br, y: r.maxY), radius: br)
        p.addLine(to: CGPoint(x: right - br, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: right, y: r.maxY), tangent2End: CGPoint(x: right, y: r.maxY - br), radius: br)
        p.addLine(to: CGPoint(x: right, y: r.minY + ear))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Meldet die Größe bei jedem Layout-Durchgang. `onChange(of: g.size)` und `onGeometryChange` tun das nicht zuverlässig: Ändert sich
/// die Größe zweimal im selben Bild (Freigabe weg, Fertig-Karte sofort da), verwirft SwiftUI die zweite Meldung. Die Insel hielt sich
/// dann für klein, und Klicks auf die Knöpfe der Karte gingen ins Fenster dahinter.
struct SizeReport: Layout {
    var report: (CGSize) -> Void
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        report(bounds.size)
        for s in subviews { s.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

private struct Blur: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

private extension AnyTransition {
    /// Inhalt taucht weich aus der Insel auf statt hart einzublenden.
    static var emerge: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.2)),
                    removal: .opacity.animation(.easeOut(duration: 0.09)))
    }
}

// MARK: - Bausteine

struct Dot: View {
    var color: Color = Theme.accent
    var pulsing = false
    @State private var on = false

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
            .background(Circle().fill(color.opacity(0.35)).scaleEffect(pulsing && on ? 2.6 : 1).opacity(pulsing && on ? 0 : 1))
            .onAppear {
                guard pulsing, !Theme.calm else { return }
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) { on = true }
            }
    }
}

/// Knöpfe liegen als schlichte Flächen auf dem Glas: im Ruhezustand kaum weiß mit Lichtkante, für die Hauptaktion der Verlauf des
/// Farbschemas, golden, wo Claude dich braucht.
struct GlassFill<S: InsettableShape>: View {
    var shape: S
    var primary = false
    var gold = false
    var body: some View {
        if primary {
            shape.fill(LinearGradient(colors: gold ? [Color(red: 1, green: 0.95, blue: 0.86), Theme.gold] : Theme.tones.button,
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: Theme.gold.opacity(gold && !LayoutProbe.active ? 0.35 : 0), radius: 7, y: 2)
        } else {
            shape.fill(Color.white.opacity(0.09))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.08), .white.opacity(0.20)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        }
    }
}

struct CapsuleStyle: ButtonStyle {
    static let compactHeight: CGFloat = 26
    var primary = false
    var compact = false
    var fill = false
    /// Hauptaktion, wo Claude dich braucht.
    var gold = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(TypeScale.small, primary ? .medium : .regular))
            .foregroundStyle(primary ? (gold ? Theme.onGold : Theme.onIce) : Color.white)
            .padding(.horizontal, compact ? 14 : 17)
            .frame(height: compact ? Self.compactHeight : 30)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(GlassFill(shape: Capsule(), primary: primary, gold: gold))
            .modifier(HoverGlow())
            .modifier(Pressed(pressed: configuration.isPressed))
            .contentShape(Capsule())
    }
}

/// Antwort auf eine Frage: neutral wie jede Kapsel, unter dem Zeiger gold. Keine Option ist vorher hervorgehoben.
/// Die Schriftstärke bleibt gleich, sonst änderte sich beim Überfahren die Breite und die Reihe spränge.
struct OptionStyle: ButtonStyle {
    /// Für Probebilder: Diese Beschriftung erscheint wie unter dem Zeiger.
    static var probe: String?
    var label: String

    func makeBody(configuration: Configuration) -> some View { Face(label: label, configuration: configuration) }

    private struct Face: View {
        var label: String
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        private var lit: Bool { over || OptionStyle.probe == label }

        var body: some View {
            configuration.label
                .font(Theme.font(TypeScale.small)).lineLimit(1)
                .foregroundStyle(lit ? Theme.onGold : Color.white)
                .padding(.horizontal, 14)
                .frame(height: CapsuleStyle.compactHeight)
                .background {
                    ZStack {
                        GlassFill(shape: Capsule()).opacity(lit ? 0 : 1)
                        GlassFill(shape: Capsule(), primary: true, gold: true).opacity(lit ? 1 : 0)
                    }
                }
                .modifier(Pressed(pressed: configuration.isPressed))
                .contentShape(Capsule())
                .onHover { h in withAnimation(.easeInOut(duration: Motion.fadeTime)) { over = h } }
        }
    }
}

/// Reihen aus Kapseln: Was nicht mehr in die Reihe passt, beginnt die nächste. Breiten auf ganze Punkte, damit die Kanten auch bei 1x scharf sind.
/// Eine Beschriftung, die breiter ist als die Fläche, wird gekürzt (der Tooltip nennt sie ganz).
struct FlowRow: Layout {
    var gap: CGFloat = Raster.gap

    private func place(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, most: CGFloat = 0
        for s in subviews {
            let ideal = s.sizeThatFits(.unspecified)
            let w = min(ceil(ideal.width), floor(width)), h = ceil(ideal.height)
            if x > 0, x + w > width { x = 0; y += row + gap; row = 0 }
            frames.append(CGRect(x: x, y: y, width: w, height: h))
            x += w + gap; row = max(row, h); most = max(most, x - gap)
        }
        return (frames, CGSize(width: most, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, f) in zip(subviews, place(bounds.width, subviews).frames) {
            s.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

struct RoundStyle: ButtonStyle {
    var primary = false
    var size: CGFloat = 28
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.38, weight: .medium))
            .foregroundStyle(primary ? Theme.onIce : Color.white)
            .frame(width: size, height: size)
            .background(GlassFill(shape: Circle(), primary: primary))
            .modifier(HoverGlow())
            .modifier(Pressed(pressed: configuration.isPressed))
            .contentShape(Circle())
    }
}

/// Kacheln erscheinen nacheinander: kurz verzögert, mit einem kleinen Weg von unten.
struct Rise: ViewModifier {
    var index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 7)
            .onAppear {
                if Theme.calm { shown = true; return }
                withAnimation(.easeOut(duration: 0.3).delay(0.12 + 0.045 * Double(index))) { shown = true }
            }
    }
}

/// Knöpfe hellen sich leicht auf, wenn die Maus darüber liegt.
struct HoverGlow: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .brightness(over ? 0.07 : 0)
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
    }
}

/// Kachel mit Symbol + Titel links und leiser Angabe rechts.
private struct Tile<Content: View>: View {
    var icon: String
    var title: String
    var info: String = ""
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                Text(title).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                if let trailing { trailing } else {
                    Text(info).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                }
            }
            content
        }
        .padding([.horizontal, .bottom], Raster.cardPad).padding(.top, Raster.cardTextTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }
}

struct Cover: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else {
                LinearGradient(colors: Theme.tones.cover,
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct AppIcon: View {
    var id: String?
    var size: CGFloat
    static let canvas: CGFloat = 1024 / 824
    var body: some View {
        if let id, Apps.url(id) == nil {
            Image(systemName: "gearshape.fill").font(.system(size: size * 0.5, weight: .regular)).foregroundStyle(Theme.soft)
                .frame(width: size, height: size).background(Circle().fill(Theme.raised))
        } else if id == nil {
            Image(systemName: "timer").font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: size, height: size).background(Circle().fill(Theme.raised))
        } else {
            // macOS-Symbole haben einen durchsichtigen Rand (Raster 824 von 1024 px). Größer zeichnen, damit die
            // sichtbare Kachel genau `size` groß ist und bündig mit Text und Karten an der Kante steht.
            Image(nsImage: Apps.icon(id)).resizable().interpolation(.high)
                .frame(width: size * Self.canvas, height: size * Self.canvas).frame(width: size, height: size)
        }
    }
}

// MARK: - Insel

struct IslandView: View {
    @ObservedObject var model: IslandModel

    /// Breite der zugeklappten Pille – sie richtet sich nach dem Statustext.
    private var compactWidth: CGFloat { Self.compactWidth(model) }

    /// Auch die Maus-Prüfung rechnet hiermit – sie darf sich nicht auf die zuletzt gemessene Größe verlassen.
    static func compactWidth(_ model: IslandModel) -> CGFloat {
        let wings = model.hasNotch ? model.notchWidth + 240 : 0
        do {
            if model.hasNotch { return wings }
            let s = TopRow.status(for: model)
            let w = ceil((s.text as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width)
            let trail = TopRow.hasTrail(model)
            if s.text.isEmpty, !trail { return 80 }                                     // nur das Leuchtfeuer
            var chrome: CGFloat = 79                                                    // Ränder 44, Leuchtfeuer 25, Abstand 8, 2 Luft
            // Rechts genau so viel Platz, wie Laufzeit, Zähler oder Timer wirklich brauchen (gemessen) – so ist der
            // Abstand zwischen Text und Laufzeit derselbe wie zwischen Leuchtfeuer und Text.
            if trail { chrome += 8 + (TopRow.workWidth(model) ?? (model.trailWidth > 0 ? model.trailWidth : (model.focusRunning && model.unread == 0 && !model.discreet ? 52 : 30))) }
            if s.text.isEmpty { chrome -= 8 }
            return min(max(120, ceil(w + chrome)), 520)
        }
    }

    private var width: CGFloat {
        let wings = model.hasNotch ? model.notchWidth + 240 : 0
        switch model.mode {
        case .compact: return compactWidth
        case .peek:
            // Gerade: Ungerade Breiten stehen mittig auf halben Punkten, bei 1x rutschen Linse und Symbole dann um einen halben Pixel.
            return (max(peekWidth(wings), headerNeed) / 2).rounded(.up) * 2
        case .drop: return max(model.dropSessions.isEmpty ? 380 : 600, wings, headerNeed)
        case .expanded:
            // Eine Breite für alle Reiter: So bleiben die Symbole der Kopfzeile beim Wechsel an ihrem Platz,
            // nur die Höhe und der Inhalt darunter ändern sich.
            return max(760, wings)
        }
    }

    /// Am Notch: so breit, dass der Text der Kopfzeile ganz in den linken Flügel passt – gekürzt wird erst ab 200 Punkten.
    private var headerNeed: CGFloat {
        guard model.hasNotch else { return 0 }
        let s = TopRow.status(for: model)
        let w = ceil(((s.short.isEmpty ? s.text : s.short) as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width)
        return model.notchWidth + 12 + 44 + 2 * (min(w, 200) + 20)      // Aussparung mit Luft, Ränder, je Flügel Punkt + Text
    }

    private func peekWidth(_ wings: CGFloat) -> CGFloat {
        do {
            if model.peekAsk != nil { return max(560, wings) }
            // Kurze Bestätigungen bleiben eine schmale Pille; alles andere wird eine Karte.
            if let n = model.peekNotice, n.bigCard { return max(540, wings) }
            if let n = model.peekNotice, let c = n.card { return max(c == "mail" ? 430 : 344, compactWidth) }
            if let n = model.peekNotice, n.brief {
                let font = NSFont(name: "Geist-Medium", size: 13) ?? NSFont.systemFont(ofSize: 12, weight: .semibold)
                let w = ((n.title + "  " + n.body) as NSString).size(withAttributes: [.font: font]).width
                // Die Pille behält die Breite der Kopfzeile: Der Notch bekommt nur ein „Kinn".
                return max(min(ceil(w) + 84, 470), compactWidth)
            }
            return max(470, wings)
        }
    }

    /// Die Korona des Leuchtfeuers warnt nur noch rot, ab 95 % des 5-Stunden-Limits, und nur in der kleinen Insel und im Hinweis. Gelb ab 80 %
    /// sah am kleinen Ring aus wie das Gold für „braucht dich“; das zeigen die Ringe am Dock und in der großen Insel der Balken.
    private var sea: Int {
        guard model.mode != .expanded, let p = model.limits.first(where: { $0.label == "5 Stunden" })?.percent else { return 0 }
        return p >= UsageTone.redFrom ? 2 : 0
    }

    private var radius: CGFloat {
        switch model.mode {
        case .compact: return 11
        case .peek where model.peekAsk == nil && DeviceCard.symbol(model.peekNotice?.card) != nil: return DeviceCard.islandRadius
        case .peek: return model.peekNotice?.small == true ? 13 : CapsuleStyle.compactHeight / 2 + Raster.edge   // Knöpfe (Kapsel, Radius 13) in den Ecken: konzentrisch
        case .drop, .expanded: return Raster.islandRadius      // Karten in den Ecken: konzentrisch

        }
    }

    /// Am Notch liegt die Leuchtlinie um ihre halbe Breite tiefer: So schließt sie genau an die schwarze Unterkante an (`stripHeight`),
    /// die unter der Aussparung liegt. Mit mehr Abstand blieb dazwischen ein Streifen Hintergrund stehen.
    static let chin: CGFloat = 0.7

    /// Geht die Insel auf, ist die Leuchtlinie im selben Bild weg: Ihr Ausblenden läge sonst quer über der Fläche, die `IslandStage` darunter malt.
    private var hidden: Hidden { Hidden(on: model.mode != .compact) }
    private struct Hidden: ViewModifier {
        var on: Bool
        func body(content: Content) -> some View { ZStack { content }.opacity(on ? 0 : 1).transaction(value: on) { $0.animation = nil } }
    }

    @ViewBuilder private var trail: some View {
        if model.mode == .compact, !model.morphing, !model.discreet, model.wave != .off,
           model.live.contains(where: { $0.status == .working }) || model.now < model.wavePreviewUntil {
            Group {
                if model.wave == .outline {
                    OutlineGlow(radius: radius)
                } else {
                    WorkWave(style: model.wave).frame(height: 22).padding(.horizontal, 12).offset(y: 19 + (model.hasNotch ? IslandView.chin : 0))
                }
            }
            .allowsHitTesting(false)
            // Weg, bevor die Insel aufgeht: Sonst läge die Linie quer über der wachsenden Karte.
            // Und erst da, wenn die Pille breit ist, sonst schwebte sie daneben.
            .transition(Motion.follow)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TopRow(model: model).frame(height: model.topInset)
                // Während `IslandStage` die Form führt, springt der Aufbau; Reiter und Text der Kopfzeile blenden trotzdem ineinander.
                .transaction { if model.morphing { $0.animation = Motion.small } }
            switch model.mode {
            case .compact: EmptyView()
            case .peek:
                if let n = model.peekNotice { PeekView(model: model, notice: n).id(n.id).transition(.emerge) }
            case .drop:
                DropTargets(model: model).transition(.emerge)
            case .expanded:
                Group {
                    switch model.tab {
                    case .home: HomeView(model: model)
                    case .work: WorkView(model: model)
                    case .mix: MixerView(model: model)
                    case .stow: StowView(model: model)
                    }
                }
                // Jeder Reiter füllt die ganze Breite: Ein schmalerer Inhalt ließ die Kopfzeile seitlich überstehen.
                // Fläche = Breite minus Ohren; darin überall `Raster.edge` Rand.
                .padding(.horizontal, Raster.edge).padding(.top, Raster.edge).padding(.bottom, Raster.edge)
                .frame(width: width - 2 * NotchShape.earWidth)
                .frame(maxWidth: .infinity)
                .id(model.tab)
                .transition(.asymmetric(insertion: Motion.tabInsertion, removal: .opacity.animation(.easeOut(duration: 0.09))))
            }
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(IslandSurface(style: model.glass, compact: model.mode == .compact, expanded: model.mode == .expanded, away: model.morphing,
                                notch: model.hasNotch, topInset: model.topInset, radius: radius))
        // „Bewegung reduzieren“: Die Insel springt auf ihre Größe und blendet nur ein.
        .modifier(ReducedFade(value: model.mode, strip: model.topInset, radius: 11))
        // Arbeitet Claude, zeigt die Ruhe-Pille das mit einer Lichtspur am Rand. Am Notch liegt sie hinter der Pille: Ihr Schein reichte sonst
        // mit harter Kante in das Schwarz. Der Umriss liegt immer darüber, er gehört auf die Kante.
        .background(alignment: .bottom) { if model.hasNotch, model.wave != .outline { trail.modifier(hidden) } }
        .overlay(alignment: .bottom) { if !model.hasNotch || model.wave == .outline { trail.modifier(hidden) } }
        // Hinter der Fläche, damit auch sie mitwächst: Davor sprang die kleine Insel in einem Bild auf die neue Breite.
        .animation(model.morphing ? nil : model.widthMotion, value: width)
        .background(SizeReport(report: { [radius] size in
            model.pillSize = size
            model.stage?.report(.init(size: size, radius: radius, bare: model.hasNotch && model.mode == .compact, shadow: model.mode != .compact), model)
        }) { Color.clear })
        // Führt `IslandStage` die Bewegung, springt der Aufbau; Übergänge mit eigener Zeit (Text, Karten, Zeichen) laufen weiter.
        .transaction { if model.morphing { $0.animation = nil } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.glass, model.glass)
        .environment(\.sea, sea)
        .id(model.palette)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Glas

enum GlassStyle: String, CaseIterable {
    case liquid, frosted, solid, preview
    var title: String {
        switch self {
        case .liquid: return L("Schiefer mit Verlauf (Standard)", "Slate with gradient (default)")
        case .frosted: return L("Milchglas", "Frosted glass")
        case .solid: return L("Dunkel, undurchsichtig", "Dark, opaque")
        case .preview: return L("Vorschau", "Preview")
        }
    }
}

/// Klassische Unschärfe des Hintergrunds hinter dem Fenster.
struct BehindBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Die Fläche der Insel. Im Liquid-Glass-Stil gilt: zugeklappt und beim Kurz-Hinweis ist die Insel EIN Stück
/// klares Glas; aufgeklappt gibt es keinen Kasten mehr – jede Kachel ist ihr eigenes Glasstück.
/// Die Arbeitswelle am unteren Rand der Pille, in mehreren Spielarten.
struct WorkWave: View {
    var style: WaveStyle = .fine
    /// Fester Zeitpunkt für Vergleichsbilder.
    var at: Double? = nil
    @ObservedObject private var sight = RingSight.shared

    static var colors: [Color] { Theme.tones.wave }
    static let breathSpeed = 1.6, cometSpeed = 1.1
    /// Die Linie blendet an beiden Enden auf 24 pt aus, gleich wie breit die Insel ist. Mit 16 % der Breite wurde sie am Notch so langsam hell,
    /// dass die gerade Unterkante links abzufallen schien.
    static func fade(_ width: CGFloat) -> CGFloat { min(0.16, 24 / max(width, 1)) }
    /// Glimmen: Stärke zur Zeit `t`.
    static func breath(_ t: Double) -> Double { 0.35 + 0.65 * (0.5 + 0.5 * sin(t * breathSpeed)) }
    /// Länge des Schweifs (−1…1): in der Mitte voll, vor der Umkehr läuft er zusammen.
    static func tail(_ t: Double) -> Double { let c = cos(t * cometSpeed); return c / max(abs(c), 0.35) }
    /// Nach dieser Zeit wiederholt sich die Welle ohne Sprung (alle Läufe darin sind Vielfache von 0,3).
    static let wavePeriod = 2 * Double.pi / 0.3

    /// Zwei gegenläufige Wellenberge plus ein feines Kräuseln; zu den Enden hin flach.
    static func line(_ size: CGSize, t: Double, bold: Bool) -> Path {
        var path = Path()
        let w = size.width, steps = max(2, Int(w / 2))
        for i in 0...steps {
            let x = w * CGFloat(i) / CGFloat(steps), u = Double(x / w)
            let a = exp(-pow((u - (0.5 + 0.42 * sin(t * 0.9))) / 0.09, 2))
            let b = exp(-pow((u - (0.5 + 0.36 * sin(t * 0.6 + 2.1))) / 0.13, 2)) * 0.6
            let ripple = sin(u * 26 - t * 3.3) * 0.12
            let y = 3 + CGFloat((a + b + ripple) * sin(u * .pi)) * (bold ? 11 : 6)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }

    var body: some View {
        if LightRing.live && !Theme.calm {
            WaveLayers(style: style, running: sight.visible).allowsHitTesting(false).accessibilityHidden(true)
        } else {
            painted(at ?? Probe.time ?? 0.8)
        }
    }

    /// Standbild: für Probebilder und „Bewegung reduzieren“.
    private func painted(_ t: Double) -> some View {
            Canvas { g, size in
                let w = size.width
                let shift = CGFloat((t * 0.12).truncatingRemainder(dividingBy: 1)) * w
                let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: Self.colors + Self.colors),
                                                                   startPoint: CGPoint(x: -w + shift, y: 0), endPoint: CGPoint(x: w + shift, y: 0))
                switch style {
                case .comet:
                    // Ein heller Punkt mit Schweif pendelt am Rand entlang.
                    let u = 0.5 + 0.46 * sin(t * 1.1)
                    let dir = CGFloat(Self.tail(t))
                    let x = w * CGFloat(u)
                    var line = Path(); line.move(to: CGPoint(x: 0, y: 3)); line.addLine(to: CGPoint(x: w, y: 3))
                    g.stroke(line, with: .color(Theme.accent.opacity(0.18)), lineWidth: 1)
                    let tail = Path { p in p.move(to: CGPoint(x: x - dir * 70, y: 3)); p.addLine(to: CGPoint(x: x, y: 3)) }
                    let fade = GraphicsContext.Shading.linearGradient(Gradient(colors: [.clear, Self.colors[1], .white]),
                                                                      startPoint: CGPoint(x: x - dir * 70, y: 3), endPoint: CGPoint(x: x, y: 3))
                    var glow = g; glow.addFilter(.blur(radius: 5))
                    glow.stroke(tail, with: fade, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    g.stroke(tail, with: fade, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                case .breath:
                    // Der ganze Rand glimmt langsam auf und ab.
                    let k = Self.breath(t)
                    var line = Path(); line.move(to: CGPoint(x: 0, y: 3)); line.addLine(to: CGPoint(x: w, y: 3))
                    var glow = g; glow.addFilter(.blur(radius: 7)); glow.opacity = k
                    glow.stroke(line, with: shade, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    var sharp = g; sharp.opacity = 0.4 + 0.6 * k
                    sharp.stroke(line, with: shade, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                default:
                    let bold = style == .bold
                    let path = Self.line(size, t: t, bold: bold)
                    var glow = g; glow.addFilter(.blur(radius: bold ? 8 : 5))
                    glow.stroke(path, with: shade, style: StrokeStyle(lineWidth: bold ? 8 : 5, lineCap: .round))
                    g.stroke(path, with: shade, style: StrokeStyle(lineWidth: bold ? 2.2 : 1.4, lineCap: .round, lineJoin: .round))
                }
            }
        // Zu den Rändern hin ausblenden, damit die Linie aus der Pille herauswächst.
        .mask(GeometryReader { g in
            let e = Self.fade(g.size.width)
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: e),
                                   .init(color: .black, location: 1 - e), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        })
        .accessibilityHidden(true)
    }
}

/// Spielart „Umriss": Ein Lichtband läuft um Seiten und Unterkante der Pille.
struct OutlineGlow: View {
    var radius: CGFloat
    @ObservedObject private var sight = RingSight.shared

    var body: some View {
        if LightRing.live && !Theme.calm {
            WaveLayers(style: .outline, radius: radius, running: sight.visible).allowsHitTesting(false).accessibilityHidden(true)
        } else {
            let shape = NotchShape(bottomRadius: radius)
            let paint = AngularGradient(colors: [.clear, Theme.tones.wave[0], Theme.tones.wave[1], Theme.tones.wave[2], .clear], center: .center, angle: .zero)
            ZStack {
                shape.stroke(paint, lineWidth: 5).blur(radius: 5)
                shape.stroke(paint, lineWidth: 1.5)
            }
            // Die Oberkante liegt am Bildschirmrand – dort kein Licht.
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                                 startPoint: .top, endPoint: .bottom).padding(-12))
            .accessibilityHidden(true)
        }
    }
}

struct IslandSurface: ViewModifier {
    var style: GlassStyle
    var compact: Bool
    var expanded: Bool
    /// Fläche, Kante und Schatten malt gerade `IslandStage`, die auch den Ausschnitt führt.
    var away = false
    var notch: Bool
    var topInset: CGFloat
    var radius: CGFloat

    private var shape: NotchShape { NotchShape(bottomRadius: radius) }
    private static var tint: Color { Theme.tones.tint }

    /// Am echten Notch bleibt der obere Streifen schwarz, damit die Insel aus dem Notch herauswächst.
    @ViewBuilder private var notchBand: some View {
        if notch {
            VStack(spacing: 0) {
                Color.black.frame(height: topInset)
                Spacer(minLength: 0)
            }
        }
    }

    private var rim: some View {
        shape.stroke(LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
    }

    func body(content: Content) -> some View {
        if LayoutProbe.active, !(notch && compact) {
            // Zum Ausmessen: Fläche einfarbig blau, Notch-Streifen schwarz, ohne Kante und Schatten.
            content.background(notchBand).clipShape(shape).background(shape.fill(LayoutProbe.surface))
        } else if #available(macOS 26.0, *), style == .liquid {
            // Am Notch ist die Pille schwarz ohne Kante (der Notch selbst ist Hardware, kein Glas). Bewusst dieselbe Ansicht in anderer
            // Farbe und kein eigener Zweig: Sonst blendete beim Öffnen eine fertige große Insel über die noch wachsende Pille.
            let bare = notch && compact
                // Dunkle Fläche um alles (bewusst so), die Kacheln darauf sind eigene Glasstücke.
                // Die Fläche ist bewusst kein Glas und kein Elternteil mit Maske – sonst würden die Kacheln matt.
                // Goldenes Licht der Rückfrage: hinter dem Inhalt und hinter dem Notch-Streifen, der schwarz bleibt.
                content
                    .background(notchBand)
                    .background(Color.black.opacity(bare && !away ? 1 : 0))
                    .backgroundPreferenceValue(RingLight.Key.self) { RingGlow(light: $0, shape: Rectangle(), part: .hof(0.22, reach: 300)) }
                    .clipShape(away ? AnyShape(Rectangle().inset(by: -1000)) : AnyShape(shape))
                    .background(
                        shape.fill(LinearGradient(colors: Theme.tones.surface,
                                                  startPoint: .top, endPoint: .bottom))
                            .opacity(away ? 0 : 1)
                            .shadow(color: .black.opacity(compact ? 0 : 0.45), radius: 24, y: 10)
                    )
                    .overlay(rim.opacity(bare || away ? 0 : 1))      // feine Kante: ohne sie verschwindet die Fläche vor dunklen Fenstern
        } else if style == .frosted || style == .liquid {
            painted(content, blur: true, opacity: 0.38)
        } else {
            painted(content, blur: false, opacity: style == .solid ? 1 : 0.45)
        }
    }

    private func painted(_ content: Content, blur: Bool, opacity: Double) -> some View {
        content
            .background(ZStack {
                if blur { BehindBlur() }
                Self.tint.opacity(opacity)
                LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom)
                notchBand
            })
            .clipShape(shape)
            .overlay(rim)
            .shadow(color: .black.opacity(compact ? 0.1 : 0.4), radius: compact ? 6 : 26, y: compact ? 2 : 12)
    }
}

// MARK: - Kopfzeile (immer sichtbar, in Höhe der Menüleiste)

struct TopRow: View {
    @ObservedObject var model: IslandModel
    @Namespace private var ns

    struct Status {
        var text: String
        var short: String = ""
        var color: Color = Theme.faint
        var pulsing = false
    }

    private var status: Status { Self.status(for: model) }
    /// So weit darf der Lichthof des Punkts (`Dot`: 6 pt, mal 2,6) über den linken Flügel hinausragen.
    private static let glow: CGFloat = 6

    static func status(for model: IslandModel) -> Status {
        if model.mode == .peek, let n = model.peekNotice, !n.small {
            if n.kind == .calendar, n.event != nil {
                return Status(text: L("Termin", "Event"), color: Theme.accent, pulsing: true)
            }
            // Am Notch steht in der Kopfzeile nur, von wem der Hinweis kommt – der Titel steht ohnehin in der Karte darunter.
            let from = n.appName.components(separatedBy: " · ").first ?? ""
            return Status(text: n.kind == .system ? n.appName : n.title, short: from.isEmpty ? n.title : from, color: n.needsYou ? Theme.gold : Theme.accent, pulsing: true)
        }
        if model.mode == .drop { return Status(text: L("Ablage", "Shelf"), color: Theme.accent, pulsing: true) }
        // Im Besprechungsmodus nennt die Pille keine Projekt- oder Terminnamen.
        let hide = model.discreet
        if let a = model.asks.first, a.isQuestion {
            return Status(text: hide ? a.agent.asks : "\(a.agent.asks) · \(a.project)", short: L("Frage", "Question"), color: Theme.gold, pulsing: true)
        }
        if let a = model.asks.first {
            return Status(text: hide ? a.agent.waits : "\(a.agent.waits) · \(a.project)", short: "OK?", color: Theme.gold, pulsing: true)
        }
        if let s = model.live.first(where: { $0.status == .waiting }) {
            return Status(text: hide ? s.agent.needsYou : "\(s.agent.needsYou) · \(s.project)", short: s.agent.short, color: Theme.gold, pulsing: true)
        }
        let busy = model.live.contains { $0.status == .working }
        // Arbeitet Claude, zeigt die Pille, woran – der nächste Termin drängt sich erst fünf Minuten vorher vor.
        // Steht der Termin unten neben dem Dock, nennt ihn die Laufschrift nicht noch einmal.
        if !model.dockEventHint, let e = model.nextEvent, e.start.timeIntervalSince(model.now) < (busy ? 300 : 3600),
           !busy || e.start.timeIntervalSince(model.now) > -60 {
            // Läuft der Termin schon, sagt die Pille, welcher es ist und bis wann – „läuft" allein erklärt nichts.
            if e.start <= model.now {
                let end = L("bis ", "until ") + Fmt.time.string(from: e.end)
                return Status(text: (hide ? L("Termin", "Event") : e.title) + " · " + end, short: L("Termin", "Event"), color: Theme.accent)
            }
            let t = Fmt.until(e.start, now: model.now)
            return Status(text: hide ? L("Termin \(t)", "Event \(t)") : "\(e.title) \(t)", short: t, color: Theme.accent, pulsing: e.start.timeIntervalSince(model.now) < 300)
        }
        let working = model.live.filter { $0.status == .working }
        if working.count > 1 {
            // Mehrere Sessions zugleich: die Pille nennt die Zahl und die Projekte, Einzelheiten stehen aufgeklappt.
            var names: [String] = []
            for s in working where !names.contains(s.project) { names.append(s.project) }
            let list = names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " +\(names.count - 2)" : "")
            return Status(text: hide ? L("\(working.count) Sessions arbeiten", "\(working.count) sessions working") : L("\(working.count) Sessions arbeiten · \(list)", "\(working.count) sessions working · \(list)"),
                          short: "\(working.count)×", color: Theme.accent, pulsing: true)
        }
        if let s = model.live.first(where: { $0.status == .working }) {
            let what = s.planStep.isEmpty ? s.detail : s.planStep
            let text = what.isEmpty ? L("\(s.agent.name) arbeitet · \(s.project)", "\(s.agent.name) is working · \(s.project)") : "\(s.project) · \(what)"
            return Status(text: hide ? L("\(s.agent.name) arbeitet", "\(s.agent.name) is working") : text, short: s.agent.short, color: Theme.accent, pulsing: true)
        }
        // Ist die Musik-Lippe am rechten Rand an, bleibt oben nur das Cover: die Flügel gehören dann Claude, Terminen und Mitteilungen.
        if let t = model.track, t.isPlaying { return Status(text: model.dockMusicHint ? "" : "\(t.title) · \(t.artist)") }
        if !model.dockEventHint, let e = model.nextEvent, e.start.timeIntervalSince(model.now) < 8 * 3600 {
            let time = Fmt.time.string(from: e.start)
            return Status(text: hide ? L("Termin · \(time)", "Event · \(time)") : "\(e.title) · \(time)", short: time)
        }
        // Nichts los: Datum und Uhr stehen schon in der Menüleiste – die Pille zeigt dann nur das Leuchtfeuer.
        return Status(text: "")
    }

    /// Der Statustext, aufgeteilt auf die beiden Flügel am Notch: vor und nach dem ersten „ · ".
    static func halves(_ s: Status) -> (String, String) {
        guard let r = s.text.range(of: " · ") else { return (s.text, "") }
        return (String(s.text[..<r.lowerBound]), String(s.text[r.upperBound...]))
    }

    /// Ob rechts in der Ruhe-Pille etwas steht (Zähler, Timer, Arbeitsdauer, Besprechungsmodus).
    static func hasTrail(_ model: IslandModel) -> Bool {
        if case .recording = model.recState { return true }
        return model.discreet || model.unread > 0 || model.focusRunning
            || model.live.contains { $0.status == .working && ($0.startedAt != nil || $0.planTotal > 0) }
    }

    var body: some View {
        ZStack { row.id(model.mode == .peek).transition(Motion.swap) }
    }

    private var row: some View {
        HStack(spacing: 8) {
            // Ohne Notch und ohne etwas zu melden bleibt nur das Leuchtfeuer, mittig. Es ist dieselbe Ansicht wie mit Text und wandert
            // beim Wechsel an seinen Platz, statt an einer Stelle zu verschwinden und an der anderen aufzutauchen.
            let alone = model.mode == .compact && !model.hasNotch && status.text.isEmpty && !Self.hasTrail(model)
                if model.hasNotch {
                    // Am Notch: zwei gleich breite Flügel, dazwischen die Aussparung. Was nicht in einen Flügel
                    // passt, wird gekürzt – hinter der Aussparung könnte es niemand lesen.
                    // Links 6 pt weiter offen: Der Lichthof des Punkts ragt über dessen Rahmen hinaus und wäre sonst gerade abgeschnitten.
                    HStack(spacing: 8) { if model.mode == .expanded { tabs } else { lead } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, Self.glow).clipped().padding(.leading, -Self.glow)
                    Color.clear.frame(width: max(0, model.notchWidth + 12 - 16))      // 6 Punkte Luft je Seite, abzüglich der Abstände
                    HStack(spacing: 8) {
                        if model.mode == .compact, case .recording = model.recState { trail }      // der Mitschnitt bleibt immer sichtbar
                        // Arbeitet Claude einen Plan ab, gehört der Flügel dem Fortschritt – keine Laufschrift darüber.
                        else if model.mode == .compact, workingForTrail?.planTotal ?? 0 > 0, model.unread == 0, !model.discreet, !model.focusRunning { trail }
                        else if model.mode == .compact { Ticker(full: Self.halves(status).1, alignment: .trailing, stay: !Self.hasTrail(model), color: Theme.soft) { trail } }
                        else { trail }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing).clipped()
                } else {
                if model.mode == .compact {
                    // Ring, Text und Laufzeit wandern als ein Stück: Neues kommt gleich im richtigen Abstand herein, statt an seinem Ziel zu
                    // warten, wo der Ring noch darüberliefe.
                    HStack(spacing: 8) {
                        lead
                        // Nur wenn rechts etwas steht: Auch ein leerer Platzhalter hielte 8 pt Abstand, die dem Text fehlen.
                        if !alone, Self.hasTrail(model) {
                            // Zugeklappt ohne Notch: Die Laufzeit rückt bis auf denselben Abstand an den Text heran,
                            // den auch das Leuchtfeuer zum Text hat. Der Text darf sich zuerst ausbreiten.
                            trail.fixedSize()
                                .background(GeometryReader { g in Color.clear.preference(key: TrailWidthKey.self, value: g.size.width) })
                                .onPreferenceChange(TrailWidthKey.self) { w in
                                    if w > 0, abs(w - model.trailWidth) > 0.5 { DispatchQueue.main.async { model.trailWidth = w } }
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .transition(Motion.follow)
                        }
                    }
                    .geometryGroup()
                } else {
                    if model.mode == .expanded { tabs } else { lead }
                    Spacer(minLength: 10)
                    trail
                }
                }
        }
        .padding(.horizontal, model.mode == .expanded ? Raster.side : 22)
    }

    @ViewBuilder private var lead: some View {
        let s = status
        let alone = !model.hasNotch && s.text.isEmpty && !Self.hasTrail(model)
        if model.mode == .compact, !alone, let t = model.track, t.isPlaying, !s.pulsing {
            Cover(image: t.artwork, size: 16, radius: 4)
        } else if model.mode == .compact {
            // Das Leuchtfeuer ist die Statusanzeige der Ruhe-Pille: Punkt läuft um = Claude arbeitet, goldene Wellen = braucht dich.
            Mascot(size: 25, state: mood, plan: Mascot.plan(mood == .working ? workingForTrail : nil), spoken: alone || !agentSaid)
                .environment(\.agent, speaker)
                .geometryGroup()       // sein Platz folgt der Insel, nur Farbe und Form seiner eigenen, langsameren Bewegung
        } else {
            Dot(color: s.color, pulsing: s.pulsing).id("\(s.pulsing)-\(model.mode == .peek)")
        }
        if model.hasNotch, model.mode == .compact {
            // Zugeklappt am Notch: links, worum es geht (danach das Kurzwort), rechts die Einzelheit (danach Laufzeit oder Zähler).
            Ticker(full: Self.halves(s).0) {
                Text(s.short).font(Theme.bar).foregroundStyle(Theme.text).lineLimit(1).background { TextFit(text: s.short) }
            }
        } else if !(alone && model.mode == .compact) {
            let text = model.hasNotch && !(s.short.isEmpty && model.mode == .peek) ? s.short : s.text
            Text(text)
                .font(Theme.bar).foregroundStyle(Theme.text).lineLimit(1).background { TextFit(text: text) }
                .transition(model.mode == .compact ? Motion.follow : .opacity)      // erst wandert der Ring vorbei, dann kommt der Text
                .contentTransition(.identity)
                .id(model.mode == .compact ? s.text : "")       // ein neuer Text kommt, wenn der alte weg ist, nie beide übereinander
                .layoutPriority(1)
        }
    }

    private var mood: Mascot.State {
        if !model.asks.isEmpty || model.live.contains(where: { $0.status == .waiting }) { return .waiting }
        if model.live.contains(where: { $0.status == .working }) { return .working }
        return .idle
    }

    /// Wen das Leuchtfeuer der Pille meint: dieselbe Session, die auch `mood` bestimmt.
    private var speaker: Agent {
        model.asks.first?.agent ?? (model.live.first { $0.status == .waiting } ?? model.live.first { $0.status == .working })?.agent ?? .claude
    }

    /// VoiceOver erfährt den Zustand der KI schon aus dem Statustext oder rechts aus Schrittzahl und Laufzeit: Dann schweigt das Leuchtfeuer.
    private var agentSaid: Bool {
        if status.text.hasPrefix(speaker.name) || status.text.contains(L("Sessions arbeiten", "sessions working")) { return true }
        if case .recording = model.recState { return false }
        guard mood == .working, !model.discreet, model.unread == 0, !model.focusRunning, let s = workingForTrail else { return false }
        return s.planTotal > 0 || s.startedAt != nil
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            tab(.home, "house.fill", L("Überblick", "Overview"))
            if model.shows("tab.work") { tab(.work, "timer", L("Fokus, Zwischenablage, Termine", "Focus, clipboard, events")) }
            if model.shows("tab.mix") { tab(.mix, "slider.horizontal.3", L("Lautstärke", "Volume")) }
            if model.shows("tab.stow") { tab(.stow, "tray.and.arrow.down.fill", L("Ablage", "Shelf")) }
        }
    }

    private func tab(_ t: Tab, _ icon: String, _ name: String) -> some View {
        Button { model.selectTab(t) } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.tab == t ? Theme.text : Theme.faint)
                .frame(width: 30, height: 26)
                .background {
                    // Ein einziger Kreis, der zum gewählten Reiter hinübergleitet.
                    if model.tab == t {
                        Circle().fill(Color.white.opacity(0.16)).frame(width: 24, height: 24)
                            .matchedGeometryEffect(id: "tab", in: ns)
                    }
                }
                .contentShape(Rectangle())
        }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(model.tab == t ? .isSelected : [])
        .buttonStyle(.plain)
    }

    private func tool(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint)
                .frame(width: 28, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(HoverGlow()).help(name).accessibilityLabel(name)
    }

    /// Was rechts oben als leiser Status steht.
    private var note: String {
        if model.discreet { return "" }
        if let a = model.asks.first { return a.isQuestion ? L("hat eine Frage", "has a question") : L("wartet auf dein OK", "needs your OK") }
        // „… fertig in … s“ stand hier früher auch – doppelt zum Kurz-Hinweis und zur Claude-Karte.
        return ""
    }

    /// Die arbeitende Session für den rechten Flügel: zuerst eine mit Plan, sonst eine mit Startzeit.
    private var workingForTrail: ClaudeSession? { Self.workingForTrail(model) }
    private static func workingForTrail(_ model: IslandModel) -> ClaudeSession? {
        let w = model.live.filter { $0.status == .working }
        return w.first { $0.planTotal > 0 } ?? w.first { $0.startedAt != nil }
    }

    /// Breite von Planbalken und Laufzeit, gerechnet: Käme sie erst aus der Messung, änderte sich das Ziel der Bewegung kurz nach dem Start.
    static func workWidth(_ model: IslandModel) -> CGFloat? {
        if case .recording = model.recState { return nil }
        guard !model.discreet, model.unread == 0, !model.focusRunning, let s = workingForTrail(model) else { return nil }
        let clock = s.startedAt.map { since -> CGFloat in
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
            return ceil((Fmt.elapsed(Date().timeIntervalSince(since)) as NSString).size(withAttributes: [.font: font]).width)
        }
        return (s.planTotal > 0 ? 40 : 0) + (s.planTotal > 0 && clock != nil ? 8 : 0) + (clock ?? 0)
    }

    @ViewBuilder private var trail: some View {
        if model.mode == .expanded {
            if !note.isEmpty {
                // Passt der Projektname nicht in den Flügel, bleibt nur „fertig in …" – die Session steht darunter.
                ViewThatFits(in: .horizontal) {
                    Text(note).fixedSize()
                    Text(note.range(of: L("fertig in ", "done in ")).map { String(note[$0.lowerBound...]) } ?? note).fixedSize()
                    Text(note)
                }
                .font(Theme.system(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1).padding(.trailing, 8)
            }
            tool("wifi", L("WLAN-Einstellungen öffnen", "Open Wi-Fi settings")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension")!)
            }
            tool("folder", L("Schnellzugriff auf deine Ordner", "Quick access to your folders")) { model.showFolders?() }
        } else if case .recording(let since) = model.recState, model.mode == .compact {
            // Ein laufender Mitschnitt hat Vorrang vor allem anderen – er darf nie unbemerkt weiterlaufen.
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 4) {
                    Circle().fill(RecordTile.red).frame(width: 7, height: 7)
                    Text(Fmt.elapsed(ctx.date.timeIntervalSince(since))).font(Theme.bar).monospacedDigit().foregroundStyle(Theme.text)
                }
                .accessibilityLabel(L("Mitschnitt läuft", "Recording in progress"))
            }
        } else if model.discreet, model.unread == 0, model.mode == .compact {
            // Zeigt, dass der Besprechungsmodus gerade Inhalte zurückhält.
            Image(systemName: "eye.slash.fill").font(.system(size: 10)).foregroundStyle(Theme.muted)
                .help(L("Besprechungsmodus: Inhalte von Hinweisen sind ausgeblendet", "Meeting mode: notification contents are hidden"))
                .accessibilityLabel(L("Besprechungsmodus aktiv", "Meeting mode is on"))
        } else if model.unread > 0, model.mode == .compact {
            Text("\(min(model.unread, 99))")
                .font(Theme.system(TypeScale.small, .semibold)).monospacedDigit().foregroundStyle(Theme.onIce)
                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(Theme.ice))
        } else if model.focusRunning, model.mode == .compact {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 4) {
                    Image(systemName: "timer").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(Fmt.clock(model.focusRemaining(at: ctx.date)))
                        .font(Theme.bar).monospacedDigit().foregroundStyle(Theme.text)
                }
            }
        } else if model.mode == .compact, let s = workingForTrail {
            HStack(spacing: 8) {
                // Hat Claude einen Plan, füllt sich mit jedem erledigten Schritt ein schmaler Balken.
                if s.planTotal > 0 {
                    PlanTrack(done: s.planDone, total: s.planTotal).frame(width: 40)
                        .help(L("Schritt \(min(s.planDone + 1, s.planTotal)) von \(s.planTotal)", "Step \(min(s.planDone + 1, s.planTotal)) of \(s.planTotal)"))
                        .accessibilityLabel(L("\(s.agent.name) hat \(s.planDone) von \(s.planTotal) Schritten erledigt", "\(s.agent.name) has done \(s.planDone) of \(s.planTotal) steps"))
                }
                // Statt der Uhr (die steht schon in der Menüleiste): wie lange Claude am laufenden Auftrag arbeitet.
                if let since = s.startedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Fmt.elapsed(ctx.date.timeIntervalSince(since)))
                            .font(Theme.bar).monospacedDigit().foregroundStyle(Theme.muted)
                            .accessibilityLabel(L("\(s.agent.name) arbeitet seit \(Int(ctx.date.timeIntervalSince(since)) / 60) Minuten", "\(s.agent.name) has been working for \(Int(ctx.date.timeIntervalSince(since)) / 60) minutes"))
                    }
                }
            }
        }
    }
}

/// Nur für den Selbsttest: meldet, wie viel Platz ein Text der Kopfzeile wirklich bekommt.
struct TextFit: View {
    var text: String
    @MainActor static var probe: ((String, CGFloat) -> Void)?
    var body: some View {
        if let probe = Self.probe { GeometryReader { g in let _ = probe(text, g.size.width); Color.clear } }
    }
}

/// Eine Zeile, die nie gekürzt werden darf. Im Selbsttest meldet sie, wie viel Platz sie bekommt und wie viel sie braucht;
/// die Schrift kommt von außen (`.font`), damit beide Maße dieselbe nehmen.
struct FitLine: View {
    var text: String
    init(_ text: String) { self.text = text }
    @MainActor static var probe: ((_ text: String, _ got: CGFloat, _ need: CGFloat) -> Void)?
    var body: some View {
        Text(text).lineLimit(1).background {
            if let probe = Self.probe {
                GeometryReader { got in
                    Text(text).fixedSize().hidden()
                        .background(GeometryReader { need in let _ = probe(text, got.size.width, need.size.width); Color.clear })
                }
            }
        }
    }
}

/// Laufschrift in einem Flügel neben der Aussparung: Ändert sich der Text, läuft er einmal durch
/// (Anfang kurz stehen lassen, dann bis zum Ende schieben), danach steht wieder der Ruhe-Inhalt (`rest`):
/// links das Kurzwort, rechts Laufzeit oder Zähler. Zwischen zwei Läufen liegen mindestens 12 Sekunden Ruhe –
/// sonst liefe sie bei jeder kleinen Änderung los und würde ständig am Blickrand zappeln.
struct Ticker<Rest: View>: View {
    let full: String
    var alignment: Alignment = .leading
    /// Passt der Text ganz in den Flügel: bleibt er stehen, oder macht er nach ein paar Sekunden Platz (rechts, wenn dort
    /// sonst Laufzeit oder Zähler stehen)?
    var stay = true
    var color: Color = Theme.text
    @ViewBuilder var rest: Rest
    @State private var latest = ""          // der aktuelle Text, für die Schleife unten
    @State private var shown = ""           // der Text, der gerade durchläuft
    @State private var start: Date?
    @State private var wing: CGFloat = 0
    private var still: Bool { Motion.reduced }

    /// Rund 34 pt/s, auf den Takt des Bildschirms gelegt: Text steht nur auf ganzen Pixeln scharf, also rückt er in jedem n-ten Bild
    /// genau einen Pixel. Bei 34 pt/s auf 50 Hz wären es mal ein, mal zwei Bilder je Pixel, das ruckelt.
    private static var speed: Double { Motion.evenSpeed(34) }
    private static var lead: Double { 0.9 }
    private static var hold: Double { 1.1 }
    private static var pause: Double { 12 }
    private static func width(_ s: String) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width)
    }

    var body: some View {
        GeometryReader { g in
            Group {
                if let start, !shown.isEmpty {
                    let over = max(0, Self.width(shown) - g.size.width)
                    TimelineView(.animation(paused: over == 0)) { ctx in
                        let t = ctx.date.timeIntervalSince(start)
                        label(shown).fixedSize().offset(x: -min(max(0, (t - Self.lead) * Self.speed), over))
                    }
                    .frame(width: g.size.width, alignment: over > 0 ? .leading : alignment).clipped()
                    .mask(LinearGradient(stops: [.init(color: over > 0 ? .clear : .black, location: 0), .init(color: .black, location: 0.08),
                                                 .init(color: .black, location: 0.9), .init(color: over > 0 ? .clear : .black, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .transition(.opacity)
                } else if stay, !full.isEmpty, Self.width(full) <= g.size.width {
                    label(full).transition(.opacity)         // passt ganz: dann steht einfach der volle Text da
                } else {
                    rest.transition(.opacity)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: alignment)
            .onChange(of: g.size.width, initial: true) { _, w in wing = w }
        }
        .onChange(of: full, initial: true) { _, f in latest = f }
        // Eine Schleife statt eines Laufs je Änderung: Ein laufender Text wird zu Ende gezeigt, auch wenn inzwischen
        // ein neuer da ist – sonst käme bei schnellen Wechseln nie einer durch.
        .task {
            var done = ""
            while !Task.isCancelled {
                let text = latest
                let fits = Self.width(text) <= wing
                if text == done || text.isEmpty || wing <= 0 || (fits && stay) || (!fits && still) {
                    if text.isEmpty { done = "" }
                    try? await Task.sleep(for: .seconds(0.3)); continue
                }
                shown = text; done = text
                withAnimation(.easeInOut(duration: 0.3)) { start = Date() }
                let over = max(0, Self.width(text) - wing)
                try? await Task.sleep(for: .seconds(fits ? 4 : Self.lead + over / Self.speed + Self.hold))
                withAnimation(.easeInOut(duration: 0.3)) { start = nil }
                try? await Task.sleep(for: .seconds(Self.pause))
            }
        }
        .accessibilityLabel(full)
    }

    private func label(_ s: String) -> some View {
        Text(s).font(Theme.bar).foregroundStyle(color).lineLimit(1)
    }
}

// MARK: - Kurz-Hinweis

struct PeekView: View {
    @ObservedObject var model: IslandModel
    let notice: Notice

    /// Fertig ohne Ergebnissatz: dieselbe Gestalt wie mit Satz, nur ohne den Satz.
    private var finishedSession: ClaudeSession? {
        guard notice.kind == .claude, notice.title == notice.agent.finished, !model.discreet, let sid = notice.sessionID else { return nil }
        return model.sessions.first { $0.id == sid && $0.status == .done }
    }

    private var doneSession: ClaudeSession? {
        guard notice.kind == .claude, !model.discreet, let sid = notice.sessionID else { return nil }
        return model.sessions.first { $0.id == sid && $0.status == .done && !$0.summary.isEmpty }
    }

    var body: some View {
        if notice.card == "away", let a = model.away {
            AwayView(model: model, summary: a)
        } else if notice.card == "leave" {
            if let c = model.leave, c.event.id == notice.event?.id { LeaveView(model: model, card: c) }
        } else if notice.card == "leave-ask" {
            LeaveAskView(model: model)
        } else if notice.card == IslandModel.setupCard {
            SetupCardView(model: model)
        } else if notice.card == IslandModel.payCard {
            PaymentView(model: model)
        } else if notice.card == Landed.card {
            LandedBadge(title: notice.title, target: notice.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Raster.side).padding(.top, Raster.textTop).padding(.bottom, Raster.edge)
                .transition(.opacity.animation(.easeOut(duration: Landed.fadeIn)))
        } else if let card = notice.card {
            // Ein Klick auf die Karte öffnet, worum es geht (z. B. die Mail-App).
            Button { model.open(notice); model.dismissPeek() } label: {
                DeviceCard(kind: card, title: notice.title, subtitle: notice.body).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if notice.brief {
            // Kleine Meldung: eine Zeile direkt unter der Kopfzeile.
            HStack(spacing: 8) {
                Image(systemName: notice.symbol ?? (notice.title == L("Abgelehnt", "Denied") ? "xmark.circle.fill" : "checkmark.circle.fill"))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(notice.title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text)
                if !notice.body.isEmpty {
                    Text(notice.body).font(Theme.font(TypeScale.body)).monospacedDigit().foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            .padding(.horizontal, Raster.side).padding(.top, Raster.textTop).padding(.bottom, Raster.textBottom)
        } else {
            Group {
                if let ask = model.peekAsk {
                    AskScene(model: model, ask: ask, staged: true)
                } else if notice.kind == .calendar, let e = notice.event {
                    CalendarPeek(model: model, notice: notice, event: e)
                } else if let s = doneSession {
                    VStack(alignment: .leading, spacing: 12) {
                        DoneScene(model: model, session: s, staged: true)
                        buttons.padding(.leading, FinishedText.textInset).modifier(SlideIn(step: 2))
                    }
                } else {
                    plain
                }
            }
            .padding(.horizontal, Raster.side).padding(.top, Raster.textTop)
            // Eine beantwortbare Frage endet mit einer Textzeile, alles andere mit Knöpfen.
            .padding(.bottom, model.peekAsk?.live == true ? Raster.textBottom + 1 : Raster.edge)      // + 1: „Später“ hat eine Unterlänge
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(L("Später", "Later")) { model.dismissPeek() }.buttonStyle(CapsuleStyle(compact: true))
            if notice.kind != .info {
                Button(notice.kind == .calendar ? (notice.url != nil ? L("Beitreten", "Join") : "OK") : L("Öffnen", "Open")) {
                    model.open(notice); model.dismissPeek()
                }
                .buttonStyle(CapsuleStyle(primary: true, compact: true, gold: notice.needsYou))
            }
        }
    }

    private var plain: some View {
        HStack(alignment: .top, spacing: FinishedText.symbolGap) {
            Group {
                if notice.kind == .claude {
                    // „Claude braucht dich" (oder Codex …) / „hat eine Frage": das Leuchtfeuer mit goldenen Wellen.
                    StagedMascot(size: 42) { _ in notice.needsYou ? .waiting : .idle }.environment(\.agent, notice.agent)
                } else {
                    // Die Kachel hat keine Zeilenluft wie der Text daneben: um diese tiefer, dann stehen beide auf `edge`.
                    AppIcon(id: notice.appID, size: 34).padding(.top, Raster.edge - Raster.textTop)
                }
            }
            .frame(width: FinishedText.symbolWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                if let s = finishedSession {
                    FinishedText(title: s.project, line: FinishedText.took(s.agent, s.tookSeconds), dot: true, changed: s.changed)
                } else if model.hasNotch || notice.kind == .system {
                    FinishedText(title: notice.title, line: notice.body)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(notice.appName).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                        if !notice.body.isEmpty {
                            Text(notice.body).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.soft)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                buttons
            }
            .modifier(SlideIn(step: 0, active: notice.kind == .claude))
            Spacer(minLength: 0)
        }
    }
}

/// Die Terminkarte einer Erinnerung: Man soll sofort sehen, welcher Termin gemeint ist.
struct CalendarPeek: View {
    @ObservedObject var model: IslandModel
    let notice: Notice
    let event: CalEvent

    private var title: String { event.label(discreet: model.discreet) }
    private var span: String { "\(Fmt.time.string(from: event.start)) – \(Fmt.time.string(from: event.end))" }
    private var minutes: Int { max(0, Int(ceil(event.start.timeIntervalSince(model.now) / 60))) }
    private var started: Bool { event.start <= model.now }
    private var duration: String {
        let m = Int(event.end.timeIntervalSince(event.start) / 60)
        return m >= 60 && m % 60 == 0 ? L("\(m / 60) Std", "\(m / 60) hr") : m > 60 ? L("\(m / 60) Std \(m % 60) Min", "\(m / 60) hr \(m % 60) min") : L("\(m) Min", "\(m) min")
    }
    private var place: String { model.discreet && event.role == .personal ? "" : event.whereLabel }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(L("Später", "Later")) { model.dismissPeek() }.buttonStyle(CapsuleStyle(compact: true))
            Button(notice.url != nil ? L("Beitreten", "Join") : "OK") { model.open(notice); model.dismissPeek() }
                .buttonStyle(CapsuleStyle(primary: true, compact: true))
        }
        .fixedSize().layoutPriority(1)      // die Knöpfe bleiben ganz, bei Platzmangel kürzen die Marken
    }

    /// Eine Kennzeile (wie bald, von wann bis wann), der Titel groß, Eckdaten als Marken, Knöpfe rechts.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(event.color).frame(width: 7, height: 7)
                Text((started ? L("BEGINNT JETZT", "STARTING NOW") : "IN \(minutes) MIN") + " · " + span)
                    .font(Theme.font(TypeScale.caption, .semibold)).tracking(0.7).monospacedDigit().foregroundStyle(Theme.accent)
            }
            Text(title).font(Theme.font(TypeScale.display, .semibold)).foregroundStyle(Theme.text)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                if let s = event.role.symbol { chip(s, event.role.title) }
                if !place.isEmpty { chip(event.joinURL != nil ? "video.fill" : "mappin.and.ellipse", place) }
                chip("clock", duration)
                Spacer(minLength: 8)
                buttons
            }
        }
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .medium))
            Text(text).font(Theme.font(TypeScale.small)).lineLimit(1)
        }
        .foregroundStyle(Theme.soft)
        .padding(.horizontal, 8).frame(height: 22)
        .background(Capsule().fill(Theme.tile))
    }
}

/// Text gleitet mit dem Öffnen von links herein; Text und Knöpfe warten nicht auf das Leuchtfeuer daneben.
struct SlideIn: ViewModifier {
    var step: Int
    var active = true
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || !active ? 1 : 0)
            .offset(x: shown || !active ? 0 : -7)
            .onAppear {
                guard active else { return }
                if Theme.calm || StagedMascot.instant { shown = true; return }
                withAnimation(Motion.arrive(step)) { shown = true }
            }
    }
}

/// Rundes Zeichen in derselben Glaslinse wie das Leuchtfeuer: Mail, Kopfhörer. Ein SF-Symbol im cremefarbenen Licht, im Kurz-Hinweis am
/// Rand der Lichtpunkt für „neu“ bzw. „verbunden“. Wirft kein Licht auf die Fläche, das bleibt dem Ring vorbehalten.
struct LensIcon: View {
    var symbol: String
    var size: CGFloat = LensIcon.large
    /// Kurz-Hinweis: Die Linse blendet mit der Form ein, danach läuft der Lichtpunkt einmal um die Glaskante (`LensOrbit`). In Listen steht sie einfach da, ohne Punkt.
    var staged = false
    /// So groß wie die Linse des Leuchtfeuers in einem Hinweis (0,74 × 46) und wie ein App-Symbol dort.
    static let large: CGFloat = 34
    @State private var here = false

    var body: some View {
        let still = Theme.calm || StagedMascot.instant      // Probebilder und „Bewegung reduzieren“: gleich alles da
        ZStack {
            Canvas { g, sz in LightRing.glass(g, CGPoint(x: sz.width / 2, y: sz.height / 2), Double(sz.width) / 2 / 0.74, .accent, 0) }
            LensGlyph(symbol: symbol, size: size)
            // Oben rechts auf der Glaskante; in Ruhe bleibt der Hof im Rahmen der Linse, sonst stünde er näher am Rand der Insel.
            if staged { if still || !LightRing.live { LensSpot() } else { LensOrbit(size: size) } }
        }
        .frame(width: size, height: size)
        .opacity(LayoutProbe.active || (staged && !here && !still) ? 0 : 1)
        .background { if LayoutProbe.active { Circle().fill(LayoutProbe.card) } }      // Messbild: die Linse als volle Scheibe
        .onAppear {
            guard staged, !still else { return }
            withAnimation(Motion.arrive()) { here = true }
        }
        .accessibilityHidden(true)
    }
}

/// Das Zeichen allein, damit `LayoutCheck.lensTest` nachmisst, ob es in der Mitte der Linse steht.
/// Gezeichnet im `Canvas` statt als `Image`: SwiftUI rundet den Rahmen eines Symbols auf ganze Punkte und die Schrift ihre Lage auf ganze
/// Pixel, je nach Auflösung saß das Zeichen bis zu 0,7 Pixel daneben. Achtfach groß gesetzt und verkleinert schrumpft der Rundungsfehler mit.
struct LensGlyph: View {
    var symbol: String
    var size: CGFloat
    private static let fine: CGFloat = 8
    /// Der Umriss der Kopfhörer sitzt in seinem Rahmen etwas zu hoch: Anteil der Schriftgröße, bei jeder Auflösung gleich.
    private static let drop: [String: CGFloat] = ["headphones": 0.0063]
    var body: some View {
        let point = (size * 0.42).rounded()
        Canvas { g, sz in
            g.translateBy(x: sz.width / 2, y: sz.height / 2 + point * (Self.drop[symbol] ?? 0))
            g.scaleBy(x: 1 / Self.fine, y: 1 / Self.fine)
            var image = g.resolve(Image(systemName: symbol))
            image.shading = .color(Theme.cream)
            g.draw(image, at: .zero)
        }
        .font(.system(size: point * Self.fine, weight: .medium))
        .frame(width: size, height: size)
    }
}

/// Karte für neue Mails und verbundene Kopfhörer: Linse mit Zeichen, daneben zwei Zeilen. Der Text beginnt an derselben Stelle wie in
/// jedem anderen Hinweis (`FinishedText.textInset`). Der Inhalt kommt mit der Form, danach läuft einmal der Lichtpunkt um die Linse.
struct DeviceCard: View {
    var kind = "headphones"
    var title: String
    var subtitle: String
    /// Ecke der Insel um die Karte: konzentrisch zur Linse.
    static let islandRadius: CGFloat = LensIcon.large / 2 + Raster.edge
    static func symbol(_ card: String?) -> String? { ["mail": "envelope", "headphones": "headphones"][card ?? ""] }

    var body: some View {
        HStack(spacing: FinishedText.symbolGap) {
            LensIcon(symbol: Self.symbol(kind) ?? "bell", staged: true).frame(width: FinishedText.symbolWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.font(TypeScale.title, .semibold)).foregroundStyle(Theme.text)
                Text(subtitle).font(Theme.font(TypeScale.small)).foregroundStyle(kind == "mail" ? Theme.soft : Theme.accent)
            }
            .lineLimit(1)
            // Nur der Text gleitet, die Linse steht wie das Leuchtfeuer an ihrem Platz. Er kommt 30 ms nach ihr: Der wachsende Rand der
            // Insel gibt die Linse außen später frei als den Text, mit gleichem Start stünde der Name rund 40 ms allein da.
            .modifier(SlideIn(step: 1))
            Spacer(minLength: 0)
        }
        .frame(height: LensIcon.large)       // die Linse gibt die Höhe vor, nicht die Zeilenluft der Schrift
        .padding(.horizontal, Raster.side).padding(.vertical, Raster.edge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(subtitle)")
    }
}

/// „Claude ist fertig": ein Funke am Ring, daneben steht in einem Satz, was erreicht wurde.
/// Text eines Fertig-Hinweises – überall gleich: Titel 13 halbfett, Statuszeile 11, Ergebnissatz 13.
/// Gilt für Claudes Fertig-Karte (mit und ohne Ergebnissatz) und die Fertig-Mitteilung der Claude-App.
struct FinishedText: View {
    let title: String
    var line = ""
    var sentence = ""
    var dot = false
    /// In diesem Auftrag geänderte Dateien, eine Zeile darunter.
    var changed: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if dot { Dot(color: Theme.accent) }
                Text(title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            }
            if !line.isEmpty {
                Text(line).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            if !sentence.isEmpty {
                Text(sentence).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            if !changed.isEmpty { ChangedFiles(paths: changed).padding(.top, 4) }      // mit dem Zeilenabstand 8 pt
        }
    }

    /// Linke Spalte für Leuchtfeuer oder App-Symbol und Abstand zum Text – so beginnt der Text in jedem Hinweis an derselben Stelle.
    static let symbolWidth: CGFloat = 46
    static let symbolGap: CGFloat = 16
    static var textInset: CGFloat { symbolWidth + symbolGap }

    /// „Claude fertig in 20 s“ – oder schlicht „Claude ist fertig“, wenn die Dauer fehlt.
    static func took(_ agent: Agent, _ seconds: Int?) -> String {
        guard let t = seconds else { return agent.finished }
        return t < 90 ? L("\(agent.name) fertig in \(t) s", "\(agent.name) done in \(t) s") : L("\(agent.name) fertig in \(t / 60) Min", "\(agent.name) done in \(t / 60) min")
    }
}

struct DoneScene: View {
    @ObservedObject var model: IslandModel
    let session: ClaudeSession
    var staged = false

    var body: some View {
        HStack(alignment: .center, spacing: FinishedText.symbolGap) {
            Group {
                if staged {
                    // Erst zeichnet sich der Ring, dann blitzt einmal der Funke auf.
                    StagedMascot(size: 46) { ready in .done(since: ready) }
                } else {
                    Mascot(size: 46, state: .done(since: session.doneAt ?? .distantPast))
                }
            }
            .frame(width: FinishedText.symbolWidth)
            .environment(\.agent, session.agent)
            FinishedText(title: session.project, line: FinishedText.took(session.agent, session.tookSeconds), sentence: session.summary, dot: true, changed: model.discreet ? [] : session.changed)
                .modifier(SlideIn(step: 0, active: staged))
            Spacer(minLength: 0)
        }
    }

}

/// „Claude möchte einen Befehl ausführen“ – direkt aus der Insel beantworten.
struct AskScene: View {
    @ObservedObject var model: IslandModel
    let ask: PermissionAsk
    /// Im Kurz-Hinweis baut sich die Szene Schritt für Schritt auf.
    var staged = false

    private var risky: Bool { !ask.risk.isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: 23) {
            LensRing(state: .waiting, staged: staged).padding(.top, 3.5).environment(\.agent, ask.agent)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(ask.project).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(sentence).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .modifier(SlideIn(step: 0, active: staged))
                if ask.live, let q = ask.questions.first {
                    choices(q).transition(Motion.swap)      // gibt Lotse die Frage frei, ist das Alte weg, bevor das Neue kommt
                } else if ask.isQuestion {
                    VStack(alignment: .leading, spacing: 8) {
                        questions.modifier(SlideIn(step: 1, active: staged))
                        HStack(spacing: 8) {
                            Button(L("In \(ask.agent.name) beantworten", "Answer in \(ask.agent.name)")) { model.askInApp(ask) }
                                .buttonStyle(CapsuleStyle(primary: true, compact: true, gold: true))
                            Text("⌃⌥J").font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                            if ask.early { quiet(L("Später", "Later")) { model.askLater(ask) }.padding(.leading, 4) }
                        }
                        .modifier(SlideIn(step: 3, active: staged))
                    }
                    .transition(Motion.swap)
                }
                if !ask.isQuestion, !ask.summary.isEmpty {
                    Text(ask.summary).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.text)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        .modifier(SlideIn(step: 1, active: staged))
                }
                if !ask.isQuestion, !ask.detail.isEmpty { command.modifier(SlideIn(step: 2, active: staged)) }
                if risky {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                        Text(L("Vorsicht: \(ask.tool == "Bash" ? "Dieser Befehl" : "Diese Aktion") \(ask.risk). Bitte erst lesen.", "Careful: this \(ask.tool == "Bash" ? "command" : "action") \(ask.risk). Read it first."))
                            .font(Theme.font(TypeScale.small)).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.warn)
                }
                if !ask.isQuestion {
                HStack(spacing: 8) {
                    Button { model.answer?(ask, "deny") } label: { keyed(L("Ablehnen", "Deny"), "⌃⌥N") }
                        .buttonStyle(CapsuleStyle(compact: true))
                    // Bei riskanten Befehlen gibt es kein Kürzel und keine hervorgehobene Voreinstellung.
                    Button { model.answer?(ask, "allow") } label: { keyed(L("Erlauben", "Allow"), risky ? "" : "⌃⌥Y", dim: 0.72) }
                        .buttonStyle(CapsuleStyle(primary: !risky, compact: true, gold: true))
                    Button(L("In \(ask.agent.name) ansehen", "View in \(ask.agent.name)")) { model.askInApp(ask) }
                    .buttonStyle(.plain).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).padding(.leading, 4)
                }
                .modifier(SlideIn(step: 3, active: staged))
                }
            }
            // Füllt die Breite selbst: Ein Spacer daneben bekäme die 16 pt HStack-Abstand und rückte den Rand rechts ein.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Eine Frage, auf deren Antwort der Hook wartet: je Option eine Kapsel, ein Klick beantwortet sie.
    private func choices(_ q: PermissionAsk.Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(q.text).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                .modifier(SlideIn(step: 1, active: staged))
            FlowRow {
                ForEach(Array(q.options.enumerated()), id: \.offset) { i, o in
                    let hint = i < q.hints.count ? q.hints[i] : ""
                    Button(o) { model.pickOption(ask, o) }
                        .buttonStyle(OptionStyle(label: o))
                        .help(hint.isEmpty ? o : "\(o): \(hint)")
                        .accessibilityHint(hint)
                }
            }
            .modifier(SlideIn(step: 2, active: staged))
            HStack(spacing: 16) {
                quiet(L("Später", "Later")) { model.askLater(ask) }
                quiet(L("In \(ask.agent.name) beantworten", "Answer in \(ask.agent.name)")) { model.askInApp(ask) }
            }
            .modifier(SlideIn(step: 3, active: staged))
        }
    }

    /// Leiser Knopf ohne Fläche. Greifbar ist er so hoch wie eine Kapsel, im Aufbau zählt nur die Schrift.
    private func quiet(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                .padding(.vertical, 6).contentShape(Rectangle()).padding(.vertical, -6)
        }
        .buttonStyle(.press).modifier(HoverGlow())
    }

    /// Die Fassung ohne Antwort-Knöpfe: mehrere Fragen, Mehrfachauswahl, andere KIs, oder Claude stellt die Frage inzwischen selbst.
    /// Fragen im Wortlaut, darunter die Antwortmöglichkeiten als schlichte Liste; beantwortet wird in der App.
    private var questions: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(ask.questions.prefix(3).enumerated()), id: \.element.id) { i, q in
                VStack(alignment: .leading, spacing: 8) {
                    Text(q.text).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                        .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    if !q.options.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(q.options.prefix(4).enumerated()), id: \.offset) { _, o in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("–").font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                                    Text(o).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.soft).lineLimit(1)
                                }
                            }
                            if q.options.count > 4 {
                                Text(L("und \(q.options.count - 4) weitere", "and \(q.options.count - 4) more")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L("Frage \(i + 1): \(q.text). Antworten: \(q.options.joined(separator: ", "))", "Question \(i + 1): \(q.text). Answers: \(q.options.joined(separator: ", "))"))
            }
            if ask.questions.count > 3 {
                Text(L("und \(ask.questions.count - 3) weitere", "and \(ask.questions.count - 3) more")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(field(Color.white.opacity(0.13)))
    }

    /// Vertiefung für Befehl und Fragen: dunkler als die Fläche, damit das goldene Licht dahinter die Schrift nicht stört.
    private func field(_ edge: Color) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.34)).strokeBorder(edge, lineWidth: 1)
    }

    /// Der Befehl steht immer vollständig da – kurze direkt, lange in einem scrollbaren Feld.
    @ViewBuilder private var command: some View {
        let long = ask.detail.count > 260 || ask.detail.filter { $0 == "\n" }.count > 3
        let text = Text(ask.detail).font(Theme.mono(TypeScale.small)).foregroundStyle(Theme.soft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        Group {
            if long {
                ScrollView { text.padding(.horizontal, 12).padding(.vertical, 8) }.frame(height: 104)
            } else {
                text.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .background(field(risky ? Theme.warn.opacity(0.55) : .white.opacity(0.13)))
        .accessibilityLabel(L("Befehl: \(ask.detail)", "Command: \(ask.detail)"))
    }

    /// Knopftext mit leise danebengestelltem Tastenkürzel.
    private func keyed(_ title: String, _ keys: String, dim: Double = 0.6) -> some View {
        HStack(spacing: 8) {
            Text(title)
            if !keys.isEmpty { Text(keys).font(Theme.font(TypeScale.small)).opacity(dim) }
        }
    }

    private var sentence: String {
        let who = ask.agent.name
        if ask.isQuestion { return ask.questions.count == 1 ? ask.agent.asks : L("\(who) hat \(ask.questions.count) Fragen", "\(who) has \(ask.questions.count) questions") }
        switch ask.tool {
        case "Bash": return L("\(who) möchte einen Befehl ausführen", "\(who) wants to run a command")
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return L("\(who) möchte \(ask.detail.contains("\n") ? "Dateien" : "eine Datei") ändern", "\(who) wants to change \(ask.detail.contains("\n") ? "files" : "a file")")
        case "WebFetch", "WebSearch": return L("\(who) möchte ins Web", "\(who) wants to access the web")
        default:
            return ask.tool.hasPrefix("mcp__")
                ? L("\(who) möchte \(ClaudeSource.readable(ask.tool)) nutzen (externes Werkzeug)", "\(who) wants to use \(ClaudeSource.readable(ask.tool)) (external tool)")
                : L("\(who) möchte \(ask.tool) nutzen", "\(who) wants to use \(ask.tool)")
        }
    }
}

struct DropHint: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
            Text(L("Hier loslassen, um zu parken", "Drop here to park")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity).frame(height: 54)
        .background(RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)
            .strokeBorder(Theme.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
        .padding(.horizontal, Raster.side).padding(.top, Raster.edge).padding(.bottom, Raster.edge)
    }
}

/// Beim Hineinziehen: links parken, rechts direkt an eine laufende Session geben.
struct DropTargets: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let list = model.dropSessions
        if list.isEmpty {
            DropHint()
        } else {
            HStack(alignment: .top, spacing: 8) {
                park.frame(width: 170)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("AN SESSION GEBEN", "GIVE TO SESSION")).font(Theme.font(TypeScale.caption, .semibold)).tracking(0.7).foregroundStyle(Theme.faint)
                        .padding(.leading, 4).padding(.bottom, 1)
                    ForEach(list) { s in row(s) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Raster.side).padding(.top, Raster.edge).padding(.bottom, Raster.edge)
            .coordinateSpace(name: "drop")
        }
    }

    private var park: some View {
        let on = model.dropTarget == nil
        return VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 18, weight: .medium))
                .foregroundStyle(on ? Theme.accent : Theme.muted)
            Text(L("Parken", "Park")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(on ? Theme.text : Theme.soft)
            Text(L("in der Ablage", "on the shelf")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 120)
        .background(RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)
            .strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.line, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
    }

    private func row(_ s: ClaudeSession) -> some View {
        let on = model.dropTarget == s.id
        let state = s.status == .working ? L("arbeitet", "working") : s.status == .waiting ? L("wartet auf dich", "waiting for you") : L("fertig · ", "done · ") + Fmt.ago(s.doneAt ?? s.updated, now: model.now)
        return HStack(spacing: 8) {
            Mascot(size: 26, state: s.status == .waiting ? .waiting : s.status == .working ? .working : .idle)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.project).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(on ? Theme.onIce : Theme.text).lineLimit(1)
                Text(state).font(Theme.font(TypeScale.small)).foregroundStyle(on ? Theme.onIce.opacity(0.7) : Theme.faint).lineLimit(1)
            }
            Spacer(minLength: 6)
            if on {
                Image(systemName: "arrow.turn.down.left").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onIce)
            }
        }
        .padding(.horizontal, 12).frame(height: 38)
        .background(RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous).fill(on ? Theme.ice : Theme.raised))
        .background(GeometryReader { g in
            Color.clear.onAppear { model.dropFrames[s.id] = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { _, f in model.dropFrames[s.id] = f }
        })
        .animation(.easeOut(duration: 0.12), value: on)
    }
}

// MARK: - Reiter „Überblick“

struct HomeView: View {
    @ObservedObject var model: IslandModel

    /// Drei Kacheln mit dem Wetter in der Mitte, und oben ist eine Aussparung: Dann steht das Wetter genau darunter.
    private var weatherUnderNotch: Bool {
        model.hasNotch && model.notchWidth > 0 && model.track != nil && model.shows("home.music") && model.shows("home.date")
            && !(model.focusRunning || model.focusPaused != nil)
    }

    /// Sind alle Kacheln der Leiste abgeschaltet oder leer?
    private var stripEmpty: Bool {
        !(model.track != nil && model.shows("home.music")) && !model.shows("home.weather") && !model.shows("home.date")
            && !(model.focusRunning || model.focusPaused != nil)
    }

    var body: some View {
        VStack(spacing: Raster.gap) {
            // Die Kachelleiste: das Wichtigste des Tages in einer flachen Reihe.
            HStack(spacing: Raster.gap) {
                if model.track != nil, model.shows("home.music") { StripMusic(model: model).frame(maxWidth: .infinity).modifier(Rise(index: 0)) }
                if model.shows("home.weather") {
                    // Steht das Wetter in der Mitte, ist es genau so breit wie die Aussparung darüber.
                    StripWeather(model: model).frame(maxWidth: weatherUnderNotch ? model.notchWidth : .infinity).modifier(Rise(index: 1))
                }
                if model.shows("home.date") { StripDate(model: model).frame(maxWidth: .infinity).anchorPreference(key: HintAnchors.self, value: .bounds) { [.date: $0] }.modifier(Rise(index: 2)) }
                // Der Timer steht im Überblick nur, solange er gebraucht wird – gestartet wird er im Reiter „Fokus, Zwischenablage, Termine".
                if model.focusRunning || model.focusPaused != nil {
                    StripTimer(model: model).frame(width: 96).modifier(Rise(index: 3))
                }
            }
            .frame(height: stripEmpty ? 0 : 92)
            // Fehlt eine Freigabe: Platz für die Sprechblase. Gezeichnet wird sie darüber (`setupHint`), weil ihr Pfeil die Kachel kennen muss.
            if let gap = model.hint {
                SetupHint(model: model, gap: gap).hidden().anchorPreference(key: HintAnchors.self, value: .bounds) { [.slot: $0] }
                    .transition(.identity)
            }
            if model.showForecast, model.shows("home.weather"), !model.forecast.isEmpty {
                ForecastRow(model: model).transition(Motion.reveal)
            }
            if model.showWeek, model.shows("home.date") {
                WeekRow(model: model).transition(Motion.reveal)
            }
            if !model.sessions.isEmpty || !model.cloud.isEmpty || !model.asks.isEmpty || !model.limits.isEmpty || !model.usageHint.isEmpty {
                // Als ein Stück: Springt die Sekunde um, während die Karte wandert, stünde die neue Laufzeit sonst schon blass am Ziel.
                ClaudeTile(model: model).geometryGroup().modifier(Rise(index: 4))
            }
            // Leere Mitteilungen bekommen keine Kachel.
            if model.shows("home.notices"), !model.notices.isEmpty || !model.cleared.isEmpty || model.notificationsDenied {
                NotificationsTile(model: model).modifier(Rise(index: 5))
            }
        }
        .setupHint(model)
    }
}

/// Gemeinsame Hülle der flachen Leisten-Kacheln.
private struct StripTile<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, Raster.cardPad).padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }
}

struct StripMusic: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        StripTile {
            if let t = model.track {
                HStack(spacing: 12) {
                    Cover(image: t.artwork, size: 52, radius: 9)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                        Text(t.artist).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                        HStack(spacing: 4) {
                            control(t.isPlaying ? "pause.fill" : "play.fill", "playpause", t.isPlaying ? "Pause" : L("Wiedergabe", "Play"))
                            control("forward.fill", "next track", L("Nächster Titel", "Next track"))
                        }
                        .padding(.leading, -7).padding(.top, 1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
    private func control(_ icon: String, _ command: String, _ name: String) -> some View {
        Button { model.musicCommand(command) } label: {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.text).frame(width: 28, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.press).modifier(HoverGlow()).help(name).accessibilityLabel(name)
    }
}

/// Wetterzeichen ohne eigene Farbe: Wolke gedämpft weiß, Sonne, Mond und Niederschlag cremefarben. Die erste Ebene ist bei allen
/// Wolken-Zeichen die Wolke, bei Sonne und Mond das Gestirn (alle zehn Zeichen aus `Weather` nachgesehen).
struct WeatherIcon: View {
    var symbol: String
    var size: CGFloat
    var body: some View {
        Image(systemName: symbol).symbolRenderingMode(.palette)
            .foregroundStyle(symbol.hasPrefix("cloud") ? Color.white.opacity(0.72) : Theme.cream, Theme.cream)
            .font(.system(size: size))
    }
}

struct StripWeather: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        StripTile {
            if let w = model.weather {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        Text("\(w.temperature)°").font(Theme.font(TypeScale.figure, .light)).foregroundStyle(Theme.text)
                        Spacer()
                        WeatherIcon(symbol: w.symbol, size: 22)
                    }
                    Text(w.city).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(L("H \(w.high)°  T \(w.low)°", "H \(w.high)°  L \(w.low)°")).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(w.city): \(w.temperature) Grad, Höchstwert \(w.high), Tiefstwert \(w.low)", "\(w.city): \(w.temperature) degrees, high \(w.high), low \(w.low)"))
                .accessibilityAddTraits(.isButton)
                .contentShape(Rectangle())
                .onTapGesture { model.toggleForecast() }
                .help(model.showForecast ? L("Vorschau schließen", "Close forecast") : L("Die nächsten Stunden zeigen", "Show the next few hours"))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.weatherCity.isEmpty ? L("Wetter", "Weather") : L("Wetter wird geladen …", "Loading weather …")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    if model.weatherCity.isEmpty {
                        Button(L("Ort festlegen", "Set a place")) { model.askWeatherCity?() }.buttonStyle(CapsuleStyle(compact: true))
                    }
                }
            }
        }
    }
}

/// Die nächsten Stunden: Uhrzeit, Wetter, Temperatur, Regenwahrscheinlichkeit.
struct ForecastRow: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.forecast.prefix(8).enumerated()), id: \.element.id) { i, h in
                VStack(spacing: 4) {
                    Text(i == 0 ? L("jetzt", "now") : String(Fmt.time.string(from: h.time).prefix(2)) + L(" Uhr", ":00"))
                        .font(Theme.font(TypeScale.small)).foregroundStyle(i == 0 ? Theme.text : Theme.muted)
                    WeatherIcon(symbol: h.symbol, size: 15).frame(height: 18)
                    Text("\(h.temperature)°").font(Theme.font(TypeScale.body, .medium)).monospacedDigit().foregroundStyle(Theme.text)
                    Text(h.rain >= 20 ? L("\(h.rain) %", "\(h.rain)%") : " ").font(Theme.font(TypeScale.caption)).monospacedDigit().foregroundStyle(Theme.accent)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(Fmt.time.string(from: h.time)): \(h.temperature) Grad, Regen \(h.rain) Prozent", "\(Fmt.time.string(from: h.time)): \(h.temperature) degrees, rain \(h.rain) percent"))
            }
            Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Weather.app")) } label: {
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(HoverGlow()).help(L("Wetter-App öffnen", "Open Weather app")).accessibilityLabel(L("Wetter-App öffnen", "Open Weather app"))
        }
        .padding(.horizontal, Raster.cardPad).padding(.vertical, 12)
        .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }
}

/// Die Woche: heute und die sechs Tage danach, je Tag eine Spalte mit allen Terminen.
struct WeekRow: View {
    @ObservedObject var model: IslandModel
    private static let head: DateFormatter = {
        let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = L("EE d.", "EE d"); return f
    }()

    private var days: [Date] {
        let cal = Calendar.current, start = cal.startOfDay(for: model.now)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func events(on day: Date) -> [CalEvent] {
        let cal = Calendar.current
        guard let next = cal.date(byAdding: .day, value: 1, to: day) else { return [] }
        // Ganztägiges zuerst; mehrtägige Termine erscheinen an jedem ihrer Tage.
        return model.week.filter { $0.start < next && $0.end > day && (model.weekRole == .none || $0.role == model.weekRole) }.sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                Text(L("Die nächsten sieben Tage", "The next seven days")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                Spacer()
                // Nur anbieten, wenn überhaupt ein Kalender als Arbeit oder privat markiert ist.
                if model.week.contains(where: { $0.role != .none }) {
                    HStack(spacing: 4) {
                        ForEach([CalRole.none, .work, .personal], id: \.self) { r in
                            Button { model.setWeekRole(r) } label: {
                                Text(r == .none ? L("Alle", "All") : r.title).font(Theme.font(TypeScale.caption, .medium))
                                    .foregroundStyle(model.weekRole == r ? Theme.text : Theme.muted)
                                    .padding(.horizontal, 8).frame(height: 22)
                                    .background(Capsule().fill(model.weekRole == r ? Theme.text.opacity(0.14) : .clear))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) } label: {
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(HoverGlow()).help(L("Kalender öffnen", "Open Calendar")).accessibilityLabel(L("Kalender öffnen", "Open Calendar"))
                Button { model.closeWeek() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(HoverGlow()).help(L("Woche schließen", "Close week")).accessibilityLabel(L("Woche schließen", "Close week"))
            }
            if model.calendarDenied {
                Text(L("Kein Kalenderzugriff.", "No calendar access.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(days.enumerated()), id: \.element) { i, day in column(day, today: i == 0) }
                }
            }
        }
        .padding(Raster.cardPad)
        .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }

    private func column(_ day: Date, today: Bool) -> some View {
        // Heute zählt, was noch kommt: Vorbei ist nur ein Vermerk am Ende, sonst schieben die Termine vom Vormittag
        // die anstehenden unter „weitere“.
        let all = events(on: day)
        let list = today ? all.filter { $0.allDay || $0.end > model.now } : all
        let gone = all.count - list.count
        return VStack(alignment: .leading, spacing: 8) {
            Text(Self.head.string(from: day).replacingOccurrences(of: ".", with: "", options: [], range: nil).uppercased() + L(".", ""))
                .font(Theme.font(TypeScale.caption, .semibold)).foregroundStyle(today ? Theme.accent : Theme.muted)
            Rectangle().fill(today ? Theme.accent.opacity(0.6) : Theme.line).frame(height: 1)
            if list.isEmpty {
                Text(gone > 0 ? L("nichts mehr", "nothing more") : L("frei", "free")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
            }
            ForEach(list.prefix(6)) { e in
                let past = e.end < model.now
                // Läuft gerade: hervorgehoben mit Endzeit. Vorbei: ausgegraut. Ganztägiges bleibt neutral.
                let running = !e.allDay && !e.spansDays && e.start <= model.now && e.end > model.now
                VStack(alignment: .leading, spacing: 0) {
                    // Das Rollen-Symbol steht in der Zeitzeile, damit es bei langen Titeln nicht allein umbricht.
                    HStack(spacing: 4) {
                        Text(e.allDay ? L("ganztägig", "all day") : e.spansDays ? DockEvent.until(e) : running ? L("jetzt · bis \(Fmt.time.string(from: e.end))", "now · until \(Fmt.time.string(from: e.end))") : Fmt.time.string(from: e.start))
                            .font(Theme.font(TypeScale.caption, running ? .semibold : .regular)).monospacedDigit()
                        if !running, let sym = e.role.symbol { Image(systemName: sym).font(.system(size: 8.5, weight: .semibold)) }
                    }
                    .foregroundStyle(past ? Theme.faint : Theme.accent).lineLimit(1)
                    // Ein einzelnes langes Wort wird leicht verkleinert statt mitten im Wort umzubrechen.
                    Text(e.label(discreet: model.discreet)).font(Theme.font(TypeScale.small, running ? .semibold : .medium))
                        .minimumScaleFactor(0.8).allowsTightening(true)
                        .foregroundStyle(past ? Theme.faint : Theme.text)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, running ? 6 : 0).padding(.vertical, running ? 4 : 0)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(running ? 0.18 : 0)))
                .overlay(alignment: .leading) {
                    if running { RoundedRectangle(cornerRadius: 1).fill(Theme.accent).frame(width: 2).padding(.vertical, 4) }
                }
                .opacity(past ? 0.45 : 1)
                .accessibilityElement(children: .combine)
                .help("\(e.label(discreet: model.discreet))\(e.role == .none ? "" : " (" + e.role.title + ")") · \(e.allDay ? L("ganztägig", "all day") : Fmt.time.string(from: e.start) + " – " + Fmt.time.string(from: e.end))")
            }
            let more = [list.count > 6 ? L("+ \(list.count - 6) weitere", "+ \(list.count - 6) more") : nil, gone > 0 ? L("\(gone) vorbei", "\(gone) past") : nil].compactMap { $0 }
            if !more.isEmpty {
                Text(more.joined(separator: " · ")).font(Theme.font(TypeScale.caption)).foregroundStyle(Theme.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct StripDate: View {
    @ObservedObject var model: IslandModel
    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.locale = Lang.locale; f.dateFormat = "EE"; return f
    }()
    var body: some View {
        StripTile {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: -2) {
                    Text(Self.weekday.string(from: model.now).uppercased().replacingOccurrences(of: ".", with: ""))
                        .font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.muted)
                    Text("\(Calendar.current.component(.day, from: model.now))")
                        .font(Theme.font(TypeScale.figure, .light)).monospacedDigit().foregroundStyle(Theme.text)
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let e = model.nextEvent {
                        e.marked(discreet: model.discreet).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                        Text(when(e)).font(Theme.font(TypeScale.small)).monospacedDigit()
                            .foregroundStyle(e.start.timeIntervalSince(model.now) < 3600 ? Theme.soft : Theme.muted).lineLimit(1)
                        if let url = e.joinURL, e.start.timeIntervalSince(model.now) < 15 * 60 {
                            // Erst in den letzten fünf Minuten wird er zum hellsten Knopf.
                            Button(L("Beitreten", "Join")) { NSWorkspace.shared.open(url) }
                                // 3 pt Abstand: So passt die Kachel mit Knopf genau in die 92 pt der Reihe (mit 4 ragte sie 1 pt heraus).
                                .buttonStyle(CapsuleStyle(primary: e.start.timeIntervalSince(model.now) < 5 * 60, compact: true)).padding(.top, 3)
                        }
                    } else if let gap = model.calendarGap, !model.gapsDone.contains(gap) {
                        Group {
                            HStack(spacing: 8) {
                                FitLine(L("Kalender fehlt", "No calendar")).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text)
                                Dot()
                            }
                            FitLine(gap.short).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                        }
                        .transition(Motion.swap)
                    } else {
                        Text(model.calendarDenied && model.calendarGap == nil ? L("Kein Kalenderzugriff", "No calendar access") : L("Nichts geplant", "Nothing planned")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                            .transition(Motion.swap)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.toggleWeek() }
            .help(model.calendarGap != nil ? L("Zeigen, was dem Kalender fehlt", "Show what the calendar needs") : model.showWeek ? L("Woche schließen", "Close week") : L("Alle Termine der Woche zeigen", "Show all events this week"))
        }
    }
    private func when(_ e: CalEvent) -> String {
        let range = "\(Fmt.time.string(from: e.start)) – \(Fmt.time.string(from: e.end))"
        if !Calendar.current.isDate(e.start, inSameDayAs: model.now) { return L("morgen, \(range)", "tomorrow, \(range)") }
        // Kurz vor Beginn zählt der Abstand; das Ende steht im Reiter „Fokus, Zwischenablage, Termine".
        return e.start.timeIntervalSince(model.now) < 3600 ? "\(Fmt.until(e.start, now: model.now)) · \(Fmt.time.string(from: e.start))" : range
    }
}

struct StripTimer: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        StripTile {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(Fmt.clock(model.focusRemaining(at: ctx.date)))
                        .font(Theme.font(TypeScale.display, .light)).monospacedDigit().foregroundStyle(Theme.text)
                }
                Button { model.focusToggle() } label: { Image(systemName: model.focusRunning ? "pause.fill" : "play.fill") }
                    .buttonStyle(RoundStyle(size: 28))
                    .help(model.focusRunning ? L("Fokus pausieren", "Pause focus") : L("Fokus starten", "Start focus"))
                    .accessibilityLabel(model.focusRunning ? L("Fokus pausieren", "Pause focus") : L("Fokus starten", "Start focus"))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct Hint: View {
    var text: String
    var button: String
    var url: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Button(button) { NSWorkspace.shared.open(URL(string: url)!) }.buttonStyle(CapsuleStyle(compact: true))
        }
    }
}

struct ClaudeTile: View {
    @ObservedObject var model: IslandModel

    /// Die Session, die gerade am meisten Aufmerksamkeit verdient.
    private var lead: ClaudeSession? {
        model.sessions.first { $0.status == .waiting } ?? model.sessions.first { $0.status == .working } ?? model.sessions.first
    }

    var body: some View {
        Tile(icon: "sparkle", title: title, info: info) {
            VStack(alignment: .leading, spacing: 12) {
                if let ask = model.asks.first {
                    AskScene(model: model, ask: ask)
                } else if !model.cloud.isEmpty {
                    board
                } else if model.sessions.count > 1 {
                    // Mehrere Sessions: jede bekommt dieselbe Bahn – Status, woran sie arbeitet, Strecke und Laufzeit.
                    ForEach(Array(lanes.prefix(Self.maxLanes).enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                        Button { model.openSession?(s) } label: { lane(s) }.buttonStyle(.plain)
                            .overlay(alignment: .trailing) { laneMessage(s) }
                    }
                    if lanes.count > Self.maxLanes {
                        Text(lanes.count == Self.maxLanes + 1 ? L("und 1 weitere Session", "and 1 more session") : L("und \(lanes.count - Self.maxLanes) weitere Sessions", "and \(lanes.count - Self.maxLanes) more sessions"))
                            .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                    }
                } else if let s = lead {
                    Button { model.openSession?(s) } label: {
                        if s.status == .done, !s.summary.isEmpty, !model.silent {
                            DoneScene(model: model, session: s).contentShape(Rectangle())
                        } else {
                            scene(s)
                        }
                    }
                    .buttonStyle(.plain)
                    // Neben dem Knopf, nicht in ihm: Ein Klick ins Feld soll nicht die Session öffnen.
                    .overlay(alignment: .leading) { if fieldOpen(s) { sceneField(s) } }
                    .overlay(alignment: .trailing) { sceneButton(s) }
                }
                let shown = model.asks.first?.sessionID ?? lead?.id
                // Solange eine Freigabe zu sehen ist, bleibt die Kachel kompakt.
                let rest = model.asks.isEmpty && (model.sessions.count > 1 || !model.cloud.isEmpty) ? [] : Array(model.sessions.filter { $0.id != shown }.prefix(model.asks.isEmpty ? 4 : 1))
                if !rest.isEmpty {
                    Rectangle().fill(Theme.line).frame(height: 1)
                    ForEach(rest) { s in
                        Button { model.openSession?(s) } label: { row(s) }.buttonStyle(.plain)
                    }
                    let hidden = model.sessions.count - 1 - rest.count
                    if hidden > 0 {
                        Text(hidden == 1 ? L("und 1 weitere Session", "and 1 more session") : L("und \(hidden) weitere Sessions", "and \(hidden) more sessions"))
                            .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                    }
                }
                ForEach(strayNotes) { n in
                    if !model.sessions.isEmpty || !model.cloud.isEmpty { Rectangle().fill(Theme.line).frame(height: 1) }
                    HStack(spacing: 12) {
                        MessageLine(note: n, hideText: model.discreet)
                        Spacer(minLength: 0)
                        LostActions(model: model, sid: n.sessionID)
                    }
                    if model.sessions.isEmpty, model.cloud.isEmpty { Rectangle().fill(Theme.line).frame(height: 1) }      // sonst klebte sie an den Leisten darunter
                }
                // Lädt die Nutzung noch, stehen die Leisten schon als Platzhalter da (die Karte wächst später nicht um diese Zeile).
                if !model.limits.isEmpty || model.usageHint.isEmpty {
                    if !model.sessions.isEmpty || !model.cloud.isEmpty { Rectangle().fill(Theme.line).frame(height: 1) }
                    HStack(spacing: 16) {
                        ForEach(model.limits.isEmpty ? UsageLimit.pending : model.limits) { l in
                            Meter(limit: l, now: model.now, pending: model.limits.isEmpty)
                        }
                    }
                }
                if let d = model.today, d.tokens > 0, !model.silent {
                    Text(Self.day(d)).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint).lineLimit(1)
                }
                if model.limits.isEmpty, !model.usageHint.isEmpty {
                    Text(model.usageHint).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                } else if let u = model.limitsUpdated, !model.limits.isEmpty, model.now.timeIntervalSince(u) > 20 * 60 {
                    Text(L("Nutzung: Stand \(Fmt.ago(u, now: model.now))", "Usage: updated \(Fmt.ago(u, now: model.now))")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                }
            }
        }
    }

    /// „Claude“, mit anderen KIs zusammen „Claude · Codex“. Claude steht auch ohne Session da, solange seine Nutzung zu sehen ist.
    private var title: String {
        let used = Set(model.sessions.map(\.agent) + model.asks.map(\.agent))
        return Agent.allCases.filter { used.contains($0) || $0 == .claude && (used.isEmpty || !model.limits.isEmpty) }
            .map(\.name).joined(separator: " · ")
    }

    /// Reihenfolge der Bahnen: erst wer dich braucht, dann wer arbeitet, zuletzt Fertiges.
    private var lanes: [ClaudeSession] { Self.lanes(model.sessions) }
    static let maxLanes = 5
    /// Steht diese Session gerade als Bahn in der Karte?
    static func shows(_ id: String, _ model: IslandModel) -> Bool {
        model.cloud.isEmpty ? lanes(model.sessions).prefix(maxLanes).contains { $0.id == id }
            : LaneBoard(lanes(model.sessions), model.cloud, open: model.cloudOpen).ids.contains(id)
    }

    /// Mit Arbeiten aus der Cloud: Wartendes, Arbeitendes, Fertiges, je Projekt eine Zeile zum Aufklappen.
    @ViewBuilder private var board: some View {
        let b = LaneBoard(lanes, model.cloud, open: model.cloudOpen)
        ForEach(Array(b.rows.enumerated()), id: \.element.id) { i, r in
            if i > 0, !r.isHead, !b.rows[i - 1].isHead { Rectangle().fill(Theme.line).frame(height: 1) }
            switch r {
            case .head(let s):
                Text(s == .waiting ? L("BRAUCHT DICH", "NEEDS YOU") : s == .working ? L("ARBEITET", "WORKING") : L("FERTIG", "DONE"))
                    .font(Theme.font(TypeScale.caption, .semibold)).tracking(0.7).foregroundStyle(s == .waiting ? Theme.gold : Theme.faint)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, Raster.gap - 12)      // näher an der eigenen Gruppe als an der darüber
            case .one(let s, let inset):
                if s.cloud != nil {
                    Button { CloudSource.open(s) } label: { lane(s) }.buttonStyle(.plain).padding(.leading, inset ? 25 + 12 : 0)
                } else {
                    Button { model.openSession?(s) } label: { lane(s) }.buttonStyle(.plain).overlay(alignment: .trailing) { laneMessage(s) }
                }
            case .group(let g, let mates):
                Button { model.toggleCloudGroup(g) } label: { groupLane(mates, open: model.cloudOpen.contains(g)) }.buttonStyle(.plain)
            }
        }
        if b.hidden > 0 {
            Text(b.hidden == 1 ? L("und 1 weitere Session", "and 1 more session") : L("und \(b.hidden) weitere Sessions", "and \(b.hidden) more sessions"))
                .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
        }
    }

    private var cloudMark: some View {
        Image(systemName: "cloud").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.soft).accessibilityLabel(L("in der Cloud", "in the cloud"))
    }

    /// Mehrere Arbeiten eines Projekts in einer Zeile: wie viele, welche, seit wann die älteste läuft.
    private func groupLane(_ mates: [ClaudeSession], open: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Mascot(size: 25, state: .working, plan: nil)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(mates[0].project).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    cloudMark
                    Text(L("\(mates.count) Arbeiten", "\(mates.count) tasks")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                let titles = mates.compactMap { $0.cloud?.title }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !titles.isEmpty {
                    Text(titles).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1).truncationMode(.tail)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(open ? 180 : 0))
            if let since = mates.compactMap(\.startedAt).min() { clock(since) }
            if laneSlot { Color.clear.frame(width: MessageField.button, height: 1) }
        }
        .contentShape(Rectangle())
        .accessibilityValue(open ? L("aufgeklappt", "expanded") : L("zugeklappt", "collapsed"))
    }

    private func clock(_ since: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(Fmt.elapsed(ctx.date.timeIntervalSince(since))).font(Theme.font(TypeScale.small)).monospacedDigit()
                .foregroundStyle(Theme.soft).fixedSize().frame(minWidth: 44, alignment: .trailing)
        }
    }
    static func lanes(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        func rank(_ s: ClaudeSession) -> Int { s.status == .waiting ? 0 : s.status == .working ? 1 : 2 }
        return sessions.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// Eine Bahn: links das Leuchtfeuer als Status, in der Mitte Projekt und Tätigkeit, rechts Strecke, Schritt und Laufzeit.
    private func lane(_ s: ClaudeSession) -> some View {
        let waiting = s.status == .waiting
        let second = waiting ? (s.message.isEmpty ? L("Wartet auf deine Eingabe.", "Waiting for your input.") : s.message)
            : s.status == .working ? s.detail : (s.summary.isEmpty ? "" : s.summary)
        return HStack(alignment: .center, spacing: 12) {
            Mascot(size: 25, state: s.status == .working ? .working : waiting ? .waiting : .idle, plan: Mascot.plan(s)).environment(\.agent, s.agent)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(s.project).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    if s.cloud != nil { cloudMark }
                    // Die Quittung nimmt den Platz des Satzes: gleiche Schrift, keine Zeile mehr, die Bahn bleibt gleich hoch.
                    if let n = lineNote(s) { MessageLine(note: n, hideText: model.discreet).transition(Motion.swap) }
                    else { Text(sentence(s)).font(Theme.font(TypeScale.small)).foregroundStyle(waiting ? Theme.gold : Theme.muted).lineLimit(1).transition(Motion.swap) }
                }
                if !second.isEmpty {
                    Text(second).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1).truncationMode(.tail)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            if s.status == .working {
                if s.planTotal > 1 {
                    PlanTrack(done: s.planDone, total: s.planTotal).frame(width: 78)
                    Text("\(min(s.planDone + 1, s.planTotal))/\(s.planTotal)").font(Theme.font(TypeScale.small)).monospacedDigit()
                        .foregroundStyle(Theme.muted).frame(width: 30, alignment: .trailing)
                }
                if let since = s.startedAt { clock(since) }
            } else {
                // Die Zeit behält ihre Breite: Ohne `fixedSize` nahm eine lange Zusammenfassung ihr den Platz, und „jetzt“ stand Buchstabe für Buchstabe untereinander.
                Text(Fmt.ago(s.updated, now: model.now)).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint).fixedSize()
            }
            // Platz für den Knopf in jeder Bahn, sobald ihn eine hat: Die Laufzeiten bleiben untereinander.
            if laneSlot { Color.clear.frame(width: MessageField.button, height: 1) }
        }
        // Das offene Feld steht über allem rechts vom Ring.
        .mask(alignment: .leading) { if fieldOpen(s) { Rectangle().frame(width: 25 + 6) } else { Rectangle() } }
        .contentShape(Rectangle())
        .opacity(s.status == .done ? 0.78 : 1)
    }

    private var laneSlot: Bool { lanes.prefix(Self.maxLanes).contains { model.canMessage($0) || lineNote($0) != nil } }

    /// Der runde Knopf am Ende der Bahn und das Feld, das über ihr aufgeht. Beides liegt über der Bahn und ändert ihre Höhe nicht.
    @ViewBuilder private func laneMessage(_ s: ClaudeSession) -> some View {
        if fieldOpen(s) {
            MessageField(model: model, session: s).padding(.leading, 25 + 12).transition(Motion.swap)
        } else if model.canMessage(s) {
            Button { model.openMessage(s.id) } label: {
                Image(systemName: "text.bubble").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.soft)
                    .frame(width: MessageField.button, height: MessageField.button)
                    .background(GlassFill(shape: Circle())).contentShape(Circle())
            }
            .buttonStyle(.press).help(L("Nachricht an \(s.project)", "Message \(s.project)")).accessibilityLabel(L("Nachricht an \(s.project)", "Message \(s.project)"))
            .transition(Motion.swap)
        }
    }

    private func fieldOpen(_ s: ClaudeSession) -> Bool { model.messageOpen == s.id && model.messageFieldShown }
    /// Steht im Platz der Statuszeile. „Nicht angekommen“ nur in der großen Szene, sonst als eigene Zeile darunter (`strayNotes`).
    private func lineNote(_ s: ClaudeSession) -> SessionNote? {
        guard let n = model.sessionNotes[s.id], n.state != .lost || inScene(s) else { return nil }
        return n
    }
    private func inScene(_ s: ClaudeSession) -> Bool { model.sessions.count == 1 && model.asks.isEmpty && s.status == .working }
    /// Nicht Angekommenes ohne Platz in einer Statuszeile: Session fertig, beendet oder eine von mehreren.
    private var strayNotes: [SessionNote] {
        model.sessionNotes.values.filter { n in n.state == .lost && !model.sessions.contains { $0.id == n.sessionID && inScene($0) } }.sorted { $0.date < $1.date }
    }

    /// „Heute: 4,3 Mio. Tokens · 6 Sessions · 812 Werkzeug-Aufrufe · am meisten in Lotse"
    static func day(_ d: ClaudeDay) -> String {
        let n = Double(d.tokens)
        let millions = String(format: "%.1f", n / 1_000_000)
        let tokens = n >= 1_000_000 ? L(millions.replacingOccurrences(of: ".", with: ",", options: [], range: nil) + " Mio.", millions + "M")
            : n >= 1_000 ? L("\(Int(n / 1_000)) Tsd.", "\(Int(n / 1_000))K") : "\(d.tokens)"
        var parts = [L("Heute: \(tokens) Tokens", "Today: \(tokens) tokens"), d.sessions == 1 ? L("1 Session", "1 session") : L("\(d.sessions) Sessions", "\(d.sessions) sessions")]
        if d.tools > 0 { parts.append(L("\(d.tools) Werkzeug-Aufrufe", "\(d.tools) tool calls")) }
        if !d.top.isEmpty, d.sessions > 1 { parts.append(L("am meisten in \(d.top)", "most in \(d.top)")) }
        return parts.joined(separator: " · ")
    }

    private var info: String {
        // Den Zustand zeigen Leuchtfeuer und Satz – hier steht nur, wie viele Sessions es gibt.
        if !model.cloud.isEmpty {
            let all = model.sessions + model.cloud, waits = all.filter { $0.status == .waiting }.count, works = all.filter { $0.status == .working }.count
            return [waits == 0 ? "" : waits == 1 ? L("1 wartet", "1 waiting") : L("\(waits) warten", "\(waits) waiting"),
                    works == 0 ? "" : works == 1 ? L("1 arbeitet", "1 working") : L("\(works) arbeiten", "\(works) working")].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return model.sessions.count > 1 ? L("\(model.sessions.count) Sessions", "\(model.sessions.count) sessions") : ""
    }

    private func sentence(_ s: ClaudeSession) -> String {
        if let t = s.cloud?.title, !t.isEmpty { return t }
        switch s.status {
        case .working: return s.planStep.isEmpty ? L("\(s.agent.name) arbeitet", "\(s.agent.name) is working") : s.planStep
        case .waiting: return s.agent.needsYou
        case .done: return s.agent.finished
        }
    }

    /// Große Szene: links der Ring in seiner Linse, bündig am Innenrand der Karte; rechts drei Zeilen, mittig zum Ring:
    /// Projekt und Satz, was gerade läuft, Schritt und Rahmendaten. Die Planschritte zeigt der Ring selbst.
    private func scene(_ s: ClaudeSession) -> some View {
        let now = s.status == .waiting ? s.message : s.status == .working ? s.detail : ""
        let step = s.status == .working && s.planTotal > 0 ? L("Schritt \(min(s.planDone + 1, s.planTotal)) von \(s.planTotal)", "Step \(min(s.planDone + 1, s.planTotal)) of \(s.planTotal)") : ""
        let rest = Text((step.isEmpty ? "" : " · ") + meta(s)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
        var lines = [AnyView(HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(s.project).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text)
            Text(sentence(s)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
        })]
        if !now.isEmpty { lines.append(AnyView(Text(now).font(Theme.font(TypeScale.body)).foregroundStyle(Color.white.opacity(0.92)))) }
        let note = lineNote(s), open = fieldOpen(s)
        lines.append(AnyView(ZStack(alignment: .leadingFirstTextBaseline) {
            if open { EmptyView() }
            else if let note { MessageLine(note: note, hideText: model.discreet).transition(Motion.swap) }
            else { Text("\(Text(step).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.soft))\(rest)").monospacedDigit().transition(Motion.swap) }
        }))
        return HStack(alignment: .center, spacing: 22) {
            LensRing(state: s.status == .working ? .working : s.status == .waiting ? .waiting : .idle, plan: Mascot.plan(s)).environment(\.agent, s.agent)
            // Grundlinien im festen Abstand, auch bei verschieden großer Schrift.
            ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                ForEach(lines.indices, id: \.self) { i in
                    lines[i].lineLimit(1).truncationMode(.tail).offset(y: Self.lineStep * (CGFloat(i) - CGFloat(lines.count - 1) / 2) - (open ? Self.fieldLift(lines.count) : 0))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, sceneButtonWidth(s))
        }
        // So hoch wie die Szene mit Feld und Planleiste war: Die Karte ist mit und ohne den neuen Aufbau gleich hoch.
        .frame(minHeight: now.isEmpty ? nil : s.status == .working && s.planTotal > 1 ? 89 : 77)
        .contentShape(Rectangle())
    }
    /// Abstand der Grundlinien in der großen Szene.
    private static let lineStep: CGFloat = 21

    /// Mit offenem Feld stehen die Zeilen darüber etwas höher, damit das Ganze wieder mittig zum Ring sitzt.
    private static func fieldLift(_ lines: Int) -> CGFloat { lines > 2 ? 11 : 9 }

    /// Das Feld über die ganze Textbreite, an der Stelle der Statuszeile; mittig zum Ring gerechnet.
    private func sceneField(_ s: ClaudeSession) -> some View {
        MessageField(model: model, session: s)
            .padding(.leading, LensRing.lens + 22)
            .offset(y: s.detail.isEmpty ? 12 : 21)
            .transition(Motion.swap)
    }

    /// Rechts, mittig zum Ring, bündig am Innenrand der Karte.
    @ViewBuilder private func sceneButton(_ s: ClaudeSession) -> some View {
        if inScene(s), !fieldOpen(s) {
            if model.sessionNotes[s.id]?.state == .lost {
                LostActions(model: model, sid: s.id).transition(Motion.swap)
            } else if model.canMessage(s) {
                Button(MessageButton.title) { model.openMessage(s.id) }.buttonStyle(CapsuleStyle(compact: true)).fixedSize()
                    .help(L("Etwas nachschieben, ohne Claude zu unterbrechen", "Add something without interrupting Claude"))
                    .transition(Motion.swap)
            }
        }
    }
    private func sceneButtonWidth(_ s: ClaudeSession) -> CGFloat {
        guard inScene(s), !fieldOpen(s) else { return 0 }
        return model.sessionNotes[s.id]?.state == .lost ? LostActions.width + 12 : model.canMessage(s) ? MessageButton.width(MessageButton.title) + 12 : 0
    }

    private func meta(_ s: ClaudeSession) -> String {
        var parts: [String] = []
        if !s.model.isEmpty { parts.append(s.model) }
        if let c = s.contextPercent { parts.append(L("Kontext \(c) %", "Context \(c)%")) }
        parts.append(Fmt.ago(s.updated, now: model.now))
        return parts.joined(separator: " · ")
    }

    /// Weitere Sessions: eine Zeile mit kleinem Leuchtfeuer.
    private func row(_ s: ClaudeSession) -> some View {
        HStack(spacing: 8) {
            Mascot(size: 25, state: s.status == .working ? .working : s.status == .waiting ? .waiting : .idle, plan: Mascot.plan(s),
                   spoken: s.status == .working && !s.detail.isEmpty).environment(\.agent, s.agent)
            Text(s.project).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text).lineLimit(1)
            Text(s.status == .working && !s.detail.isEmpty ? s.detail : sentence(s))
                .font(Theme.font(TypeScale.small)).foregroundStyle(s.status == .waiting ? Theme.gold : Theme.muted).lineLimit(1)
            Spacer(minLength: 6)
            // Bei arbeitenden Sessions zählt, wie weit sie sind und wie lange sie schon laufen.
            if s.status == .working {
                if s.planTotal > 0 {
                    Text("\(min(s.planDone + 1, s.planTotal))/\(s.planTotal)").font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint)
                }
                if let since = s.startedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Fmt.elapsed(ctx.date.timeIntervalSince(since))).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                }
            } else {
                Text(Fmt.ago(s.updated, now: model.now)).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint).fixedSize()
            }
        }
        .contentShape(Rectangle())
    }
}

/// Farbe der Claude-Nutzung (Leisten in der Insel, Ringe am Dock): Aqua Splash, solange genug übrig ist,
/// erst wenn es wirklich knapp wird Gelb, dann Rot – unabhängig vom Farbschema.
enum UsageTone {
    /// Ab hier Gelb (Prozent verbraucht).
    static let yellowFrom = 80.0
    /// Ab hier Rot.
    static let redFrom = 95.0
    /// Aqua Splash (PANTONE 14-4812 TCX, Farbe des Jahres 2027), digital #85CED1.
    static let aqua = Color(red: 133 / 255, green: 206 / 255, blue: 209 / 255)
    static let yellow = Color(nsColor: .systemYellow)
    static let red = Color(nsColor: .systemRed)
    static func color(_ percent: Double) -> Color {
        percent >= redFrom ? red : percent >= yellowFrom ? yellow : aqua
    }
    /// Schrift in Rot ist heller als der Ring: Systemrot erreicht auf der dunklen Karte nur 3,9 : 1, dieses 5,9 : 1.
    static let redText = Color(red: 1.0, green: 0.54, blue: 0.50)
    /// Farbe für Zahl und Rest-Angabe in der Insel (nur wenn knapp). Am Dock bleibt die Schrift immer neutral.
    static func textColor(_ percent: Double) -> Color { percent >= redFrom ? redText : color(percent) }
    /// Knapp: dann färben sich in der Insel auch Zahl und Rest-Angabe, am Dock leuchtet der Ring.
    static func tight(_ percent: Double) -> Bool { percent >= yellowFrom }
}

/// Nutzungsstand eines Limits als schmale Leiste. Ab 80 % gelb, ab 95 % rot (`UsageTone`).
struct Meter: View {
    var limit: UsageLimit
    var now: Date
    /// Noch keine Werte: Beschriftung steht, Zahl „– %“, die Leiste ist leer.
    var pending = false

    private var high: Bool { UsageTone.tight(limit.percent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(limit.title).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 4)
                Text(pending ? L("– %", "–%") : L("\(Int(limit.percent.rounded())) %", "\(Int(limit.percent.rounded()))%")).font(Theme.font(TypeScale.small, .semibold)).monospacedDigit()
                    .foregroundStyle(high ? UsageTone.textColor(limit.percent) : Theme.soft)
                if let r = limit.resets, r > now {
                    Text(reset(r)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                }
            }
            MeterBar(share: pending ? nil : limit.percent / 100, color: UsageTone.color(limit.percent))
                .animation(Motion.content, value: limit.percent)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pending ? L("\(limit.title): wird geladen", "\(limit.title): loading")
            : L("\(limit.title): \(Int(limit.percent.rounded())) Prozent verbraucht\(high ? ", fast aufgebraucht" : "")",
                "\(limit.title): \(Int(limit.percent.rounded())) percent used\(high ? ", almost used up" : "")"))
    }

    private func reset(_ d: Date) -> String {
        let h = d.timeIntervalSince(now) / 3600
        if h < 1 { return L("neu in \(max(1, Int(h * 60))) Min.", "resets in \(max(1, Int(h * 60))) min") }
        if h < 24 { return L("neu in \(Int(h.rounded())) Std.", "resets in \(Int(h.rounded())) hr") }
        let days = Int((h / 24).rounded())
        return days == 1 ? L("neu morgen", "resets tomorrow") : L("neu in \(days) Tagen", "resets in \(days) days")
    }
}

/// Die Leiste eines Limits im Licht des Rings: Der gefüllte Teil wird zum Ende hin heller, dort sitzt der Lichtpunkt (`spark`) in einem
/// Schein. Punkt und Schein ragen über die Leiste hinaus, ohne Platz zu beanspruchen (gebaut wie `LipProgress`).
private struct MeterBar: View, Animatable {
    /// nil = noch kein Wert: leere Bahn ohne Licht.
    var share: Double?
    var color: Color
    private static let height: CGFloat = 3, reach: CGFloat = 7
    nonisolated var animatableData: Double { get { share ?? 0 } set { if share != nil { share = newValue } } }

    var body: some View {
        Capsule().fill(Color.white.opacity(0.13))
            .overlay {
                if let share {
                    Canvas { c, sz in
                        let h = Self.height, x0 = Self.reach, y = sz.height / 2
                        // Nie kürzer als hoch: Sonst wäre das Ende kein Halbkreis, und das Licht stünde neben der Leiste.
                        let end = max(h, (sz.width - 2 * x0) * min(1, max(0, share)))
                        let bar = CGRect(x: x0, y: y - h / 2, width: end, height: h)
                        let tip = Color(nsColor: NSColor(color).usingColorSpace(.sRGB)?.blended(withFraction: 0.5, of: NSColor(Theme.cream)) ?? NSColor(color))
                        c.fill(Capsule().path(in: bar), with: .linearGradient(
                            Gradient(stops: [.init(color: color.opacity(0.30), location: 0), .init(color: color.opacity(0.85), location: 0.75), .init(color: tip, location: 1)]),
                            startPoint: CGPoint(x: bar.minX, y: y), endPoint: CGPoint(x: bar.maxX, y: y)))
                        let m = CGPoint(x: bar.maxX - h / 2, y: y), r = Self.reach
                        c.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)), with: .radialGradient(
                            Gradient(stops: [.init(color: color.opacity(0.5), location: 0), .init(color: color.opacity(0.25), location: 0.4),
                                             .init(color: color.opacity(0.07), location: 0.72), .init(color: color.opacity(0), location: 1)]),
                            center: m, startRadius: 0, endRadius: r))
                        spark(c, m, core: 1.6, glow: 4.2)
                    }
                    .padding(.horizontal, -Self.reach).padding(.vertical, Self.height / 2 - Self.reach)
                    .allowsHitTesting(false)
                }
            }
            .frame(height: Self.height)
    }
}

struct CalendarTile: View {
    @ObservedObject var model: IslandModel
    var compact = false

    /// Der Tag, um den es geht: heute, solange noch etwas ansteht – sonst morgen.
    private var day: (label: String, date: Date, events: [CalEvent]) {
        let cal = Calendar.current
        let today = model.events.filter { cal.isDate($0.start, inSameDayAs: model.now) }
        if today.contains(where: { $0.end > model.now }) { return (L("Heute", "Today"), model.now, today) }
        let next = cal.date(byAdding: .day, value: 1, to: model.now) ?? model.now
        let tomorrow = model.events.filter { cal.isDate($0.start, inSameDayAs: next) }
        if !tomorrow.isEmpty { return (L("Morgen", "Tomorrow"), next, tomorrow) }
        return (L("Heute", "Today"), model.now, today)
    }

    var body: some View {
        let d = day
        let open = d.events.filter { $0.end > model.now }
        Tile(icon: "calendar", title: compact ? L("Termine", "Events") : d.label, info: info(d.label, d.events.count)) {
            if model.calendarDenied {
                Hint(text: L("Lotse darf deinen Kalender noch nicht lesen.", "Lotse can’t read your calendar yet."), button: L("Zugriff erlauben", "Allow access"),
                     url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
            } else if d.events.isEmpty {
                Text(L("Heute und morgen steht nichts an.", "Nothing on today or tomorrow.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
            } else if compact {
                list(d.events, lead: open.first)
                // Ist heute wenig los, füllt der nächste Tag die Spalte, statt sie leer zu lassen.
                let cal = Calendar.current
                let next = cal.date(byAdding: .day, value: 1, to: d.date) ?? d.date
                let later = model.events.filter { cal.isDate($0.start, inSameDayAs: next) }
                if d.events.count < 5, !later.isEmpty {
                    Text(d.label == L("Heute", "Today") ? L("MORGEN", "TOMORROW") : L("ÜBERMORGEN", "THE DAY AFTER")).font(Theme.font(TypeScale.caption, .semibold)).tracking(0.6)
                        .foregroundStyle(Theme.faint).padding(.top, 8)
                    list(Array(later.prefix(6 - d.events.count)), lead: nil)
                }
            } else {
                if let e = open.first { lead(e) }
                let rest = d.events.filter { $0.id != open.first?.id }
                if !rest.isEmpty {
                    if open.first != nil { Rectangle().fill(Theme.line).frame(height: 1) }
                    list(rest, lead: nil)
                }
            }
        }
    }

    private func info(_ label: String, _ count: Int) -> String {
        if count == 0 { return "" }
        let n = count == 1 ? L("1 Termin", "1 event") : L("\(count) Termine", "\(count) events")
        return compact ? "\(label.lowercased()) · \(n)" : n
    }

    /// Der nächste Termin groß, mit Countdown und – kurz vorher – dem Knopf zum Beitreten.
    private func lead(_ e: CalEvent) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("\(Fmt.time.string(from: e.start)) bis \(Fmt.time.string(from: e.end))", "\(Fmt.time.string(from: e.start)) to \(Fmt.time.string(from: e.end))"))
                    .font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.faint)
                e.marked(discreet: model.discreet).font(Theme.font(TypeScale.title)).foregroundStyle(Theme.text).lineLimit(1)
                // Steht der Termin erst morgen an, sagt die Überschrift schon alles.
                if Calendar.current.isDate(e.start, inSameDayAs: model.now) {
                    Text(Fmt.until(e.start, now: model.now))
                        .font(Theme.font(TypeScale.small, .medium)).monospacedDigit()
                        .foregroundStyle(e.start.timeIntervalSince(model.now) < 3600 ? Theme.accent : Theme.muted)
                }
            }
            Spacer()
            // Der Knopf erscheint erst, wenn der Termin wirklich ansteht – vorher lenkt er nur ab.
            // Erst in den letzten fünf Minuten wird er zum hellsten Knopf.
            if let url = e.joinURL, e.start.timeIntervalSince(model.now) < 15 * 60 {
                Button(L("Beitreten", "Join")) { NSWorkspace.shared.open(url) }
                    .buttonStyle(CapsuleStyle(primary: e.start.timeIntervalSince(model.now) < 5 * 60, compact: true))
            }
        }
    }

    /// Alle Termine des Tages in Reihenfolge; Vergangenes tritt zurück. Bei vielen Terminen scrollbar.
    @ViewBuilder private func list(_ events: [CalEvent], lead: CalEvent?) -> some View {
        let rows = VStack(alignment: .leading, spacing: 8) {
            ForEach(events) { e in
                let past = e.end <= model.now
                HStack(spacing: 8) {
                    Text(Fmt.time.string(from: e.start)).font(Theme.font(TypeScale.small)).monospacedDigit()
                        .foregroundStyle(e.id == lead?.id ? Theme.accent : Theme.faint)
                        .frame(width: 38, alignment: .leading)
                    e.marked(discreet: model.discreet).font(Theme.font(TypeScale.body, e.id == lead?.id ? .medium : .regular))
                        .foregroundStyle(past ? Theme.faint : (e.id == lead?.id ? Theme.text : Theme.soft)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .opacity(past ? 0.75 : 1)
            }
        }
        let limit = compact ? 7 : 6
        if events.count > limit {
            ScrollView { rows }.scrollIndicators(.never).frame(height: CGFloat(limit) * 21.5)
        } else {
            rows
        }
    }
}

/// Musik als eine ruhige Zeile: Cover, Titel, drei Knöpfe.
struct MusicTile: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        if let t = model.track {
            HStack(spacing: 12) {
                Cover(image: t.artwork, size: 34, radius: 9)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.title).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(t.artist).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    control("backward.fill", "previous track", L("Vorheriger Titel", "Previous track"))
                    control(t.isPlaying ? "pause.fill" : "play.fill", "playpause", t.isPlaying ? "Pause" : L("Wiedergabe", "Play"), size: 30)
                    control("forward.fill", "next track", L("Nächster Titel", "Next track"))
                }
            }
            .padding(.horizontal, Raster.cardPad).padding(.vertical, 8)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
            .accessibilityElement(children: .contain)
        }
    }

    private func control(_ icon: String, _ command: String, _ name: String, size: CGFloat = 26) -> some View {
        Button { model.musicCommand(command) } label: { Image(systemName: icon) }
            .buttonStyle(RoundStyle(size: size))
            .help(name)
            .accessibilityLabel(name)
    }
}

struct NotificationsTile: View {
    @ObservedObject var model: IslandModel
    @State private var all = false

    var body: some View {
        Tile(icon: "bell.fill", title: L("Mitteilungen", "Notifications"),
             trailing: model.notices.isEmpty ? nil : AnyView(
                Button(model.cleared.isEmpty ? L("Leeren", "Clear") : L("Rückgängig", "Undo")) {
                    if model.cleared.isEmpty { model.clearNotices() } else { model.restoreNotices() }
                }
                    .buttonStyle(.plain).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.muted))) {
            if model.notificationsDenied {
                Hint(text: L("Damit Lotse die Mitteilungen anderer Apps zeigen kann, braucht es Festplattenvollzugriff.", "Lotse needs Full Disk Access to show notifications from other apps."),
                     button: L("Einstellungen öffnen", "Open settings"),
                     url: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
            } else if model.notices.isEmpty {
                HStack(spacing: 8) {
                    Text(model.cleared.isEmpty ? L("Alles ruhig.", "All quiet.") : L("Mitteilungen geleert.", "Notifications cleared."))
                        .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    if !model.cleared.isEmpty {
                        Button(L("Rückgängig", "Undo")) { model.restoreNotices() }.buttonStyle(CapsuleStyle(compact: true))
                    }
                }
            } else {
                VStack(spacing: 0) {
                    let items = Array(model.notices.prefix(all ? 8 : 3))
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                        if i > 0 { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 32).padding(.vertical, 8) }
                        // Die Zeile selbst tut nichts – rechts stehen zwei kleine Knöpfe: öffnen oder abhaken.
                        HStack(spacing: 8) {
                            HStack(spacing: 8) {
                                if n.card == "mail" {
                                    LensIcon(symbol: "envelope", size: 24)
                                } else {
                                    AppIcon(id: n.appID, size: 24)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    // Absender und Zeit stehen auf der Grundlinie des Titels, nicht mittig daneben.
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(model.silent ? n.appName : n.title).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                        Spacer(minLength: 6)
                                        Text("\(n.appName) · \(Fmt.ago(n.date, now: model.now))")
                                            .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                                    }
                                    if !n.body.isEmpty {
                                        // Solange der Bildschirm geteilt wird, bleibt der Inhalt auch hier verborgen.
                                        Text(model.silent ? L("Inhalt ausgeblendet (Besprechungsmodus)", "Content hidden (meeting mode)") : n.body)
                                            .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                                    }
                                }
                            }
                            Button { model.open(n) } label: {
                                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                                    .frame(width: 30, height: 24)
                                    .background(Capsule().fill(Color.white.opacity(0.09)).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).modifier(HoverGlow()).help(L("In \(n.appName) öffnen", "Open in \(n.appName)")).accessibilityLabel(L("Öffnen", "Open"))
                            Button { withAnimation(Motion.content) { model.notices.removeAll { $0.id == n.id } } } label: {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                                    .frame(width: 30, height: 24)
                                    .background(Capsule().fill(Color.white.opacity(0.09)).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).modifier(HoverGlow()).help(L("Abhaken", "Mark as done")).accessibilityLabel(L("Abhaken", "Mark as done"))
                        }
                    }
                    if model.notices.count > 3 {
                        Button {
                            withAnimation(Motion.content) { all.toggle() }
                        } label: {
                            Text(all ? L("Weniger zeigen", "Show less") : L("\(min(model.notices.count, 8) - 3) weitere zeigen", "Show \(min(model.notices.count, 8) - 3) more"))
                                .font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 32).padding(.top, 8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Die Ablage: geparkte Dateien als Kacheln. Jede lässt sich herausziehen; Lotse merkt sich nur den Ort der Datei.
struct ShelfView: View {
    @ObservedObject var model: IslandModel
    @State private var hovered: String?

    private var note: String {
        model.shelfMinutes == 0 ? L("bleibt, bis du sie entfernst", "stays until you remove it")
            : model.shelfMinutes < 60 ? L("verschwindet nach \(model.shelfMinutes) Min aus der Ablage", "leaves the shelf after \(model.shelfMinutes) min")
            : L("verschwindet nach \(model.shelfMinutes / 60) Std aus der Ablage", "leaves the shelf after \(model.shelfMinutes / 60) hr")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "tray.full.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                Text(L("Ablage", "Shelf")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                Text(note).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                Spacer(minLength: 6)
                Button { model.prepareForClaude(Array(model.shelf.prefix(10).map(\.url))) } label: {
                    Label(model.shelf.count == 1 ? L("An Claude", "To Claude") : L("Alle an Claude", "All to Claude"), systemImage: "sparkle")
                }
                .buttonStyle(CapsuleStyle(compact: true))
                .help(L("Neue Claude-Session mit diesen Dateien vorbereiten", "Prepare a new Claude session with these files"))
                if model.shelf.contains(where: { Stow.isImage($0.url) }) {
                    Button(L("Bilder umwandeln", "Convert images")) { model.convertShelfImages() }.buttonStyle(CapsuleStyle(compact: true))
                }
                Button(L("Leeren", "Clear")) { withAnimation(Motion.content) { model.shelf = [] } }
                    .buttonStyle(.plain).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(model.shelf.prefix(12)) { item in tile(item) }
            }
            if model.shelf.count > 12 {
                Text(L("und \(model.shelf.count - 12) weitere", "and \(model.shelf.count - 12) more")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
            }
        }
        .padding([.horizontal, .bottom], Raster.cardPad).padding(.top, Raster.cardTextTop)
        .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }

    private func tile(_ item: ShelfItem) -> some View {
        let on = hovered == item.id
        return VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if Stow.isImage(item.url), let img = Stow.thumbnail(item.url, size: 160) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 52, height: 52)
                            .frame(width: 60, height: 60)
                    }
                }
                if on {
                    Button { withAnimation(Motion.content) { model.shelf.removeAll { $0.id == item.id } } } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.onIce)
                            .frame(width: 18, height: 18).background(Circle().fill(Theme.ice))
                    }
                    .buttonStyle(.plain).offset(x: 6, y: -6)
                    .help(L("Aus der Ablage nehmen (die Datei bleibt)", "Remove from the shelf (the file stays)")).accessibilityLabel(L("\(item.url.lastPathComponent) aus der Ablage nehmen", "Remove \(item.url.lastPathComponent) from the shelf"))
                }
                if on {
                    Button { model.prepareForClaude([item.url]) } label: {
                        Image(systemName: "sparkle").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.onIce)
                            .frame(width: 18, height: 18).background(Circle().fill(Theme.ice))
                    }
                    .buttonStyle(.plain).offset(x: 6, y: 48)
                    .help(L("An Claude geben", "Give to Claude")).accessibilityLabel(L("\(item.url.lastPathComponent) an Claude geben", "Give \(item.url.lastPathComponent) to Claude"))
                }
            }
            Text(item.url.lastPathComponent).font(Theme.font(TypeScale.caption)).foregroundStyle(Theme.soft)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity)
        }
        .padding(.vertical, 8).padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(on ? 0.10 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? item.id : (hovered == item.id ? nil : hovered) }
        // Herausziehen in jede andere App; ein Doppelklick öffnet die Datei.
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .help(L("\(item.url.lastPathComponent) – herausziehen oder doppelklicken zum Öffnen", "\(item.url.lastPathComponent): drag it out, or double-click to open"))
    }
}

// MARK: - Reiter „Arbeitsplatz“

struct WorkView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(alignment: .top, spacing: Raster.gap) {
            VStack(spacing: Raster.gap) {
                FocusTile(model: model)
                RecordTile(model: model).frame(height: 112)
            }
            .frame(width: 190).modifier(Rise(index: 0))
            ClipTile(model: model).modifier(Rise(index: 1))
            CalendarTile(model: model, compact: true).frame(width: 240).modifier(Rise(index: 2))
        }
        .frame(height: 308)
    }
}

/// Verlauf der Zwischenablage: Ein Klick legt den Eintrag wieder in die Zwischenablage, danach wie gewohnt einfügen.
struct ClipTile: View {
    @ObservedObject var model: IslandModel
    @State private var copied: UUID?
    @State private var hovered: UUID?
    @State private var query = ""

    private var found: [Clip] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.clips : model.clips.filter { $0.text.localizedCaseInsensitiveContains(q) || $0.app.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        Tile(icon: "doc.on.clipboard", title: L("Zwischenablage", "Clipboard"),
             trailing: model.clips.isEmpty ? nil : AnyView(
                Button(L("Leeren", "Clear")) { withAnimation(Motion.content) { model.clips = []; query = "" } }
                    .buttonStyle(.plain).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.muted))) {
            // Die Suche erscheint erst, wenn es etwas zu durchsuchen gibt.
            if model.clipboardOn, model.clips.count > 4 {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint)
                    TextField(L("Suchen", "Search"), text: $query).textFieldStyle(.plain).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.text)
                        .accessibilityLabel(L("Zwischenablage durchsuchen", "Search clipboard"))
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.faint) }
                            .buttonStyle(.plain).accessibilityLabel(L("Suche leeren", "Clear search"))
                    }
                }
                .padding(.horizontal, 8).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.raised))
            }
            if !model.clipboardOn {
                Text(L("Der Verlauf ist in den Einstellungen abgeschaltet.", "The history is turned off in the settings.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
            } else if model.clips.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Noch nichts kopiert.", "Nothing copied yet.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    Text(L("Was du ab jetzt kopierst – Text, Bilder, Dateien –, steht hier zum erneuten Einfügen bereit.", "Whatever you copy from now on (text, images, files) waits here to be pasted again."))
                        .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                }
            } else if found.isEmpty {
                Text(L("Nichts gefunden für „\(query)“.", "Nothing found for “\(query)”.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
            } else {
                // Bis acht Einträge passen ohne Rollen; erst darüber wird die Liste rollbar.
                Group {
                    if found.count <= 7 {
                        VStack(spacing: 4) { ForEach(found) { clip in row(clip) } }
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 4) { ForEach(found) { clip in row(clip) } }
                        }
                    }
                }
                .padding(.horizontal, -6)
            }
        }
    }

    private func row(_ clip: Clip) -> some View {
        Button {
            model.copyClip?(clip)
            copied = clip.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if copied == clip.id { copied = nil } }
        } label: {
            HStack(spacing: 8) {
                switch clip.kind {
                case .image:
                    if let img = clip.thumbnail {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 28, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                case .files:
                    Image(systemName: "doc.fill").font(.system(size: 10)).foregroundStyle(Theme.accent).frame(width: 14)
                case .text:
                    EmptyView()
                }
                Text(Self.line(clip.text)).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.tail).layoutPriority(1)
                Spacer(minLength: 6)
                if copied == clip.id {
                    Label(L("kopiert", "copied"), systemImage: "checkmark").font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.accent)
                } else {
                    // Nur die Zeit – der Text selbst braucht den Platz; die Herkunft steht im Hinweis beim Darüberfahren.
                    Text(Fmt.ago(clip.date, now: model.now)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).fixedSize()
                }
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovered == clip.id ? 0.10 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hovered = inside ? clip.id : (hovered == clip.id ? nil : hovered) }
        .help((clip.app.isEmpty ? "" : L("Kopiert in \(clip.app)\n\n", "Copied in \(clip.app)\n\n")) + String(clip.text.prefix(600)))
        .accessibilityLabel(L("Kopieren: \(Self.line(clip.text))", "Copy: \(Self.line(clip.text))"))
    }

    /// Erste nichtleere Zeile, ohne Einrückung – mehrzeiliges bekommt ein Auslassungszeichen.
    private static func line(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return "" }
        return lines.count > 1 ? first + " …" : first
    }
}

/// Mitschnitt eines Calls: ein Knopf startet und stoppt, die Tondatei landet im Ordner „Lotse Mitschnitte".
struct RecordTile: View {
    @ObservedObject var model: IslandModel
    static let red = Color(red: 1.0, green: 0.45, blue: 0.42)

    private var info: String {
        switch model.recState {
        case .recording: return L("läuft", "now")
        case .starting: return L("startet", "starting")
        case .saving: return L("speichert", "saving")
        default: return ""
        }
    }

    var body: some View {
        Tile(icon: "waveform", title: L("Mitschnitt", "Recording"), info: info) {
            switch model.recState {
            case .recording(let since):
                HStack(spacing: 8) {
                    Dot(color: Self.red, pulsing: true)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Fmt.elapsed(ctx.date.timeIntervalSince(since)))
                            .font(Theme.font(TypeScale.display, .light)).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    Spacer(minLength: 0)
                    Button(L("Stopp", "Stop")) { model.toggleRecording?() }.buttonStyle(CapsuleStyle(primary: true, compact: true))
                }
                .frame(maxHeight: .infinity)
            case .starting, .saving:
                Text(model.recState == .saving ? L("Wird gespeichert …", "Saving …") : L("Startet …", "Starting …"))
                    .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).frame(maxHeight: .infinity)
            case .done(let url):
                VStack(alignment: .leading, spacing: 8) {
                    switch model.transcript {
                    case .working(let step):
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                            Text(step).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    case .ready(let text):
                        HStack(spacing: 8) {
                            Button("Text") { NSWorkspace.shared.open(text) }.buttonStyle(CapsuleStyle(compact: true)).fixedSize()
                                .help(L("Das Transkript öffnen", "Open the transcript"))
                            Button(L("An Claude", "To Claude")) { model.askClaude?(text) }.buttonStyle(CapsuleStyle(primary: true, compact: true)).fixedSize()
                                .help(L("Kopiert einen Auftrag zur Zusammenfassung samt Transkript und öffnet Claude", "Copies a request for a summary with the transcript and opens Claude"))
                        }
                    case .failed(let why):
                        Text(why).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.warn).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    case .none:
                        Button(L("Mitschreiben", "Transcribe")) { model.transcribe?(url) }.buttonStyle(CapsuleStyle(compact: true))
                            .help(L("Schreibt den Mitschnitt auf diesem Mac mit", "Transcribes the recording on this Mac"))
                    }
                    HStack(spacing: 8) {
                        Button(L("Zeigen", "Show")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(CapsuleStyle(compact: true))
                        Button(L("Neu", "New")) { model.toggleRecording?() }.buttonStyle(CapsuleStyle(compact: true))
                    }
                }
            case .failed(let why):
                VStack(alignment: .leading, spacing: 8) {
                    Text(why).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.warn).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Button(L("Nochmal", "Try again")) { model.toggleRecording?() }.buttonStyle(CapsuleStyle(compact: true))
                }
            case .idle:
                VStack(alignment: .leading, spacing: 8) {
                    Button { model.toggleRecording?() } label: {
                        HStack(spacing: 8) { Circle().fill(Self.red).frame(width: 7, height: 7); Text(L("Ton aufnehmen", "Record audio")) }
                    }
                    .buttonStyle(CapsuleStyle(compact: true))
                    .help(L("Nimmt den Ton des Macs und dein Mikrofon auf – kein Bild", "Records the Mac’s sound and your microphone, no picture"))
                    Text(L("Nur mit Einverständnis aller.", "Only if everyone agrees.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                }
            }
        }
    }
}

struct FocusTile: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        Tile(icon: "timer", title: L("Fokus", "Focus"), info: model.focusRunning ? L("läuft", "now") : model.focusPaused != nil ? L("pausiert", "paused") : L("bereit", "ready")) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = model.focusRemaining(at: ctx.date)
                let total = TimeInterval(model.focusMinutes * 60)
                VStack(spacing: 8) {
                    Text(Fmt.clock(left)).font(Theme.font(TypeScale.figureL, .light)).monospacedDigit().foregroundStyle(Theme.text)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(Theme.accent).frame(width: g.size.width * max(0, min(1, 1 - left / total)))
                        }
                    }
                    .frame(height: 3)
                }
                // Uhr, Balken und Knöpfe bilden einen Block in der Mitte statt oben und unten zu kleben.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            HStack(spacing: 8) {
                if model.focusRunning || model.focusPaused != nil {
                    Button { model.focusReset() } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(RoundStyle(size: 26))
                        .help(L("Zurücksetzen", "Reset")).accessibilityLabel(L("Fokus zurücksetzen", "Reset focus"))
                } else {
                    Button { model.focusAdjust(-5) } label: { Image(systemName: "minus") }.buttonStyle(RoundStyle(size: 26))
                        .help(L("5 Minuten weniger", "5 minutes less")).accessibilityLabel(L("5 Minuten weniger", "5 minutes less"))
                }
                Button(model.focusRunning ? "Pause" : model.focusPaused != nil ? L("Weiter", "Resume") : "Start") { model.focusToggle() }
                    .buttonStyle(CapsuleStyle(primary: true, compact: true))
                if !(model.focusRunning || model.focusPaused != nil) {
                    Button { model.focusAdjust(5) } label: { Image(systemName: "plus") }.buttonStyle(RoundStyle(size: 26))
                        .help(L("5 Minuten mehr", "5 minutes more")).accessibilityLabel(L("5 Minuten mehr", "5 minutes more"))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Reiter „Ablage“

struct StowView: View {
    @ObservedObject var model: IslandModel
    @State private var hovered: String?

    var body: some View {
        if !model.claudeFiles.isEmpty {
            ToClaudeView(model: model)
        } else if model.stowFiles.isEmpty, model.shelf.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.accent)
                Text(L("Zieh Dateien auf die Insel, um sie hier zu parken.", "Drag files onto the island to park them here.")).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.soft)
                Text(L("Von dort ziehst du sie in jede App. Bilder lassen sich umwandeln.", "From there you can drag them into any app. Images can be converted."))
                    .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
            }
            .frame(maxWidth: .infinity).frame(height: 120)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
        } else if model.stowFiles.isEmpty {
            ShelfView(model: model)
        } else {
            HStack(alignment: .top, spacing: Raster.gap) {
                stack.frame(width: 150)
                VStack(spacing: Raster.gap) {
                    HStack(spacing: Raster.gap) {
                        big("globe", "Web", "JPEG, 2000 px") { model.runStow(.web) }
                        big("paperplane.fill", L("Senden", "Send"), "JPEG, 1280 px") { model.runStow(.send) }
                        big("printer.fill", L("Drucken", "Print"), "PDF, A4") { model.runStow(.print) }
                    }
                    HStack(spacing: 8) {
                        ForEach(Stow.formats, id: \.ext) { f in
                            Button(f.label) { model.runStow(.format(f.ext)) }.buttonStyle(CapsuleStyle(compact: true, fill: true))
                        }
                    }
                    HStack(spacing: 8) {
                        if model.stowBusy {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                            Text(L("Wandle um …", "Converting …")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                        } else {
                            Text(model.stowMessage.isEmpty ? L("Wähle, was daraus werden soll.", "Choose what to turn it into.") : model.stowMessage)
                                .font(Theme.font(TypeScale.small)).foregroundStyle(model.stowResult.isEmpty ? Theme.faint : Theme.soft).lineLimit(1)
                        }
                        Spacer()
                        if !model.stowResult.isEmpty {
                            Button(L("Im Finder zeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(model.stowResult) }
                                .buttonStyle(CapsuleStyle(primary: true, compact: true))
                        }
                        Button(model.stowResult.isEmpty ? L("Abbrechen", "Cancel") : L("Fertig", "Done")) { model.closeStow() }.buttonStyle(CapsuleStyle(compact: true))
                    }
                }
            }
            .disabled(model.stowBusy)
        }
    }

    private var stack: some View {
        VStack(spacing: 8) {
            ZStack {
                ForEach(Array(model.stowFiles.prefix(3).enumerated().reversed()), id: \.offset) { i, url in
                    Group {
                        if let img = Stow.thumbnail(url) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                        else { Theme.raised }
                    }
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    .rotationEffect(.degrees(Double(i) * -5))
                    .offset(x: CGFloat(i) * -5, y: CGFloat(i) * -3)
                }
            }
            .frame(height: 92)
            Text(model.stowFiles.count == 1 ? model.stowFiles[0].lastPathComponent : L("\(model.stowFiles.count) Bilder", "\(model.stowFiles.count) images"))
                .font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 12).frame(height: 22).background(Capsule().fill(Theme.raised))
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
    }

    private func big(_ icon: String, _ title: String, _ result: String, _ action: @escaping () -> Void) -> some View {
        let on = hovered == title
        let shape = RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(on ? Theme.onIce : Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(on ? Color.white.opacity(0.92) : Theme.raised))
                // Im Ruhezustand nur der Name; unter der Maus das konkrete Ergebnis – an derselben Stelle.
                ZStack {
                    Text(title).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.muted).opacity(on ? 0 : 1)
                    Text(result).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).opacity(on ? 1 : 0)
                }
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background {
                if on {
                    shape.fill(LinearGradient(colors: Theme.tones.chosen,
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .modifier(GlassPiece(shape: shape))
            .scaleEffect(on ? 1.035 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { if h { hovered = title } else if hovered == title { hovered = nil } }
        }
        .accessibilityLabel("\(title): \(result)")
    }
}


// MARK: - Reiter „Lautstärke“

/// Schlanker Regler: dünne Spur, helle Füllung, kleiner Knopf. Ziehen oder klicken setzt den Wert.
struct LevelSlider: View {
    var value: Double
    var enabled = true
    var onChange: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(height: 2)
                Capsule().fill(Color.white.opacity(enabled ? 0.92 : 0.3)).frame(width: max(0, w * value), height: 2)
                Circle().fill(Color.white.opacity(enabled ? 1 : 0.4)).frame(width: 9, height: 9)
                    .offset(x: min(max(0, w * value - 4.5), w - 9))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                guard enabled, w > 0 else { return }
                onChange(min(1, max(0, d.location.x / w)))
            })
        }
        .frame(height: 16)
        .accessibilityValue(L("\(Int((value * 100).rounded())) Prozent", "\(Int((value * 100).rounded())) percent"))
    }
}

/// Drehscheibe mit Strichkranz und Zahl in der Mitte: die Gesamtlautstärke.
struct VolumeDial: View {
    var value: Double
    var muted: Bool
    var enabled = true
    var onChange: (Double) -> Void = { _ in }

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                let outer = min(sz.width, sz.height) / 2 - 1
                let lit = Int((value * 60).rounded())
                for i in 0..<60 {
                    let a = Double(i) / 60 * 2 * Double.pi - Double.pi / 2
                    let on = i < lit && !muted
                    let len: CGFloat = i % 5 == 0 ? 7 : 5
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + CGFloat(cos(a)) * (outer - len), y: c.y + CGFloat(sin(a)) * (outer - len)))
                    p.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * outer, y: c.y + CGFloat(sin(a)) * outer))
                    ctx.stroke(p, with: .color(on ? Color.white.opacity(0.9) : Color.white.opacity(0.16)),
                               style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                }
            }
            VStack(spacing: 0) {
                Text(muted ? "–" : "\(Int((value * 100).rounded()))")
                    .font(Theme.font(TypeScale.figureS, .light)).monospacedDigit().foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                Text(muted ? L("stumm", "muted") : L("gesamt", "overall")).font(Theme.font(TypeScale.caption, .medium)).foregroundStyle(Theme.faint)
            }
        }
        .frame(width: 104, height: 104)
        .contentShape(Circle())
        // Am Strichkranz drehen: oben ist 0, im Uhrzeigersinn bis 100.
        .gesture(DragGesture(minimumDistance: 0).onChanged { d in
            guard enabled else { return }
            let a = atan2(Double(d.location.x - 52), Double(52 - d.location.y))
            var v = (a < 0 ? a + 2 * Double.pi : a) / (2 * Double.pi)
            if value < 0.15 && v > 0.85 { v = 0 } else if value > 0.85 && v < 0.15 { v = 1 }  // nicht über die Null springen
            onChange(min(1, max(0, v)))
        })
        .help(enabled ? L("Am Kranz drehen, um die Lautstärke zu ändern", "Turn the dial to change the volume") : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(muted ? L("Ton aus", "Muted") : L("Gesamtlautstärke \(Int((value * 100).rounded())) Prozent", "Overall volume \(Int((value * 100).rounded())) percent"))
        .accessibilityAdjustableAction { dir in
            guard enabled else { return }
            onChange(min(1, max(0, value + (dir == .increment ? 0.05 : -0.05))))
        }
    }
}

struct MixerView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(alignment: .top, spacing: Raster.gap) {
            // Links: die Gesamtlautstärke
            // Die Scheibe selbst ist der Regler, ein zweiter Schieber wäre doppelt.
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                VolumeDial(value: model.volume, muted: model.muted, enabled: model.volumeAdjustable) { model.setVolume?($0) }
                Button { model.setMuted?(!model.muted) } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(RoundStyle(primary: model.muted, size: 28))
                .help(model.muted ? L("Ton einschalten", "Unmute") : L("Ton ausschalten", "Mute"))
                .accessibilityLabel(model.muted ? L("Ton einschalten", "Unmute") : L("Ton ausschalten", "Mute"))
                Spacer(minLength: 0)
            }
            .padding(Raster.cardPad)
            .frame(maxHeight: .infinity)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
            .modifier(Rise(index: 0))

            // Rechts: was gerade Ton ausgibt
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                    Text("Apps").font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                    Spacer()
                    // Steht unten die Geräteauswahl, wäre der Name hier doppelt.
                    if model.outputs.count <= 1 {
                        Text(model.outputName).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                }
                if !model.volumeAdjustable {
                    Text(L("Dieses Ausgabegerät lässt sich nicht vom Mac aus regeln (z. B. ein Monitor über HDMI).", "This output device can’t be controlled from the Mac (e.g. a monitor connected by HDMI)."))
                        .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                if model.mixApps.isEmpty {
                    Text(L("Gerade gibt keine App Ton aus.", "No app is playing sound right now.")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                } else {
                    ForEach(model.mixApps.prefix(4)) { app in row(app) }
                }
                Spacer(minLength: 4)
                if let t = model.track { playing(t) }
                if model.outputs.count > 1 { outputs }
            }
            .padding([.horizontal, .bottom], Raster.cardPad).padding(.top, Raster.cardTextTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(GlassPiece(shape: RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)))
            .modifier(Rise(index: 1))
        }
        .frame(minHeight: 216)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Was gerade läuft – mit Cover und Steuerung.
    private func playing(_ t: Track) -> some View {
        HStack(spacing: 12) {
            Cover(image: t.artwork, size: 40, radius: 9)
            VStack(alignment: .leading, spacing: 4) {
                Text(t.title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(t.artist).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                control("backward.fill", "previous track", L("Vorheriger Titel", "Previous track"))
                control(t.isPlaying ? "pause.fill" : "play.fill", "playpause", t.isPlaying ? "Pause" : L("Wiedergabe", "Play"), big: true)
                control("forward.fill", "next track", L("Nächster Titel", "Next track"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.raised))
    }

    private func control(_ icon: String, _ command: String, _ name: String, big: Bool = false) -> some View {
        Button { model.musicCommand(command) } label: {
            Image(systemName: icon).font(.system(size: big ? 14 : 11)).foregroundStyle(Theme.text)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.press).modifier(HoverGlow()).help(name).accessibilityLabel(name)
    }

    /// Wohin der Ton geht – ein Klick schaltet um.
    private var outputs: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hifispeaker.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
                Text(L("Ausgabe", "Output")).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
            }
            // Eine Zeile je Gerät, damit auch lange Namen ganz zu lesen sind.
            VStack(spacing: 4) {
                ForEach(model.outputs.prefix(4)) { o in
                    Button { model.setOutput?(o) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: o.symbol).font(.system(size: 10, weight: .medium)).frame(width: 14)
                            Text(o.name).font(Theme.font(TypeScale.small, o.current ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            if o.current { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                        }
                        .foregroundStyle(o.current ? Theme.onIce : Theme.soft)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(o.current ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(Theme.raised)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(o.current ? L("\(o.name) ist das aktuelle Ausgabegerät", "\(o.name) is the current output device") : L("Ton auf \(o.name) ausgeben", "Play sound on \(o.name)"))
                    .accessibilityLabel(o.current ? L("\(o.name), aktuelles Ausgabegerät", "\(o.name), current output device") : L("Ton auf \(o.name) ausgeben", "Play sound on \(o.name)"))
                }
            }
        }
    }

    private func row(_ app: MixApp) -> some View {
        HStack(spacing: 8) {
            Group {
                if let url = app.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
                else { Image(systemName: "app.fill").resizable().foregroundStyle(Theme.faint) }
            }
            .frame(width: 22, height: 22)
            Text(app.name).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.text).lineLimit(1).frame(width: 104, alignment: .leading)
            if app.scriptable, let level = app.level {
                LevelSlider(value: level) { model.setAppLevel?(app.id, $0) }
                Text(L("\(Int((level * 100).rounded())) %", "\(Int((level * 100).rounded()))%")).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.soft)
                    .frame(width: 40, alignment: .trailing)
            } else {
                // Ohne eigenen Regler: Lotse zeigt die App, kann sie aber (noch) nicht einzeln leiser machen.
                LevelSlider(value: 1, enabled: false) { _ in }
                Image(systemName: "lock.fill").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.faint)
                    .frame(width: 40, alignment: .trailing)
                    .help(L("\(app.name) lässt sich nicht einzeln regeln und folgt der Gesamtlautstärke", "\(app.name) can’t be controlled separately and follows the overall volume"))
                    .accessibilityLabel(L("folgt der Gesamtlautstärke", "follows overall volume"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
