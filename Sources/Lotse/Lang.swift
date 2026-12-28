import AppKit

/// Die Sprache der Oberfläche. Beide Fassungen stehen nebeneinander im Code: `L("Später", "Later")`.
/// So fehlt nie ein Text, und wer einen neuen schreibt, schreibt beide.
/// Protokoll, Tests und Schlüssel, nach denen Lotse sucht, bleiben deutsch.
enum Lang {
    /// Schlüssel der Einstellung: `de`, `en`, sonst wie das System.
    static let key = "sprache"

    /// Die gespeicherte Wahl, leer heißt „wie das System“.
    static var saved: String {
        let s = UserDefaults.standard.string(forKey: key) ?? ""
        return s == "de" || s == "en" ? s : ""
    }
    /// Die Wahl, mit der Lotse läuft (gemerkt beim ersten Text, also beim Start).
    static let savedAtStart = saved

    /// Gilt bis zum Beenden, sonst stünden nach dem Umschalten beide Sprachen gemischt in der Insel.
    static let english: Bool = decide(override: ProcessInfo.processInfo.environment["LOTSE_LANG"],
                                      installed: installed,
                                      saved: savedAtStart,
                                      system: Locale.preferredLanguages.first)

    /// Datum und Wochentage. Englisch nach britischer Art: Tag vor Monat, 24 Stunden wie überall in Lotse.
    static let locale = Locale(identifier: english ? "en_GB" : "de_DE")

    /// Selbsttest und Probebilder aus dem Bauordner sind deutsch, egal wie der Rechner eingestellt ist
    /// (die Prüfung auf GitHub läuft auf einem englischen Mac). Englisch dort mit `LOTSE_LANG=en`.
    private static var installed: Bool {
        Bundle.main.bundlePath.hasSuffix("Applications/Lotse.app") && !CommandLine.arguments.contains("--selftest")
    }

    static func decide(override: String?, installed: Bool, saved: String?, system: String?) -> Bool {
        if let o = override, o == "de" || o == "en" { return o == "en" }
        guard installed else { return false }
        if let s = saved, s == "de" || s == "en" { return s == "en" }
        return !(system ?? "de").lowercased().hasPrefix("de")
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Sprache: " + what) } }
        check(!decide(override: nil, installed: true, saved: nil, system: "de-DE"), "deutscher Mac zeigt nicht Deutsch")
        check(!decide(override: nil, installed: true, saved: nil, system: "de-AT"), "österreichischer Mac zeigt nicht Deutsch")
        check(!decide(override: nil, installed: true, saved: nil, system: nil), "ohne Angabe nicht Deutsch")
        check(decide(override: nil, installed: true, saved: nil, system: "en-US"), "englischer Mac zeigt nicht Englisch")
        check(decide(override: nil, installed: true, saved: nil, system: "fr-FR"), "andere Sprache zeigt nicht Englisch")
        check(!decide(override: nil, installed: true, saved: "de", system: "en-US"), "Wahl Deutsch gilt nicht")
        check(decide(override: nil, installed: true, saved: "en", system: "de-DE"), "Wahl Englisch gilt nicht")
        check(!decide(override: nil, installed: false, saved: "en", system: "en-US"), "Testfassung nicht deutsch")
        check(decide(override: "en", installed: false, saved: "de", system: "de-DE"), "LOTSE_LANG gilt nicht")
        check(Set([UsagePlan.loginTitle, UsagePlan.loginText, UsagePlan.loginShort]).count == 3, "Anmelde-Hinweis zeigt mehrmals denselben Text")
        guard english else { return out }
        // Was sich je Sprache rechnet, einmal in Englisch.
        check(Payment.euro("EUR1234.5") == "€1,234.50", "Betrag: \(Payment.euro("EUR1234.5") ?? "–")")
        check(UsageLimit.title("Woche (nur Fable)") == "Week (Fable)", "Name des Fensters: \(UsageLimit.title("Woche (nur Fable)"))")
        check(UsageText.short("5 Stunden") == "5 hr" && UsageText.short("Woche") == "Week" && UsageText.short("Woche (nur Fable)") == "Fable", "kurzer Name des Fensters")
        check(Leave.distance(6140) == "6.1 km", "Entfernung: \(Leave.distance(6140))")
        return out
    }
}

/// Beendet Lotse und startet es neu.
enum Relaunch {
    @MainActor static func now() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open '\(Bundle.main.bundlePath)'"]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Deutsch und Englisch desselben Textes. Gerechnet wird nur die Fassung, die gilt.
/// In Typen je Text eine eigene Deklaration: Bei `static let a = L(…), b = L(…)` gibt Swift 6 auch für `b` den Text von `a` zurück
/// (Compilerfehler, betrifft auch `let` und `var` an Instanzen; in Funktionen geht es).
func L(_ de: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String {
    Lang.english ? en() : de()
}
