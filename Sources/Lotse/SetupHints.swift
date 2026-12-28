import AppKit
import EventKit
import Security
import SwiftUI

// Was Lotse noch fehlt (Freigaben, Kalender, Claude-Verbindung) und wie es das sagt: einmal nach einem Update als Karte,
// danach als Sprechblase im Überblick. Eine gemeinsame Liste (`SetupGap.open`) speist Karte, Sprechblase und Einstellungen.
// Nichts davon fragt macOS von selbst nach einer Freigabe – das passiert nur nach einem Klick (`SetupWatcher.fix`).

/// Ein offener Punkt der Einrichtung.
enum SetupGap: String, CaseIterable, Identifiable {
    case accessibility, calendar, calendarDenied, calendarEmpty, notices, hooks
    var id: String { rawValue }

    /// „Später“ und „Nicht mehr zeigen“ gelten für das Thema: Ein verweigerter Kalender ist kein neuer Punkt.
    var topic: String { isCalendar ? "calendar" : rawValue }
    var isCalendar: Bool { self == .calendar || self == .calendarDenied || self == .calendarEmpty }
    /// Punkte, bei denen eine geänderte Signatur den Schalter in den Systemeinstellungen wirkungslos macht.
    var isGrant: Bool { self == .accessibility || self == .calendarDenied || self == .notices }

    /// Die offenen Punkte in fester Reihenfolge. Nur, was eine eingeschaltete Funktion wirklich braucht.
    static func open(_ s: SetupStatus, uses: SetupUses) -> [SetupGap] {
        var out: [SetupGap] = []
        if !s.accessibility, uses.dock || uses.snap { out.append(.accessibility) }
        if uses.calendar {
            switch s.calendar {
            case .fullAccess: if s.calendars == 0 { out.append(.calendarEmpty) }
            case .notDetermined: out.append(.calendar)
            default: out.append(.calendarDenied)
            }
        }
        if !s.notices, uses.notices { out.append(.notices) }
        if s.claudeCode, s.hooks != .connected { out.append(.hooks) }
        return out
    }

    // MARK: Texte

    /// Karte: was gerade nicht geht, darunter warum.
    var what: String {
        switch self {
        case .accessibility: return L("Anzeigen am Dock", "Displays next to the Dock")
        case .calendar, .calendarDenied, .calendarEmpty: return L("Termine", "Events")
        case .notices: return L("Mitteilungen anderer Apps", "Notifications from other apps")
        case .hooks: return L("Claude in der Insel", "Claude in the island")
        }
    }
    var why: String {
        switch self {
        case .accessibility: return L("Die Freigabe „Bedienungshilfen“ fehlt", "The Accessibility permission is missing")
        case .calendar: return L("Dein Kalender ist noch nicht verbunden", "Your calendar is not connected yet")
        case .calendarDenied: return L("Der Kalenderzugriff ist gesperrt", "Calendar access is blocked")
        case .calendarEmpty: return L("Auf diesem Mac ist kein Kalenderkonto da", "There is no calendar account on this Mac")
        case .notices: return L("Der Festplattenvollzugriff fehlt", "Full Disk Access is missing")
        case .hooks: return L("Claude Code ist nicht ganz verbunden", "Claude Code is not fully connected")
        }
    }
    /// Datums-Kachel: eine Zeile, die in die schmale Kachel passt.
    var short: String {
        switch self {
        case .calendarDenied: return L("Zugriff gesperrt", "Access blocked")
        case .calendarEmpty: return L("Kein Konto gefunden", "No account found")
        default: return L("Noch nicht verbunden", "Not connected yet")
        }
    }
    /// Sprechblase: Überschrift und was zu tun ist.
    var title: String {
        switch self {
        case .accessibility: return L("Bedienungshilfen fehlen", "Accessibility is missing")
        case .calendar: return L("Kalender verbinden", "Connect calendar")
        case .calendarDenied: return L("Kalender ist gesperrt", "Calendar is blocked")
        case .calendarEmpty: return L("Kein Kalender gefunden", "No calendar found")
        case .notices: return L("Festplattenvollzugriff fehlt", "Full Disk Access is missing")
        case .hooks: return L("Claude verbinden", "Connect Claude")
        }
    }
    func todo(relearn: Bool) -> String {
        if relearn, isGrant { return L("Nach dem Update nötig: Schalter bei Lotse aus und wieder an.", "Needed after the update: turn Lotse’s switch off and on.") }
        switch self {
        case .accessibility: return L("Ohne sie erscheint nichts am Dock, und Fenster rasten nicht ein.", "Without it, nothing shows at the Dock and windows don’t snap.")
        case .calendar: return L("macOS fragt gleich nach: „Vollzugriff“ wählen.", "macOS will ask in a moment: choose “Full Access”.")
        case .calendarDenied: return L("In den Systemeinstellungen bei Lotse „Vollzugriff“ wählen.", "Choose “Full Access” for Lotse in System Settings.")
        case .calendarEmpty: return L("Konto hinzufügen und dort „Kalender“ einschalten.", "Add an account and turn on “Calendars” there.")
        case .notices: return L("Bei Lotse einschalten. macOS startet Lotse danach neu.", "Turn it on for Lotse. macOS then restarts Lotse.")
        case .hooks: return L("Danach zeigt die Insel neue Claude-Sessions.", "The island then shows new Claude sessions.")
        }
    }
    var button: String {
        switch self {
        case .calendar, .hooks: return L("Verbinden", "Connect")
        case .calendarEmpty: return L("Hinzufügen", "Add")
        default: return L("Freigeben", "Grant")
        }
    }
    var solved: String {
        switch self {
        case .calendar, .calendarDenied, .calendarEmpty: return L("Kalender verbunden", "Calendar connected")
        case .hooks: return L("Claude verbunden", "Claude connected")
        default: return L("Freigabe erteilt", "Permission granted")
        }
    }
    var symbol: String {
        switch self {
        case .accessibility: return "dock.rectangle"
        case .calendar, .calendarDenied, .calendarEmpty: return "calendar"
        case .notices: return "bell"
        case .hooks: return "sparkle"
        }
    }
    /// Die Stelle in den Systemeinstellungen.
    var settingsURL: URL? {
        switch self {
        case .accessibility: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .calendar, .calendarDenied: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        case .calendarEmpty: return URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
        case .notices: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        case .hooks: return nil
        }
    }
}

/// Welche eingeschalteten Funktionen eine Freigabe brauchen.
struct SetupUses {
    var dock = true, snap = true, calendar = true, notices = true

    static func read(model m: IslandModel, snap: WindowSnap) -> SetupUses {
        SetupUses(dock: m.dockUsageOn || m.dockEventOn || m.dockShelfOn, snap: snap.enabled,
                  calendar: m.shows("home.date") || m.dockEventOn || m.leaveOn, notices: m.shows("home.notices"))
    }
}

// MARK: - Modell

extension IslandModel {
    static let setupCard = "setup"

    /// Der offene Kalender-Punkt: Dann öffnet die Datums-Kachel die Sprechblase statt einer leeren Woche.
    var calendarGap: SetupGap? { gaps.first(where: \.isCalendar) }

    /// Die eine Sprechblase im Überblick. Nie während einer Rückfrage, im Call oder beim Teilen, nie neben Woche oder Vorhersage.
    /// Fehlender Festplattenvollzugriff steht schon in der Mitteilungs-Kachel und bekommt keine zweite Stelle.
    var hint: SetupGap? {
        guard asks.isEmpty, !discreet, !inCall, !sharing, !showWeek, !showForecast else { return nil }
        if hintForced, let g = calendarGap { return g }
        return gaps.first { $0 != .notices && !setupLater.contains($0.topic) && !setupNever.contains($0.topic) }
    }

    /// Zeilen der Karte nach dem Update.
    var cardGaps: [SetupGap] { gaps.filter { !setupNever.contains($0.topic) } }

    /// „Später“: Ruhe bis zum nächsten Update.
    func hintLater(_ g: SetupGap) { mute { setupLater.insert(g.topic) } }
    /// „Nicht mehr zeigen“: dauerhaft; in den Einstellungen bleibt der Punkt sichtbar.
    func hintNever(_ g: SetupGap) { mute { setupNever.insert(g.topic) } }
    private func mute(_ change: () -> Void) {
        withAnimation(Motion.content) { change(); hintForced = false }
        if !gapsTest { saveMutes?() }
    }

    /// Ein Punkt ist erledigt: Haken an Ort und Stelle (oder als Kurz-Hinweis, wenn die Insel zu ist), dann verschwindet er.
    func gapSolved(_ g: SetupGap) {
        guard gaps.contains(g), !gapsDone.contains(g) else { return }
        log("Einrichtung: \(g.solved)")
        if mode == .compact {
            gaps.removeAll { $0 == g }
            land(g.solved, "", at: .peek)
            return
        }
        withAnimation(Motion.fade) { _ = gapsDone.insert(g) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.leaveTime + Landed.fadeIn + Landed.stand) { [weak self] in
            guard let self else { return }
            withAnimation(Motion.content) { self.gaps.removeAll { $0 == g } }
            // Der Haken gilt, bis nichts mehr davon zu sehen ist; sonst schiene beim Ausblenden der alte Text wieder durch.
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.duration) { [weak self] in self?.gapsDone.remove(g) }
            if self.cardGaps.isEmpty, self.mode == .peek, self.peekNotice?.card == Self.setupCard { self.dismissPeek() }
        }
    }

    static func setupNotice() -> Notice {
        Notice(kind: .info, appName: "Lotse", title: L("Lotse ist aktualisiert", "Lotse has been updated"), body: "", card: setupCard, hold: 60)
    }
}

// MARK: - Beobachter

/// Hält die Liste aktuell und zeigt die Karte genau einmal je Update. `tick` ruft der Fünf-Sekunden-Takt der Einrichtung.
final class SetupWatcher {
    private let model: IslandModel
    private let snap: WindowSnap
    private let store: UserDefaults
    private let build: String
    private let born = Date()
    private var cardDue = false
    /// Themen, um die sich die Person in diesem Lauf gekümmert hat: Nur dafür gibt es den Haken.
    private var asked = Set<String>()
    private var promptedAX = false
    /// Erst nach ein paar Sekunden steht fest, was wirklich fehlt (Mitteilungen und Kalender lesen nebenher).
    var settle: TimeInterval = 6

    init(model: IslandModel, snap: WindowSnap, store: UserDefaults = .standard, onboarded: Bool = OnboardingWindow.done,
         build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1",
         signature: String? = SetupWatcher.signature()) {
        self.model = model; self.snap = snap; self.store = store; self.build = build
        // Wer Lotse gerade zum ersten Mal startet, hat den Assistenten vor sich und braucht keine Karte.
        if onboarded { cardDue = store.string(forKey: "setupCardBuild") != build } else { store.set(build, forKey: "setupCardBuild") }
        if let signature {
            if let old = store.string(forKey: "setupSignature"), old != signature {
                store.set(true, forKey: "setupRelearn")
                log("Einrichtung: Signatur hat sich geändert, Freigaben müssen neu gesetzt werden")
            }
            store.set(signature, forKey: "setupSignature")
        }
        model.setupRelearn = store.bool(forKey: "setupRelearn")
        model.setupNever = Set(store.stringArray(forKey: "setupNever") ?? [])
        let later = store.dictionary(forKey: "setupLater") as? [String: String] ?? [:]
        model.setupLater = Set(later.filter { $0.value == build }.keys)
        model.saveMutes = { [weak self] in self?.save() }
        model.fixGap = { [weak self] in self?.fix($0) }
    }

    private func save() {
        store.set(Dictionary(uniqueKeysWithValues: model.setupLater.map { ($0, build) }), forKey: "setupLater")
        store.set(model.setupNever.sorted(), forKey: "setupNever")
    }

    func tick(_ status: SetupStatus, uses: SetupUses? = nil, onboarded: Bool = OnboardingWindow.done) {
        guard !model.gapsTest, onboarded else { return }
        var next = SetupGap.open(status, uses: uses ?? .read(model: model, snap: snap))
        // Zugriff da, Kalender noch nicht gelesen: abwarten, sonst käme „verbunden“ vor „kein Konto gefunden“.
        if status.calendar == .fullAccess, status.calendars == nil, let old = model.calendarGap { next.append(old) }
        let topics = Set(next.map(\.topic))
        for g in model.gaps where !topics.contains(g.topic) && !model.gapsDone.contains(g) && asked.remove(g.topic) != nil { model.gapSolved(g) }
        next += model.gapsDone.filter { model.gaps.contains($0) && !next.contains($0) }
        next.sort { SetupGap.allCases.firstIndex(of: $0)! < SetupGap.allCases.firstIndex(of: $1)! }
        if next != model.gaps { withAnimation(Motion.content) { model.gaps = next } }

        guard Date().timeIntervalSince(born) >= settle else { return }
        if model.setupRelearn, !next.contains(where: \.isGrant) { model.setupRelearn = false; store.set(false, forKey: "setupRelearn") }
        guard cardDue, !(status.calendar == .fullAccess && status.calendars == nil) else { return }
        if model.cardGaps.isEmpty { cardShown(); return }
        // Nicht dazwischenreden: Die Karte wartet, bis die Insel ruht und niemand im Call ist oder den Bildschirm teilt.
        guard model.mode == .compact, model.asks.isEmpty, !model.discreet, !model.inCall, !model.sharing, model.peekGate == nil else { return }
        cardShown()
        log("Einrichtung: Karte nach dem Update, offen: \(model.cardGaps.map(\.rawValue).joined(separator: ", "))")
        model.post(IslandModel.setupNotice())
    }

    private func cardShown() { cardDue = false; store.set(build, forKey: "setupCardBuild") }

    /// Nach einem Klick: Erst jetzt darf macOS fragen.
    private func fix(_ g: SetupGap) {
        asked.insert(g.topic)
        switch g {
        case .calendar: model.requestCalendar?()
        case .hooks:
            do { try ClaudeHooks.install(); if ClaudeHooks.state() == .connected { asked.remove(g.topic); model.gapSolved(g) } }
            catch { log("Einrichtung: Verbinden mit Claude ging nicht"); model.openSetup?() }
        case .accessibility where !promptedAX && !model.setupRelearn:
            // Der Dialog von macOS trägt Lotse in die Liste ein und führt selbst in die Systemeinstellungen.
            promptedAX = true; snap.askPermission()
        default: if let url = g.settingsURL { NSWorkspace.shared.open(url) }
        }
    }

    /// Woran macOS Lotse wiedererkennt. Ändert sich die Regel (anderes oder kein Zertifikat), gelten alte Freigaben nicht mehr.
    static func signature() -> String? {
        var code: SecCode?, fixed: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &fixed) == errSecSuccess, let fixed,
              SecCodeCopyDesignatedRequirement(fixed, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }
}

// MARK: - Karte nach dem Update

struct SetupCardView: View {
    @ObservedObject var model: IslandModel
    /// Gleich breite Knöpfe untereinander.
    static let buttonWidth: CGFloat = 92
    static let limit = 3

    private var heading: String {
        let n = model.cardGaps.filter { !model.gapsDone.contains($0) }.count
        if n == 0 { return L("Alles eingerichtet", "Everything is set up") }
        let word = ["", L("Ein", "One"), L("Zwei", "Two"), L("Drei", "Three"), L("Vier", "Four")]
        return n == 1 ? L("Ein Punkt fehlt noch", "One item is still missing") : L("\(n < word.count ? word[n] : "\(n)") Punkte fehlen noch", "\(n < word.count ? word[n] : "\(n)") items are still missing")
    }

    var body: some View {
        let list = Array(model.cardGaps.prefix(Self.limit)), more = model.cardGaps.count - list.count
        HStack(alignment: .top, spacing: 23) {
            // Ohne Korona: Gelb am Ring hieße hier „Claude braucht dich“, und die Karte hat mit dem Limit nichts zu tun.
            LensRing(state: .idle).environment(\.sea, 0).padding(.top, 3.5)
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .leading) {
                    FitLine(heading).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).id(heading).transition(Motion.swap)
                }
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element) { i, g in
                        VStack(spacing: 0) {
                            if i > 0 { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 28).padding(.vertical, 8) }
                            row(g, primary: i == 0)
                        }
                        // Die erledigte Zeile ist weg, bevor die nächste über ihren Platz wandert.
                        .transition(Motion.follow)
                    }
                }
                HStack(spacing: 8) {
                    FitLine(more > 0 ? L("\(more) weiterer Punkt in den Einstellungen", "\(more) more in the settings") : L("Jederzeit in den Einstellungen", "Any time in the settings"))
                        .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
                    Spacer(minLength: 8)
                    Button(L("Später", "Later")) { model.dismissPeek() }.buttonStyle(CapsuleStyle(compact: true, fill: true)).frame(width: Self.buttonWidth)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Raster.side).padding(.top, Raster.textTop).padding(.bottom, Raster.edge)
    }

    private func row(_ g: SetupGap, primary: Bool) -> some View {
        let done = model.gapsDone.contains(g)
        return HStack(spacing: 12) {
            Image(systemName: g.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.soft).frame(width: 16)
            VStack(alignment: .leading, spacing: 4) {
                FitLine(g.what).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text)
                // Neben dem Haken steht nie mehr, was fehlte.
                ZStack(alignment: .leading) {
                    FitLine(g.why).modifier(Leaves(done: done))
                    if done { FitLine(g.solved).transition(Motion.swap) }
                }
                .font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            SetupAction(model: model, gap: g, primary: primary, width: Self.buttonWidth)
        }
    }
}

/// Was dem Haken weicht: hält unsichtbar seinen Platz und ist weg, bevor die Bestätigung kommt (`Motion.swap`).
private struct Leaves: ViewModifier {
    var done: Bool
    func body(content: Content) -> some View {
        content.opacity(done ? 0 : 1).animation(Motion.leave, value: done).accessibilityHidden(done)
    }
}

/// Der Knopf eines Punkts; ist er erledigt, steht dort der Haken, bündig mit der rechten Kante der Knöpfe.
struct SetupAction: View {
    @ObservedObject var model: IslandModel
    let gap: SetupGap
    var primary = true
    var width: CGFloat
    var body: some View {
        let done = model.gapsDone.contains(gap)
        ZStack(alignment: .trailing) {
            Button { model.fixGap?(gap) } label: { FitLine(gap.button) }.buttonStyle(CapsuleStyle(primary: primary, compact: true, fill: true))
                .disabled(done).modifier(Leaves(done: done))
            if done {
                Circle().fill(Theme.accent).frame(width: 24, height: 24)
                    .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onIce))
                    .transition(Motion.swap).accessibilityElement().accessibilityLabel(gap.solved)
            }
        }
        .frame(width: width)
    }
}

// MARK: - Sprechblase im Überblick

/// Wo Datums-Kachel und Platz der Sprechblase liegen.
enum HintSpot: Hashable { case date, slot }
struct HintAnchors: PreferenceKey {
    static let defaultValue: [HintSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [HintSpot: Anchor<CGRect>], nextValue: () -> [HintSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Karte mit Pfeil nach oben. Der Pfeil ragt in den Abstand zur Kachel darüber und berührt sie nicht.
struct BubbleShape: InsettableShape {
    static let arrow = CGSize(width: 14, height: 6)
    /// Mitte des Pfeils, gemessen vom linken Rand; nil = ohne Pfeil.
    var tip: CGFloat?
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> BubbleShape { var s = self; s.inset += amount; return s }
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset), radius = max(0, Raster.cardRadius - inset)
        let card = Path(roundedRect: r, cornerRadius: radius, style: .continuous)
        return tip == nil ? card : card.union(arrow(in: rect))
    }
    /// Nur der Pfeil. `open`: ohne Unterkante, zum Nachziehen seiner beiden Seiten.
    func arrow(in rect: CGRect, open: Bool = false) -> Path {
        guard let tip else { return Path() }
        let r = rect.insetBy(dx: inset, dy: inset), radius = max(0, Raster.cardRadius - inset)
        let w = Self.arrow.width / 2, x = min(max(rect.minX + tip, r.minX + radius + w), r.maxX - radius - w), top = r.minY - Self.arrow.height
        var p = Path()
        if open { p.move(to: CGPoint(x: x - w, y: r.minY)) } else { p.move(to: CGPoint(x: x - w, y: r.minY + 1)); p.addLine(to: CGPoint(x: x - w, y: r.minY)) }
        p.addQuadCurve(to: CGPoint(x: x - 1.5, y: top + 1), control: CGPoint(x: x - w / 2, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: x + 1.5, y: top + 1), control: CGPoint(x: x, y: top - 0.5))
        p.addQuadCurve(to: CGPoint(x: x + w, y: r.minY), control: CGPoint(x: x + w / 2, y: r.minY))
        if !open { p.addLine(to: CGPoint(x: x + w, y: r.minY + 1)); p.closeSubpath() }
        return p
    }
}

/// Der Pfeil ist nur 6 pt hoch und ginge mit dem Licht der Karte auf der dunklen Insel unter: Er bekommt mehr davon,
/// Fläche und Seiten, die Karte selbst nicht. Es läuft zum Fuß hin aus, damit er aus ihrer Kante wächst.
private struct ArrowLight: View {
    var tip: CGFloat?
    var body: some View {
        if tip != nil, !LayoutProbe.active {
            Canvas { c, size in
                // Die Zeichenfläche beginnt über der Karte, damit der Pfeil hineinpasst.
                let card = CGRect(x: 0, y: BubbleShape.arrow.height, width: size.width, height: size.height - BubbleShape.arrow.height)
                func light(_ top: Double) -> GraphicsContext.Shading {
                    .linearGradient(Gradient(colors: [.white.opacity(top), .white.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: card.minY + 1))
                }
                var above = c
                above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: card.minY)))
                above.fill(BubbleShape(tip: tip).arrow(in: card), with: light(0.14))
                c.stroke(BubbleShape(tip: tip, inset: 0.5).arrow(in: card, open: true), with: light(0.24), lineWidth: 1)
            }
            .padding(.top, -BubbleShape.arrow.height)
            .allowsHitTesting(false)
        }
    }
}

/// Eine flache Karte unter der Kachelleiste: hat ihren eigenen Platz und verdeckt nichts Klickbares.
struct SetupHint: View {
    @ObservedObject var model: IslandModel
    let gap: SetupGap
    var tip: CGFloat? = nil
    static let buttonWidth: CGFloat = 92

    var body: some View {
        // Rückt nach „Später“ der nächste Punkt nach, bleibt die Karte stehen und nur ihr Inhalt wechselt: erst weg, dann da.
        ZStack { content.id(gap).transition(Motion.swap) }
            .padding(Raster.cardPad)
            .frame(maxWidth: .infinity)
            .modifier(GlassPiece(shape: BubbleShape(tip: tip)))
            .overlay { ArrowLight(tip: tip) }
            .accessibilityElement(children: .contain)
    }

    private var content: some View {
        let done = model.gapsDone.contains(gap)
        return HStack(spacing: 8) {
            // Erledigt: Der alte Text hält unsichtbar die Höhe, die Bestätigung blendet auf der Mittellinie des Hakens ein.
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 4) {
                    FitLine(gap.title).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text)
                    FitLine(gap.todo(relearn: model.setupRelearn)).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.soft)
                }
                .modifier(Leaves(done: done))
                if done {
                    FitLine(gap.solved).font(Theme.font(TypeScale.body, .semibold)).foregroundStyle(Theme.text).transition(Motion.swap)
                }
            }
            Spacer(minLength: 8)
            Group {
                Button(L("Nicht mehr zeigen", "Don’t show again")) { model.hintNever(gap) }
                Button(L("Später", "Later")) { model.hintLater(gap) }
            }
            .buttonStyle(CapsuleStyle(compact: true)).fixedSize().disabled(done).modifier(Leaves(done: done))
            SetupAction(model: model, gap: gap, width: Self.buttonWidth)
        }
    }
}

extension View {
    /// Zeichnet die Sprechblase an ihren freigehaltenen Platz. Beim Aufklappen kommt sie in der Staffelung der Kacheln (`Rise`),
    /// bei offener Insel, sobald ihr Platz da ist (`Motion.follow`).
    func setupHint(_ model: IslandModel) -> some View {
        // Der Punkt wird hier gelesen und hineingereicht: SwiftUI führt den Block unten nur neu aus, wenn sich der Platz oder etwas
        // Mitgegebenes ändert. Las er ihn selbst aus dem Modell, blieb bei gleich großem Platz der alte Punkt stehen.
        let gap = model.hint
        return overlayPreferenceValue(HintAnchors.self) { spots in
            GeometryReader { g in
                if let gap, let slot = spots[.slot].map({ g[$0] }) {
                    SetupHint(model: model, gap: gap, tip: gap.isCalendar ? spots[.date].map { g[$0].midX - slot.minX } : nil)
                        .frame(width: slot.width, height: slot.height)
                        .offset(x: slot.minX, y: slot.minY)
                        .transition(Motion.follow)
                }
            }
            .modifier(Rise(index: 3))
        }
    }
}

// MARK: - Selbsttest

extension SetupGap {
    static func selfTest() -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Einrichtung: \(what)") } }
        // Wartet auf den Zustand, nicht auf die Uhr: Verzögerte Aufrufe kommen bis zu einem Zehntel später, auf vollen Rechnern noch mehr.
        func wait(_ until: () -> Bool) {
            let end = Date().addingTimeInterval(10)
            while !until(), Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        }
        var all = SetupStatus()
        all.hooks = .connected; all.claudeCode = true; all.calendar = .fullAccess; all.calendars = 2; all.notices = true; all.accessibility = true
        let uses = SetupUses()
        func gaps(_ change: (inout SetupStatus) -> Void) -> [SetupGap] { var s = all; change(&s); return open(s, uses: uses) }
        check(gaps { _ in }.isEmpty, "alles erteilt, trotzdem ein Hinweis")
        check(gaps { $0.accessibility = false } == [.accessibility], "Bedienungshilfen")
        check(gaps { $0.calendar = .notDetermined } == [.calendar], "Kalender nie gefragt")
        check(gaps { $0.calendar = .denied } == [.calendarDenied] && gaps { $0.calendar = .writeOnly } == [.calendarDenied], "Kalender gesperrt")
        check(gaps { $0.calendars = 0 } == [.calendarEmpty], "kein Kalenderkonto")
        check(gaps { $0.calendars = nil }.isEmpty, "Kalender noch nicht gelesen ist kein fehlendes Konto")
        check(gaps { $0.notices = false } == [.notices], "Festplattenvollzugriff")
        check(gaps { $0.hooks = .partial } == [.hooks] && gaps { $0.hooks = .missing; $0.claudeCode = false }.isEmpty, "Claude-Hooks")
        check(open(SetupStatus(), uses: SetupUses(dock: false, snap: false, calendar: false, notices: false)).isEmpty, "abgeschaltete Funktion meldet sich")

        // Eigener Speicher, damit der Test die echten Einstellungen nicht anfasst.
        let suite = "local.lotse.selftest.setup.\(getpid())"
        guard let store = UserDefaults(suiteName: suite) else { return bad + ["Einrichtung: kein Testspeicher"] }
        store.removePersistentDomain(forName: suite)
        defer { store.removePersistentDomain(forName: suite) }
        let snap = WindowSnap()
        func start(_ build: String, onboarded: Bool = true, signature: String = "a") -> (IslandModel, SetupWatcher) {
            let m = IslandModel(persist: false)
            let w = SetupWatcher(model: m, snap: snap, store: store, onboarded: onboarded, build: build, signature: signature)
            w.settle = 0
            return (m, w)
        }
        var open2 = all; open2.calendar = .denied; open2.accessibility = false
        func tick(_ w: SetupWatcher, _ s: SetupStatus) { w.tick(s, uses: uses, onboarded: true) }

        var (m, w) = start("1", onboarded: false)
        tick(w, open2)
        check(m.mode == .compact && m.gaps.count == 2, "erste Einrichtung zeigt eine Karte")
        (m, w) = start("2"); tick(w, open2)
        check(m.mode == .peek && m.peekNotice?.card == IslandModel.setupCard, "Update zeigt keine Karte")
        m.dismissPeek(); tick(w, open2)
        check(m.mode == .compact, "Karte kommt in einem Lauf zweimal")
        (m, w) = start("2"); tick(w, open2)
        check(m.mode == .compact, "Karte kommt beim Neustart derselben Fassung noch einmal")
        (m, w) = start("3"); tick(w, all)
        check(m.mode == .compact && m.gaps.isEmpty, "Update ohne offene Punkte zeigt etwas")
        (m, w) = start("4"); m.inCall = true; tick(w, open2)
        check(m.mode == .compact && m.hint == nil, "Hinweis im Call")
        m.inCall = false; tick(w, open2)
        check(m.mode == .peek, "Karte kommt nach dem Call nicht nach")

        // Sprechblase: eine auf einmal, „Später“ bis zum nächsten Update, „Nicht mehr zeigen“ dauerhaft.
        m.dismissPeek()
        check(m.hint == .accessibility, "falsche Reihenfolge der Hinweise")
        m.hintLater(.accessibility)
        check(m.hint == .calendarDenied, "nach „Später“ folgt nicht der nächste Punkt")
        m.hintNever(.calendarDenied)
        check(m.hint == nil && m.cardGaps == [.accessibility], "„Nicht mehr zeigen“ wirkt nicht")
        m.toggleWeek()
        check(m.hint == .calendarDenied && !m.showWeek, "Datums-Kachel öffnet ohne Kalender die leere Woche")
        m.toggleWeek()
        check(m.hint == nil && !m.showWeek, "zweiter Klick auf die Datums-Kachel schließt die Sprechblase nicht")
        (m, w) = start("4"); tick(w, open2)
        check(m.hint == nil, "„Später“ gilt nach einem Neustart nicht mehr")
        (m, w) = start("5"); tick(w, open2); m.dismissPeek()
        check(m.hint == .accessibility, "„Später“ überdauert das Update oder „Nicht mehr zeigen“ nicht")
        m.asks = [PermissionAsk(id: "s", sessionID: "s", project: "Probe", tool: "Bash", detail: "ls")]
        check(m.hint == nil, "Hinweis während einer Rückfrage")
        m.asks = []

        // Erledigt: Haken an Ort und Stelle, dann weg.
        m.mode = .expanded; m.gapSolved(.accessibility)
        check(m.gapsDone == [.accessibility] && m.hint == .accessibility, "kein Haken nach dem Freigeben")
        wait { !m.gaps.contains(.accessibility) }
        check(!m.gaps.contains(.accessibility) && m.gapsDone == [.accessibility], "Haken verschwindet vor der Sprechblase")
        tick(w, { var s = open2; s.accessibility = true; return s }())
        check(!m.gaps.contains(.accessibility), "erledigter Punkt kommt beim Ausblenden zurück")
        wait { m.gapsDone.isEmpty }
        check(!m.gaps.contains(.accessibility) && m.gapsDone.isEmpty, "Hinweis bleibt nach dem Freigeben stehen")

        // Andere Signatur: alte Freigaben gelten nicht mehr, bis wieder alles erteilt ist.
        (m, w) = start("6", signature: "b"); tick(w, open2)
        check(m.setupRelearn, "geänderte Signatur nicht erkannt")
        tick(w, all)
        check(!m.setupRelearn && !start("6", signature: "b").0.setupRelearn, "Signatur-Hinweis bleibt nach dem Freigeben")
        return bad
    }
}
