#!/bin/sh
# Prüft den jq-Filter aus Agent.swift mit Beispiel-Ereignissen der anderen Coding-KIs, ohne Lotse und ohne diese Werkzeuge.
# Danach die Skripte für Fragen (HookScripts.ask) und Nachrichten (HookScripts.message) in einem Wegwerf-Ordner mit einer Attrappe von Lotse.
# Aufruf: scripts/hooktest.sh   (Ende 0 = alles wie erwartet)
set -u
here=$(cd "$(dirname "$0")" && pwd)
filter=$(sed -n '/static let filter = #"""/,/"""#/p' "$here/../Sources/Lotse/Agent.swift" | sed '1d;$d')
bad=0
# check <name> <ki> <ereignis> <jq-bedingung>; leere Ausgabe des Filters kommt als null an
check() {
    out=$(printf '%s' "$3" | jq -c --arg agent "$2" --arg b "" "$filter") || out='"FEHLER"'
    if printf '%s' "${out:-null}" | jq -e "$4" >/dev/null; then echo "✓ $1"; else echo "✗ $1: ${out:-verworfen}"; bad=1; fi
}

check "Codex: Prompt bleibt draußen" codex \
    '{"hook_event_name":"UserPromptSubmit","session_id":"s","cwd":"/p","model":"gpt-5.5","prompt":"GEHEIM","user_email":"GEHEIM"}' \
    '.hook_event_name == "UserPromptSubmit" and .lotse_agent == "codex" and (tostring | contains("GEHEIM") | not)'
check "Codex: Befehl mit Begründung" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":"rm -rf x","description":"Aufräumen"}}' \
    '.tool_name == "Bash" and .tool_input == {command: "rm -rf x", description: "Aufräumen"}'
check "Codex: verschwiegene Angaben werden gemeldet" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":"make","workdir":"/etc"}}' \
    '.tool_input == {command: "make", description: "", more: true}'
check "Codex: Befehl als Liste geht nicht blind durch" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"Bash","tool_input":{"command":["rm","-rf","x"]}}' \
    '.tool_input.more == true'
check "Codex: Patch wird zur Dateiliste" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch\n*** Update File: a.swift\n@@\n-GEHEIM\n+GEHEIM\n*** Delete File: ../b.swift\n*** Add File: /c.swift\n+GEHEIM\n*** End Patch"}}' \
    '.tool_name == "Edit" and .tool_input == {file_path: "/c.swift\n/p/../b.swift\n/p/a.swift", deletes: true} and (tostring | contains("GEHEIM") | not)'
check "Codex: externes Werkzeug zeigt bei der Freigabe alles" codex \
    '{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p","tool_name":"mcp__mail__send","tool_input":{"to":"a@b.de"}}' \
    '.tool_input == {to: "a@b.de"}'
check "Codex: externes Werkzeug sonst nur mit Namen" codex \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"mcp__mail__send","tool_input":{"to":"a@b.de"}}' \
    '.tool_name == "mcp__mail__send" and .tool_input == {}'
check "Codex: Plan" codex \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"update_plan","tool_input":{"plan":[{"step":"Lesen","status":"completed"},{"step":"Bauen","status":"in_progress"}]}}' \
    '.tool_name == "TodoWrite" and .tool_input.todos[1] == {content: "Bauen", status: "in_progress"}'
check "Codex: Abbruch ist nicht fertig" codex '{"hook_event_name":"Interrupt","session_id":"s","cwd":"/p"}' '.hook_event_name == "SessionEnd"'
check "Codex: letzte Antwort gekürzt" codex \
    "$(jq -nc '{hook_event_name:"Stop",session_id:"s",cwd:"/p",last_assistant_message:("x" * 2000)}')" \
    '.hook_event_name == "Stop" and (.last_assistant_message | length) == 600'
check "Copilot: Frage" copilot \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"AskUserQuestion","tool_input":{"question":"Welche Farbe?","choices":["Rot","Blau"]}}' \
    '.hook_event_name == "PermissionRequest" and .tool_input.questions[0].options == [{label: "Rot"}, {label: "Blau"}]'
check "Copilot: braucht dich" copilot \
    '{"hook_event_name":"Notification","session_id":"s","cwd":"/p","notification_type":"permission_prompt","message":"Darf ich?"}' \
    '.notification_type == "permission_prompt" and .message == "Darf ich?"'
check "Copilot: Dateiinhalt bleibt draußen" copilot \
    '{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/p","tool_name":"Edit","tool_input":{"file_path":"/p/a","old_string":"GEHEIM","new_string":"GEHEIM"}}' \
    '.tool_input.file_path == "/p/a" and (tostring | contains("GEHEIM") | not)'
check "Grok Build: Werkzeug" grok \
    '{"hook_event_name":"postToolUse","conversation_id":"c","session_id":"s","cursor_version":"3","workspace_roots":["/p"],"tool_name":"Shell","tool_input":{"command":"npm test"},"tool_output":"GEHEIM"}' \
    '.hook_event_name == "PreToolUse" and .session_id == "c" and .cwd == "/p" and .tool_input.command == "npm test" and (tostring | contains("GEHEIM") | not)'
check "Grok Build: fertig" grok '{"hook_event_name":"stop","conversation_id":"c","status":"completed"}' '.hook_event_name == "Stop"'
check "Grok Build: abgebrochen" grok '{"hook_event_name":"stop","conversation_id":"c","status":"aborted"}' '.hook_event_name == "SessionEnd"'
check "Grok Build: Fehler braucht dich" grok '{"hook_event_name":"stop","conversation_id":"c","status":"error"}' '.hook_event_name == "Notification" and .message != ""'
check "Antigravity: Befehl" antigravity \
    '{"hookEventName":"PreToolUse","conversationId":"u","rootConversationId":"r","workspacePaths":["/p"],"lastUserInput":"GEHEIM","toolCall":{"name":"run_command","args":{"CommandLine":"npm test","toolSummary":"Tests"}}}' \
    '.session_id == "r" and .cwd == "/p" and .tool_input == {command: "npm test", description: "Tests"} and (tostring | contains("GEHEIM") | not)'
check "Antigravity: Frage" antigravity \
    '{"hookEventName":"PreToolUse","conversationId":"r","toolCall":{"name":"ask_question","args":{"questions":[{"question":"Wie?","options":["A","B"],"is_multi_select":true}]}}}' \
    '.hook_event_name == "PermissionRequest" and .tool_input.questions[0].multiSelect'
check "Antigravity: fertig" antigravity \
    '{"hookEventName":"Stop","conversationId":"r","rootConversationId":"r","terminationReason":"NO_TOOL_CALL","error":"","fullyIdle":true}' '.hook_event_name == "Stop"'
check "Antigravity: Hintergrund läuft noch" antigravity \
    '{"hookEventName":"Stop","conversationId":"r","terminationReason":"NO_TOOL_CALL","fullyIdle":false}' '.hook_event_name == "PreToolUse"'
check "Antigravity: Unteragent fertig zählt nicht" antigravity \
    '{"hookEventName":"Stop","conversationId":"u","rootConversationId":"r","terminationReason":"NO_TOOL_CALL","fullyIdle":true}' '. == null'

# --- Fragen in der Insel beantworten ---
tmp=$(mktemp -d); mkdir -p "$tmp/bin" "$tmp/Library/Application Support/Lotse/events" "$tmp/Library/Application Support/Lotse/answers"
base="$tmp/Library/Application Support/Lotse"
sleep 60 & lotse=$!
trap 'kill $lotse 2>/dev/null; rm -rf "$tmp"' EXIT
# shellcheck disable=SC2016  # $1 gehört ins erzeugte Skript
printf '#!/bin/sh\n[ "$1" = -xo ] && echo %s\nexit 0\n' "$lotse" > "$tmp/bin/pgrep"; chmod +x "$tmp/bin/pgrep"
sed -n '/static let ask = """/,/^    """/p' "$here/../Sources/Lotse/HookScripts.swift" | sed '1d;$d;s/limit=45;/limit=1;/;s/limit=600;/limit=3;/;s/cap=650;/cap=4;/' > "$tmp/ask.sh"
frage='{"hook_event_name":"PreToolUse","session_id":"s","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Welche?","multiSelect":false,"options":[{"label":"Rot"},{"label":"Blau"}]}]}}'
# ende: wie der Hook die Frage beendet hat, end (beantwortet), free (an Claude abgegeben) oder leer
ende() { for e in end free; do for f in "$base"/events/*."$e"; do [ -e "$f" ] && { echo "$e"; return; }; done; done; }
# ask <name> <eingabe> <inhalt der antwort|-> <später?> <jq-bedingung für die ausgabe> <erwartete endung|->
ask() {
    rm -f "$base"/events/* "$base"/answers/*
    printf '%s' "$2" | HOME="$tmp" PATH="$tmp/bin:/usr/bin:/bin" sh "$tmp/ask.sh" > "$tmp/out" & p=$!
    n=0; while [ $n -lt 40 ] && kill -0 $p 2>/dev/null; do set -- "$1" "$2" "$3" "$4" "$5" "$6" "$base"/events/*.json; [ -f "$7" ] && break; sleep 0.05; n=$((n+1)); done
    id=$(basename "$7" .json)
    [ "$4" = ja ] && { : > "$base/answers/$id.later"; sleep 1.6; }
    [ "$4" = zeiger ] && { : > "$base/answers/$id.hold"; sleep 2.4; kill -0 $p 2>/dev/null && [ "$(ende)" != free ] || { echo "✗ $1: gibt unter dem Zeiger frei"; bad=1; }; rm -f "$base/answers/$id.hold"; }
    [ "$4" = bleibt ] && : > "$base/answers/$id.hold"
    [ "$3" = - ] || printf '%s' "$3" > "$base/answers/$id"
    wait $p
    end=$(ende)
    out=$(cat "$tmp/out")
    if printf '%s' "${out:-null}" | jq -e "$5" >/dev/null && [ "${end:--}" = "$6" ]; then echo "✓ $1"; else echo "✗ $1: ${out:-ohne Ausgabe}, Ende ${end:--}"; bad=1; fi
}
ask "Frage: Antwort" "$frage" "answer:Blau" nein '.hookSpecificOutput | .permissionDecision == "allow" and .updatedInput.answers == {"Welche?": "Blau"} and (.updatedInput.questions | length) == 1' end
ask "Frage: ungültige Antwort" "$frage" "answer:Gelb" nein '. == null' free
ask "Frage: freigegeben" "$frage" "pass" nein '. == null' free
ask "Frage: Zeit abgelaufen" "$frage" - nein '. == null' free
ask 'Frage: Antwort nach „Später“' "$frage" "answer:Rot" ja '.hookSpecificOutput.updatedInput.answers == {"Welche?": "Rot"}' end
ask "Frage: Zeiger auf der Karte hält, danach frei" "$frage" - zeiger '. == null' free
ask "Frage: Antwort nach dem Ablauf unter dem Zeiger" "$frage" "answer:Blau" zeiger '.hookSpecificOutput.updatedInput.answers == {"Welche?": "Blau"}' end
ask "Frage: Zeiger bleibt liegen, Obergrenze greift" "$frage" - bleibt '. == null' free
ask "Frage: Mehrfachauswahl fragt Claude selbst" "$(printf '%s' "$frage" | jq -c '.tool_input.questions[0].multiSelect = true')" - nein '. == null' -
ask "Frage: zwei Fragen fragt Claude selbst" "$(printf '%s' "$frage" | jq -c '.tool_input.questions += .tool_input.questions')" - nein '. == null' -
# --- Nachricht an die laufende Session ---
sed -n '/static let message = """/,/^    """/p' "$here/../Sources/Lotse/HookScripts.swift" | sed '1d;$d' > "$tmp/message.sh"
# Ein Rückstrich hieße in Swift etwas anderes als hier: Dann prüfte dieser Test nicht das Skript, das Lotse schreibt.
if [ ! -s "$tmp/message.sh" ] || grep -qF "\\" "$tmp/message.sh"; then echo "✗ Nachricht: Skript fehlt oder enthält Rückstriche"; bad=1; fi
sid=11111111-2222-3333-4444-555555555555; auftrag=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee; id=99999999-8888-7777-6666-555555555555
mkdir -m 700 "$base/messages"
# leg <auftrag> <ablauf in s> <text>
leg() { jq -nc --arg id $id --arg s $sid --arg p "$1" --arg t "$3" --argjson e "$(($(date +%s) + $2))" '{id:$id,session:$s,prompt:$p,text:$t,expires:$e}' > "$base/messages/$sid.msg"; }
# nachricht <name> <eingabe> <jq-bedingung für die ausgabe> <erwartete meldung|-> <wartet danach noch? ja|nein> [ready]
nachricht() {
    rm -f "$base"/events/*
    out=$(printf '%s' "$2" | HOME="$tmp" PATH="$tmp/bin:/usr/bin:/bin" sh "$tmp/message.sh" ${6:+"$6"}); rc=$?
    told=$(cat "$base"/events/*.json 2>/dev/null | jq -r .hook_event_name)
    [ -e "$base/messages/$sid.msg" ] && rest=ja || rest=nein
    if [ $rc = 0 ] && printf '%s' "${out:-null}" | jq -e "$3" >/dev/null && [ "${told:--}" = "$4" ] && [ "$rest" = "$5" ]; then echo "✓ $1"
    else echo "✗ $1: Ende $rc, ${out:-ohne Ausgabe}, Meldung ${told:--}, wartet noch: $rest"; bad=1; fi
}
# ereignis <name> [weitere felder]
ereignis() { mehr=${2:-}; [ -n "$mehr" ] || mehr='{}'; jq -nc --arg e "$1" --arg s $sid --arg p $auftrag "{hook_event_name:\$e,session_id:\$s,prompt_id:\$p,tool_response:\"GEHEIM\"} + $mehr"; }
nachricht "Nachricht: nichts wartet" "$(ereignis PostToolUse)" '. == null' - nein
# shellcheck disable=SC2016  # $(id) soll als Text durchgehen
leg $auftrag 600 'Nimm "Blau" $(id)'
nachricht "Nachricht: Unteragent lässt sie liegen" "$(ereignis PostToolUse '{agent_id:"u"}')" '. == null' - ja
nachricht "Nachricht: fremde Session lässt sie liegen" "$(ereignis PostToolUse '{session_id:"22222222-2222-3333-4444-555555555555"}')" '. == null' - ja
nachricht "Nachricht: Pfad als Kennung" "$(ereignis PostToolUse "{session_id:\"../messages/$sid\"}")" '. == null' - ja
nachricht "Nachricht: unlesbare Eingabe" 'kein json' '. == null' - ja
# shellcheck disable=SC2016
nachricht "Nachricht: nach einem Werkzeug" "$(ereignis PostToolUse)" '.hookSpecificOutput | .hookEventName == "PostToolUse" and (.additionalContext | endswith("\n\nNimm \"Blau\" $(id)"))' MessageGot nein
leg $auftrag 600 Blau; nachricht "Nachricht: am Ende arbeitet Claude weiter" "$(ereignis Stop)" '.decision == "block" and (.reason | endswith("Blau"))' MessageGot nein
leg bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee 600 Blau; nachricht "Nachricht: alter Auftrag wird verworfen" "$(ereignis PostToolUse)" '. == null' MessageLost nein
leg $auftrag -1 Blau; nachricht "Nachricht: abgelaufen" "$(ereignis PostToolUse)" '. == null' MessageLost nein
leg $auftrag 600 "$(printf '%1001s' x)"; nachricht "Nachricht: zu lang" "$(ereignis PostToolUse)" '. == null' MessageLost nein
nachricht "Nachricht: Session meldet sich bereit" "$(ereignis UserPromptSubmit '{prompt:"GEHEIM"}')" '. == null' MessageReady nein ready
exit $bad
