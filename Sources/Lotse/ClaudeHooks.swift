import Foundation

/// Trägt Lotses Hooks in die Einstellungen von Claude Code ein (`~/.claude/settings.json`) – und auf Wunsch in die der
/// anderen Coding-KIs. Welche Datei und welche Ereignisse das je Werkzeug sind, steht in `Agent.swift`.
///
/// Über diese Hooks erfährt die Insel, woran die KI arbeitet, wann eine Session fertig ist und wann
/// eine Freigabe wartet. Fremde Einträge bleiben unberührt; vor der ersten Änderung entsteht eine Sicherung.
enum ClaudeHooks {
    enum State: Equatable {
        case connected            // alle Einträge vorhanden
        case partial              // einige fehlen (z. B. nach einem Update von Lotse)
        case missing              // nichts eingetragen
        case unreadable           // die Datei ist kein gültiges JSON – Lotse fasst sie nicht an
    }

    enum Problem: LocalizedError {
        case unreadable(Agent)
        var errorDescription: String? {
            switch self {
            case .unreadable(let agent): return L("Die Datei ~/\(agent.settingsPath) lässt sich nicht lesen. Lotse hat sie nicht verändert – bitte Claude bitten, sie zu reparieren.", "The file ~/\(agent.settingsPath) can’t be read. Lotse has not changed it. Ask Claude to repair it.")
            }
        }
    }

    private static let markers = ["Lotse/claude-hook.sh", "Lotse/claude-ask.sh", "Lotse/claude-message.sh"]

    private static func read(_ url: URL) -> [String: Any]?? {
        guard FileManager.default.fileExists(atPath: url.path) else { return .some(nil) }
        guard let data = try? Data(contentsOf: url) else { return nil }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x09 || $0 == 0x0D }) { return .some(nil) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return .some(json)
    }

    /// Der Eintrag ohne Lotses Befehle; nil, wenn dann nichts übrig ist.
    private static func strip(_ group: [String: Any], _ marks: [String] = markers) -> [String: Any]? {
        func ours(_ h: [String: Any]) -> Bool { marks.contains { (h["command"] as? String ?? "").contains($0) } }
        guard let inner = group["hooks"] as? [[String: Any]] else { return ours(group) ? nil : group }
        let rest = inner.filter { !ours($0) }
        if rest.count == inner.count { return group }
        if rest.isEmpty { return nil }
        var g = group
        g["hooks"] = rest
        return g
    }

    private static func has(_ hooks: [String: Any], _ h: Agent.Hook) -> Bool {
        (hooks[h.event] as? [[String: Any]] ?? []).contains { g in
            let rest = strip(g, [markers[h.note ? 2 : h.ask ? 1 : 0]])
            return rest.map { !NSDictionary(dictionary: $0).isEqual(to: g) } ?? true
        }
    }

    static func state(_ agent: Agent = .claude, at url: URL? = nil) -> State {
        guard let file = read(url ?? agent.settingsURL) else { return .unreadable }
        let hooks = file?[agent.hooksKey] as? [String: Any] ?? [:]
        let found = agent.hooks.filter { has(hooks, $0) }.count
        return found == agent.hooks.count ? .connected : found == 0 ? .missing : .partial
    }

    /// Ergänzt fehlende Einträge. Vorhandenes – auch von anderen Werkzeugen – bleibt stehen.
    static func install(_ agent: Agent = .claude, at place: URL? = nil) throws {
        let url = place ?? agent.settingsURL
        guard let file = read(url) else { throw Problem.unreadable(agent) }
        var root = file ?? (agent == .copilot || agent == .grok ? ["version": 1] : [:])
        // Steht an der Stelle etwas anderes als erwartet, nicht überschreiben.
        if let there = root[agent.hooksKey], !(there is [String: Any]) { throw Problem.unreadable(agent) }
        var hooks = root[agent.hooksKey] as? [String: Any] ?? [:]
        var changed = false
        for h in agent.hooks where !has(hooks, h) {
            if let there = hooks[h.event], !(there is [[String: Any]]) { throw Problem.unreadable(agent) }
            hooks[h.event] = (hooks[h.event] as? [[String: Any]] ?? []) + [agent.entry(h)]
            changed = true
        }
        guard changed else { return }
        root[agent.hooksKey] = hooks
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Einmalige Sicherung des Standes vor Lotse.
        let backup = url.appendingPathExtension("vor-lotse")
        if fm.fileExists(atPath: url.path), !fm.fileExists(atPath: backup.path) { try? fm.copyItem(at: url, to: backup) }
        try write(root, to: url)
    }

    /// Nimmt Lotses Einträge wieder heraus (für die Deinstallation).
    static func remove(_ agent: Agent = .claude, at place: URL? = nil) throws {
        let url = place ?? agent.settingsURL
        guard let file = read(url) else { throw Problem.unreadable(agent) }
        guard var root = file, var hooks = root[agent.hooksKey] as? [String: Any] else { return }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let rest = groups.compactMap { strip($0) }
            hooks[event] = rest.isEmpty ? nil : rest
        }
        root[agent.hooksKey] = hooks.isEmpty ? nil : hooks
        // Bleibt nichts Fremdes übrig, war es nur Lotses Datei. Die Einstellungen von Claude Code bleiben immer liegen.
        if agent != .claude, root.keys.allSatisfy({ $0 == "version" }) { try FileManager.default.removeItem(at: url); return }
        try write(root, to: url)
    }

    private static func write(_ root: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }

    /// Selbsttest an einer Wegwerf-Datei: fremde Einträge überleben, zweimal eintragen verdoppelt nichts.
    static func selfTest() -> [String] {
        var out: [String] = []
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lotse-hooktest-\(ProcessInfo.processInfo.processIdentifier)")
        let url = dir.appendingPathComponent("settings.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let foreign = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo fremd"}]}]}}"#
        try? foreign.write(to: url, atomically: true, encoding: .utf8)
        if state(at: url) != .missing { out.append("HOOKS: fremde Datei nicht als „fehlt“ erkannt") }
        do {
            try install(at: url); try install(at: url)
            if state(at: url) != .connected { out.append("HOOKS: nach dem Eintragen nicht verbunden") }
            let j = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]) ?? [:]
            let stop = (j["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]] ?? []
            if stop.count != 3 { out.append("HOOKS: Stop hat \(stop.count) statt 3 Einträge (fremd, Ereignis, Nachricht)") }
            let commands = ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "Stop"].map { e in
                ((j["hooks"] as? [String: Any])?[e] as? [[String: Any]] ?? []).flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.filter { ($0["command"] as? String ?? "").contains(markers[2]) }
            }
            if commands.contains(where: { $0.count != 1 || $0[0]["async"] != nil }) || (commands[0].first?["command"] as? String)?.hasSuffix(" ready") != true {
                out.append("HOOKS: Nachrichten brauchen je Ereignis genau einen synchronen Eintrag")
            }
            let pre = (j["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]] ?? []
            if pre.count != 2 || pre.filter({ $0["matcher"] as? String == "AskUserQuestion" }).count != 1 { out.append("HOOKS: PreToolUse braucht Ereignis und Frage, hat \(pre.count) Einträge") }
            // Stand vor den Fragen: „unvollständig“, und Verbinden ergänzt genau diesen Eintrag.
            var older = j, events = j["hooks"] as? [String: Any] ?? [:]
            events["PreToolUse"] = pre.filter { $0["matcher"] == nil }; older["hooks"] = events
            try write(older, to: url)
            if state(at: url) != .partial { out.append("HOOKS: fehlender Eintrag für Fragen fällt nicht auf") }
            try install(at: url)
            if !NSDictionary(dictionary: (try JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]).isEqual(to: j) { out.append("HOOKS: Nachtragen für Fragen ändert mehr als diesen Eintrag") }
            // Stand vor den Nachrichten: „unvollständig“, Verbinden ergänzt nur sie.
            var before = j; before["hooks"] = (j["hooks"] as? [String: Any] ?? [:]).mapValues { v in (v as? [[String: Any]] ?? []).compactMap { strip($0, [markers[2]]) } }
            try write(before, to: url)
            if state(at: url) != .partial { out.append("HOOKS: fehlende Einträge für Nachrichten fallen nicht auf") }
            try install(at: url)
            if state(at: url) != .connected { out.append("HOOKS: Nachtragen für Nachrichten unvollständig") }
            if j["model"] as? String != "opus" { out.append("HOOKS: fremder Schlüssel verloren") }
            try remove(at: url)
            if state(at: url) != .missing { out.append("HOOKS: nach dem Entfernen noch Einträge da") }
            let k = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]) ?? [:]
            if ((k["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])?.count != 1 { out.append("HOOKS: fremder Hook beim Entfernen verloren") }
        } catch { out.append("HOOKS: \(error.localizedDescription)") }
        try? "{ kaputt".write(to: url, atomically: true, encoding: .utf8)
        if state(at: url) != .unreadable { out.append("HOOKS: kaputte Datei nicht erkannt") }
        if (try? install(at: url)) != nil { out.append("HOOKS: kaputte Datei wurde überschrieben") }
        // Die anderen Werkzeuge: neben Fremdem eintragen, zweimal ohne Verdopplung, wieder heraus. Allein bleibt keine Datei zurück.
        for a in Agent.others {
            let event = a.hooks[0].event
            let theirs: [String: Any] = a == .codex ? ["hooks": [["type": "command", "command": "echo fremd"]]] : ["command": "echo fremd"]
            let before: NSDictionary = [(a == .antigravity ? "fremd" : "hooks"): [event: [theirs]]]
            do {
                try? FileManager.default.removeItem(at: url)
                try JSONSerialization.data(withJSONObject: before).write(to: url)
                try install(a, at: url)
                let once = try Data(contentsOf: url)
                try install(a, at: url)
                if try Data(contentsOf: url) != once { out.append("HOOKS \(a.name): zweimal eintragen ändert die Datei") }
                if state(a, at: url) != .connected { out.append("HOOKS \(a.name): nach dem Eintragen nicht verbunden") }
                try remove(a, at: url)
                let after = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
                if !before.isEqual(to: after) { out.append("HOOKS \(a.name): nach dem Entfernen steht nicht mehr genau das Fremde da") }
                try FileManager.default.removeItem(at: url)
                try install(a, at: url); try remove(a, at: url)
                if FileManager.default.fileExists(atPath: url.path) { out.append("HOOKS \(a.name): leere Datei bleibt liegen") }
            } catch { out.append("HOOKS \(a.name): \(error.localizedDescription)") }
        }
        return out
    }
}
