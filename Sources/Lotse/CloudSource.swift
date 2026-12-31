import AppKit
import SwiftUI
import Security

/// Claude-Arbeiten, die nicht auf diesem Mac laufen: Projekt-Threads, Cloud-Sitzungen, geplante Aufgaben, Cowork.
/// Ein Plugin (`cloud/plugin`) meldet ihren Zustand verschlüsselt an einen Zwischenspeicher (`cloud/worker.js`), Lotse holt ihn dort ab.
/// Lesen kann ihn nur, wer `cloud/privat.pem` hat, und die liegt allein auf diesem Mac. Ohne Einrichtung tut diese Datei nichts.
enum CloudWork {
    /// Was das Plugin meldet. Kurze Namen, weil in einen RSA-Block nur 440 Bytes passen.
    struct State: Codable, Equatable {
        var i: String           // Kennung der Sitzung
        var w: String           // work, wait, done
        var m: Double           // gemeldet um
        var c: String?          // Projekt
        var h: String?          // Thread im Projekt
        var p: String?          // Name des Projekts
        var t: String?          // Titel
        var s: String?          // laufender Planschritt
        var u: String?          // Werkzeug
        var a: String?          // sein lesbares Argument
        var x: String?          // Frage oder Ergebnis
        var y: String?          // Oberfläche, aus der die Sitzung kommt
        var z: String?
        var g: Int?             // 1 = Haupt-Chat eines Projekts
        var d: Int?
        var n: Int?
        var b: Double?          // Beginn des Durchgangs
        var e: Double?          // Ende
    }

    /// So lange bleibt Fertiges stehen, wie bei den Sitzungen auf diesem Mac.
    static let doneFor: TimeInterval = 15 * 60
    /// Ohne jedes Lebenszeichen gilt eine arbeitende Sitzung als fertig.
    static let quiet: TimeInterval = 15 * 60
    static let day: TimeInterval = 24 * 3600
    /// So lange steht eine offene Frage in der Karte. Wird ein Thread von außen abgehakt, läuft dort kein Hook, und Lotse erfährt nichts davon.
    static let waitFor: TimeInterval = 4 * 3600
    /// So lange färbt eine offene Frage aus der Cloud auch die kleine Insel gold. Danach steht sie nur noch in der Karte.
    static let nagFor: TimeInterval = 10 * 60

    /// Neue Meldungen einarbeiten. Fehlt ein Name (der Rechner der Sitzung wurde neu aufgesetzt), gilt der bekannte weiter.
    static func merge(_ old: [String: State], _ new: [State]) -> [String: State] {
        var all = old
        for var s in new {
            if let o = all[s.i] {
                guard s.m >= o.m else { continue }
                s.c = s.c ?? o.c; s.p = s.p ?? o.p
                // Ein Thread behält seine Kennung. Wechselt sie, spricht hier der Haupt-Chat des Projekts.
                if o.g == 1 || (o.h != nil && s.h != nil && s.h != o.h) { s.g = 1 }
                s.h = s.g == 1 ? nil : s.h ?? o.h
                if o.c != nil || s.t == nil { s.t = s.t ?? o.t }
            }
            all[s.i] = s
        }
        return all
    }

    /// `known` = Namen der Projekte aus `cloud/projekte.json`. Die Meldungen tragen meist nur die Kennung.
    /// `opened` = zuletzt angeklickte Meldung je Sitzung. Sie ist gesehen und fällt weg, bis die Sitzung sich neu meldet.
    static func sessions(_ states: [String: State], known: [String: String] = [:], opened: [String: Double] = [:], now: Date) -> [ClaudeSession] {
        var names = known
        for s in states.values { if let c = s.c, let p = s.p { names[c] = p } }
        return states.values.compactMap { s -> ClaudeSession? in
            if s.g == 1, s.w == "done" { return nil }      // Der Haupt-Chat ist nach jeder Antwort „fertig“, das sagt nichts.
            if s.z == "resolved", s.w != "work" { return nil }      // im Projekt abgehakt
            let seen = Date(timeIntervalSince1970: min(s.m, now.timeIntervalSince1970))
            let age = now.timeIntervalSince(seen)
            let stale = s.w == "work" && age > quiet
            let status: ClaudeSession.Status = s.w == "wait" ? .waiting : s.w == "work" && !stale ? .working : .done
            if status != .working, let o = opened[s.i], s.m <= o { return nil }
            guard age < (status == .waiting ? waitFor : status == .working ? quiet : stale ? quiet + doneFor : doneFor) else { return nil }
            let place = clean(s.p ?? s.c.flatMap { names[$0] })
            let fallback = (s.y ?? "").contains("cowork") ? "Cowork" : s.c != nil ? L("Projekt", "Project") : L("Cloud-Sitzung", "Cloud session")
            var out = ClaudeSession(id: s.i, project: place.isEmpty ? fallback : place, status: status, message: status == .waiting ? clean(s.x) : "", updated: seen)
            out.cloud = CloudPlace(group: s.c ?? "", title: s.g == 1 ? L("Haupt-Chat", "Main chat") : clean(s.t), link: link(s), said: s.m)
            out.titled = true
            if status == .working {
                out.planTotal = min(max(s.n ?? 0, 0), 99); out.planDone = min(max(s.d ?? 0, 0), out.planTotal)
                out.planStep = clean(s.s)
                out.detail = out.planStep.isEmpty ? doing(s) : out.planStep
                out.startedAt = s.b.map { Date(timeIntervalSince1970: min($0, now.timeIntervalSince1970)) }
            } else if status == .done {
                out.summary = stale ? "" : clean(s.x)
                out.doneAt = seen
            }
            return out
        }
        // Feste Reihenfolge: das Jüngste oben, bei Arbeitendem nach Beginn. Sonst sprängen die Bahnen mit jeder Meldung.
        .sorted { a, b in
            let x = a.startedAt ?? a.updated, y = b.startedAt ?? b.updated
            return x == y ? a.id < b.id : x > y
        }
    }

    /// „liest main.swift“, in derselben Sprache und Form wie bei Sitzungen auf diesem Mac.
    private static func doing(_ s: State) -> String {
        guard let tool = s.u, !tool.isEmpty else { return "" }
        let a = clean(s.a)
        let key: String
        switch tool {
        case "Edit", "Write", "MultiEdit", "Read": key = "file_path"
        case "NotebookEdit": key = "notebook_path"
        case "Grep", "Glob": key = "pattern"
        case "WebSearch": key = "query"
        case "WebFetch": key = "url"
        case "Skill": key = "skill"
        default: key = "description"
        }
        return ClaudeSource.describe(tool, a.isEmpty ? [:] : [key: tool == "WebFetch" ? "https://" + a : a]) ?? ""
    }

    /// Texte kommen von außen: eine Zeile, ohne Steuerzeichen, begrenzt.
    private static func clean(_ s: String?) -> String {
        guard let s else { return "" }
        let ok = String(String.UnicodeScalarView(s.unicodeScalars.filter { Guard.isPlain(String($0)) }))
        return String(ok.prefix(240)).trimmingCharacters(in: .whitespaces)
    }

    /// Pfad zum Thread oder zur Sitzung, nur aus geprüften Kennungen gebaut.
    static func link(_ s: State) -> String? {
        func plain(_ t: String, _ prefix: String) -> Bool { t.range(of: "^\(prefix)_[A-Za-z0-9]{6,80}$", options: .regularExpression) != nil }
        if let c = s.c, plain(c, "chan") {
            if let h = s.h, plain(h, "cmsg") { return "code/project/\(c)?thread=\(h)" }
            return "code/project/\(c)"
        }
        return plain(s.i, "cse") ? "code/session_" + s.i.dropFirst(4) : nil
    }

    // MARK: Schlüssel

    static func key(pem: String) -> SecKey? {
        let body = pem.components(separatedBy: .newlines).filter { !$0.hasPrefix("-----") }.joined()
        guard var der = Data(base64Encoded: body) else { return nil }
        // „BEGIN PRIVATE KEY“ (PKCS#8) trägt vor dem eigentlichen Schlüssel 26 Bytes Hülle.
        if pem.contains("BEGIN PRIVATE KEY"), der.count > 26 { der = der.dropFirst(26) }
        return SecKeyCreateWithData(Data(der) as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil)
    }

    static func open(_ sealed: String, with key: SecKey) -> State? {
        guard let data = Data(base64Encoded: sealed) else { return nil }
        let size = SecKeyGetBlockSize(key)
        guard size > 0, !data.isEmpty, data.count % size == 0, data.count / size <= 4 else { return nil }
        var plain = Data()
        for at in stride(from: 0, to: data.count, by: size) {
            guard let part = SecKeyCreateDecryptedData(key, .rsaEncryptionOAEPSHA256, data.subdata(in: at..<at + size) as CFData, nil) else { return nil }
            plain.append(part as Data)
        }
        return try? JSONDecoder().decode(State.self, from: plain)
    }

    // MARK: Selbsttest

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Cloud: \(what)") } }
        let now = Date(timeIntervalSince1970: 1_800_000_000), t = now.timeIntervalSince1970
        func s(_ i: String, _ w: String, ago: Double, _ change: (inout State) -> Void = { _ in }) -> State {
            var s = State(i: i, w: w, m: t - ago); change(&s); return s
        }
        // Hin und zurück mit einem Wegwerf-Schlüssel, zwei Blöcke lang.
        if let priv = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil), let pub = SecKeyCopyPublicKey(priv),
           let raw = try? JSONEncoder().encode(s("cse_1", "work", ago: 0) { $0.t = String(repeating: "ü", count: 90) }) {
            var sealed = Data()
            for at in stride(from: 0, to: raw.count, by: 190) {
                if let part = SecKeyCreateEncryptedData(pub, .rsaEncryptionOAEPSHA256, raw.subdata(in: at..<min(at + 190, raw.count)) as CFData, nil) { sealed.append(part as Data) }
            }
            check(open(sealed.base64EncodedString(), with: priv)?.t?.count == 90, "Meldung lässt sich nicht entschlüsseln")
            check(open(Data(count: sealed.count).base64EncodedString(), with: priv) == nil, "Müll gilt als Meldung")
        } else { check(false, "kein Testschlüssel") }

        var all = merge([:], [s("cse_aaaaaaa", "work", ago: 60) { $0.c = "chan_aaaaaaa"; $0.h = "cmsg_aaaaaaa"; $0.p = "Hafen"; $0.t = "Kran"; $0.d = 1; $0.n = 3; $0.b = t - 60 }])
        all = merge(all, [s("cse_aaaaaaa", "wait", ago: 5) { $0.x = "A oder B?" }])
        var one = sessions(all, now: now).first
        check(one?.project == "Hafen" && one?.cloud?.title == "Kran" && one?.status == .waiting && one?.message == "A oder B?", "Name geht beim Fortschreiben verloren")
        check(one?.cloud?.link == "code/project/chan_aaaaaaa?thread=cmsg_aaaaaaa", "Link zum Thread falsch")
        check(sessions(merge(all, [s("cse_aaaaaaa", "work", ago: 50)]), now: now).first?.status == .waiting, "alte Meldung überschreibt neue")
        check(sessions(all, now: now.addingTimeInterval(3.9 * 3600)).count == 1 && sessions(all, now: now.addingTimeInterval(4.1 * 3600)).isEmpty, "offene Frage bleibt nicht vier Stunden")
        let seen = ["cse_aaaaaaa": one?.cloud?.said ?? 0]
        check(sessions(all, opened: seen, now: now).isEmpty, "angeklickte Frage bleibt stehen")
        check(sessions(merge(all, [s("cse_aaaaaaa", "work", ago: 1)]), opened: seen, now: now).first?.status == .working, "angeklickter Thread arbeitet unsichtbar")
        check(sessions(merge(all, [s("cse_aaaaaaa", "wait", ago: 1) { $0.x = "Neu?" }]), opened: seen, now: now).first?.message == "Neu?", "neue Frage nach dem Klick fehlt")
        one = sessions(["x": s("cse_bbbbbbb", "work", ago: 16 * 60)], now: now).first
        check(one?.status == .done && one?.summary == "", "stille Sitzung arbeitet ewig")
        check(sessions(["x": s("cse_bbbbbbb", "work", ago: 16 * 60)], opened: ["cse_bbbbbbb": t - 16 * 60], now: now).isEmpty, "angeklickte stille Sitzung kommt wieder")
        check(sessions(["x": s("cse_bbbbbbb", "work", ago: 31 * 60)], now: now).isEmpty, "stille Sitzung verschwindet nie")
        check(sessions(["x": s("cse_bbbbbbb", "done", ago: 16 * 60)], now: now).isEmpty, "Fertiges bleibt stehen")
        check(link(s("cse_bbbbbbb", "done", ago: 0)) == "code/session_bbbbbbb" && link(s("cse_b/../x", "done", ago: 0) { $0.c = "chan_a b" }) == nil, "Link aus ungeprüfter Kennung")

        // Projektname aus der Liste, Haupt-Chat ohne fremden Thread-Link.
        let chat = merge(["x": s("x", "work", ago: 9) { $0.c = "chan_aaaaaaa"; $0.h = "cmsg_aaaaaaa" }], [s("x", "work", ago: 1) { $0.c = "chan_aaaaaaa"; $0.h = "cmsg_bbbbbbb" }])
        one = sessions(chat, known: ["chan_aaaaaaa": "Hafen"], now: now).first
        check(one?.project == "Hafen" && one?.cloud?.link == "code/project/chan_aaaaaaa", "Haupt-Chat führt in einen Thread")
        check(sessions(merge(chat, [s("x", "done", ago: 0)]), now: now).isEmpty, "Haupt-Chat steht als fertig da")

        // Ordnung der Bahnen: Wartendes oben, zwei Arbeiten eines Projekts in einer Zeile, Sitzungen vom Mac bleiben einzeln.
        func c(_ id: String, _ status: ClaudeSession.Status, _ group: String) -> ClaudeSession {
            var x = ClaudeSession(id: id, project: group.isEmpty ? "Einzeln" : group, status: status, message: "", updated: now)
            x.cloud = CloudPlace(group: group, title: id, link: nil); return x
        }
        let mac = ClaudeSession(id: "mac", project: "Lotse", status: .working, message: "", updated: now)
        let cloud = [c("1", .working, "P"), c("2", .working, "P"), c("3", .waiting, "P"), c("4", .done, "P"), c("5", .working, "")]
        let shut = LaneBoard([mac], cloud, open: [])
        check(shut.ids == ["head-waiting", "3", "head-working", "mac", "group-P", "5", "head-done", "4"] && shut.hidden == 0, "Ordnung der Bahnen: \(shut.ids)")
        check(LaneBoard([mac], cloud, open: ["P"]).ids == ["head-waiting", "3", "head-working", "mac", "group-P", "1", "2", "5", "head-done", "4"], "aufgeklappte Gruppe")
        let many = LaneBoard([], (0..<9).map { c("e\($0)", .working, "") }, open: [])
        check(many.ids.count == 5 && many.hidden == 4, "zu viele Bahnen: \(many.ids.count), verborgen \(many.hidden)")
        let crowd = (0..<9).map { c("p\($0)", .working, "P") }
        let full = LaneBoard([], crowd + (0..<4).map { c("e\($0)", .working, "") }, open: ["P"])
        check(full.ids.count == LaneBoard.maxOpen && full.hidden == 6, "aufgeklappt zu hoch: \(full.ids.count), verborgen \(full.hidden)")
        let alone = LaneBoard([], crowd, open: ["P"])
        check(alone.ids.count == 7 && alone.hidden == 3, "aufgeklappt allein: \(alone.ids.count), verborgen \(alone.hidden)")
        return out
    }
}

/// Woher eine Cloud-Sitzung kommt.
struct CloudPlace: Equatable {
    var group: String       // Kennung des Projekts, leer bei einzelnen Sitzungen
    var title: String
    var link: String?       // Pfad hinter claude.ai/
    var said: Double = 0    // Zeit der gezeigten Meldung
}

/// Die Bahnen der Claude-Karte, wenn auch Cloud-Arbeiten dabei sind: Wartendes, Arbeitendes, Fertiges, je Projekt eine Zeile.
struct LaneBoard {
    enum Row: Identifiable {
        case head(ClaudeSession.Status)
        case one(ClaudeSession, inset: Bool)
        case group(String, [ClaudeSession])
        var id: String {
            switch self {
            case .head(let s): return s == .waiting ? "head-waiting" : s == .working ? "head-working" : "head-done"
            case .one(let s, _): return s.id
            case .group(let g, _): return "group-" + g
            }
        }
        var isHead: Bool { if case .head = self { return true }; return false }
    }
    static let max = 5
    /// Alle Bahnen samt aufgeklappten: Mehr passt auf einen MacBook-Bildschirm nicht, macOS schöbe die Insel sonst oben hinaus.
    static let maxOpen = 8
    private(set) var rows: [Row] = []
    private(set) var hidden = 0
    var ids: [String] { rows.map(\.id) }

    init(_ local: [ClaudeSession], _ cloud: [ClaudeSession], open: Set<String>) {
        var used = 0
        let order: [ClaudeSession.Status] = [.waiting, .working, .done]
        let parts = order.map { status -> (ClaudeSession.Status, [Row]) in
            let here = local.filter { $0.status == status }, there = cloud.filter { $0.status == status }
            guard status == .working else { return (status, (here + there).map { .one($0, inset: false) }) }
            var rows: [Row] = here.map { .one($0, inset: false) }, seen = Set<String>()
            for s in there {
                let g = s.cloud?.group ?? "", mates = g.isEmpty ? [s] : there.filter { $0.cloud?.group == g }
                if mates.count == 1 { rows.append(.one(s, inset: false)) } else if seen.insert(g).inserted { rows.append(.group(g, mates)) }
            }
            return (status, rows)
        }
        let titled = parts.filter { !$0.1.isEmpty }.count > 1
        var room = Self.maxOpen - Swift.min(Self.max, parts.reduce(0) { $0 + $1.1.count })
        for (status, list) in parts {
            let shown = list.prefix(Swift.max(0, Self.max - used))
            used += shown.count
            for r in list.dropFirst(shown.count) { if case .group(_, let m) = r { hidden += m.count } else { hidden += 1 } }
            guard !shown.isEmpty else { continue }
            if titled { rows.append(.head(status)) }
            for r in shown {
                rows.append(r)
                if case .group(let g, let mates) = r, open.contains(g) {
                    let inside = mates.prefix(Swift.min(6, room))
                    room -= inside.count; hidden += mates.count - inside.count
                    rows += inside.map { .one($0, inset: true) }
                }
            }
        }
    }
}

extension IslandModel {
    /// Alle Sitzungen, die die kleine Insel betreffen: die auf diesem Mac und die Arbeiten aus der Cloud.
    /// Eine offene Frage aus der Cloud zählt hier nur kurz, sonst bliebe die Insel tagelang gold.
    var live: [ClaudeSession] {
        cloud.isEmpty ? sessions : sessions + cloud.filter { $0.status == .working || $0.status == .waiting && now.timeIntervalSince($0.updated) < CloudWork.nagFor }
    }
    /// Klick auf eine Cloud-Bahn: Thread öffnen. Wartendes und Fertiges gilt damit als gesehen und fällt weg.
    func openCloud(_ s: ClaudeSession) {
        CloudSource.open(s)
        guard s.status != .working, let said = s.cloud?.said else { return }
        CloudSource.opened[s.id] = said
        withAnimation(Motion.content) { cloud.removeAll { $0.id == s.id } }
    }
    /// Immer nur ein Projekt offen, sonst reicht der Platz nicht für beide.
    func toggleCloudGroup(_ g: String) {
        withAnimation(Motion.content) { cloudOpen = cloudOpen.contains(g) ? [] : [g] }
    }
}

/// Holt die Meldungen ab: alle fünf Sekunden, solange in der Cloud etwas läuft, sonst alle zwanzig.
final class CloudSource {
    private struct Setup: Decodable { var url: String; var token: String }
    private struct Answer: Decodable { struct Row: Decodable { var v: String }; var rev: Int; var rows: [Row] }

    static let folder = ClaudeSource.base.appendingPathComponent("cloud")
    /// Angeklickte Meldungen, nur Kennung und Zeit. Gemerkt, damit sie nach einem Neustart nicht wiederkommen.
    static var opened: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "cloudOpened") as? [String: Double] ?? [:] }
        set {
            let old = Date().timeIntervalSince1970 - CloudWork.day
            UserDefaults.standard.set(newValue.filter { $0.value > old }, forKey: "cloudOpened")
        }
    }
    private let model: IslandModel
    private var states: [String: CloudWork.State] = [:]
    private var since = 0, failures = 0
    private var shown = ""
    private var task: Task<Void, Never>?

    init(model: IslandModel) { self.model = model }

    func start() {
        guard let data = try? Data(contentsOf: Self.folder.appendingPathComponent("lotse.json")), let setup = try? JSONDecoder().decode(Setup.self, from: data),
              let base = URL(string: setup.url), base.scheme == "https", base.host != nil else { return }
        guard let pem = try? String(contentsOf: Self.folder.appendingPathComponent("privat.pem"), encoding: .utf8), let key = CloudWork.key(pem: pem) else {
            log("Cloud-Arbeiten: Schlüssel fehlt oder ist unlesbar"); return
        }
        log("Cloud-Arbeiten: eingerichtet")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10; config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let net = URLSession(configuration: config)
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let wait = await self?.poll(net, base, setup.token, key) else { return }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    @MainActor private func poll(_ net: URLSession, _ base: URL, _ token: String, _ key: SecKey) async -> TimeInterval {
        var parts = URLComponents(url: base.appendingPathComponent("s"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "since", value: String(since))]
        guard let url = parts?.url else { return 3600 }
        var r = URLRequest(url: url)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let got = try? await net.data(for: r)
        let code = (got?.1 as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200, let data = got?.0, let answer = try? JSONDecoder().decode(Answer.self, from: data) {
            if failures > 0 { log("Cloud-Arbeiten: wieder erreichbar") }
            failures = 0; since = answer.rev
            let sealed = answer.rows.map(\.v)
            // Entschlüsseln kostet je Meldung ein paar Millisekunden: nicht auf dem Hauptfaden.
            let fresh = sealed.isEmpty ? [] : await Task.detached { sealed.compactMap { CloudWork.open($0, with: key) } }.value
            if fresh.count < sealed.count { log("Cloud-Arbeiten: \(sealed.count - fresh.count) Meldungen nicht lesbar") }
            states = CloudWork.merge(states, fresh)
        } else {
            failures += 1
            if failures == 1 { log("Cloud-Arbeiten: Abruf fehlgeschlagen (\(code))") }
        }
        show()
        if failures > 0 { return min(300, 10 * pow(2, Double(min(failures, 5)))) }
        return model.cloud.contains { $0.status == .working } || model.mode == .expanded ? 5 : 20
    }

    @MainActor private func show() {
        let now = Date()
        // Von Hand oder beim Einrichten gefüllt: {"chan_…": "Name"}. Klein, deshalb jedes Mal frisch gelesen.
        let known = (try? Data(contentsOf: Self.folder.appendingPathComponent("projekte.json"))).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        states = states.filter { now.timeIntervalSince1970 - $0.value.m < CloudWork.day }
        let list = CloudWork.sessions(states, known: known, opened: Self.opened, now: now)
        // Nur bei echter Änderung veröffentlichen, sonst zeichnete die Insel alle fünf Sekunden neu.
        let print = list.map { "\($0.id)|\($0.status)|\($0.updated.timeIntervalSince1970)|\($0.project)" }.joined(separator: "\n")
        guard print != shown else { return }
        shown = print
        if model.mode == .expanded { withAnimation(Motion.content) { model.cloud = list } } else { model.cloud = list }
    }

    /// Öffnet den Thread oder die Sitzung in der Claude-App, ohne sie im Browser.
    static func open(_ s: ClaudeSession) {
        guard let path = s.cloud?.link else { Apps.activate(Apps.claude); return }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Apps.claude) != nil
        if let url = URL(string: (app ? "claude://claude.ai/" : "https://claude.ai/") + path) { NSWorkspace.shared.open(url) }
    }
}
