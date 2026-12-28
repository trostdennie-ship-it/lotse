import AppKit
import SwiftUI

/// Selbsttest für Nachrichten an die laufende Session: Postfach, Hook-Skript, Zustände, Dateizählung, Karte.
@MainActor enum MessageCheck {
    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Nachricht: \(what)") } }
        func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("lotse-nachricht-\(UUID().uuidString)")
        let base = home.appendingPathComponent("Library/Application Support/Lotse"), events = base.appendingPathComponent("events"), bin = home.appendingPathComponent("bin")
        defer { try? fm.removeItem(at: home) }
        try? fm.createDirectory(at: events, withIntermediateDirectories: true)
        try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
        func running(_ yes: Bool) {
            let u = bin.appendingPathComponent("pgrep")
            try? "#!/bin/sh\nexit \(yes ? 0 : 1)\n".write(to: u, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        running(true)
        let box = Mailbox(dir: base.appendingPathComponent("messages"))
        let sid = UUID().uuidString.lowercased(), other = UUID().uuidString.lowercased(), p1 = UUID().uuidString.lowercased(), p2 = UUID().uuidString.lowercased()
        func rights(_ u: URL) -> Int { ((try? fm.attributesOfItem(atPath: u.path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0 }
        func files() -> [String] { (try? fm.contentsOfDirectory(atPath: box.dir.path)) ?? [] }
        let slot = box.dir.appendingPathComponent(sid + ".msg")

        /// Ein Aufruf des Hooks: was Claude bekommt und was Lotse gemeldet wird.
        func start(_ event: String, _ extra: [String: Any] = [:], session: String? = nil, prompt: String? = nil, ready: Bool = false) -> (Process, Pipe) {
            let j = ["hook_event_name": event, "session_id": session ?? sid, "prompt_id": prompt ?? p1, "tool_name": "Bash", "tool_response": "GEHEIM"].merging(extra) { $1 }
            let p = Process(), input = Pipe(), output = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", HookScripts.message, "claude-message.sh"] + (ready ? ["ready"] : [])
            p.environment = ["HOME": home.path, "PATH": bin.path + ":/usr/bin:/bin"]
            p.standardInput = input; p.standardOutput = output
            signal(SIGPIPE, SIG_IGN)      // endet der Hook, ohne zu lesen, darf das den Test nicht beenden
            guard (try? p.run()) != nil else { return (p, output) }
            try? input.fileHandleForWriting.write(contentsOf: (try? JSONSerialization.data(withJSONObject: j)) ?? Data())
            try? input.fileHandleForWriting.close()
            return (p, output)
        }
        func finish(_ r: (Process, Pipe)) -> [String: Any]? {
            let d = r.1.fileHandleForReading.readDataToEndOfFile(); r.0.waitUntilExit()
            if r.0.terminationStatus != 0 { out.append("Nachricht: Hook endet mit \(r.0.terminationStatus)") }
            return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        }
        func told() -> [[String: Any]] {
            ((try? fm.contentsOfDirectory(atPath: events.path)) ?? []).sorted().compactMap { n in
                let u = events.appendingPathComponent(n); defer { try? fm.removeItem(at: u) }
                if rights(u) != 0o600 { out.append("Nachricht: Meldung mit Rechten \(String(rights(u), radix: 8))") }
                guard let d = try? Data(contentsOf: u) else { return nil }
                if String(decoding: d, as: UTF8.self).contains("dunklere") { out.append("Nachricht: Text steht in der Meldung an Lotse") }
                return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            }
        }
        func given(_ r: [String: Any]?) -> String? { (r?["reason"] ?? (r?["hookSpecificOutput"] as? [String: Any])?["additionalContext"]) as? String }
        let text = "Nimm das „dunklere“ Blau \\n $(touch x) `y` 🎨"
        func note(_ t: String? = nil, prompt: String? = nil, session: String? = nil) -> SessionNote {
            SessionNote(id: UUID().uuidString, sessionID: session ?? sid, promptID: prompt ?? p1, text: t ?? text)
        }

        // Postfach
        check(box.put(note()) && rights(box.dir) == 0o700 && rights(slot) == 0o600 && files() == [sid + ".msg"], "Ordner oder Datei mit falschen Rechten")
        check(!box.put(note(session: "../" + sid)) && !box.put(note(prompt: "x")) && !box.put(note(String(repeating: "x", count: 1001))) && !box.put(note("a\nb")), "Postfach nimmt Ungültiges an")
        check(box.withdraw(sid) && !box.withdraw(sid) && files().isEmpty, "Zurückziehen")

        // Zustellung
        _ = finish(start("PostToolUse")); check(told().isEmpty, "leeres Postfach meldet etwas")
        let n = note(); _ = box.put(n)
        check(given(finish(start("PostToolUse", ["agent_id": "u1"]))) == nil && given(finish(start("PostToolUse", session: other))) == nil
            && given(finish(start("PostToolUse", session: "../" + sid))) == nil && given(finish(start("PreToolUse"))) == nil
            && given(finish(start("PostToolUse", ["cursor_version": "3"]))) == nil && box.waits(sid) && told().isEmpty, "Unteragent, fremde Session oder fremdes Werkzeug holt sie ab")
        let got = finish(start("PostToolUse")), t = told()
        check(given(got)?.hasSuffix("Chat:\n\n" + text) == true && (got?["hookSpecificOutput"] as? [String: Any])?["hookEventName"] as? String == "PostToolUse", "Text kommt nicht unverändert an")
        check(t.count == 1 && t[0]["hook_event_name"] as? String == "MessageGot" && t[0]["message_id"] as? String == n.id && files().isEmpty, "Quittung fehlt oder Datei bleibt liegen")
        check(finish(start("PostToolUse")) == nil && told().isEmpty, "kommt zweimal an")
        _ = box.put(note()); let end = finish(start("Stop"))
        check(end?["decision"] as? String == "block" && given(end) != nil && told().first?["at"] as? String == "Stop", "am Ende abgeholt: Claude arbeitet nicht weiter")
        _ = box.put(note()); check(given(finish(start("PostToolUseFailure"))) != nil && told().count == 1, "nach einem fehlgeschlagenen Werkzeug")
        // Vier Werkzeuge zugleich: genau eins bekommt sie.
        for _ in 0..<5 {
            _ = box.put(note())
            check((0..<4).map { _ in start("PostToolUse") }.map(finish).compactMap(given).count == 1 && told().count == 1, "gleichzeitige Werkzeuge: nicht genau einmal")
        }
        // Verworfen: falscher Auftrag, abgelaufen, zu weit in der Zukunft, zu groß, Verweis, ohne Lotse.
        _ = box.put(note(prompt: p2)); check(finish(start("PostToolUse")) == nil && told().first?["hook_event_name"] as? String == "MessageLost" && files().isEmpty, "Nachricht für einen anderen Auftrag wird zugestellt")
        for (offset, why) in [(-Mailbox.lifetime - 5, "abgelaufen"), (3600.0, "Ablauf zu weit in der Zukunft")] {
            _ = box.put(note(), now: Date().addingTimeInterval(offset)); check(finish(start("PostToolUse")) == nil && told().count == 1 && files().isEmpty, why)
        }
        try? String(repeating: "x", count: 20_000).write(to: slot, atomically: true, encoding: .utf8)
        check(finish(start("PostToolUse")) == nil && files().isEmpty, "übergroße Datei")
        let aside = home.appendingPathComponent("aside.json"); _ = box.put(note()); try? fm.moveItem(at: slot, to: aside)
        try? fm.createSymbolicLink(at: slot, withDestinationURL: aside)
        check(finish(start("PostToolUse")) == nil && fm.fileExists(atPath: aside.path), "folgt einem Verweis"); try? fm.removeItem(at: slot)
        running(false); _ = box.put(note()); check(finish(start("PostToolUse")) == nil && files().isEmpty, "ohne Lotse zugestellt")
        _ = finish(start("UserPromptSubmit", ready: true)); check(told().isEmpty, "meldet sich ohne Lotse"); running(true)
        _ = finish(start("UserPromptSubmit", ready: true)); let r = told()
        check(r.count == 1 && r[0]["hook_event_name"] as? String == "MessageReady" && r[0]["prompt_id"] as? String == p1, "Session meldet sich nicht")
        // Ein Verweis statt des Ordners: weder schreiben noch lesen.
        try? fm.removeItem(at: box.dir); try? fm.createDirectory(at: home.appendingPathComponent("fremd"), withIntermediateDirectories: true)
        try? fm.createSymbolicLink(at: box.dir, withDestinationURL: home.appendingPathComponent("fremd"))
        check(!box.put(note()), "schreibt durch einen Ordner-Verweis"); try? fm.removeItem(at: box.dir)

        // Zustände im Modell, mit dem echten Skript dazwischen
        var m = IslandModel(persist: false), source = ClaudeSource(model: m), released = 0, taken = 0
        func send(_ e: String, _ extra: [String: Any] = [:], prompt: String? = nil) {
            source.inject(["hook_event_name": e, "session_id": sid, "prompt_id": prompt ?? p1, "cwd": "/tmp/probe"].merging(extra) { $1 }, file: "n")
        }
        func fresh(ready: Bool = true) {
            m = IslandModel(persist: false); source = ClaudeSource(model: m); source.mailbox = box; source.stopGrace = 0.2; box.clear(); source.connect()
            released = 0; taken = 0; m.releaseKeyboard = { released += 1 }; m.takeKeyboard = { taken += 1 }
            m.mode = .expanded; m.tab = .home
            send("UserPromptSubmit"); if ready { send("MessageReady") }
        }
        func deliver(_ e: String) { _ = finish(start(e)); for j in told() { source.inject(j, file: "n") } }
        func type(_ s: String) { m.openMessage(sid); m.setDraft(sid, s); m.sendMessage(sid) }
        var state: SessionNote.State? { m.sessionNotes[sid]?.state }

        fresh(ready: false); check(m.sessions.first.map { m.canMessage($0) } == false, "Knopf ohne Meldung der Session")
        m.openMessage(sid); check(m.messageOpen == nil, "Feld ohne Meldung der Session")
        fresh(); m.openMessage(sid); check(m.messageFieldShown && m.wantsKeyboard && taken == 1, "Feld geht nicht auf oder bekommt keine Tastatur")
        m.setDraft(sid, "halb"); m.pressEscape(); check(m.messageOpen == nil && !m.wantsKeyboard && released == 1 && m.messageDrafts[sid] == "halb", "Esc")
        m.openMessage(sid); m.mode = .compact; check(m.messageOpen == nil && released == 2 && m.messageDrafts[sid] == "halb", "Zuklappen verliert den Text oder behält die Tastatur")
        m.mode = .expanded; m.openMessage(sid); m.asks = [PermissionAsk(id: "x", sessionID: "y", project: "P", tool: "Bash", detail: "ls")]
        m.checkMessageField(); check(m.messageOpen == nil && released == 3 && m.messageDrafts[sid] == "halb", "Freigabe nimmt den Platz, Tastatur bleibt")
        m.asks = []; m.openMessage(sid); m.setDraft(sid, "  "); m.sendMessage(sid); check(m.messageOpen == sid && state == nil, "leere Nachricht geht ab")
        m.inCall = true; m.checkMessageField(); check(m.messageOpen == nil && !m.canMessage(m.sessions[0]), "Feld in der Besprechung"); m.inCall = false

        fresh(); type(text); check(state == .sent && box.waits(sid) && m.messageOpen == nil && m.messageDrafts[sid] == nil, "Absenden")
        send("PostToolUse", ["tool_name": "Bash"]); check(state == .sent, "„Angekommen“ ohne Quittung")
        source.inject(["hook_event_name": "MessageGot", "session_id": sid, "message_id": UUID().uuidString], file: "n"); check(state == .sent, "fremde Quittung zählt")
        deliver("PostToolUse"); check(state == .arrived && !box.waits(sid), "Quittung kommt nicht an")
        spin(4.5); check(state == nil, "„Angekommen“ bleibt stehen")

        fresh(); type(text); send("Stop"); check(state == .sent && m.sessions[0].status == .working, "„Fertig“ wartet nicht auf die Quittung")
        deliver("Stop"); spin(0.3); check(state == .arrived && m.sessions[0].status == .working, "am Ende abgeholt, trotzdem fertig")
        send("Stop"); check(m.sessions[0].status == .done, "zweites Ende fehlt")
        fresh(); type(text); deliver("Stop"); send("Stop"); check(state == .arrived && m.sessions[0].status == .working, "Quittung vor dem Ende")
        fresh(); type(text); send("Stop"); spin(0.4)
        check(state == .lost && m.sessions[0].status == .done && !box.waits(sid) && m.sessionNotes[sid]?.text == text, "Ende ohne Abholung")
        fresh(); type(text); send("SessionEnd"); check(state == .lost && !box.waits(sid) && m.sessionNotes[sid]?.text == text, "Session beendet")
        fresh(); type(text); send("UserPromptSubmit", prompt: p2); check(state == .lost && !box.waits(sid), "Abbruch und neuer Auftrag")
        send("MessageReady", prompt: p2); type(text); check(state == .sent && m.sessionNotes[sid]?.promptID == p2, "Nachricht im neuen Auftrag"); send("UserPromptSubmit", prompt: p2)
        check(state == .sent, "Nachschieben im selben Auftrag verwirft sie")
        source.checkMessages(now: Date().addingTimeInterval(Mailbox.lifetime + 1)); check(state == .lost && !box.waits(sid), "Ablauf")
        fresh(); type(text); try? fm.removeItem(at: slot); source.checkMessages(); check(state == .sent, "zu früh aufgegeben"); source.checkMessages(); check(state == .lost, "ohne Quittung bleibt sie unterwegs")
        fresh(); m.deliver = { _ in false }; type(text); check(state == .lost, "nicht abgelegt, trotzdem unterwegs"); m.dismissLostMessage(sid); check(state == nil, "Meldung schließen")

        // Dateien zählen
        func edit(_ tool: String, _ path: String, _ event: String = "PostToolUse", prompt: String? = nil) { send(event, ["tool_name": tool, "tool_input": [tool == "NotebookEdit" ? "notebook_path" : "file_path": path]], prompt: prompt) }
        fresh(); edit("Edit", "/w/a.html"); edit("Write", "/w/a.html"); edit("MultiEdit", "/w/./b.css"); edit("Write", "/w/b.css"); edit("NotebookEdit", "/w/c.ipynb")
        edit("Edit", "/w/d", "PostToolUseFailure"); edit("Edit", "/w/e", "PreToolUse"); edit("Read", "/w/f"); send("Stop"); edit("Edit", "/w/spaet.txt")
        check(m.sessions[0].changed == ["/w/a.html", "/w/b.css", "/w/c.ipynb", "/w/spaet.txt"], "Dateizählung \(m.sessions[0].changed)")
        send("UserPromptSubmit", prompt: p2); edit("Edit", "/w/alt.txt"); check(m.sessions[0].changed.isEmpty, "Zählung beginnt nicht neu")
        let seven = (1...7).map { "/w/\($0).txt" }
        check(ChangedFiles.names(seven, showing: 3) == "1.txt, 2.txt, 3.txt +4" && ChangedFiles.names(["/w/a"], showing: 1) == "a" && ChangedFiles.count(1) == L("1 Datei geändert", "1 file changed"), "Text der Dateizeile")

        return out + heights() + times() + focus(sid, p1)
    }

    /// Kein Zustand darf die Karte höher, niedriger oder schmaler machen.
    private static func heights() -> [String] {
        func size(_ mode: String) -> CGSize {
            let (m, _) = Demo.build(mode: mode, notch: true)
            let h = NSHostingView(rootView: HomeView(model: m).frame(width: 720)); return h.fittingSize
        }
        var out: [String] = []
        for (rest, others) in [("home-work", ["message-ruhe", "message-text", "message-unterwegs", "message-angekommen", "message-verloren"]),
                               ("message-ruhe-ohneschritt", ["message-text-ohneschritt", "message-unterwegs-ohneschritt", "message-verloren-ohneschritt"]),
                               ("message-ruhe-bahn", ["message-text-bahn", "message-unterwegs-bahn", "message-angekommen-bahn"])] {
            let want = size(rest)
            for o in others where size(o) != want { out.append("Nachricht: \(o) ist \(size(o)) statt \(want)") }
        }
        MessageField.drawn = false
        return out
    }

    /// Eine lange Zusammenfassung kürzt sich selbst; die Zeit rechts bricht nie um, mit und ohne Platz für den Nachrichtenknopf.
    private static func times() -> [String] {
        var out: [String] = []
        func height(_ mode: String, _ change: (IslandModel) -> Void) -> CGFloat {
            let (m, _) = Demo.build(mode: mode, notch: true)
            change(m)
            return NSHostingView(rootView: HomeView(model: m).frame(width: 720)).fittingSize.height
        }
        for button in [true, false] {
            let end = button ? "" : "-ohneknopf"
            let want = height("message-ruhe-bahn" + end) { _ in }
            for age in [0, 9 * 60, 59 * 60, 23 * 3600] as [TimeInterval] {
                let got = height("message-lang-bahn" + end) { m in
                    for i in m.sessions.indices where m.sessions[i].status == .done { m.sessions[i].updated = m.now.addingTimeInterval(-age) }
                }
                if got != want { out.append("Nachricht: Bahn mit langer Zusammenfassung (\(Fmt.ago(Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: age))), \(button ? "mit" : "ohne") Knopf) macht die Karte \(got) statt \(want) hoch") }
            }
        }
        MessageField.drawn = false
        return out
    }

    /// Das Feld in einem lebenden Fenster: Bekommt es den Fokus, und hält der Weg zurück?
    private static func focus(_ sid: String, _ prompt: String) -> [String] {
        MessageField.drawn = false
        let (m, _) = Demo.build(mode: "home-work", notch: false)
        var s = m.sessions[0]; s = ClaudeSession(id: sid, project: s.project, status: .working, message: "", updated: Date()); s.detail = "Probe"; s.promptID = prompt
        m.sessions = [s]
        let p = IslandPanel(); p.setContentSize(NSSize(width: 720, height: 600))
        p.contentView = NSHostingView(rootView: HomeView(model: m).frame(width: 720, height: 600, alignment: .top))
        func editing() -> Bool { (p.firstResponder as? NSTextView)?.isEditable == true }
        func spin() { RunLoop.main.run(until: Date().addingTimeInterval(0.6)) }
        spin(); let before = editing()
        m.releaseKeyboard = { p.makeFirstResponder(nil) }
        m.openMessage(sid); spin(); let open = editing()
        (p.firstResponder as? NSTextView)?.insertText("Hallo", replacementRange: NSRange(location: NSNotFound, length: 0)); spin()
        let draft = m.messageDrafts[sid]
        m.closeMessage(); spin(); let after = editing()
        if CommandLine.arguments.contains("--text-report") { print("Feld im Fenster: vorher \(before), offen \(open), Text \(draft ?? "–"), danach \(after)") }
        return !before && open && draft == "Hallo" && !after ? [] : ["Nachricht: Fokus im Fenster: vorher \(before), offen \(open), Text \(draft ?? "–"), danach \(after)"]
    }
}
