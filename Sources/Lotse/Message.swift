import AppKit
import SwiftUI

/// Eine Nachricht aus der Insel an die laufende Session von Claude Code. Der Weg: Lotse legt sie ins Postfach (`Mailbox`), der Hook
/// `claude-message.sh` holt sie nach dem nächsten Werkzeug ab, gibt sie Claude und quittiert. Erst die Quittung heißt „Angekommen“.
struct SessionNote: Identifiable, Equatable {
    enum State { case sent, arrived, lost }
    let id: String
    let sessionID: String
    /// Der Auftrag, für den sie gedacht ist. In einem späteren wird sie nie zugestellt.
    let promptID: String
    let text: String
    var state = State.sent
    var date = Date()

    static let limit = 1000

    var label: String {
        switch state {
        case .sent: return L("Kommt nach diesem Schritt an", "Arrives after this step")
        case .arrived: return L("Angekommen", "Delivered")
        case .lost: return L("Nicht angekommen", "Not delivered")
        }
    }
}

/// Das Postfach: höchstens eine Datei je Session, nur für dieses Benutzerkonto lesbar, nach kurzer Zeit ungültig.
/// Wer die Datei zuerst wegnimmt, hat sie: der Hook per `mv`, Lotse per `unlink`. Deshalb gilt nie beides, zugestellt und zurückgezogen.
struct Mailbox {
    static let lifetime: TimeInterval = 600
    var dir: URL

    private func file(_ sid: String) -> URL { dir.appendingPathComponent(sid + ".msg") }

    /// Ordner anlegen und prüfen: ein echter Ordner (kein Verweis), der diesem Benutzer gehört, Rechte 0700.
    private func ready() -> Bool {
        var st = stat()
        if lstat(dir.path, &st) != 0 {
            try? FileManager.default.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard mkdir(dir.path, 0o700) == 0, lstat(dir.path, &st) == 0 else { return false }
        }
        guard st.st_mode & S_IFMT == S_IFDIR, st.st_uid == getuid() else { return false }
        return chmod(dir.path, 0o700) == 0
    }

    func put(_ n: SessionNote, now: Date = Date()) -> Bool {
        guard Guard.isUUID(n.sessionID), Guard.isUUID(n.promptID), Guard.isUUID(n.id), Guard.message(n.text) == n.text, ready() else { return false }
        let fields: [String: Any] = ["id": n.id, "session": n.sessionID, "prompt": n.promptID, "text": n.text,
                                     "expires": Int(now.timeIntervalSince1970 + Self.lifetime)]
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return false }
        // Erst vollständig unter anderem Namen, dann in einem Zug an den Platz.
        let temp = dir.appendingPathComponent(n.id + ".tmp")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        let whole = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == data.count
        guard close(fd) == 0, whole, rename(temp.path, file(n.sessionID).path) == 0 else { unlink(temp.path); return false }
        return true
    }

    func waits(_ sid: String) -> Bool { Guard.isUUID(sid) && access(file(sid).path, F_OK) == 0 }
    /// Zurückziehen. `false`: Der Hook hat sie schon, dann entscheidet seine Quittung.
    func withdraw(_ sid: String) -> Bool { Guard.isUUID(sid) && unlink(file(sid).path) == 0 }

    /// Beim Start: Nichts Altes bleibt liegen.
    func clear() {
        guard ready() else { return }
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] { unlink(dir.appendingPathComponent(n).path) }
    }
    /// Reste eines abgebrochenen Hooks dieser Session.
    func sweep(_ sid: String) {
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where n.hasPrefix(sid + ".") && n.hasSuffix(".claim") {
            unlink(dir.appendingPathComponent(n).path)
        }
    }
}

// MARK: - Modell

extension IslandModel {
    /// Nur Claude Code, nur mitten in einem Auftrag und nur, wenn die Session den Hook dafür selbst gemeldet hat.
    /// In der Besprechung gibt es das Feld nicht: Der Text stünde für alle lesbar da.
    func canMessage(_ s: ClaudeSession) -> Bool {
        s.agent == .claude && s.status == .working && !s.promptID.isEmpty && !discreet && sessionNotes[s.id]?.state != .sent
    }

    /// Steht das offene Feld wirklich da? Eine Rückfrage, das Ende der Session oder ein anderer Reiter nehmen ihm den Platz.
    var messageFieldShown: Bool {
        guard let id = messageOpen, mode == .expanded, tab == .home, asks.isEmpty, let s = sessions.first(where: { $0.id == id }) else { return false }
        return canMessage(s) && ClaudeTile.lanes(sessions).prefix(ClaudeTile.maxLanes).contains { $0.id == id }
    }

    func openMessage(_ sid: String) {
        guard let s = sessions.first(where: { $0.id == sid }), canMessage(s) else { return }
        withAnimation(Motion.content) {
            if sessionNotes[sid]?.state == .arrived { sessionNotes[sid] = nil }
            messageOpen = sid
        }
        takeKeyboard?()
    }

    /// Feld zu, Tastatur zurück. Der angefangene Text bleibt für das nächste Mal.
    func closeMessage() {
        guard messageOpen != nil else { return }
        withAnimation(Motion.content) { messageOpen = nil }
        releaseKeyboard?()
    }

    /// Läuft im Takt der Maus-Prüfung: Ist das Feld verschwunden, darf die Insel die Tastatur nicht behalten.
    func checkMessageField() { if messageOpen != nil, !messageFieldShown { closeMessage() } }

    func setDraft(_ sid: String, _ text: String) {
        messageDrafts[sid] = text.isEmpty ? nil : String(String.UnicodeScalarView(text.unicodeScalars.prefix(SessionNote.limit)))
    }

    func sendMessage(_ sid: String) {
        guard messageOpen == sid, messageFieldShown, let s = sessions.first(where: { $0.id == sid }),
              let text = Guard.message(messageDrafts[sid] ?? "") else { return }
        let n = SessionNote(id: UUID().uuidString, sessionID: sid, promptID: s.promptID, text: text)
        messageDrafts[sid] = nil
        withAnimation(Motion.content) {
            messageOpen = nil
            sessionNotes[sid] = n
        }
        releaseKeyboard?()
        if deliver?(n) != true { settleNote(sid, .lost) }
    }

    /// Quittung oder Ende einer Nachricht. „Angekommen“ geht nach ein paar Sekunden von selbst.
    func settleNote(_ sid: String, _ state: SessionNote.State) {
        guard var n = sessionNotes[sid], n.state != state else { return }
        n.state = state; n.date = Date()
        withAnimation(Motion.content) { sessionNotes[sid] = n }
        guard state == .arrived else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.sessionNotes[sid] == n else { return }
            withAnimation(Motion.content) { self.sessionNotes[sid] = nil }
        }
    }

    /// Nicht angekommen: Text in die Zwischenablage, damit ist die Meldung erledigt.
    func copyLostMessage(_ sid: String) {
        guard let n = sessionNotes[sid], n.state == .lost else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(n.text, forType: .string)
        dismissLostMessage(sid)
    }
    func dismissLostMessage(_ sid: String) {
        guard sessionNotes[sid]?.state == .lost else { return }
        withAnimation(Motion.content) { sessionNotes[sid] = nil }
    }
}

// MARK: - Ansichten

/// „● Kommt nach diesem Schritt an · „Text““: Zustand in der Akzentfarbe, der Text blass und hinten gekürzt.
/// In der Besprechung nur der Zustand.
struct MessageLine: View {
    let note: SessionNote
    var hideText = false
    private var tint: Color { note.state == .lost ? Theme.soft : Theme.accent }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // Gleich breiter Platz für Punkt, Haken und Kreuz: Beim Wechsel springt der Text nicht.
            Text(verbatim: "0").font(Theme.font(TypeScale.small)).hidden().frame(width: 10)
                .overlay {
                    switch note.state {
                    case .sent: Circle().fill(tint).frame(width: 6, height: 6)
                    case .arrived: Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(tint)
                    case .lost: Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(tint)
                    }
                }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(note.label).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(tint).fixedSize()
                if !hideText {
                    Text(L(" · „\(note.text)“", " · “\(note.text)”")).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint)
                }
            }
        }
        .lineLimit(1).truncationMode(.tail)
        .accessibilityElement(children: .combine)
    }
}

/// Einzeiliges Eingabefeld, 32 pt hoch. Der Knopf (24) sitzt rundum 4 pt vom Rand, konzentrisch zur Rundung.
struct MessageField: View {
    @ObservedObject var model: IslandModel
    let session: ClaudeSession
    @FocusState private var typing: Bool
    static let height: CGFloat = 32, button: CGFloat = 24
    /// Probebilder zeichnen den Text selbst, weil `ImageRenderer` keine Eingabefelder kann.
    static var drawn = false

    private var draft: String { model.messageDrafts[session.id] ?? "" }
    private var hint: String { L("Nachricht an \(session.project)", "Message \(session.project)") }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if Self.drawn {
                    Text(draft.isEmpty ? hint : draft).foregroundStyle(draft.isEmpty ? Theme.faint : Theme.text)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("", text: Binding(get: { draft }, set: { model.setDraft(session.id, $0) }), prompt: Text(hint).foregroundStyle(Theme.faint))
                        .textFieldStyle(.plain).foregroundStyle(Theme.text).focused($typing)
                        .onSubmit { model.sendMessage(session.id) }
                        .onExitCommand { model.closeMessage() }
                        .accessibilityLabel(hint)
                }
            }
            .font(Theme.font(TypeScale.body))
            Button { model.sendMessage(session.id) } label: {
                Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onIce)
                    .frame(width: Self.button, height: Self.button)
                    .background(Circle().fill(Theme.accent)).contentShape(Circle())
            }
            .buttonStyle(.press)
            .opacity(Guard.message(draft) == nil ? 0.4 : 1)
            .disabled(Guard.message(draft) == nil)
            .help(L("Senden (↩), abbrechen mit Esc", "Send (↩), cancel with Esc"))
            .accessibilityLabel(L("Nachricht senden", "Send message"))
        }
        .padding(.leading, 14).padding(.trailing, (Self.height - Self.button) / 2)
        .frame(height: Self.height)
        .background(Capsule().fill(Color.black.opacity(0.34)))
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1))
        .contentShape(Capsule())
        .onAppear { typing = true }
    }
}

/// „Kopieren“ und ✕ neben einer Nachricht, die nicht ankam.
struct LostActions: View {
    @ObservedObject var model: IslandModel
    let sid: String
    static var copy: String { L("Kopieren", "Copy") }
    static let close = CapsuleStyle.compactHeight
    static var width: CGFloat { MessageButton.width(copy) + 8 + close }

    var body: some View {
        HStack(spacing: 8) {
            Button(Self.copy) { model.copyLostMessage(sid) }.buttonStyle(CapsuleStyle(compact: true))
            Button { model.dismissLostMessage(sid) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.soft)
                    .frame(width: Self.close, height: Self.close).background(GlassFill(shape: Circle())).contentShape(Circle())
            }
            .buttonStyle(.press).accessibilityLabel(L("Meldung schließen", "Dismiss"))
        }
        .fixedSize()
    }
}

enum MessageButton {
    static var title: String { L("Nachricht", "Message") }
    /// Breite der Kapsel, damit der Text daneben genau so viel Platz lässt.
    static func width(_ text: String) -> CGFloat { ceil(Theme.textWidth(text, TypeScale.small)) + 28 }
}

/// Unter dem Ergebnissatz: „3 Dateien geändert · preise.html, preise.css, start.html“. Nur ganze Namen, der Rest als „+4“.
struct ChangedFiles: View {
    let paths: [String]

    static func count(_ n: Int) -> String { n == 1 ? L("1 Datei geändert", "1 file changed") : L("\(n) Dateien geändert", "\(n) files changed") }
    static func names(_ paths: [String], showing k: Int) -> String {
        guard k > 0 else { return "" }
        let names = paths.prefix(k).map { ($0 as NSString).lastPathComponent.filter { c in Guard.isPlain(String(c)) } }.joined(separator: ", ")
        return paths.count > k ? "\(names) +\(paths.count - k)" : names
    }

    var body: some View {
        // Der erste Vorschlag, der ganz passt, gewinnt: Kein Name wird zerschnitten.
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: min(paths.count, 8), through: 0, by: -1)), id: \.self) { line($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.count(paths.count) + ": " + Self.names(paths, showing: 8))
    }

    private func line(_ k: Int) -> some View {
        let names = Self.names(paths, showing: k)
        return HStack(spacing: 0) {
            Text(Self.count(paths.count)).font(Theme.font(TypeScale.small, .medium)).foregroundStyle(Theme.soft)
            if !names.isEmpty { Text(" · " + names).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.faint) }
        }
        .lineLimit(1).fixedSize()
    }
}
