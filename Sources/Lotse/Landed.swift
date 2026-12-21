import SwiftUI

/// „Gelandet“: kurze Bestätigung, wenn etwas wirklich angekommen ist (Ablage, an Claude, Raumwahl).
/// Kreis mit Haken in der Akzentfarbe, darunter eine Zeile und das Ziel. Nur Blende, kein Hüpfen –
/// so ist es auch mit „Bewegung reduzieren“ richtig.
enum LandedPlace: Equatable {
    /// Als Kurz-Hinweis aus der Insel (Insel war zu).
    case peek
    /// Über der Ablage am Dock.
    case shelf
    /// Über dem Musik-Menü an der Lippe.
    case lip
}

struct Landed: Equatable {
    let id = UUID()
    var title: String
    var target: String
    var place: LandedPlace

    static let fadeIn: TimeInterval = 0.2
    static let stand: TimeInterval = 0.8
    static let fadeOut: TimeInterval = 0.2
    static let card = "landed"
}

extension IslandModel {
    /// Zeigt „gelandet“ am Ort des Geschehens. Nur nach echtem Erfolg aufrufen.
    func land(_ title: String, _ target: String, at place: LandedPlace) {
        log("Gelandet: \(title)")
        if place == .peek {
            post(Notice(kind: .info, appID: nil, appName: "Lotse", title: title, body: target,
                        card: Landed.card, hold: Landed.fadeIn + Landed.stand))
            return
        }
        let l = Landed(title: title, target: target, place: place)
        withAnimation(.easeOut(duration: Landed.fadeIn)) { landed = l }
        DispatchQueue.main.asyncAfter(deadline: .now() + Landed.fadeIn + Landed.stand) { [weak self] in
            guard let self, self.landed?.id == l.id else { return }
            withAnimation(.easeIn(duration: Landed.fadeOut)) { self.landed = nil }
        }
    }
}

/// Kreis mit Haken, Zeile, darunter das Ziel in der Akzentfarbe.
struct LandedBadge: View {
    var title: String
    var target: String
    /// Schrift auf dem Dock-Glas (`DockInk`) oder in der Insel (`Theme`).
    var dock = false
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onIce)
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(dock ? DockInk.primary : Theme.text)
                if !target.isEmpty {
                    Text(target).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.accent)
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Legt „gelandet“ über eine Fläche, wenn es für diesen Ort gilt: Der Inhalt blendet so lange aus.
struct LandedOverlay: ViewModifier {
    @ObservedObject var model: IslandModel
    var place: LandedPlace
    var dock = false
    func body(content: Content) -> some View {
        let shown = model.landed.flatMap { $0.place == place ? $0 : nil }
        content
            .opacity(shown == nil ? 1 : 0)
            .overlay {
                if let l = shown {
                    LandedBadge(title: l.title, target: l.target, dock: dock)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
    }
}
