import Foundation

/// Grenzen für alles, was von außen kommt: Links aus Einladungen, Dateinamen, Geräte im WLAN, Testbefehle.
enum Guard {
    // MARK: Links

    private static let meetingHosts = ["zoom.us", "teams.microsoft.com", "teams.live.com", "meet.google.com", "webex.com", "whereby.com"]
    private static let webLink = try! NSRegularExpression(pattern: #"https://[^\s<>"]+"#)

    /// Der erste Link in einer Einladung, der wirklich zu einem Besprechungsdienst führt.
    /// Einladungen schreibt jeder: `https://boese.example/zoom.us/` darf kein „Beitreten“ bekommen.
    static func meetingLink(in text: String) -> URL? {
        for m in webLink.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text), let url = URL(string: String(text[r])), isMeeting(url) else { continue }
            return url
        }
        return nil
    }

    private static func isMeeting(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.path.count > 1,
              !url.absoluteString.contains("\\"), let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Ein Klick auf eine Mitteilung öffnet nur Webseiten und die Claude-App, nie Dateien, Skripte oder andere Apps.
    static func canOpen(_ url: URL) -> Bool {
        return ["https", "claude"].contains(url.scheme?.lowercased() ?? "")
    }

    // MARK: Pfade in fremde Eingabefelder

    /// Pfad, wie er in ein Terminal oder in Claude eingefügt wird. Zeilenumbrüche und Steuerzeichen im Dateinamen
    /// könnten dort einen Befehl abschicken oder einen Auftrag vortäuschen, solche Dateien gibt Lotse nicht weiter (`nil`).
    static func pastePath(_ path: String) -> String? {
        guard isPlain(path) else { return nil }
        if path.rangeOfCharacter(from: shellSpecial) != nil { return "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }
        return path.contains(" ") ? "\"\(path)\"" : path
    }

    /// Ohne Steuerzeichen, Zeilentrenner und Zeichen, die die Leserichtung umdrehen.
    static func isPlain(_ s: String) -> Bool {
        !s.unicodeScalars.contains {
            $0.properties.generalCategory == .control || $0.properties.generalCategory == .lineSeparator
                || $0.properties.generalCategory == .paragraphSeparator || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
        }
    }

    private static let shellSpecial = CharacterSet(charactersIn: "\"'`$\\;&|<>(){}[]*?!#~\t")

    // MARK: Nachricht an eine Session

    /// Session-, Auftrags- und Nachrichten-Kennung: genau eine UUID. Sie wird zum Dateinamen, also kein Punkt, kein Schrägstrich, kein Umbruch.
    static func isUUID(_ s: String) -> Bool {
        let u = Array(s.utf8)
        return u.count == 36 && u.enumerated().allSatisfy { i, c in
            [8, 13, 18, 23].contains(i) ? c == 45 : (48...57).contains(c) || (65...70).contains(c) || (97...102).contains(c)
        }
    }

    /// Text, wie er an Claude geht: eine Zeile, ohne Steuerzeichen, höchstens `SessionNote.limit` Zeichen. `nil`: nichts zu senden.
    static func message(_ raw: String) -> String? {
        let line = raw.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ")
        let clean = String(String.UnicodeScalarView(line.unicodeScalars.filter { isPlain(String($0)) })).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty || clean.unicodeScalars.count > SessionNote.limit ? nil : clean
    }

    // MARK: Netz

    /// Lautsprecher stehen im eigenen Netz. Antwortet auf die Suche jemand mit einer anderen Adresse, spricht Lotse nicht mit ihm.
    static func isLocalHost(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, let a = parts[0], let b = parts[1], parts[2] != nil, parts[3] != nil else { return false }
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
    }

    // MARK: Testbefehle

    /// Vorführung und Testtreiber (`LotseDemo`, `LotseDrive` …) laufen nur, wenn sie auf diesem Mac eingeschaltet sind:
    /// `defaults write local.lotse.app testbefehle -bool true`. Die Skripte in `scripts/` schalten selbst ein und wieder aus.
    static var testCommands: Bool { UserDefaults.standard.bool(forKey: "testbefehle") }

    static func isTestCommand(_ event: String) -> Bool { event.hasPrefix("Lotse") }

    /// Name eines Testlaufs als Ordnername. „..“ würde sonst Lotses ganzen Ordner treffen, der vor dem Lauf geleert wird.
    static func runName(_ raw: String) -> String {
        let name = String(raw.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }.prefix(80))
        return name.isEmpty ? "lauf" : name
    }

    // MARK: Selbsttest

    // MARK: Start

    /// Warum Lotse hier nicht starten darf (nil: darf). Ein Start überschreibt Hook-Skripte und leert die Ereignisse, die auch das
    /// installierte Lotse benutzt; eine Testfassung zeigt außerdem den Assistenten. Am 27.12.2026 genügte dafür ein unbekanntes `--help`.
    /// Deshalb startet nur das Programm in einem Ordner „Applications“, und nie mit einem Schalter, den es nicht kennt.
    static func refusal(bundle: String, arguments: [String]) -> String? {
        if let odd = arguments.dropFirst().first(where: { $0.hasPrefix("--") && $0 != "--setup" }) {
            return L("Schalter „\(odd)“ unbekannt oder unvollständig. Lotse startet so nicht.", "Unknown or incomplete option “\(odd)”. Lotse won’t start this way.")
        }
        guard bundle.hasSuffix("/Applications/Lotse.app") else {
            return L("Das ist eine Testfassung, sie startet nicht als App. Prüfen mit --selftest oder --snapshot, installieren mit ./build.sh.", "This is a test build and does not start as an app. Check it with --selftest or --snapshot, install with ./build.sh.")
        }
        return nil
    }

    static func selfTest() -> [String] {
        var problems: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { problems.append("Grenzen: \(what)") } }

        for good in ["https://zoom.us/j/123?pwd=x", "https://firma.zoom.us/j/1", "https://teams.microsoft.com/l/meetup-join/x", "https://meet.google.com/abc-defg-hij"] {
            check(meetingLink(in: "Ort: \(good) bis gleich")?.absoluteString == good, "Besprechungslink nicht erkannt: \(good)")
        }
        for bad in ["https://boese.example/zoom.us/j/1", "https://boesezoom.us/j/1", "https://zoom.us@boese.example/j/1", "https://zoom.us.boese.example/j/1",
                    "https://boese.example/?u=meet.google.com/abc", #"https://boese.example\.zoom.us/j/1"#, "http://zoom.us/j/1", "https://boese.example#.zoom.us/j"] {
            check(meetingLink(in: bad) == nil, "Fremder Link gilt als Besprechung: \(bad)")
        }
        check(meetingLink(in: "https://boese.example/zoom.us/ https://zoom.us/j/9")?.host == "zoom.us", "Echter Link hinter einem fremden fehlt")

        check(canOpen(URL(string: "https://example.org")!) && canOpen(URL(string: "claude://claude.ai/chat/abc")!), "Erlaubter Link gesperrt")
        for bad in ["file:///Applications/X.app", "ssh://host", "x-apple.systempreferences:a", "javascript:alert(1)", "http://example.org", "smb://host/x"] {
            check(!canOpen(URL(string: bad)!), "Link darf nicht aufgehen: \(bad)")
        }

        check(pastePath("/a/b.txt") == "/a/b.txt", "Einfacher Pfad verändert")
        check(pastePath("/a/Neue Datei.txt") == "\"/a/Neue Datei.txt\"", "Pfad mit Leerzeichen falsch")
        check(pastePath("/a/$(rm x) y") == "'/a/$(rm x) y'", "Shell-Zeichen im Pfad nicht entschärft")
        check(pastePath("/a/it's") == #"'/a/it'\''s'"#, "Hochkomma im Pfad falsch")
        for bad in ["/a/x\nrm -rf y", "/a/x\ry", "/a/\u{1B}[201~x", "/a/x\u{2028}y", "/a/\u{202E}gpj.exe"] { check(pastePath(bad) == nil, "Steuerzeichen im Pfad durchgelassen") }

        let uuid = "a7a918f6-9a78-4e61-ac9a-e9c66916f5dc"
        check(isUUID(uuid) && isUUID(uuid.uppercased()), "Session-Kennung abgelehnt")
        for bad in ["", "../" + uuid, uuid + "\n", uuid + "/x", String(uuid.dropLast()) + "/", "..", "e2e-freigabe-1", uuid.replacingOccurrences(of: "-", with: "."), String(uuid.dropLast()) + "ä"] {
            check(!isUUID(bad), "Fremde Kennung gilt als Session: \(bad)")
        }
        check(message("  Nimm\nBlau\t🎨 ") == "Nimm Blau 🎨", "Nachricht nicht auf eine Zeile gebracht")
        check(message(" \n ") == nil && message(String(repeating: "x", count: 1001)) == nil && message(String(repeating: "x", count: 1000)) != nil, "Längengrenze der Nachricht")
        check(message("a\u{1B}[2J\u{202E}b") == "a[2Jb", "Steuerzeichen in der Nachricht")

        for good in ["192.168.1.20", "10.0.0.4", "172.16.3.9", "169.254.1.1"] { check(isLocalHost(good), "Lautsprecher im Heimnetz gesperrt: \(good)") }
        for bad in ["8.8.8.8", "172.32.0.1", "127.0.0.1", "boese.example", "192.168.1", "192.168.1.1@x", "192.168.1.300", ""] { check(!isLocalHost(bad), "Fremde Adresse gilt als Lautsprecher: \(bad)") }

        let home = "/Applications/Lotse.app"
        check(refusal(bundle: home, arguments: ["Lotse"]) == nil && refusal(bundle: "/Users/a" + home, arguments: ["Lotse", "--setup"]) == nil
              && refusal(bundle: home, arguments: ["Lotse", "-AppleLanguages", "(de)"]) == nil, "installiertes Lotse startet nicht")
        for b in ["/x/.build/release", "/x/build/Lotse.app", "/tmp/lotse-build/Lotse.app"] { check(refusal(bundle: b, arguments: ["Lotse"]) != nil, "Testfassung startet: \(b)") }
        for a in ["--help", "--snapshot", "--selbsttest"] { check(refusal(bundle: home, arguments: ["Lotse", a]) != nil, "unbekannter Schalter startet Lotse: \(a)") }
        check(refusal(bundle: Bundle.main.bundlePath, arguments: ["Lotse"]) != nil || Bundle.main.bundlePath.hasSuffix(home), "diese Fassung würde starten")
        // Probe-Modelle schreiben nicht in die Einstellungen.
        let keys = ["hoverDelay", "leaveOn", "dockUsageOn", "autoTranscribe", "meeting", "shelfMinutes"]
        func stored() -> String { keys.map { "\(UserDefaults.standard.object(forKey: $0) ?? "–")" }.joined(separator: ",") }
        let before = stored(), probe = IslandModel(persist: false)
        probe.hoverDelay += 0.13; probe.leaveOn.toggle(); probe.dockUsageOn.toggle(); probe.autoTranscribe.toggle(); probe.shelfMinutes += 7
        check(stored() == before, "Probe-Modell ändert Einstellungen")

        check(isTestCommand("LotseDrive") && isTestCommand("LotseDemo") && !isTestCommand("PermissionRequest"), "Testbefehl nicht erkannt")
        check(runName("woche-hover_out") == "woche-hover_out", "Laufname verändert")
        for bad in ["..", ".", "", "../../x", "a/../b"] { let n = runName(bad); check(!n.isEmpty && !n.contains(".") && !n.contains("/"), "Laufname verlässt den Testordner: \(bad)") }
        return problems
    }
}
