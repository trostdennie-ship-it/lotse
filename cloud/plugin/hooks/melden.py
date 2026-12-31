#!/usr/bin/env python3
"""Meldet den Zustand dieser Claude-Sitzung verschlüsselt an Lotse.

Lesen kann ihn nur der Mac mit dem privaten Schlüssel. Fehlt etwas (openssl, curl, Einrichtung, Netz),
endet das Skript still: Es darf Claude nie stören und schreibt nichts auf die Ausgabe.
"""
import base64, fcntl, hashlib, json, os, re, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EVERY = 8          # Sekunden zwischen zwei Meldungen, wenn sich nur der Handgriff ändert
BLOCK = 440        # RSA-4096 mit OAEP-SHA256 fasst 446 Bytes
BLOCKS = 3


def cut(text, size):
    """Eine Zeile, höchstens `size` Bytes, nie mitten im Zeichen."""
    line = " ".join(str(text or "").split())
    raw = line.encode()
    return line if len(raw) <= size else raw[: size - 3].decode(errors="ignore").rstrip() + "…"


def plan_of(text):
    """Checkliste eines Projekt-Threads: ✓ erledigt, ✱ läuft, ○ offen."""
    text = text or ""
    marks = re.findall(r"^\s*([✓✱○])\s*(.*)$", text, re.M)
    done = sum(m == "✓" for m, _ in marks)
    head = next((line.strip() for line in text.splitlines() if line.strip()), "")
    return done, len(marks), next((t for m, t in marks if m == "✱"), ""), "" if head[:1] in "✓✱○" else head


def first_sentence(text):
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text or "")
    text = " ".join(re.sub(r"[*_`#>]+", "", text).split())
    parts = re.split(r"(?<=[.!?])\s", text)
    return " ".join(parts[:2]) if len(parts[0]) < 25 else parts[0]      # „Fertig.“ allein sagt nichts


def read_prompt(s, text):
    """Projekt, Thread und Titel stehen in der Nachricht, mit der ein Projekt-Thread geweckt wird."""
    m = re.search(r'<project id="(chan_\w+)"([^>]*)>', text)
    if m:
        s["c"] = m[1]
        name = re.search(r'\bname="([^"]*)"', m[2])
        if name:
            s["p"] = unescape(name[1])
        thread = re.search(r'<thread ts="(cmsg_\w+)"', text)
        if thread and not s.get("g"):
            # Ein Thread hört immer dieselbe Kennung. Wechselt sie, ist das hier der Haupt-Chat des Projekts.
            if s.get("h", thread[1]) != thread[1]:
                s["g"] = 1; s.pop("h")
            else:
                s["h"] = thread[1]
    title = re.search(r'^Thread title: "(.*)"$', text, re.M)
    if title:
        s["t"] = title[1]; s["f"] = 1
    if not s.get("c") and os.environ.get("CLAUDE_CODE_ENTRYPOINT") != "remote_projects":
        # Einzelne Sitzung: Der erste Auftrag gibt ihr den Namen.
        if not s.get("t"):
            plain = re.sub(r"<(\w[\w-]*)[^>]*>.*?</\1>", " ", text, flags=re.S)
            s["t"] = " ".join(plain.split())
    # Offen bleibt eine Rückfrage, bis die Person selbst geantwortet hat, nicht bis zum nächsten Ereignis.
    return not s.get("c") or 'from="human"' in text or 'reason="decision-chosen"' in text


def unescape(t):
    import html
    return html.unescape(t)


def answer(s, inp):
    s["l"] = first_sentence(inp.get("text"))
    if inp.get("update_type") == "needs_you" and not s.get("q"):
        s["q"] = s["l"]


def change(s, e, now):
    """Den Zustand fortschreiben. Rückgabe: 2 = sofort melden, 1 = gedrosselt, 0 = nichts zu melden."""
    event, tool, inp = e.get("hook_event_name"), e.get("tool_name") or "", e.get("tool_input") or {}
    if e.get("session_title"):
        s["t"] = e["session_title"]; s["f"] = 1
    short = tool.rsplit("__", 1)[-1] if tool.startswith("mcp__") else tool
    if event == "UserPromptSubmit":
        if read_prompt(s, e.get("prompt") or ""):
            s.pop("q", None)
        s.update(w="work", b=now, u="", a="", z="")
        s.pop("l", None)
        return 2
    if event == "PreToolUse":
        level, was = 1, s.get("w")
        s["w"] = "work"
        s.setdefault("b", now)
        if short == "request_decision" and inp.get("question"):
            s["q"] = inp["question"]; return 0
        if short == "post_message":
            answer(s, inp); return 0
        if short == "edit_message":
            return 0
        if short == "close_decision":
            s.pop("q", None); return 0
        if short == "rename_thread" and inp.get("title"):
            s["t"] = inp["title"]; s["f"] = 1; return 2
        if short == "update_progress_checklist":
            s["d"], s["n"], s["s"], head = plan_of(inp.get("text"))
            if head and not s.get("f"):
                s["t"] = head      # Den Titel des Threads bekommt ein Hook nicht zu sehen, die Überschrift schon.
            return 2
        if short == "set_thread_resolved":
            if inp.get("resolved"):
                s.pop("q", None); s["z"] = "resolved"
            return 0
        if tool == "TodoWrite":
            items = inp.get("todos") or []
            s["d"], s["n"] = sum(i.get("status") == "completed" for i in items), len(items)
            s["s"] = next((i.get("content") or "" for i in items if i.get("status") == "in_progress"), "")
            return 2
        if tool == "AskUserQuestion":
            asked = inp.get("questions") or [{}]
            s.update(w="wait", x=asked[0].get("question") or ""); return 2
        # Nur Erklärung, Dateiname, Suchwort oder Rechnername. Befehle und Inhalte bleiben in der Sitzung.
        arg = inp.get("description") or os.path.basename(inp.get("file_path") or inp.get("notebook_path") or "") \
            or inp.get("pattern") or inp.get("query") or inp.get("skill") or ""
        if tool == "WebFetch":
            arg = re.sub(r"^\w+://([^/]+).*$", r"\1", inp.get("url") or "")
        s.update(u=tool, a=arg)
        return 2 if was != "work" else level
    if event == "PostToolBatch":
        # Für Antworten im Projekt läuft PreToolUse nicht immer. Kommt diese Meldung erst nach dem Ende an, gilt sie nachträglich.
        posts = [c.get("tool_input") or {} for c in e.get("tool_calls") or [] if str(c.get("tool_name")).endswith("__post_message")]
        for p in posts:
            answer(s, p)
        if not posts or s.get("w") == "work":
            return 0
        s["w"] = "wait" if s.get("q") else "done"
        s["x"] = s.get("q") or s.get("l") or ""
        return 2
    if event == "PostToolUse":
        s["w"] = "work"; return 2
    if event == "PermissionRequest" or event == "Notification" and e.get("notification_type") in (
            "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"):
        if s.get("w") == "wait":
            return 0
        s.update(w="wait", x=e.get("message") or inp.get("description") or ""); return 2
    if event in ("Stop", "StopFailure"):
        s["w"] = "wait" if s.get("q") else "done"
        s["x"] = s.get("q") or s.get("l") or first_sentence(e.get("last_assistant_message"))
        s["e"] = now
        return 2
    return 0


def payload(s, sid, now):
    out = {"i": sid, "w": s.get("w"), "m": int(now)}
    for key, size in (("c", 64), ("h", 96), ("p", 80), ("t", 160), ("s", 160), ("u", 80), ("a", 160), ("x", 240), ("z", 12)):
        if s.get(key):
            out[key] = cut(s[key], size)
    for key in ("d", "n", "b", "e", "g"):
        if s.get(key):
            out[key] = int(s[key])
    if s.get("w") != "work":
        for key in ("u", "a", "s"):
            out.pop(key, None)
    raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode()
    # Passt es nicht in drei Blöcke, fallen erst die Nebensachen weg.
    for key in ("a", "u", "s", "x"):
        if len(raw) <= BLOCK * BLOCKS:
            break
        out.pop(key, None)
        raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode()
    return raw


def seal(raw, key):
    out = b""
    for i in range(0, len(raw), BLOCK):
        out += subprocess.run(["openssl", "pkeyutl", "-encrypt", "-pubin", "-inkey", key, "-pkeyopt", "rsa_padding_mode:oaep",
                               "-pkeyopt", "rsa_oaep_md:sha256"], input=raw[i:i + BLOCK], capture_output=True, check=True, timeout=4).stdout
    return base64.b64encode(out).decode()


def main():
    if os.path.exists(os.path.expanduser("~/Library/Application Support/Lotse/claude-hook.sh")) and os.environ.get("CLAUDE_CODE_REMOTE") != "true":
        return      # Auf diesem Mac sieht Lotse die Sitzung schon selbst.
    e = json.load(sys.stdin)
    if e.get("agent_id"):
        return      # Unteragenten zählen zur Sitzung, die sie gestartet hat.
    conf = json.load(open(os.path.join(ROOT, "melder.json")))
    sid = os.environ.get("CLAUDE_CODE_REMOTE_SESSION_ID") or e.get("session_id") or ""
    if not sid:
        return
    name = hashlib.sha256(("lotse:" + sid).encode()).hexdigest()[:32]
    folder = os.path.join(tempfile.gettempdir(), "lotse-melder-%d" % os.getuid())
    os.makedirs(folder, mode=0o700, exist_ok=True)
    if os.stat(folder).st_uid != os.getuid():
        return
    now = time.time()
    with open(os.path.join(folder, name), "a+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        try:
            s = json.loads(f.read() or "{}")
        except ValueError:
            s = {}
        # Ein Handgriff, der erst nach dem Ende ankommt, weckt die Sitzung nicht wieder auf.
        if e.get("hook_event_name") == "PreToolUse" and s.get("w") in ("done", "wait") and s.get("e", 0) > now - 3:
            return
        level = change(s, e, now)
        send = level == 2 or level == 1 and now - s.get("o", 0) >= EVERY
        if send:
            s["o"] = now
        f.seek(0); f.truncate()
        json.dump(s, f)
    if not send:
        return
    body = json.dumps({"k": name, "n": int(now * 1000), "v": seal(payload(s, sid, now), os.path.join(ROOT, "melder.pem"))})
    # Das Kennwort geht über die Standardeingabe, damit es in keiner Prozessliste steht.
    setup = 'url = "%s/s"\nheader = "Authorization: Bearer %s"\nheader = "Content-Type: application/json"\ndata = "%s"\n' % (
        conf["url"], conf["token"], body.replace("\\", "\\\\").replace('"', '\\"'))
    subprocess.run(["curl", "-sS", "-m", "4", "-o", os.devnull, "-K", "-"], input=setup.encode(), capture_output=True, timeout=6)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
