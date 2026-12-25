import AppKit
import SwiftUI

/// Bewegung an einem Ort (nach den Animations-Grundsätzen von Glide Studio): eine Kurve für Öffnen und Inhaltswechsel,
/// sofortiges Feedback beim Drücken, und „Bewegung reduzieren“ an einer Stelle statt in jeder Ansicht.
enum Motion {
    /// macOS-Einstellung „Bewegung reduzieren“ (Bedienungshilfen → Anzeige). Für Tests: `LOTSE_REDUCE_MOTION=1`.
    static var reduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || ProcessInfo.processInfo.environment["LOTSE_REDUCE_MOTION"] == "1"
    }

    /// Öffnen per Hover und Inhaltswechsel (Reiter, Karten, Woche): gleichmäßig, in beide Richtungen gleich.
    static let duration: TimeInterval = 0.35
    static let ease = Animation.easeInOut(duration: duration)

    /// Kleines, das an seinen neuen Platz gleitet (Griff des Lautstärkereglers). Mit „Bewegung reduzieren“ springt es.
    static var small: Animation? { reduced ? nil : .easeOut(duration: 0.2) }

    /// Zustandswechsel des Leuchtfeuers (`Mascot`): dieselbe Form in Bewegung, jederzeit umkehrbar. Mit „Bewegung reduzieren“ blendet
    /// `Mascot` stattdessen in 0,2 s von Standbild zu Standbild (`fade`).
    static var morph: Animation? { reduced ? nil : .easeInOut(duration: 0.7) }

    /// Kleines, das an seinem Platz ein- oder ausblendet; bleibt auch mit „Bewegung reduzieren“.
    static let fade = Animation.easeOut(duration: 0.2)

    /// Drücken: Der Knopf gibt sofort nach (0,96) und federt beim Loslassen zurück, beides in 0,1 s.
    static let pressScale: CGFloat = 0.96
    static let pressDuration: TimeInterval = 0.1

    /// Größenänderung (Insel, Lippe). Mit „Bewegung reduzieren“ springt die Größe, die Fläche blendet nur ein (`ReducedFade`).
    static func size(_ a: Animation) -> Animation? { reduced ? nil : a }
    /// Inhaltswechsel bei offener Insel. Mit „Bewegung reduzieren“ ohne Wachsen, nur die Übergänge blenden.
    static var content: Animation? { reduced ? nil : ease }

    /// Zeile, die oben aufklappt (Woche, Vorhersage): rutscht herein, mit „Bewegung reduzieren“ nur Einblenden.
    static var reveal: AnyTransition {
        reduced ? .opacity.animation(ease) : .opacity.combined(with: .move(edge: .top))
    }
    /// Neuer Reiter: steht sofort da; mit „Bewegung reduzieren“ blendet er ein, weil die Fläche nicht mitwächst.
    static var tabInsertion: AnyTransition { reduced ? .opacity.animation(ease) : .identity }
}

/// Mit „Bewegung reduzieren“: Ändert sich `value` (Insel auf/zu, Lippe auf/zu), springt die Form und die Fläche blendet
/// in `Motion.duration` ein – statt zu wachsen oder zu federn. Ohne die Einstellung tut der Modifier nichts.
struct ReducedFade<V: Equatable>: ViewModifier {
    var value: V
    @State private var shown: Double = 1
    func body(content: Content) -> some View {
        content
            .opacity(shown)
            .onChange(of: value) { _, _ in
                guard Motion.reduced else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = 0 }
                DispatchQueue.main.async { withAnimation(Motion.ease) { shown = 1 } }
            }
    }
}

/// Gedrückt: etwas kleiner (`Motion.pressScale`), mit „Bewegung reduzieren“ nur etwas blasser.
struct Pressed: ViewModifier {
    var pressed: Bool
    var scale: CGFloat = Motion.pressScale
    func body(content: Content) -> some View {
        let still = Motion.reduced
        content
            .scaleEffect(pressed && !still ? scale : 1)
            .opacity(pressed ? 0.75 : 1)
            .animation(.easeOut(duration: Motion.pressDuration), value: pressed)
    }
}

/// Gemeinsamer Stil für Knöpfe ohne eigene Fläche (Musik-Tasten, Dock-Kacheln, Chips): drückt sich kurz ein.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Pressed(pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}
