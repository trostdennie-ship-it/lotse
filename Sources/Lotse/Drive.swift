import AppKit
import SwiftUI

// MARK: - Testtreiber in der laufenden App

/// Fährt die laufende Insel von innen, Schritt für Schritt, und schreibt nach jedem Schritt den Zustand (JSON) und ein Bild
/// des eigenen Fensterinhalts nach `~/Library/Application Support/Lotse/e2e/<lauf>/`.
///
/// Ausgelöst über eine Datei im Ereignis-Ordner:
/// `{"hook_event_name":"LotseDrive","run":"woche-hover-out","steps":["hover-out","wait 0.6","tap date","expect week=true"]}`
///
/// Die Maus wird nicht bewegt und es wird nichts geklickt: Der Treiber setzt eine virtuelle Maus im Insel-Controller
/// (dieselbe Prüfung wie bei der echten Maus) und ruft für Knöpfe dieselben Funktionen auf, die die Knöpfe aufrufen.
/// Alles mit Außenwirkung (Musik, Freigaben, Mitschnitt, Apps öffnen) wird nur bis zur Grenze geprüft (`wired`).
final class Driver {
    static var shared: Driver?

    private let model: IslandModel
    private let controller: IslandController
    private var busy = false
    private var queue: [[String: Any]] = []

    static let dir = ClaudeSource.base.appendingPathComponent("e2e")

    init(model: IslandModel, controller: IslandController) {
        self.model = model
        self.controller = controller
    }

    // Zustand eines Laufs
    private var runName = ""
    private var out: URL = Driver.dir
    private var step = 0
    private var passed = 0
    private var failures: [String] = []
    private var posted: [UUID] = []
    private var startNotices = 0
    private var startShelf: [ShelfItem] = []
    private var startUnread = 0
    private var startRole: CalRole = .none
    private var startFocus = 25
    private var tempFile: URL?
    private var entries: [[String: Any]] = []
    /// Testbühne (`stage`): Dann gelten alle Schritte dem Testmodell, das echte bleibt unberührt.
    private var stage: Stage?
    private var act: IslandModel { stage?.model ?? model }
    private var aborted: String?
    /// Lauf auf der Testbühne: Am echten Modell wird nichts angehalten und nichts zurückgesetzt.
    private var staged = false

    /// Lauf sofort beenden (Skript abgebrochen, echte Freigabe oder Mitteilung): Der Rest entfällt, aufgeräumt wird wie sonst.
    private func abort(_ why: String) {
        guard busy, aborted == nil else { return }
        aborted = why
        log("Testtreiber: Abbruch – \(why)")
        stage?.end(); controller.virtualMouse = nil; controller.virtualDrag = nil
    }

    func run(_ j: [String: Any]) {
        if j["cancel"] as? Bool == true { queue = []; abort("Skript abgebrochen"); return }
        if busy { queue.append(j); return }
        guard let steps = j["steps"] as? [String] else { return }
        busy = true
        runName = Guard.runName(j["run"] as? String ?? "")
        out = Self.dir.appendingPathComponent(runName)
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        step = 0; passed = 0; failures = []; posted = []; entries = []; aborted = nil
        startNotices = model.notices.filter { $0.appName == Self.testApp }.count; startShelf = model.shelf; startUnread = model.unread
        startRole = model.weekRole; startFocus = model.focusMinutes
        // Echte Mitteilungen dürfen den Lauf nicht stören: Ein offener fremder Kurz-Hinweis geht zu, neue warten bis zum Ende.
        staged = steps.first?.hasPrefix("stage ") == true
        guard !staged else { log("Testtreiber: Lauf „\(runName)“ auf der Testbühne, \(steps.count) Schritte"); next(steps[...]); return }
        model.heldPeeks = []
        model.peekGate = { [weak self] n in (self?.posted.contains(n.id) ?? true) || n.sessionID?.hasPrefix(Self.testSession) == true }
        if model.mode == .peek, let id = model.peekNotice?.id, !posted.contains(id) { model.dismissPeek() }
        log("Testtreiber: Lauf „\(runName)“ mit \(steps.count) Schritten")
        next(steps[...])
    }

    private func next(_ rest: ArraySlice<String>) {
        guard aborted == nil, let s = rest.first else { finish(); return }
        let more = rest.dropFirst()
        step += 1
        let parts = s.split(separator: " ").map(String.init)
        let cmd = parts.first ?? ""
        let arg = parts.dropFirst().joined(separator: " ")
        if cmd == "wait" {
            let secs = Double(arg) ?? 0.5
            record(s, note: "")
            DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in self?.next(more) }
            return
        }
        let note = perform(cmd, arg, parts)
        // Ein Takt der Maus-Prüfung, damit die virtuelle Maus sofort zählt; dann kurz warten, bis SwiftUI gezeichnet hat.
        controller.tick()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.record(s, note: note)
            guard cmd != "expect", cmd != "wired" else { self.next(more); return }
            // Das Bild erst, wenn die Feder-Animation (0,42 s) durch ist – sonst sind neue Teile noch durchsichtig.
            let nr = self.step
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self else { return }
                self.capture(String(format: "%02d", nr))
                self.next(more)
            }
        }
    }

    /// Führt einen Schritt aus. Rückgabe: Notiz fürs Protokoll.
    private func perform(_ cmd: String, _ arg: String, _ parts: [String]) -> String {
        switch cmd {
        case "stage":
            // Nur auf ruhender Insel: Wer sie gerade benutzt oder gefragt wird, behält sie.
            guard model.mode == .compact, model.asks.isEmpty, !model.isHovering else { abort("Insel ist gerade in Benutzung"); return "Insel belegt" }
            guard !model.discreet else { abort("Besprechungsmodus"); return "Besprechungsmodus" }
            guard staged else { return fail("„stage“ muss der erste Schritt sein") }
            var values: [String: String] = [:]
            for p in parts.dropFirst(2) { let kv = p.split(separator: "=", maxSplits: 1).map(String.init); if kv.count == 2 { values[kv[0]] = kv[1] } }
            controller.virtualMouse = false
            stage?.end()
            stage = MainActor.assumeIsolated { Stage(mode: parts.count > 1 ? parts[1] : "", values: values, real: model) { [weak self] why in self?.abort(why) } }
        case "show": stage?.show()
        case "land": stage?.model.land("an Claude gesendet", "Lotse", at: .peek)
        case "lip": if stage != nil { Stage.lip = arg == "open" }
        case "hover-in": controller.virtualMouse = true
        case "hover-out": controller.virtualMouse = false
        case "drag-start": controller.virtualDrag = true
        case "drag-end": controller.virtualDrag = false
        case "tab":
            guard let t = Tab(rawValue: arg) else { return fail("unbekannter Reiter \(arg)") }
            act.selectTab(t)
        case "open-week-dock": act.openWeekFromDock()       // dieselbe Funktion wie der Knopf am Dock-Termin
        case "pin": act.togglePinned()                       // ⌃⌥I
        case "esc": act.pressEscape()                        // Esc, solange per Kürzel offen
        case "collapse-direct":
            // So klappen „An Claude → Starten“ und „Datei auf Session“ die Insel zu (ToClaude.start/give).
            withAnimation(Motion.size(IslandModel.spring)) { act.mode = .compact }
        case "tap":
            switch arg {
            case "date": act.toggleWeek()
            case "weather": act.toggleForecast()
            case "week-close": act.closeWeek()
            case "role-all": act.setWeekRole(.none)
            case "role-work": act.setWeekRole(.work)
            case "role-personal": act.setWeekRole(.personal)
            case "focus": act.focusToggle()
            case "focus-reset": act.focusReset()
            case "focus-plus": act.focusAdjust(5)
            case "focus-minus": act.focusAdjust(-5)
            case "volume-plus": model.room.step(0.05)      // stellt die echte Lautstärke des spielenden Raums
            case "volume-minus": model.room.step(-0.05)
            case "hint-later", "hint-never":
                // Nur mit vorgetäuschten Punkten: Sonst merkte sich Lotse den Klick wirklich.
                guard act.gapsTest || stage != nil, let g = act.hint else { return fail("keine Test-Sprechblase offen") }
                if arg == "hint-later" { act.hintLater(g) } else { act.hintNever(g) }
            case "clear": act.clearNotices()
            case "undo": act.restoreNotices()
            case "peek-later": act.dismissPeek()
            // Nur das Feld auf- und zumachen, nur an erfundenen Sessions. Abschicken kann der Treiber nicht: Aus Testbefehlen geht nie etwas an Claude.
            case "message-open":
                guard let s = model.sessions.first(where: { $0.id.hasPrefix(Self.testSession) && model.canMessage($0) }) else { return fail("keine Testsession, die Nachrichten annimmt") }
                model.openMessage(s.id)
            case "message-draft":
                guard let id = model.messageOpen, id.hasPrefix(Self.testSession) else { return fail("kein offenes Feld einer Testsession") }
                model.setDraft(id, "Probetext")
            case "option-1", "ask-later":
                // Nur an der erfundenen Frage. „In Claude beantworten“ öffnet eine App und bleibt außen vor.
                guard let a = model.asks.first(where: { $0.sessionID.hasPrefix(Self.testSession) && $0.isQuestion }) else { return fail("keine Testfrage") }
                if arg == "ask-later" { model.askLater(a) } else { model.pickOption(a, a.questions[0].options[0]) }
            case "to-claude": model.prepareForClaude([temp()])
            case "to-claude-cancel": model.cancelForClaude()
            default: return fail("unbekannter Knopf \(arg)")
            }
        case "gap":
            // Fehlende Freigaben vortäuschen (`gap calendar accessibility`, `gap none`); gefragt oder geöffnet wird dabei nichts.
            let list = parts.dropFirst().filter { $0 != "none" }.map { ($0, SetupGap(rawValue: $0)) }
            if let wrong = list.first(where: { $0.1 == nil }) { return fail("unbekannter Punkt \(wrong.0)") }
            holdGaps()
            withAnimation(Motion.content) { act.gapsDone = []; act.gaps = list.compactMap { $0.1 } }
        case "solve":
            guard let g = SetupGap(rawValue: arg), act.gaps.contains(g) else { return fail("Punkt \(arg) ist nicht offen") }
            act.gapSolved(g)
        case "post":
            var n: Notice
            switch arg {
            case "system": n = Notice(kind: .system, appID: nil, appName: Self.testApp, title: "Testmitteilung", body: "vom Testtreiber")
            case "brief": n = Notice(kind: .info, appID: nil, appName: "", title: "Test", body: "kurz", brief: true, symbol: "checkmark")
            case "card": n = Notice(kind: .info, appName: "Lotse-Test", title: "Testkarte", body: "", card: "away", hold: 30)
            case "setup": n = IslandModel.setupNotice()
            default: return fail("unbekannte Mitteilung \(arg)")
            }
            posted.append(n.id)
            model.post(n)
        case "hook": return hook(arg)
        case "keyprobe": return keyProbe()
        // Was ein Klick auf „Erlauben“ auslöst, ohne zu klicken: dieselbe Funktion wie der Knopf …
        case "answer":
            guard let ask = model.asks.first(where: { $0.sessionID.hasPrefix(Self.testSession) }) else { return fail("keine Test-Freigabe") }
            model.answer?(ask, arg.isEmpty ? "allow" : arg)
        // … und was AppKit beim Klick mit dem Fenster macht, wenn die Ansicht es verlangt (needsPanelToBecomeKey).
        case "click-focus":
            if (controller.panel.contentView as? IslandStage)?.host.needsPanelToBecomeKey == true { controller.panel.makeKey() }
        case "release-key": model.releaseKeyboard?()
        case "drop-file": model.acceptDrop([temp()])           // wie das Loslassen einer Datei auf der Insel
        case "expect": return expect(parts.dropFirst().map { $0 })
        case "wired": return wired()
        case "snap": capture(arg.isEmpty ? String(format: "%02d", step) : arg); return "Bild \(arg)"
        default: return fail("unbekannter Schritt \(cmd)")
        }
        return ""
    }

    /// Der echte Stand (offene Punkte, „Später“, „Nicht mehr zeigen“) wird gemerkt und nach dem Lauf zurückgesetzt.
    private var realMutes: (later: Set<String>, never: Set<String>, gaps: [SetupGap])?
    private func holdGaps() {
        guard stage == nil, realMutes == nil else { return }
        realMutes = (model.setupLater, model.setupNever, model.gaps)
        model.gapsTest = true; model.setupLater = []; model.setupNever = []
    }
    private func releaseGaps() {
        guard let r = realMutes else { return }
        realMutes = nil
        model.setupLater = r.later; model.setupNever = r.never; model.gapsDone = []; model.gaps = r.gaps; model.hintForced = false
        model.gapsTest = false
    }

    private func temp() -> URL {
        if let t = tempFile { return t }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("lotse-e2e-probe.txt")
        try? "Probedatei des Lotse-Testtreibers".write(to: u, atomically: true, encoding: .utf8)
        tempFile = u
        return u
    }

    // MARK: Zustand

    func state() -> [String: String] {
        let m = act
        return [
            "hint": m.hint?.rawValue ?? "none", "gaps": m.gaps.isEmpty ? "none" : m.gaps.map(\.rawValue).joined(separator: ","),
            "stage": "\(stage != nil && Stage.active)",
            "mode": "\(m.mode)", "tab": m.tab.rawValue, "week": "\(m.showWeek)", "forecast": "\(m.showForecast)",
            "pinned": "\(m.pinned)", "pinnedOpen": "\(m.pinnedOpen)", "role": m.weekRole.rawValue, "unread": "\(m.unread)",
            "hovering": "\(m.isHovering)", "peek": m.mode == .peek ? (m.peekNotice?.title ?? "") : "none",
            // Nur die eigenen Testmitteilungen zählen: echte Mitteilungen, die während des Laufs eintreffen, landen auch
            // in der Liste und machten Zählungen sonst zufällig falsch (so fiel „19-leeren-rueckgaengig“ einmal durch).
            "notices": "\(m.notices.filter { $0.appName == Self.testApp }.count - startNotices)",
            "noticesEmpty": "\(!m.notices.contains { $0.appName == Self.testApp })", "claudeFiles": "\(m.claudeFiles.count)",
            "dragging": "\(m.filesDragging)", "shelf": "\(m.shelf.count - startShelf.count)",
            "focusMinutes": "\(m.focusMinutes)", "focusRunning": "\(m.focusRunning)", "cleared": "\(m.cleared.count)",
            "pill": "\(Int(m.pillSize.width))x\(Int(m.pillSize.height))",
            "clickable": "\(!controller.panel.ignoresMouseEvents)",
            "key": "\(controller.panel.isKeyWindow)",
            "needsKey": "\((controller.panel.contentView as? IslandStage)?.host.needsPanelToBecomeKey ?? false)",
            "systemNeedsKey": "\((controller.panel.contentView as? IslandStage)?.host.systemNeedsKey ?? false)",
            "message": "\(m.messageOpen?.hasPrefix(Self.testSession) == true)", "messageDraft": "\(m.messageDrafts.contains { $0.key.hasPrefix(Self.testSession) })",
            "live": "\(m.asks.contains { $0.live && $0.sessionID.hasPrefix(Self.testSession) })",
            "asks": "\(m.asks.filter { $0.sessionID.hasPrefix(Self.testSession) }.count)",
        ]
    }

    static func windows() -> [[String: Any]] {
        NSApp.windows.map { w in
            ["fenster": String(describing: type(of: w)), "inhalt": w.contentView.map { String(describing: type(of: $0)) } ?? "",
             "sichtbar": w.isVisible, "titel": w.title,
             "rahmen": [Int(w.frame.minX), Int(w.frame.minY), Int(w.frame.width), Int(w.frame.height)]]
        }
    }

    private func record(_ step: String, note: String) {
        var e: [String: Any] = ["nr": self.step, "schritt": step, "zustand": state(), "fenster": Self.windows()]
        if !note.isEmpty { e["notiz"] = note }
        entries.append(e)
        if let d = try? JSONSerialization.data(withJSONObject: e, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: out.appendingPathComponent(String(format: "%02d.json", self.step)))
        }
    }

    /// Bild des eigenen Fensterinhalts (nicht der Bildschirm), zugeschnitten auf die Insel.
    private func capture(_ name: String) {
        guard let v = controller.panel.contentView else { return }
        let b = v.bounds, s = act.pillSize
        let w = min(b.width, s.width + 40), h = min(b.height, max(s.height, 30) + 24)
        let r = NSRect(x: ((b.width - w) / 2).rounded(), y: v.isFlipped ? 0 : b.height - h, width: w, height: h)
        guard let rep = v.bitmapImageRepForCachingDisplay(in: r) else { return }
        v.cacheDisplay(in: r, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    // MARK: Prüfen

    static let testApp = "Lotse-Test"

    private func fail(_ s: String) -> String {
        failures.append("Schritt \(step): \(s)")
        log("Testtreiber: Schritt \(step) – \(s)")
        return "FEHLER: " + s
    }

    /// Nur lesen, nichts klicken: Welche Ansichten der Insel würden beim Klick das Fenster zum Tastaturfenster machen?
    private func keyProbe() -> String {
        guard let root = controller.panel.contentView else { return fail("keine Ansicht") }
        var found: [String: Int] = [:]
        let b = root.bounds
        for x in stride(from: b.minX + 4, to: b.maxX, by: 8) {
            for y in stride(from: b.minY + 4, to: b.maxY, by: 8) {
                guard let v = root.hitTest(NSPoint(x: x, y: y)) else { continue }
                let k = "\(type(of: v)) needsKey=\(v.needsPanelToBecomeKey) firstResponder=\(v.acceptsFirstResponder)"
                found[k, default: 0] += 1
            }
        }
        let note = found.sorted { $0.value > $1.value }.map { "\($0.key) ×\($0.value)" }.joined(separator: " | ")
        log("Testtreiber keyprobe: \(note)")
        return note
    }

    /// Erfundene Claude-Session für Freigabe-Läufe. Ereignisse gehen durch `ClaudeSource.handle` wie echte Hooks;
    /// es läuft kein Hook-Skript, also wartet auch kein Claude auf eine Antwort.
    static let testSession = "e2e-freigabe"
    private var hookAsk = 0
    private func hook(_ arg: String) -> String {
        guard let src = ClaudeSource.shared else { return fail("keine Claude-Quelle") }
        let p = arg.split(separator: " ").map(String.init)
        let kind = p.first ?? "", sid = Self.testSession + "-" + (p.count > 1 ? p[1] : "1")
        var j: [String: Any] = ["session_id": sid, "cwd": "/tmp/lotse-e2e"]
        let bash: [String: Any] = ["command": "ls e2e", "description": "Testbefehl"]
        let question: [String: Any] = ["questions": [["question": "Testfrage?", "header": "Test", "options": [["label": "A"], ["label": "B"]]]]]
        switch kind {
        case "ask": hookAsk += 1; j["hook_event_name"] = "PermissionRequest"; j["tool_name"] = "Bash"; j["tool_input"] = bash
        case "question": hookAsk += 1; j["hook_event_name"] = "PermissionRequest"; j["tool_name"] = "AskUserQuestion"; j["tool_input"] = question
        // Dieselbe Frage auf dem neuen Weg: Der Hook wartet (hier wartet keiner), `free` gibt sie frei.
        case "question-early": hookAsk += 1; j["hook_event_name"] = "PreToolUse"; j["lotse_question"] = true; j["tool_name"] = "AskUserQuestion"; j["tool_input"] = question
            j["lotse_bundle"] = "local.lotse.probe"      // eine App, die nie vorn ist
        case "free": src.injectFree("e2e-ask-\(hookAsk)"); return "Hook gibt die Frage frei"
        case "posttool": j["hook_event_name"] = "PostToolUse"; j["tool_name"] = "Bash"; j["tool_input"] = bash
        case "posttool-question": j["hook_event_name"] = "PostToolUse"; j["tool_name"] = "AskUserQuestion"; j["tool_input"] = question
        case "notification": j["hook_event_name"] = "Notification"; j["notification_type"] = "permission_prompt"; j["message"] = "Testmeldung"
        case "prompt": j["hook_event_name"] = "UserPromptSubmit"
        // Die Testsession kann „Nachrichten annehmen“: nur für die Anzeige, ihre Kennung ist keine UUID, das Postfach nähme nichts an.
        case "message-ready":
            guard let i = model.sessions.firstIndex(where: { $0.id == sid }) else { return fail("keine Testsession") }
            model.sessions[i].promptID = "e2e"; return "Session \(sid) nimmt Nachrichten an"
        case "stop": j["hook_event_name"] = "Stop"
        case "end": src.injectEnd("e2e-ask-\(hookAsk)"); return "Hook endet ohne Antwort"
        case "sessionend": j["hook_event_name"] = "SessionEnd"
        default: return fail("unbekanntes Hook-Ereignis \(kind)")
        }
        src.inject(j, file: "e2e-ask-\(hookAsk)")
        return "Hook \(kind) für \(sid)"
    }

    private func expect(_ pairs: [String]) -> String {
        let st = state()
        var notes: [String] = []
        for p in pairs {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { notes.append(fail("Erwartung „\(p)“ unlesbar")); continue }
            let got = st[kv[0]] ?? "?"
            if got == kv[1] { passed += 1; notes.append("ok \(p)") }
            else { notes.append(fail("erwartet \(p), ist \(kv[0])=\(got)")) }
        }
        return notes.joined(separator: "; ")
    }

    /// Knöpfe mit Außenwirkung: nur prüfen, dass sie an eine Funktion angeschlossen sind – nicht auslösen.
    private func wired() -> String {
        let m = model
        let hooks: [(String, Bool)] = [
            ("musicAction", m.musicAction != nil), ("answer", m.answer != nil), ("deliver", m.deliver != nil), ("takeKeyboard", m.takeKeyboard != nil), ("openSession", m.openSession != nil),
            ("openSessionRoute", m.openSessionRoute != nil), ("toggleRecording", m.toggleRecording != nil),
            ("transcribe", m.transcribe != nil), ("askClaude", m.askClaude != nil), ("setVolume", m.setVolume != nil),
            ("setMuted", m.setMuted != nil), ("setOutput", m.setOutput != nil), ("setAppLevel", m.setAppLevel != nil),
            ("copyClip", m.copyClip != nil), ("askWeatherCity", m.askWeatherCity != nil), ("setWeatherCity", m.setWeatherCity != nil),
            ("showFolders", m.showFolders != nil), ("openSettings", m.openSettings != nil), ("openSetup", m.openSetup != nil),
            ("toggleCalendar", m.toggleCalendar != nil), ("requestCalendar", m.requestCalendar != nil),
            ("fixGap", m.fixGap != nil), ("saveMutes", m.saveMutes != nil),
            ("setCalendarRole", m.setCalendarRole != nil), ("leavePick", m.leavePick != nil), ("leaveLater", m.leaveLater != nil),
            ("leaveAllow", m.leaveAllow != nil), ("leaveNotNow", m.leaveNotNow != nil), ("awayLater", m.awayLater != nil),
            ("showAway", m.showAway != nil), ("releaseKeyboard", m.releaseKeyboard != nil),
        ]
        var notes: [String] = []
        for (name, ok) in hooks {
            if ok { passed += 1 } else { notes.append(fail("Knopf-Funktion \(name) ist nicht angeschlossen")) }
        }
        return notes.isEmpty ? "alle \(hooks.count) Funktionen angeschlossen" : notes.joined(separator: "; ")
    }

    private func finish() {
        stage?.end(); stage = nil
        // Aufräumen: echte Maus zurück, Testmitteilungen und Probedatei weg, Einstellungen wie vorher.
        controller.virtualMouse = nil
        controller.virtualDrag = nil
        if staged {
            if let t = tempFile { try? FileManager.default.removeItem(at: t); tempFile = nil }
            report()
            if !queue.isEmpty { run(queue.removeFirst()) }
            return
        }
        model.notices.removeAll { posted.contains($0.id) }
        releaseGaps()
        if model.mode == .peek, let id = model.peekNotice?.id, posted.contains(id) { model.dismissPeek() }
        // Tastatur zurückgeben, falls ein Lauf das Fenster zum Tastaturfenster gemacht hat.
        if controller.panel.isKeyWindow { model.releaseKeyboard?() }
        // Erfundene Freigabe-Sessions samt ihrer Hinweise wieder weg.
        model.asks.removeAll { $0.sessionID.hasPrefix(Self.testSession) }
        if model.messageOpen?.hasPrefix(Self.testSession) == true { model.closeMessage() }
        model.messageDrafts = model.messageDrafts.filter { !$0.key.hasPrefix(Self.testSession) }
        model.sessions.removeAll { $0.id.hasPrefix(Self.testSession) }
        if model.mode == .peek, model.peekNotice?.sessionID?.hasPrefix(Self.testSession) == true { model.dismissPeek() }
        if model.shelf != startShelf { model.shelf = startShelf }
        if !model.claudeFiles.isEmpty, model.claudeFiles.allSatisfy({ $0 == tempFile }) { model.claudeFiles = [] }
        model.weekRole = startRole
        if model.focusRunning || model.focusPaused != nil { model.focusReset() }
        if model.focusMinutes != startFocus { model.focusMinutes = startFocus }
        // Was während des Laufs echt hereinkam, zählt weiter und wird jetzt als Kurz-Hinweis nachgereicht.
        model.peekGate = nil
        let held = model.heldPeeks; model.heldPeeks = []
        model.unread = startUnread + held.filter { $0.kind == .system }.count
        if let t = tempFile { try? FileManager.default.removeItem(at: t); tempFile = nil }
        report()
        if !queue.isEmpty { run(queue.removeFirst()) }
        // Systemmitteilungen stehen schon in der Liste und im Zähler; nur Termin-, Claude- und Lotse-Hinweise kommen nach.
        else if let last = held.last(where: { $0.kind != .system }) { model.post(last, count: false) }
    }

    private func report() {
        let result: [String: Any] = ["lauf": runName, "bestanden": passed, "fehler": failures, "schritte": step, "fertig": true, "abbruch": aborted ?? ""]
        if let d = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: out.appendingPathComponent("result.json"))
        }
        log("Testtreiber: Lauf „\(runName)“ fertig, \(passed) Prüfungen bestanden, \(failures.count) Fehler")
        busy = false
        controller.tick()
    }
}

// MARK: - Abläufe im Selbsttest (ohne laufende App)

/// Spielt die Abläufe des Insel-Modells ohne Fenster durch: Hover, Woche, Vorhersage, Dock, Kürzel, Hinweise, Ziehen.
/// Die Zeitgeber laufen echt (kurz eingestellt); dazwischen läuft der Haupt-Run-Loop weiter.
enum IslandFlow {
    /// `--peek-film <ordner>`: Öffnen einer Freigabe als Einzelbilder, gerendert in einem Fenster, das nie auf den Bildschirm kommt.
    static func peekFilm(_ dir: URL) {
        let m = IslandModel(persist: false); m.topInset = 30
        var s = ClaudeSession(id: "s9", project: "lotse-e2e", status: .working, message: "", updated: Date())
        s.detail = "Beispielschritt"; s.startedAt = Date(); m.sessions = [s]
        let host = NSHostingView(rootView: IslandView(model: m))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 220), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = host; win.backgroundColor = .darkGray
        host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        s.status = .waiting; m.sessions = [s]
        var a = PermissionAsk(id: "x9", sessionID: "s9", project: "lotse-e2e", tool: "Bash", detail: "ls e2e"); a.summary = "Testbefehl"
        m.asks = [a]
        m.post(Notice(kind: .claude, appID: nil, appName: "Claude", title: "Claude wartet auf dein OK", body: "ls", sessionID: "s9"))
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 1.8 {
            let t = Date().timeIntervalSince(t0)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { break }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(String(format: "%04d.png", Int(t * 1000))))
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }

    static func doneAfterAsk() -> [String] {
        var bad: [String] = []
        func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Insel-Ablauf: \(what)") } }
        // 20. Fertig-Meldung direkt nach einer offenen Freigabe (Stop kommt mit beidem im selben Moment): Die gemeldete Größe der Insel
        // muss zur gezeichneten Karte passen, sonst gehen Klicks auf „Später“ und „Öffnen“ durch sie hindurch. Die Ansicht liegt
        // dafür in einem Fenster, das nie auf den Bildschirm kommt.
        let m = IslandModel(persist: false)
        let host = NSHostingView(rootView: IslandView(model: m))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = host
        host.layoutSubtreeIfNeeded(); spin(0.3)
        var s = ClaudeSession(id: "s9", project: "Probe", status: .waiting, message: "", updated: Date())
        m.sessions = [s]; m.asks = [PermissionAsk(id: "x9", sessionID: "s9", project: "Probe", tool: "Bash", detail: "ls")]
        m.post(Notice(kind: .claude, appID: nil, appName: "Claude", title: "Claude wartet auf dein OK", body: "ls", sessionID: "s9"))
        // Text und Knöpfe kommen mit dem Öffnen: Nach 0,6 s (0,35 s und Luft für einen ausgelasteten Rechner) sind sie so hell wie am Ende.
        func content() -> Int {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
            host.cacheDisplay(in: host.bounds, to: rep)
            let k = CGFloat(rep.pixelsWide) / host.bounds.width
            var n = 0       // helle Punkte rechts vom Leuchtfeuer: Text, Befehl, Knöpfe
            for y in stride(from: 40, to: 130, by: 2) { for x in stride(from: 285, to: 700, by: 2) {
                if (rep.colorAt(x: Int(CGFloat(x) * k), y: Int(CGFloat(y) * k))?.usingColorSpace(.sRGB)?.greenComponent ?? 0) > 0.55 { n += 1 }
            } }
            return n
        }
        // Der erste Aufbau blockiert auf einem langsamen Rechner (GitHub, ohne Grafikchip) spürbar; die Uhr läuft erst danach.
        let posted = Date()
        spin(0.02)
        let lag = max(0, Date().timeIntervalSince(posted) - 0.02)
        spin(0.6)
        let early = content()
        spin(1.2)
        let late = content()
        check(late > 300 && early * 100 >= late * 90, "Freigabe: Text und Knöpfe sind 0,6 s nach dem Öffnen noch nicht da (helle Punkte \(early) von \(late), erster Aufbau \(Int(lag * 1000)) ms)")
        check(m.pillSize.height > 100, "Freigabe: gemeldete Größe \(m.pillSize) ist die der kleinen Insel")
        m.asks.removeAll { $0.sessionID == "s9" }
        s.status = .done; s.tookSeconds = 6; s.doneAt = Date(); m.sessions = [s]
        m.post(Notice(kind: .claude, appID: nil, appName: "Claude", title: "Claude ist fertig", body: "", sessionID: "s9"))
        spin(1.2)
        check(m.mode == .peek && m.pillSize.width > 440 && m.pillSize.height > 80, "Fertig nach Freigabe: gemeldete Größe \(m.pillSize) ist nicht die der Karte")
        win.contentView = nil; win.close()
        return bad
    }

    static func selfTest() -> [String] {
        var bad: [String] = []
        func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Insel-Ablauf: \(what)") } }
        func fresh() -> IslandModel { let m = IslandModel(persist: false); m.dockWeekTimeout = 0.3; return m }
        let open = 0.15 + (UserDefaults.standard.object(forKey: "hoverDelay") as? Double ?? IslandModel.hoverOpenDelay)

        // 1. Maus auf die Pille: klappt auf, Überblick.
        var m = fresh()
        m.tab = .mix
        m.setHover(true); spin(open)
        check(m.mode == .expanded && m.tab == .home, "Hover öffnet nicht den Überblick (\(m.mode), \(m.tab))")

        // 2. Woche offen, Maus geht: zu, und die Woche ist beim nächsten Mal geschlossen.
        m.toggleWeek()
        check(m.showWeek && !m.showForecast, "Datums-Kachel öffnet die Woche nicht")
        m.setHover(false); spin(0.5)
        check(m.mode == .compact && !m.showWeek, "Woche offen, Maus weg: bleibt groß oder Woche bleibt offen")

        // 3. Woche und Vorhersage schließen einander aus; ✕ schließt die Woche.
        m.setHover(true); spin(open)
        m.toggleWeek(); m.toggleForecast()
        check(!m.showWeek && m.showForecast, "Vorhersage schließt die Woche nicht")
        m.toggleWeek()
        check(m.showWeek && !m.showForecast, "Woche schließt die Vorhersage nicht")
        m.closeWeek()
        check(!m.showWeek && m.mode == .expanded, "✕ schließt die Woche nicht")
        m.setHover(false); spin(0.5)

        // 4. Woche vom Dock, Maus kommt nicht hinauf: klappt nach der Frist zu.
        m.openWeekFromDock()
        check(m.mode == .expanded && m.showWeek && m.tab == .home, "Dock-Knopf öffnet die Woche nicht")
        spin(0.5)
        check(m.mode == .compact && !m.showWeek, "Woche vom Dock klappt nicht von selbst zu")

        // 5. Woche vom Dock, Maus kommt hinauf: bleibt offen über die Frist; geht sie, klappt es zu.
        m.openWeekFromDock(); spin(0.1)
        m.setHover(true); spin(0.4)
        check(m.mode == .expanded && m.showWeek, "Woche vom Dock schließt trotz Maus auf der Insel")
        m.setHover(false); spin(0.5)
        check(m.mode == .compact && !m.showWeek, "Woche vom Dock: Maus weg, bleibt offen")

        // 6. ⌃⌥I hält offen, Esc schließt; ohne Hover klappt es zu.
        m.togglePinned()
        check(m.mode == .expanded && m.pinnedOpen, "⌃⌥I öffnet nicht")
        m.pressEscape()
        check(m.mode == .compact && !m.pinnedOpen, "Esc schließt die festgehaltene Insel nicht")
        m.pressEscape()
        check(m.mode == .compact, "Esc ohne festgehaltene Insel ändert etwas")

        // 7. Festgehalten und auf anderem Weg zugeklappt (An Claude, Datei auf Session): darf nicht festgehalten bleiben.
        m.togglePinned(); m.toggleWeek(); m.toggleForecast()
        m.mode = .compact
        check(!m.pinnedOpen && !m.pinned, "Zuklappen von außen lässt die Insel festgehalten – sie ginge gleich wieder auf")
        check(!m.showWeek && !m.showForecast, "Zuklappen von außen lässt Woche oder Vorhersage offen")

        // 7b. Festgehalten, aber im Vollbild-Space unsichtbar: bleibt festgehalten und geht beim Zurückkommen wieder auf.
        m.togglePinned(); m.islandVisible = false
        m.mode = .compact
        check(m.pinnedOpen, "Vollbild-Space beendet das Festhalten")
        m.islandVisible = true; m.pressEscape()
        check(!m.pinnedOpen && m.mode == .compact, "Esc nach dem Vollbild schließt nicht")

        // 8. Dateien für Claude halten die Insel offen, bis abgebrochen wird.
        m.prepareForClaude([URL(fileURLWithPath: "/etc/hosts")])
        check(m.pinned, "Dateien für Claude halten die Insel nicht offen")
        m.cancelForClaude()
        check(!m.pinned, "Abbrechen gibt die Insel nicht frei")

        // 9. Mitteilung bei zugeklappter Insel: Kurz-Hinweis und Zähler; „Später“ klappt zu.
        m = fresh()
        m.post(Notice(kind: .system, appID: nil, appName: "Test", title: "Hallo", body: "Welt"))
        check(m.mode == .peek && m.peekNotice?.title == "Hallo" && m.unread == 1, "Mitteilung zeigt keinen Kurz-Hinweis (\(m.mode), \(m.unread))")
        m.dismissPeek()
        check(m.mode == .compact, "„Später“ schließt den Hinweis nicht")
        m.setHover(true); spin(open)
        check(m.unread == 0, "Aufklappen setzt den Zähler nicht zurück")

        // 10. Große Karte bei offener Insel wartet und kommt nach dem Zuklappen.
        m.post(Notice(kind: .info, appName: "Test", title: "Später zeigen", body: "", card: "away", hold: 30))
        check(m.mode == .expanded, "Karte drängt sich in die offene Insel")
        m.setHover(false); spin(1.0)
        check(m.mode == .peek && m.peekNotice?.title == "Später zeigen", "Wartende Karte kommt nach dem Zuklappen nicht (\(m.mode))")
        m.dismissPeek()

        // 11. Dateien ziehen: Ablage-Ziel, danach wieder klein.
        m.setDragging(true)
        check(m.mode == .drop && m.filesDragging, "Ziehen öffnet das Ablage-Ziel nicht")
        m.setDragging(false)
        check(m.mode == .compact && !m.filesDragging, "Nach dem Ziehen bleibt das Ablage-Ziel offen")

        // 12. Leeren lässt sich zurücknehmen.
        m.notices = [Notice(kind: .system, appID: nil, appName: "A", title: "1", body: ""), Notice(kind: .system, appID: nil, appName: "B", title: "2", body: "")]
        m.clearNotices()
        check(m.notices.isEmpty && m.cleared.count == 2, "Leeren leert nicht")
        m.restoreNotices()
        check(m.notices.count == 2 && m.cleared.isEmpty, "Rückgängig holt die Mitteilungen nicht zurück")

        // 12b. Während eines Testlaufs halten fremde Mitteilungen still, eigene erscheinen.
        let mine = Notice(kind: .system, appID: nil, appName: "Test", title: "Eigene", body: "")
        m.peekGate = { $0.id == mine.id }
        m.post(Notice(kind: .system, appID: nil, appName: "Mail", title: "Fremd", body: ""))
        check(m.mode == .compact && m.heldPeeks.count == 1 && m.notices.first?.title == "Fremd", "fremde Mitteilung stört den Testlauf")
        m.post(mine)
        check(m.mode == .peek && m.peekNotice?.id == mine.id, "eigene Mitteilung erscheint im Testlauf nicht")
        m.dismissPeek(); m.peekGate = nil; m.heldPeeks = []; spin(0.4)

        // 13. Fokus-Minuten bleiben zwischen 5 und 120.
        for _ in 0..<40 { m.focusAdjust(-5) }
        check(m.focusMinutes == 5, "Fokus unter 5 Minuten (\(m.focusMinutes))")
        for _ in 0..<40 { m.focusAdjust(5) }
        check(m.focusMinutes == 120, "Fokus über 120 Minuten (\(m.focusMinutes))")
        m.focusToggle()
        check(m.focusRunning, "Fokus startet nicht")
        m.focusToggle()
        check(!m.focusRunning && m.focusPaused != nil, "Fokus pausiert nicht")
        m.focusReset()
        check(!m.focusRunning && m.focusPaused == nil, "Fokus lässt sich nicht zurücksetzen")

        // 14. Reiter wählen.
        m.setHover(true); spin(open)
        for t in Tab.allCases { m.selectTab(t); check(m.tab == t, "Reiter \(t) lässt sich nicht wählen") }
        m.setHover(false); spin(0.5)
        m.setHover(true); spin(open)
        check(m.tab == .home, "Neues Aufklappen beginnt nicht beim Überblick")
        m.setHover(false); spin(0.5)

        // 15. Musik-Taste quittiert sofort; folgt die Quelle nicht, springt sie zurück (ohne echte Wiedergabe).
        m = fresh()
        var sent: [String] = []
        m.musicAction = { sent.append($0) }
        m.track = Track(title: "Probe", artist: "Lotse", isPlaying: false)
        m.musicCommand("playpause")
        check(m.track?.isPlaying == true && sent == ["playpause"], "Play zeigt nicht sofort Pause")
        m.settleMusic(nil)
        check(m.track?.isPlaying == false, "Spotify folgt nicht, Taste bleibt trotzdem auf Pause")
        m.musicCommand("playpause"); m.musicCommand("playpause")
        check(m.track?.isPlaying == false, "Zweimal schnell gedrückt: Zustand falsch")
        m.settleMusic(true)
        check(m.track?.isPlaying == true, "Bestätigter Zustand der Quelle gilt nicht")
        m.musicCommand("next track")
        check(m.track?.isPlaying == true && sent.last == "next track", "Weiter ändert den Abspielzustand")

        // 16. Bewegung: eine Kurve für Öffnen und Inhaltswechsel, Drücken 0,96 in 0,1 s.
        check(Motion.duration == IslandModel.hoverMotionDuration && Motion.duration == 0.35, "Inhaltswechsel nicht 0,35 s wie das Öffnen")
        check(Motion.pressScale == 0.96 && Motion.pressDuration == 0.1, "Drücken nicht 0,96 / 0,1 s")
        if Motion.reduced {
            check(Motion.content == nil && Motion.size(IslandModel.spring) == nil, "Bewegung reduzieren: Insel wächst trotzdem")
        } else {
            check(Motion.content != nil && Motion.size(IslandModel.spring) != nil, "Ohne „Bewegung reduzieren“ fehlt die Bewegung")
        }

        // 17. „Gelandet“: 0,2 s ein, 0,8 s stehen, dann weg; nur bei echtem Erfolg (am Dock: Datei steht in der Ablage).
        m = fresh()
        check(Landed.fadeIn == 0.2 && Landed.stand == 0.8, "Gelandet nicht 0,2 s ein / 0,8 s stehen")
        let file = URL(fileURLWithPath: "/etc/hosts")
        m.acceptDrop([file], open: false)
        check(m.landed?.place == .shelf && m.landed?.title == L("Datei abgelegt", "File parked"), "Ablage am Dock zeigt kein „Datei abgelegt“")
        spin(1.4)
        check(m.landed == nil, "„Gelandet“ geht nicht wieder weg")
        m.land("an Claude gesendet", "Lotse", at: .peek)
        check(m.mode == .peek && m.peekNotice?.card == Landed.card && m.landed == nil, "„an Claude gesendet“ erscheint nicht als Kurz-Hinweis")
        m.dismissPeek(); spin(0.4)

        // 18. Freigabe im Kurz-Hinweis: Wird sie anderswo erledigt (in Claude beantwortet, Frage beantwortet, Session vorbei,
        //     veraltet), geht der Hinweis zu – er darf nicht oben stehen bleiben.
        func askPeek(_ m: IslandModel, _ id: String, question: Bool = false) {
            var a = PermissionAsk(id: id, sessionID: "selbsttest-\(id)", project: "Test", tool: question ? "AskUserQuestion" : "Bash", detail: "ls")
            if question { a.questions = [.init(header: "", text: "Welche?", options: ["A", "B"], multi: false)] }
            m.asks.insert(a, at: 0)
            m.post(Notice(kind: .claude, appID: nil, appName: "Claude · Test", title: "Claude wartet auf dein OK", body: "ls", sessionID: a.sessionID))
        }
        m = fresh()
        askPeek(m, "a1"); spin(0.3)
        check(m.mode == .peek && m.peekAsk != nil, "Freigabe erscheint nicht als Kurz-Hinweis")
        spin(6.5)
        check(m.mode == .peek, "Offene Freigabe verschwindet, obwohl sie noch wartet")
        m.asks.removeAll { $0.id == "a1" }   // wie PostToolUse: in Claude selbst beantwortet
        spin(0.6)
        check(m.mode == .compact, "In Claude beantwortete Freigabe: Insel bleibt oben stehen")
        askPeek(m, "q1", question: true); spin(0.3)
        m.asks.removeAll()                   // wie Stop / SessionEnd / veraltet
        spin(0.6)
        check(m.mode == .compact, "Beantwortete Frage: Insel bleibt oben stehen")
        // Maus auf dem Hinweis, Freigabe wird woanders erledigt, Maus geht: zu.
        askPeek(m, "a2"); spin(0.3)
        m.holdPeek(true); m.asks.removeAll(); m.holdPeek(false); spin(2.0)
        check(m.mode == .compact, "Freigabe erledigt, während die Maus auf dem Hinweis lag: bleibt stehen")
        // Zwei Sessions: Die eine wird erledigt, die gezeigte wartet weiter – dann bleibt der Hinweis.
        askPeek(m, "b1"); askPeek(m, "b2"); spin(0.3)
        m.asks.removeAll { $0.id == "b1" }; spin(0.6)
        check(m.mode == .peek && m.peekAsk?.id == "b2", "Andere Session erledigt: gezeigte Freigabe verschwindet zu früh")
        m.asks.removeAll(); spin(0.6)
        check(m.mode == .compact, "Letzte Freigabe erledigt: Insel bleibt oben stehen")

        bad += doneAfterAsk()

        // 19. Testbühne: eigenes Modell, das echte bleibt unberührt; eine echte Freigabe oder Mitteilung meldet sich sofort.
        MainActor.assumeIsolated {
            let glass = UserDefaults.standard.string(forKey: "glass")
            for (what, act) in [("Freigabe", { (r: IslandModel) in askPeek(r, "s1") }),
                                ("Mitteilung", { r in r.post(Notice(kind: .system, appID: nil, appName: "Mail", title: "Echt", body: "")) })] {
                let real = fresh(); real.limits = [UsageLimit(label: "5 Stunden", percent: 12)]
                var shown: IslandModel?, why = ""
                Stage.windows = [{ shown = $0 }]
                let st = Stage(mode: "home-work", values: ["usage": "95,40,20"], real: real) { why = $0 }
                check(shown === st.model && st.model.mode == .compact && st.model.limits.first?.percent == 95 && Stage.active, "Bühne zeigt ihr Testmodell nicht")
                check(st.model.shelf.isEmpty, "Bühne zeigt die echte Ablage")
                st.show()
                check(st.model.mode == .expanded && real.mode == .compact && real.limits.first?.percent == 12 && real.sessions.isEmpty, "Bühne verändert das echte Modell")
                check(why.isEmpty, "Bühne bricht ohne echtes Ereignis ab (\(why))")
                act(real)
                check(!why.isEmpty, "echte \(what) beendet die Bühne nicht")
                st.end()
                check(shown == nil && !Stage.active && Stage.lip == nil, "Bühne räumt nicht auf")
            }
            Stage.windows = []
            check(UserDefaults.standard.string(forKey: "glass") == glass, "Bühne überschreibt eine Einstellung")
        }
        return bad
    }
}
