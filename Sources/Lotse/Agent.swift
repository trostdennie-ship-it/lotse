import AppKit
import SwiftUI

/// Die Coding-KIs, deren Arbeit die Insel zeigt. Alle melden sich über ihre eigenen Hooks beim selben Skript (`claude-hook.sh <werkzeug>`);
/// `Agent.filter` bringt ihre Ereignisse in die Form von Claude Code, danach geht alles denselben Weg (`ClaudeSource.handle`).
enum Agent: String, CaseIterable, Identifiable {
    case claude, codex, copilot, grok, antigravity
    var id: String { rawValue }
    static var others: [Agent] { allCases.filter { $0 != .claude } }

    /// So heißt das Werkzeug in der Insel („Codex ist fertig“).
    var name: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .copilot: return "Copilot"
        case .grok: return "Grok Build"
        case .antigravity: return "Antigravity"
        }
    }

    /// Im Flügel neben der Aussparung sind nur 54 pt Platz.
    var short: String {
        switch self {
        case .grok: return "Grok"
        case .antigravity: return "Antigrav"
        default: return name
        }
    }

    /// Ausführlich, für den Assistenten.
    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return L("Codex (ChatGPT-App, Terminal, VS Code)", "Codex (ChatGPT app, terminal, VS Code)")
        case .copilot: return L("GitHub Copilot (VS Code, Terminal)", "GitHub Copilot (VS Code, terminal)")
        case .grok: return L("Grok Build (früher Cursor)", "Grok Build (formerly Cursor)")
        case .antigravity: return "Antigravity"
        }
    }

    /// Was die Insel von diesem Werkzeug erfährt, für den Assistenten.
    var offers: String {
        switch self {
        case .claude, .codex: return L("Arbeitet, fertig, braucht dich. Freigaben beantwortest du in der Insel.", "Working, done, needs you. You answer approvals in the island.")
        case .copilot: return L("Arbeitet, fertig, braucht dich. Freigaben und Fragen beantwortest du in Copilot.", "Working, done, needs you. You answer approvals and questions in Copilot.")
        case .grok: return L("Arbeitet und fertig. Wartet es auf eine Freigabe, meldet es das nicht.", "Working and done. It does not report when it is waiting for an approval.")
        case .antigravity: return L("Arbeitet, fertig und Fragen. Wartet es auf eine Freigabe, meldet es das nicht.", "Working, done and questions. It does not report when it is waiting for an approval.")
        }
    }

    var finished: String { L("\(name) ist fertig", "\(name) is done") }
    var waits: String { L("\(name) wartet auf dein OK", "\(name) needs your OK") }
    var asks: String { L("\(name) hat eine Frage", "\(name) has a question") }
    var needsYou: String { L("\(name) braucht dich", "\(name) needs you") }

    /// Die App hinter dem Werkzeug, gefunden über ihr Link-Schema – unabhängig davon, wie sie gerade heißt.
    var appURL: URL? {
        let scheme: String
        switch self {
        case .claude: scheme = "claude"
        case .codex: scheme = "codex"
        case .copilot: scheme = "vscode"
        case .grok: scheme = "cursor"
        case .antigravity: scheme = "antigravity"
        }
        return NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\(scheme)://open")!)
    }
    var bundle: String? { self == .claude ? Apps.claude : appURL.flatMap { Bundle(url: $0)?.bundleIdentifier } }

    /// App vorhanden oder schon einmal benutzt (dann gibt es den Einstellungsordner).
    var found: Bool {
        FileManager.default.fileExists(atPath: settingsURL.deletingLastPathComponent().path)
            || self == .copilot && FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.copilot") || appURL != nil
    }

    /// Der Link zu genau dieser Unterhaltung – den gibt es nur für die ChatGPT-App.
    func link(_ s: ClaudeSession) -> URL? {
        guard self == .codex, s.bundle.isEmpty || s.bundle.hasPrefix("com.openai."), UUID(uuidString: s.id) != nil else { return nil }
        return URL(string: "codex://threads/\(s.id)")
    }

    // MARK: Hooks

    var settingsPath: String {
        switch self {
        case .claude: return ".claude/settings.json"
        case .codex: return ".codex/hooks.json"
        case .copilot: return ".copilot/hooks/lotse.json"
        case .grok: return ".cursor/hooks.json"
        case .antigravity: return ".gemini/config/hooks.json"
        }
    }
    var settingsURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(settingsPath) }

    /// Unter diesem Schlüssel stehen die Ereignisse. Bei Antigravity hat jedes Werkzeug seinen eigenen Block.
    var hooksKey: String { self == .antigravity ? "lotse" : "hooks" }

    struct Hook {
        var event: String
        var note = false               // Nachricht aus der Insel zustellen (Message.swift)
        var ask = false                // Freigabe: wartet auf die Antwort aus der Insel
        var timeout = 5                // Sekunden
        var async = false              // im Hintergrund, soweit das Werkzeug das kennt
        var matcher: String? = nil
    }

    var hooks: [Hook] {
        switch self {
        case .claude:
            return [Hook(event: "SessionStart"), Hook(event: "SessionEnd"), Hook(event: "UserPromptSubmit"),
                    Hook(event: "Stop"), Hook(event: "Notification"),
                    Hook(event: "PreToolUse", async: true), Hook(event: "PostToolUse", async: true), Hook(event: "PostToolUseFailure", async: true),
                    Hook(event: "PermissionRequest", ask: true, timeout: 60),
                    // Fragen aus der Insel beantworten: 45 s, dann nach „Später“ bis zu 600 s, dazu Luft.
                    Hook(event: "PreToolUse", ask: true, timeout: 660, matcher: "AskUserQuestion"),
                    // Nachricht aus der Insel: synchron, weil nur dann ihr Text bei Claude ankommt. UserPromptSubmit meldet nur, dass die Session das kann.
                    Hook(event: "UserPromptSubmit", note: true), Hook(event: "PostToolUse", note: true),
                    Hook(event: "PostToolUseFailure", note: true), Hook(event: "Stop", note: true)]
        case .codex:
            // Beim Sitzungsende und Abbruch lässt Codex höchstens 3 Sekunden zu.
            return [Hook(event: "SessionStart"), Hook(event: "SessionEnd", timeout: 3), Hook(event: "UserPromptSubmit"),
                    Hook(event: "Stop"), Hook(event: "Interrupt", timeout: 3),
                    Hook(event: "PreToolUse", async: true), Hook(event: "PostToolUse", async: true),
                    Hook(event: "PermissionRequest", ask: true, timeout: 60)]
        case .copilot:
            // Kein PermissionRequest: Copilot löst es für jedes Werkzeug aus, auch für längst Erlaubtes. Jeder Aufruf würde warten.
            return ["SessionStart", "SessionEnd", "UserPromptSubmit", "Stop", "PreToolUse", "PostToolUse", "PostToolUseFailure"].map { Hook(event: $0) }
                + [Hook(event: "Notification", matcher: "permission_prompt|elicitation_dialog")]
        case .grok:
            // Kein preToolUse: Eine unerwartete Antwort darauf würde das Werkzeug sperren.
            return ["sessionStart", "sessionEnd", "beforeSubmitPrompt", "postToolUse", "postToolUseFailure", "stop"].map { Hook(event: $0) }
        case .antigravity:
            return [Hook(event: "SessionStart"), Hook(event: "PreInvocation"), Hook(event: "Stop"),
                    Hook(event: "PreToolUse", matcher: ""), Hook(event: "PostToolUse", matcher: "")]
        }
    }

    /// Der Befehl prüft erst, ob das Skript noch da ist – so stört ein gelöschtes Lotse die KI nie.
    /// Nicht ohne Not ändern: Codex bindet das Vertrauen in einen Hook an seinen Wortlaut.
    func command(ask: Bool) -> String {
        let path = (ask ? ClaudeSource.askHook : ClaudeSource.hook).path
        return "[ ! -x '\(path)' ] || '\(path)'" + (self == .claude ? "" : " \(rawValue)")
    }

    /// Der dritte Eintrag, nur für Claude Code. Eigene Funktion, damit der Wortlaut oben für Codex gleich bleibt.
    static func noteCommand(ready: Bool) -> String {
        let path = ClaudeSource.messageHook.path
        return "[ ! -x '\(path)' ] || '\(path)'" + (ready ? " ready" : "")
    }

    /// Ein Eintrag in der Schreibweise des Werkzeugs.
    func entry(_ h: Hook) -> [String: Any] {
        var e: [String: Any] = ["type": "command", "command": h.note ? Self.noteCommand(ready: h.event == "UserPromptSubmit") : command(ask: h.ask), (self == .copilot ? "timeoutSec" : "timeout"): h.timeout]
        if h.async { e["async"] = true }
        let nested = self == .claude || self == .codex || self == .antigravity && h.matcher != nil
        var out: [String: Any] = nested ? ["hooks": [e]] : e
        if let m = h.matcher { out["matcher"] = m }
        return out
    }

    /// Selbsttest (`Lotse --selftest`): Ein übersetztes Ereignis läuft unter dem Namen der KI durch, von der Rückfrage bis „fertig“.
    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("KI: \(what)") } }
        let m = IslandModel(persist: false), source = ClaudeSource(model: m)
        func send(_ event: String, _ more: [String: Any] = [:]) {
            source.inject(["hook_event_name": event, "session_id": "k", "cwd": "/tmp/probe", "model": "gpt-5.5-codex", "lotse_agent": "codex"]
                .merging(more) { $1 }, file: "ask-k")
        }
        let bash: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls", "description": ""]]
        send("UserPromptSubmit")
        check(m.sessions.first?.agent == .codex && m.sessions.first?.model == "GPT 5.5 Codex", "Session heißt nicht nach Codex")
        check(m.dropSessions.isEmpty, "Datei ließe sich an eine fremde KI geben")
        send("PermissionRequest", bash)
        check(m.asks.first?.agent == .codex && m.asks.first?.detail == "ls", "Freigabe von Codex kommt nicht an")
        check(m.notices.first.map { $0.title == "Codex wartet auf dein OK" && $0.needsYou } ?? true, "Hinweis nennt Codex nicht oder ist nicht golden")
        send("PostToolUse", bash)
        check(m.asks.isEmpty && m.sessions.first?.status == .working, "in Codex beantwortete Freigabe bleibt stehen")
        send("Stop", ["last_assistant_message": "Alles erledigt."])
        check(m.sessions.first?.status == .done && m.sessions.first?.summary == "Alles erledigt.", "„fertig“ kommt nicht an")
        send("PreInvocation", ["lotse_agent": "antigravity"])
        let start = m.sessions.first?.startedAt
        send("PreInvocation", ["lotse_agent": "antigravity"])
        check(start != nil && m.sessions.first?.startedAt == start, "jeder Modellaufruf beginnt einen neuen Durchgang")
        return out + questionTest()
    }

    /// Frage von Claude aus der Insel beantworten: Antwort, falsche Option, Ablauf, „Später“, App vorn, Zeiger auf der Karte, Mehrfachfrage, dazu der Grund im Protokoll. Ohne Hook-Skript; die Antworten landen in einem Wegwerf-Ordner.
    private static func questionTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Frage: \(what)") } }
        func spin(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lotse-fragen-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let one: [[String: Any]] = [["question": "Welche?", "options": [["label": "A", "description": "erste"], ["label": "B"]]]]
        var m = IslandModel(persist: false), source = ClaudeSource(model: m), opened = 0, notes: [String] = []
        func fresh() {
            m = IslandModel(persist: false); source = ClaudeSource(model: m); opened = 0; notes = []
            source.answerDir = dir; source.note = { notes.append($0) }; source.connect(); m.openSession = { _ in opened += 1 }
        }
        func send(_ event: String, _ questions: [[String: Any]] = one, early: Bool = false, answers: Bool = false) {
            var input: [String: Any] = ["questions": questions]
            if answers { input["answers"] = ["Welche?": "A"] }
            source.inject(["hook_event_name": event, "session_id": "f", "cwd": "/tmp/probe", "lotse_bundle": "com.apple.Terminal", "tool_name": "AskUserQuestion",
                           "tool_input": input].merging(early ? ["lotse_question": true] : [:]) { $1 }, file: early ? "ask-f" : "ask-p")
        }
        func file(_ name: String = "ask-f") -> String? { try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) }
        func wipe() { for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) } }

        // Antwort; der asynchrone PreToolUse kommt danach und ändert nichts.
        fresh(); send("PreToolUse", early: true); send("PreToolUse")
        check(m.asks.count == 1 && m.asks[0].live && m.asks[0].questions[0].hints == ["erste", ""] && m.sessions.first?.status == .waiting && m.mode == .peek, "erscheint nicht beantwortbar")
        m.pickOption(m.asks[0], "C")
        check(m.asks.count == 1 && file() == nil, "nimmt eine Antwort an, die keine Option ist")
        m.pickOption(m.asks[0], "B")
        check(file() == "answer:B" && m.asks.isEmpty && m.sessions.first?.status == .working, "Klick auf eine Option kommt nicht an")
        wipe()
        // Ablauf: Karte bleibt, ohne Knöpfe je Option; PermissionRequest ändert nur sie; Antwort in Claude räumt ab.
        fresh(); send("PreToolUse", early: true); source.injectFree("ask-f")
        check(m.asks.count == 1 && !m.asks[0].live, "nach dem Ablauf verschwindet die Karte oder bleibt anklickbar")
        let shown = m.peekNotice?.id
        send("PermissionRequest"); spin(0.5)
        check(m.asks.count == 1 && m.asks[0].id == "ask-f" && m.peekNotice?.id == shown && m.mode == .peek, "PermissionRequest meldet dieselbe Frage doppelt")
        m.pickOption(m.asks[0], "A")
        check(file() == nil && m.asks.count == 1, "Klick nach dem Ablauf schreibt noch eine Antwort")
        send("PostToolUse", answers: true)
        check(m.asks.isEmpty && m.sessions.first?.status == .working, "in Claude beantwortete Frage bleibt stehen")
        // „Später“: zu, Frage bleibt, auch wenn Claude sie inzwischen selbst stellt.
        fresh(); send("PreToolUse", early: true); m.askLater(m.asks[0]); spin(0.5)
        check(m.mode == .compact && m.asks.first?.live == true && file("ask-f.later") != nil && TopRow.status(for: m).short == L("Frage", "Question"), "„Später“ klappt nicht zu oder verliert die Frage")
        source.injectFree("ask-f"); send("PermissionRequest"); spin(0.5)
        check(m.mode == .compact && m.asks.count == 1 && TopRow.status(for: m).short == L("Frage", "Question"), "nach „Später“ klappt die Insel wieder auf")
        m.hoverDelay = 0.05; m.setHover(true); spin(0.2)
        check(m.mode == .expanded && m.tab == .home && m.visibleAsk != nil, "Zeiger auf die kleine Insel zeigt die Frage nicht")
        m.askLater(m.asks[0]); spin(0.5)
        check(m.mode == .compact && m.asks.count == 1, "„Später“ in der großen Insel klappt nicht zu")
        send("UserPromptSubmit")
        check(m.asks.isEmpty, "abgebrochene Frage überlebt den nächsten Auftrag")
        wipe()
        // Der Fall vom 27.12.2026, 15:20: Claude ist vorn, eine Frage, drei Optionen. Die Knöpfe kommen sofort und bleiben, auch wenn Claude nach vorn kommt.
        let three: [[String: Any]] = [["question": "Welche?", "multiSelect": false, "options": [["label": "A"], ["label": "B"], ["label": "C"]]]]
        fresh(); send("PreToolUse", three, early: true)
        check(m.asks.count == 1 && m.asks.first?.live == true && m.asks.first?.questions.first?.options.count == 3 && m.mode == .peek && file() == nil && notes.isEmpty, "App vorn: Knöpfe fehlen oder die Insel klappt nicht auf")
        source.releaseFront("com.apple.Terminal")
        check(m.asks.first?.live == true && file() == nil, "App kommt nach vorn: Knöpfe verschwinden")
        if let a = m.asks.first { m.pickOption(a, "C") }
        check(file() == "answer:C" && notes.isEmpty, "App vorn: Klick auf eine Option kommt nicht an")
        wipe()
        // Nach „Später“ gibt nur die App der Session frei, nie Lotse selbst oder eine fremde App.
        fresh(); send("PreToolUse", early: true); if let a = m.asks.first { m.askLater(a) }
        source.releaseFront("local.lotse.app"); source.releaseFront("com.apple.finder"); source.releaseFront(nil)
        check(m.asks.first?.live == true && file() == nil && notes.isEmpty, "nach „Später“ gibt Lotse oder eine fremde App die Frage frei")
        source.releaseFront("com.apple.terminal")
        check(m.asks.first?.live == false && file() == "pass" && notes == ["App vorn nach „Später“"], "nach „Später“: App vorn gibt nicht frei (\(notes))")
        wipe()
        // Zeiger auf der Insel: Der Hook wartet über den Ablauf hinaus, auch wenn die Frage erst unter dem Zeiger ankommt.
        fresh(); send("PreToolUse", early: true); m.setHover(true)
        check(file("ask-f.hold") != nil, "Zeiger auf der Karte hält die Frage nicht")
        m.setHover(false)
        check(file("ask-f.hold") == nil, "Zeiger weg: Frage bleibt gehalten")
        m.setHover(true); source.injectFree("ask-f")
        check(file("ask-f.hold") == nil && notes == ["Zeit abgelaufen"], "Ablauf steht nicht im Protokoll oder lässt den Halt liegen (\(notes))")
        wipe()
        fresh(); m.setHover(true); send("PreToolUse", early: true)
        check(file("ask-f.hold") != nil, "Frage unter dem Zeiger wird nicht gehalten")
        m.setHover(false); wipe()
        // Wer die Session öffnet, sucht die Frage dort.
        fresh(); send("PreToolUse", early: true); source.handOver("f", "Session geöffnet")
        check(m.asks.first?.live == false && file() == "pass" && notes == ["Session geöffnet"], "Session geöffnet: Frage hängt weiter in der Insel (\(notes))")
        wipe()
        fresh(); send("PreToolUse", early: true); m.askInApp(m.asks[0], shortcut: true)
        check(file() == "pass" && notes == ["Kürzel"] && opened == 1, "Kürzel gibt nicht frei (\(notes))")
        wipe()
        // „In Claude beantworten“ gibt frei, öffnet die Session und klappt nicht noch einmal auf.
        fresh(); send("PreToolUse", early: true); m.askInApp(m.asks[0])
        let freed = file() == "pass"
        send("PermissionRequest"); spin(0.5)
        check(notes == ["Klick"] && opened == 1 && freed && m.mode == .compact && m.asks.first?.live == false, "„In Claude beantworten“ gibt nicht frei oder klappt wieder auf")
        wipe()
        // Abbruch (Esc) räumt ab. Eine Freigabe derselben Session lässt die wartende Frage stehen.
        fresh(); send("PreToolUse", early: true)
        source.inject(["hook_event_name": "PermissionRequest", "session_id": "f", "tool_name": "Bash", "tool_input": ["command": "ls"]], file: "ask-b")
        check(m.asks.map(\.id) == ["ask-b", "ask-f"], "Freigabe verdrängt die wartende Frage")
        if let b = m.asks.first { m.answer?(b, "allow") }
        check(file("ask-b") == "allow" && m.asks.map(\.id) == ["ask-f"] && m.sessions.first?.status == .waiting, "nach der Freigabe fehlt die Frage")
        source.injectEnd("ask-f")
        check(m.asks.isEmpty, "abgebrochene Frage bleibt stehen")
        wipe()
        // Mehrere Fragen oder Mehrfachauswahl: wie bisher.
        for q in [one + one, [one[0].merging(["multiSelect": true]) { $1 }]] {
            fresh(); send("PreToolUse", q, early: true)
            check(m.asks.isEmpty && file() == "pass", "mehrere Antworten: Hook wartet trotzdem")
            send("PermissionRequest", q)
            check(notes.last == "mehrere Antworten möglich", "Mehrfachfrage steht nicht im Protokoll (\(notes))")
            check(m.asks.count == 1 && !m.asks[0].live, "mehrere Antworten erscheinen nicht wie bisher")
            wipe()
        }
        return out
    }

    /// Filter für jq: übersetzt die Ereignisse der anderen KIs in die Form von Claude Code. Eine Positivliste: Was hier nicht steht
    /// (Prompts, Dateiinhalte, Ausgaben, E-Mail-Adresse), verlässt das Werkzeug nicht. Prüfen mit `scripts/hooktest.sh`.
    static let filter = #"""
    def str: if type == "string" then . else "" end;
    def cut($n): str | .[0:$n];
    def obj: (if type == "string" then (fromjson? // {}) else . end) | if type == "object" then . else {} end;
    ((.cwd // .workspacePaths[0]? // .workspace_roots[0]?) | str) as $cwd
    | def abs: str | if . == "" or startswith("/") or startswith("~") or $cwd == "" then . else $cwd + "/" + . end;
    ((.toolCall // {}) | obj) as $call
    | ((.tool_input // $call.args) | obj) as $in
    | ((.tool_name // $call.name) | str) as $name
    | ({"Shell": "Bash", "run_command": "Bash", "read_file": "Read", "write_file": "Write", "edit_file": "Edit", "apply_patch": "Edit",
        "search_web": "WebSearch", "ask_question": "AskUserQuestion", "update_plan": "TodoWrite", "spawn_agent": "Agent",
        "invoke_subagent": "Agent", "Delete": "Edit"}[$name] // $name) as $tool
    | (if $name == "apply_patch" then
         [($in.command // $in.patch // $in.input) | str | split("\n")[]
          | capture("^\\s*\\*\\*\\* (?<do>Add File|Update File|Delete File|Move to): (?<file>.*\\S)")]
         | {file_path: (map(.file | abs) | unique | join("\n")), deletes: any(.[]; .do == "Delete File")}
       elif $tool == "Bash" then {command: (($in.command // $in.CommandLine) | str), description: (($in.description // $in.toolSummary) | str)}
       elif $tool == "TodoWrite" then {todos: [($in.plan // $in.todos // [])[]? | {content: ((.step // .content) | str), status}]}
       elif $tool == "AskUserQuestion" then
         {questions: [($in.questions // [$in])[]? | {question: (.question | str), multiSelect: ((.multiSelect // .is_multi_select) == true),
                      options: [(.options // .choices // [])[]? | if type == "object" then {label: (.label | str)} else {label: tostring} end]}
                      | select(.question != "")]}
       elif ["Read", "Write", "Edit", "MultiEdit"] | index([$tool]) then
         {file_path: (($in.file_path // $in.path // $in.Path // $in.target_file) | abs), deletes: ($name == "Delete")}
       elif $tool == "Grep" or $tool == "Glob" then {pattern: ($in.pattern | str)}
       elif $tool == "WebFetch" then {url: ($in.url | str)}
       elif $tool == "WebSearch" then {query: ($in.query | str)}
       elif $tool == "Agent" or $tool == "Task" then {description: ($in.description | cut(200))}
       # Wer eine Freigabe erteilt, muss alles sehen: Nur dann kommen die Angaben unbekannter Werkzeuge mit.
       elif .hook_event_name == "PermissionRequest" then $in
       else {} end) as $shown
    # Zeigt die Insel nur einen Teil (oder kommt der Befehl als Liste), sagt sie das und sperrt das Kürzel (`Risk`).
    | (if .hook_event_name == "PermissionRequest" and (["Bash", "Read", "Grep", "Glob", "WebFetch", "WebSearch"] | index([$tool]))
          and (($in | del(.timeout, .timeout_ms)) as $all | any($all | keys[]; . as $k | $all[$k] != $shown[$k])) then $shown + {more: true}
       else $shown end) as $input
    | ((.hook_event_name // .hookEventName) | str) as $raw
    | ((.terminationReason // .status) | str | ascii_downcase) as $end
    | ({"sessionStart": "SessionStart", "sessionEnd": "SessionEnd", "beforeSubmitPrompt": "UserPromptSubmit", "stop": "Stop",
        "postToolUse": "PreToolUse", "postToolUseFailure": "PreToolUse", "Interrupt": "SessionEnd"}[$raw] // $raw) as $mapped
    # Abgebrochen ist nicht fertig, ein Fehler braucht dich, und laufende Hintergrundarbeit heißt: arbeitet noch.
    | (if $mapped == "Stop" and ($end == "aborted" or $end == "user_canceled") then "SessionEnd"
       elif $mapped == "Stop" and $end == "error" then "Notification"
       elif $mapped == "Stop" and .fullyIdle == false then "PreToolUse"
       elif $mapped == "PreToolUse" and $tool == "AskUserQuestion" and ($input.questions | length) > 0 then "PermissionRequest"
       else $mapped end) as $event
    | ((.conversation_id // .session_id // .rootConversationId // .conversationId) | str) as $sid
    # Das Ende eines Unteragenten ist nicht das Ende der Unterhaltung.
    | select($sid != "" and $event != "" and ($mapped != "Stop" or (.rootConversationId // .conversationId) == .conversationId))
    | {hook_event_name: $event, session_id: $sid, cwd: $cwd, model: ((.model // .modelName) | str), tool_name: $tool, tool_input: $input,
       message: (if $event == "Notification" and $mapped == "Stop" then "Mit einem Fehler stehen geblieben." else (.message | cut(300)) end),
       last_assistant_message: (.last_assistant_message | cut(600)),
       lotse_agent: $agent, lotse_bundle: $b}
      + (if (.notification_type | type) == "string" and $mapped == "Notification" then {notification_type} else {} end)
    """#
}

/// Welche KI ein Leuchtfeuer meint – nur für VoiceOver.
private struct AgentKey: EnvironmentKey { static let defaultValue = Agent.claude }
extension EnvironmentValues {
    var agent: Agent { get { self[AgentKey.self] } set { self[AgentKey.self] = newValue } }
}
