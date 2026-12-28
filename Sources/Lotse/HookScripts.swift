import Foundation

/// Die Skripte, die Lotse in Claude Code als Hooks einträgt, mit Namen als Argument auch in die anderen Coding-KIs (`Agent`). Sie legen nur ab, was die Insel zeigt.
enum HookScripts {
    /// Legt Ereignisse für die Insel ab. Blockiert nie.
    static let event = """
    #!/bin/sh
    # Lotse: legt Hook-Ereignisse von Claude Code und, mit Namen als Argument, von anderen Coding-KIs fuer die Insel ab. Blockiert nie.
    umask 077
    a="$1"
    b="$HOME/Library/Application Support/Lotse"
    d="$b/events"
    # Antigravity erwartet auf jeden Hook eine Antwort. Leer heisst: nichts einzuwenden.
    [ "$a" = antigravity ] && printf '{}'
    [ -d "$d" ] || exit 0
    pgrep -xq Lotse || exit 0
    f="$d/$(date +%s)-$$-$RANDOM"
    in=$(cat)
    # Grok Build (frueher Cursor) ruft auch die Hooks von Claude Code auf. Ist es selbst verbunden, kaeme alles doppelt.
    case "$a:$in" in
        :*'"cursor_version"'*) grep -q Lotse/claude-hook.sh "$HOME/.cursor/hooks.json" 2>/dev/null && exit 0; a=grok ;;
    esac
    if [ -n "$a" ]; then
        printf '%s' "$in" | /usr/bin/jq -c --arg agent "$a" --arg b "$__CFBundleIdentifier" -f "$b/agents.jq" > "$f.tmp" 2>/dev/null
        if [ -s "$f.tmp" ]; then mv "$f.tmp" "$f.json" 2>/dev/null; else rm -f "$f.tmp"; fi
        exit 0
    fi
    # Nur das Nötige behalten (keine Dateiinhalte/Tool-Ausgaben) und merken, wo die Session läuft.
    printf '%s' "$in" | /usr/bin/jq -c --arg h "$CLAUDE_CODE_HOST_SESSION_ID" --arg e "$CLAUDE_CODE_ENTRYPOINT" --arg b "$__CFBundleIdentifier" \
        'del(.tool_response, .tool_input.content, .tool_input.new_string, .tool_input.old_string, .tool_input.edits, .tool_input.new_source, .tool_input.prompt, .tool_input.answers, .tool_input.annotations, .prompt) | (if (.last_assistant_message | type) == "string" then .last_assistant_message |= .[0:600] else . end) + {lotse_host:$h, lotse_entry:$e, lotse_bundle:$b}' \
        > "$f.tmp" 2>/dev/null || { rm -f "$f.tmp"; exit 0; }
    mv "$f.tmp" "$f.json" 2>/dev/null
    exit 0
    """

    /// Meldet eine Freigabe-Anfrage und wartet kurz auf die Antwort aus der Insel.
    /// Ohne Antwort endet das Skript ohne Entscheidung, dann fragt Claude (oder Codex) ganz normal selbst.
    /// Vor einer einzelnen Frage von Claude wartet es ebenso und gibt die angeklickte Option zurück (45 s, nach „Später“ 10 Minuten;
    /// liegt der Zeiger auf der Insel, bis er weg ist, zusammen höchstens `cap` Sekunden, knapp unter dem Zeitlimit des Hooks in `ClaudeHooks`).
    static let ask = """
    #!/bin/sh
    umask 077
    b="$HOME/Library/Application Support/Lotse"
    [ -d "$b/events" ] || exit 0
    pgrep -xq Lotse || exit 0
    id="ask-$(date +%s)-$$"
    in=$(cat)
    tool=$(printf '%s' "$in" | /usr/bin/jq -r '.tool_name // ""' 2>/dev/null)
    # Vor einer Frage von Claude (PreToolUse, synchron): Genau eine Frage ohne Mehrfachauswahl laesst sich in der Insel beantworten.
    # Alles andere geht ohne Ausgabe weiter, dann fragt Claude selbst und PermissionRequest meldet es wie bisher.
    if [ -z "$1" ] && [ "$(printf '%s' "$in" | /usr/bin/jq -r '.hook_event_name // ""' 2>/dev/null)" = PreToolUse ]; then
        printf '%s' "$in" | /usr/bin/jq -e '.tool_name == "AskUserQuestion" and .cursor_version == null and (.tool_input.questions | length == 1 and (.[0] | (.question | type == "string" and . != "") and .multiSelect != true and (.options | length > 0)))' > /dev/null 2>&1 || exit 0
        a="$b/answers/$id"
        lotse=$(pgrep -xo Lotse)
        # .end: beantwortet oder abgebrochen, die Karte geht. .free: Claude fragt jetzt selbst, die Karte bleibt.
        leave() { rm -f "$a" "$a.later" "$a.hold"; : > "$b/events/$id.$1"; }
        trap 'leave end; exit 0' TERM INT HUP
        printf '%s' "$in" | /usr/bin/jq -c --arg h "$CLAUDE_CODE_HOST_SESSION_ID" --arg e "$CLAUDE_CODE_ENTRYPOINT" --arg b "$__CFBundleIdentifier" \
            '. + {lotse_host:$h, lotse_entry:$e, lotse_bundle:$b, lotse_question:true}' > "$b/events/$id.tmp" 2>/dev/null || { rm -f "$b/events/$id.tmp"; exit 0; }
        mv "$b/events/$id.tmp" "$b/events/$id.json" 2>/dev/null || exit 0
        limit=45; cap=650; from=$(date +%s); start=$from; i=0
        while :; do
            if [ -f "$a" ]; then
                # Die Antwort gilt nur, wenn sie wirklich unter den Optionen steht. Alles andere heisst: Claude fragt selbst.
                out=$(printf '%s' "$in" | /usr/bin/jq -c --rawfile r "$a" '.tool_input as $t | $t.questions[0] as $q | ($r | ltrimstr("answer:")) as $l
                    | if ($r | startswith("answer:")) and any($q.options[]; .label == $l)
                      then {hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:($t + {answers:{($q.question):$l}})}} else empty end' 2>/dev/null)
                if [ -n "$out" ]; then leave end; printf '%s' "$out"; else leave free; fi
                exit 0
            fi
            if [ -f "$a.later" ]; then rm -f "$a.later"; limit=600; from=$(date +%s); fi
            # Lotse beendet oder neu gestartet: Niemand kennt die Frage mehr.
            kill -0 "$lotse" 2>/dev/null || { rm -f "$a" "$a.later" "$a.hold" "$b/events/$id.json"; exit 0; }
            i=$((i+1))
            # .hold: Der Zeiger liegt auf der Insel, dann verschwindet kein Knopf unter der Maus.
            if [ $((i % 5)) -eq 0 ]; then
                now=$(date +%s)
                if [ $((now - start)) -ge $cap ] || { [ $((now - from)) -ge $limit ] && [ ! -f "$a.hold" ]; }; then leave free; exit 0; fi
            fi
            sleep 0.2
        done
    fi
    if [ -n "$1" ]; then
        printf '%s' "$in" | /usr/bin/jq -c --arg agent "$1" --arg b "$__CFBundleIdentifier" -f "$b/agents.jq" > "$b/events/$id.tmp" 2>/dev/null
        [ -s "$b/events/$id.tmp" ] || { rm -f "$b/events/$id.tmp"; exit 0; }
    else
        printf '%s' "$in" | /usr/bin/jq -c --arg h "$CLAUDE_CODE_HOST_SESSION_ID" --arg e "$CLAUDE_CODE_ENTRYPOINT" --arg b "$__CFBundleIdentifier" \
            '(if ((.tool_name // "") | test("^(Edit|Write|MultiEdit|NotebookEdit)$")) then del(.tool_input.content, .tool_input.new_string, .tool_input.old_string, .tool_input.edits, .tool_input.new_source) elif ((.tool_name // "") | test("^(Task|Agent)$")) then del(.tool_input.prompt) else . end) + {lotse_host:$h, lotse_entry:$e, lotse_bundle:$b}' \
            > "$b/events/$id.tmp" 2>/dev/null || { rm -f "$b/events/$id.tmp"; exit 0; }
    fi
    mv "$b/events/$id.tmp" "$b/events/$id.json" 2>/dev/null || exit 0
    # Eine Frage an dich ist keine Freigabe: nur melden, beantwortet wird sie in Claude.
    [ "$tool" = "AskUserQuestion" ] && exit 0
    a="$b/answers/$id"
    finish() { rm -f "$a"; : > "$b/events/$id.end"; }
    trap 'finish; exit 0' TERM INT HUP
    i=0
    while [ $i -lt 225 ]; do
        if [ -f "$a" ]; then
            r=$(cat "$a"); finish
            case "$r" in
                allow) printf '%s' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
                deny) printf '%s' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"In Lotse abgelehnt."}}}' ;;
            esac
            exit 0
        fi
        sleep 0.2
        i=$((i+1))
    done
    finish
    exit 0
    """

    /// Gibt eine in der Insel eingetippte Nachricht an genau die Session weiter, für die sie bestimmt ist: nach einem Werkzeug als Zusatz, am Ende
    /// als Grund weiterzumachen. Wartet nie; jeder Fehler endet still mit 0. Das Postfach und seine Regeln: `Mailbox`.
    /// Ohne Rückstriche schreiben: `scripts/hooktest.sh` liest den Text so, wie er hier steht.
    static let message = """
    #!/bin/sh
    # Lotse: gibt eine in der Insel eingetippte Nachricht an die laufende Session von Claude Code. Haelt Claude nie auf.
    umask 077
    b="$HOME/Library/Application Support/Lotse"
    m="$b/messages"
    do=$1
    # Der Normalfall: Nichts wartet, dann endet es hier, bevor die Eingabe ueberhaupt gelesen wird.
    if [ "$do" != ready ]; then set -- "$m"/*.msg; [ -e "$1" ] || exit 0; fi
    in=$(cat)
    # Kennungen werden zu Dateinamen: nur echte UUIDs. Unteragenten und Grok Build (cursor_version) bekommen nichts.
    ids=$(printf '%s' "$in" | /usr/bin/jq -r '
        def uuid: type == "string" and length == 36 and test("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$");
        select(.agent_id == null and .cursor_version == null and (.session_id | uuid) and (.prompt_id | uuid))
        | select(.hook_event_name | IN("UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "Stop"))
        | .session_id + " " + .prompt_id + " " + .hook_event_name' 2>/dev/null)
    [ -n "$ids" ] || exit 0
    set -f; IFS=' '
    set -- $ids
    sid=$1; prompt=$2; event=$3
    # tell <ereignis> <nachricht>: Meldung an Lotse, nie mit dem Text.
    tell() {
        [ -d "$b/events" ] || return 0
        t="$b/events/$(date +%s)-$$-$1"
        printf '{"hook_event_name":"%s","session_id":"%s","prompt_id":"%s","message_id":"%s","at":"%s"}' "$1" "$sid" "$prompt" "$2" "$event" > "$t.tmp" 2>/dev/null             && mv "$t.tmp" "$t.json" 2>/dev/null
    }
    if [ "$do" = ready ]; then
        [ "$event" = UserPromptSubmit ] && pgrep -xq Lotse && tell MessageReady ""
        exit 0
    fi
    [ "$event" != UserPromptSubmit ] || exit 0
    # Ordner und Datei gehoeren diesem Benutzer und sind keine Verweise.
    [ -d "$m" ] && [ ! -L "$m" ] && [ -O "$m" ] || exit 0
    f="$m/$sid.msg"; c="$m/$sid.$$.claim"
    [ -f "$f" ] && [ ! -L "$f" ] && [ -O "$f" ] || exit 0
    # Wer sie wegnimmt, hat sie: Laufen mehrere Werkzeuge zugleich, gelingt das genau einem.
    mv "$f" "$c" 2>/dev/null || exit 0
    trap 'rm -f "$c"' EXIT
    trap 'exit 0' TERM INT HUP PIPE
    [ -f "$c" ] && [ ! -L "$c" ] && [ -O "$c" ] || exit 0
    [ "$(($(wc -c < "$c")))" -le 16384 ] || exit 0
    id=$(/usr/bin/jq -r '.id | select(type == "string" and length == 36 and test("^[0-9a-fA-F-]+$"))' "$c" 2>/dev/null)
    [ -n "$id" ] || exit 0
    # Ohne Lotse wartet niemand mehr auf die Zustellung.
    pgrep -xq Lotse || exit 0
    out=$(/usr/bin/jq -c --arg s "$sid" --arg p "$prompt" --arg e "$event" --argjson now "$(date +%s)" '
        select(.session == $s and .prompt == $p and (.expires | type) == "number" and .expires > $now and .expires <= $now + 660
            and (.text | type) == "string" and (.text | length) > 0 and (.text | length) <= 1000)
        | ("Nachricht der Person, die dich gerade bedient. Sie hat sie eben in Lotse eingetippt, während du arbeitest. Berücksichtige sie ab jetzt wie eine Eingabe im Chat:" + ([10, 10] | implode) + .text) as $t
        | if $e == "Stop" then {decision: "block", reason: $t} else {hookSpecificOutput: {hookEventName: $e, additionalContext: $t}} end' "$c" 2>/dev/null)
    if [ -n "$out" ] && printf '%s' "$out"; then tell MessageGot "$id"; else tell MessageLost "$id"; fi
    exit 0
    """

    /// Führt die Skripte in einem Wegwerf-Ordner aus und prüft, was sie ablegen (`Lotse --selftest`).
    static func selfTest() -> [String] {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("lotse-hook-\(UUID().uuidString)")
        let events = home.appendingPathComponent("Library/Application Support/Lotse/events")
        defer { try? fm.removeItem(at: home) }
        do { try fm.createDirectory(at: events, withIntermediateDirectories: true) } catch { return ["Hook: Testordner – \(error)"] }
        // Die Skripte fragen mit `pgrep`, ob Lotse läuft. Den eigenen Vorfahren, also diesen Selbsttest, zeigt es nicht an:
        // Ein Stellvertreter antwortet, damit der Test nicht davon abhängt, ob nebenbei eine installierte App läuft.
        let bin = home.appendingPathComponent("bin")
        func running(_ yes: Bool) {
            let u = bin.appendingPathComponent("pgrep")
            try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
            try? "#!/bin/sh\nexit \(yes ? 0 : 1)\n".write(to: u, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        running(true)

        /// Schickt `input` durch das Skript, gibt die neuen Dateien zurück und räumt sie weg.
        func run(_ input: String, _ script: String = event) -> [(name: String, text: String, rights: Int)] {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", script]
            p.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "PATH": bin.path + ":/usr/bin:/bin"]) { $1 }
            p.standardInput = pipe
            guard (try? p.run()) != nil else { return [] }
            pipe.fileHandleForWriting.write(Data(input.utf8))
            try? pipe.fileHandleForWriting.close()
            p.waitUntilExit()
            return ((try? fm.contentsOfDirectory(atPath: events.path)) ?? []).map { name in
                let u = events.appendingPathComponent(name)
                let rights = ((try? fm.attributesOfItem(atPath: u.path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0
                defer { try? fm.removeItem(at: u) }
                return (name, (try? String(contentsOf: u, encoding: .utf8)) ?? "", rights)
            }
        }

        var bad: [String] = []
        let good = run(#"{"hook_event_name":"PostToolUse","prompt":"GEHEIM","tool_response":"GEHEIM","tool_input":{"file_path":"/a","content":"GEHEIM","new_string":"GEHEIM","old_string":"GEHEIM","prompt":"GEHEIM","answers":{"Welche?":"GEHEIM"},"new_source":"GEHEIM","edits":[{"new_string":"GEHEIM"}]}}"#)
        if good.count != 1 || good.first?.name.hasSuffix(".json") != true { bad.append("Hook: Ereignis nicht abgelegt (\(good.map(\.name)))") }
        if good.contains(where: { $0.text.contains("GEHEIM") }) { bad.append("Hook: Prompt oder Dateiinhalt landet in der Ablage") }
        if good.contains(where: { $0.rights & 0o077 != 0 }) { bad.append("Hook: Ereignis ist für andere Benutzer lesbar") }
        // Was jq nicht lesen kann, lässt sich nicht bereinigen und darf deshalb nicht liegen bleiben.
        let broken = run(#"{"prompt":"GEHEIM""#)
        if !broken.isEmpty { bad.append("Hook: unlesbares Ereignis roh abgelegt (\(broken.map(\.name)))") }
        // Die Freigabe zeigt bei Dateien nur den Pfad, bei Agenten nur die Beschreibung. Hier ohne die Wartezeit auf eine Antwort.
        for (tool, fields) in [("Write", #""content":"GEHEIM""#), ("Edit", #""old_string":"GEHEIM","new_string":"GEHEIM""#),
                               ("MultiEdit", #""edits":[{"new_string":"GEHEIM"}]"#), ("NotebookEdit", #""new_source":"GEHEIM""#),
                               ("Agent", #""prompt":"GEHEIM""#)] {
            let asked = run(#"{"tool_name":"\#(tool)","tool_input":{\#(fields)}}"#, ask.replacingOccurrences(of: "-lt 225", with: "-lt 0"))
            if !asked.contains(where: { $0.name.hasSuffix(".json") }) { bad.append("Hook: Freigabe für \(tool) nicht abgelegt") }
            if asked.contains(where: { $0.text.contains("GEHEIM") }) { bad.append("Hook: Freigabe für \(tool) legt Inhalte ab") }
        }
        bad += questionTest(home: home, events: events, bin: bin)
        running(false)
        if !run(#"{"hook_event_name":"Stop"}"#).isEmpty || !run(#"{"tool_name":"Bash"}"#, ask).isEmpty { bad.append("Hook: legt etwas ab, obwohl Lotse nicht läuft") }
        return bad
    }

    /// Frage vor Claude (PreToolUse, synchron): Was kommt zurück, was bleibt für die Insel liegen? Wartezeiten verkürzt (45 → 1 s, 600 → 3 s).
    private static func questionTest(home: URL, events: URL, bin: URL) -> [String] {
        let fm = FileManager.default, answers = home.appendingPathComponent("Library/Application Support/Lotse/answers")
        try? fm.createDirectory(at: answers, withIntermediateDirectories: true)
        let script = ask.replacingOccurrences(of: "limit=45;", with: "limit=1;").replacingOccurrences(of: "limit=600;", with: "limit=3;")
        // Eine Attrappe von Lotse, deren Ende das Skript bemerken muss.
        let lotse = Process()
        lotse.executableURL = URL(fileURLWithPath: "/bin/sleep"); lotse.arguments = ["60"]
        guard (try? lotse.run()) != nil else { return ["Hook Frage: Attrappe startet nicht"] }
        defer { lotse.terminate() }
        let stub = bin.appendingPathComponent("pgrep")
        try? "#!/bin/sh\n[ \"$1\" = -xo ] && echo \(lotse.processIdentifier)\nexit 0\n".write(to: stub, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        func input(_ questions: Int = 1, multi: Bool = false, event: String = "PreToolUse", more: String = "") -> String {
            let q = #"{"question":"Welche \"Farbe\"?","header":"Farbe","multiSelect":\#(multi),"options":[{"label":"Rot","description":"r"},{"label":"Blau & Grün","description":"b"}]}"#
            return #"{"hook_event_name":"\#(event)","session_id":"s","tool_name":"AskUserQuestion","tool_input":{"questions":[\#(Array(repeating: q, count: questions).joined(separator: ","))]}\#(more)}"#
        }
        /// Startet das Skript, führt `act` aus, sobald die Frage in der Ablage liegt, und wartet auf das Ende.
        func run(_ text: String, _ act: (_ id: String, _ p: Process) -> Void = { _, _ in }) -> (out: String, left: Set<String>, asked: Bool, seconds: Double) {
            let p = Process(), pipe = Pipe(), back = Pipe(), t = Date()
            p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", script]
            p.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "PATH": bin.path + ":/usr/bin:/bin"]) { $1 }
            p.standardInput = pipe; p.standardOutput = back
            guard (try? p.run()) != nil else { return ("", [], false, 0) }
            pipe.fileHandleForWriting.write(Data(text.utf8)); try? pipe.fileHandleForWriting.close()
            var id: String?
            while id == nil, p.isRunning {
                id = ((try? fm.contentsOfDirectory(atPath: events.path)) ?? []).first { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
                usleep(20_000)
            }
            if let id { act(id, p) }
            let data = back.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            var left = Set<String>()
            for dir in [events, answers] {
                for n in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                    left.insert((dir == answers ? "answers." : "") + (n as NSString).pathExtension)
                    try? fm.removeItem(at: dir.appendingPathComponent(n))
                }
            }
            return (String(data: data, encoding: .utf8) ?? "", left, left.contains("json"), Date().timeIntervalSince(t))
        }
        func put(_ id: String, _ text: String) { try? text.write(to: answers.appendingPathComponent(id), atomically: true, encoding: .utf8) }
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Hook Frage: \(what)") } }

        var r = run(input()) { id, _ in put(id, "answer:Blau & Grün") }
        let out = ((try? JSONSerialization.jsonObject(with: Data(r.out.utf8))) as? [String: Any])?["hookSpecificOutput"] as? [String: Any]
        let updated = out?["updatedInput"] as? [String: Any]
        check(out?["hookEventName"] as? String == "PreToolUse" && out?["permissionDecision"] as? String == "allow"
              && updated?["answers"] as? [String: String] == ["Welche \"Farbe\"?": "Blau & Grün"]
              && ((updated?["questions"] as? [[String: Any]])?.first?["options"] as? [Any])?.count == 2, "Antwort kommt nicht richtig zurück (\(r.out))")
        check(r.left == ["json", "end"], "nach der Antwort liegt \(r.left)")
        r = run(input()) { id, _ in put(id, "answer:Gelb") }
        check(r.out.isEmpty && r.left == ["json", "free"], "Antwort, die keine Option ist, geht durch (\(r.out), \(r.left))")
        r = run(input()) { id, _ in put(id, "pass") }
        check(r.out.isEmpty && r.left == ["json", "free"] && r.seconds < 0.9, "Freigabe endet nicht sofort (\(r.seconds) s, \(r.left))")
        r = run(input())
        check(r.out.isEmpty && r.left == ["json", "free"] && r.seconds < 2.9, "Ablauf ohne Klick: \(r.seconds) s, \(r.left)")
        r = run(input()) { id, _ in put(id + ".later", "") }
        check(r.out.isEmpty && r.left == ["json", "free"] && r.seconds > 2, "„Später“ verlängert nicht (\(r.seconds) s, \(r.left))")
        r = run(input()) { id, _ in put(id + ".later", ""); usleep(1_600_000); put(id, "answer:Rot") }
        check(r.out.contains(#""Rot"}"#), "Antwort nach „Später“ geht verloren")
        r = run(input()) { _, p in p.terminate() }
        check(r.out.isEmpty && r.left == ["json", "end"], "Abbruch in Claude räumt die Karte nicht ab (\(r.left))")
        for (what, text) in [("zwei Fragen", input(2)), ("Mehrfachauswahl", input(multi: true)), ("Grok Build", input(more: #","cursor_version":"3""#))] {
            r = run(text)
            check(!r.asked && r.out.isEmpty && r.left.isEmpty && r.seconds < 0.9, "\(what): wartet, statt Claude selbst fragen zu lassen")
        }
        r = run(input(event: "PermissionRequest"))
        check(r.asked && r.out.isEmpty && r.left == ["json"] && r.seconds < 0.9, "PermissionRequest einer Frage meldet nicht wie bisher (\(r.left))")
        r = run(input()) { _, _ in lotse.terminate(); lotse.waitUntilExit() }
        check(r.out.isEmpty && r.seconds < 0.9, "Lotse beendet: Der Hook wartet \(r.seconds) s weiter")
        return bad
    }
}
