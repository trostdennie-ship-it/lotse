import AppKit
import CoreImage
import SwiftUI

// Zahlungskarte: Claude legt je Rechnung eine kleine JSON-Datei in einen Ordner, Lotse zeigt den GiroCode groß genug zum
// Scannen mit der Banking-App. Lotse zahlt nichts und weiß nicht, ob gezahlt wurde. Alles bleibt auf dem Mac.

/// Eine offene Zahlung. Alles Lesbare stammt aus dem Code selbst: Was auf der Karte steht, ist das, was die Bank liest.
struct Payment: Identifiable, Equatable {
    var id: String { file.path }
    var file: URL
    var code: String               // Inhalt des GiroCodes (EPC069-12), Zeile für Zeile
    var name: String
    var iban: String
    var amount: String             // „1.234,56 €“
    var purpose: String
    var due: Date?
    var sphere = ""                // von welchem Topf gezahlt wird, z. B. „Privat“

    var ibanGrouped: String {
        stride(from: 0, to: iban.count, by: 4).map { String(iban.dropFirst($0).prefix(4)) }.joined(separator: " ")
    }

    // MARK: Lesen

    /// `{"girocode":"BCD\n002\n…","faellig":"2027-01-15","sphaere":"Privat"}`. Alles andere wird abgelehnt (`nil`).
    static func parse(_ data: Data, file: URL) -> Payment? {
        guard data.count <= 4096, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let code = j["girocode"] as? String, var p = parse(code: code, file: file) else { return nil }
        if let raw = j["faellig"] as? String {
            guard let d = day.date(from: raw), day.string(from: d) == raw else { return nil }
            p.due = d
        }
        if let s = j["sphaere"] as? String {
            guard s.count <= 30, Guard.isPlain(s) else { return nil }
            p.sphere = s
        }
        return p
    }

    static func parse(code: String, file: URL) -> Payment? {
        let l = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard code.utf8.count <= 331, (8...12).contains(l.count), l.allSatisfy(Guard.isPlain),
              l[0] == "BCD", ["001", "002"].contains(l[1]), l[2] == "1", l[3] == "SCT",
              (1...70).contains(l[5].count), validIBAN(l[6]), let amount = euro(l[7]) else { return nil }
        let reference = l.count > 9 ? l[9] : "", text = l.count > 10 ? l[10] : ""
        guard text.count <= 140, reference.isEmpty != text.isEmpty else { return nil }
        return Payment(file: file, code: code, name: l[5], iban: l[6], amount: amount, purpose: text.isEmpty ? reference : text)
    }

    /// Prüfziffer nach ISO 13616 (mod 97).
    static func validIBAN(_ s: String) -> Bool {
        guard s.range(of: s.hasPrefix("DE") ? "^DE[0-9]{20}$" : "^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$", options: .regularExpression) != nil else { return false }
        var rest = 0
        for c in s.dropFirst(4) + s.prefix(4) {
            guard let v = Int(String(c), radix: 36) else { return false }
            rest = (rest * (v > 9 ? 100 : 10) + v) % 97
        }
        return rest == 1
    }

    /// „EUR1234.5“ → „1.234,50 €“ (englisch „€1,234.50“), ohne Umweg über Kommazahlen.
    static func euro(_ s: String) -> String? {
        guard s.range(of: #"^EUR[0-9]{1,9}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = s.dropFirst(3).split(separator: ".")
        guard let whole = Int(parts[0]) else { return nil }
        let cents = (parts.count > 1 ? String(parts[1]) : "").padding(toLength: 2, withPad: "0", startingAt: 0)
        guard whole > 0 || cents != "00" else { return nil }
        var out = ""
        for (i, c) in String(whole).reversed().enumerated() { if i > 0, i % 3 == 0 { out.append(L(".", ",")) }; out.append(c) }
        let digits = String(out.reversed())
        return L("\(digits),\(cents) €", "€\(digits).\(cents)")
    }

    static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        return f
    }()
    static let shortDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Lang.locale; f.dateFormat = L("dd.MM.yyyy", "d MMM yyyy")
        return f
    }()

    // MARK: QR-Code

    /// Der Code ohne Rand, ein Pixel je Modul. Fehlerkorrektur M, wie der Standard es verlangt.
    static func qr(_ code: String) -> CGImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(code.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = f.outputImage, let img = CIContext().createCGImage(out, from: out.extent) else { return nil }
        // Wie breit der Rand ist, den macOS mitliefert, steht nirgends: am ersten und letzten dunklen Pixel abschneiden.
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 255, count: w * h)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w where px[y * w + x] < 128 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 > x0, x1 - x0 == y1 - y0 else { return nil }
        return img.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }

    /// Kante eines Moduls in Punkten: ganze Pixel auf dem Retina-Bildschirm, dazu vier Module Ruhezone auf jeder Seite.
    static func module(count: Int, side: CGFloat) -> CGFloat { (side * 2 / CGFloat(count + 8)).rounded(.down) / 2 }

    // MARK: Beispiel und Selbsttest

    static let sampleCode = "BCD\n002\n1\nSCT\n\nMuster GmbH\nDE89370400440532013000\nEUR1234.56\n\n\nRechnung 2027-17, Kundennummer 4711"
    static func demo(_ n: Int = 1) -> Payment {
        var p = parse(code: sampleCode, file: URL(fileURLWithPath: "/beispiel/\(n).json"))!
        p.due = day.date(from: "2027-01-15"); p.sphere = L("Privat", "Private")
        return p
    }

    static func selfTest() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append("Zahlung: \(what)") } }
        let file = URL(fileURLWithPath: "/x.json")
        func json(_ code: String, _ more: [String: Any] = [:]) -> Payment? {
            parse(try! JSONSerialization.data(withJSONObject: more.merging(["girocode": code]) { $1 }), file: file)
        }

        let p = json(sampleCode, ["faellig": "2027-01-15", "sphaere": "Privat"])
        check(p?.name == "Muster GmbH" && p?.amount == L("1.234,56 €", "€1,234.56") && p?.ibanGrouped == "DE89 3704 0044 0532 0130 00"
              && p?.purpose == "Rechnung 2027-17, Kundennummer 4711" && p?.due != nil && p?.sphere == "Privat", "gültiger Code falsch gelesen")
        check(json(sampleCode.replacingOccurrences(of: "\n\nRechnung 2027-17, Kundennummer 4711", with: "\nRF18539007547034"))?.purpose == "RF18539007547034", "RF-Referenz nicht gelesen")
        for (from, to) in [("DE89", "DE88"), ("EUR1234.56", "EUR0.00"), ("EUR1234.56", "EUR-5"), ("EUR1234.56", "USD5"), ("EUR1234.56", "EUR1,50"), ("Muster GmbH", ""),
                           ("Muster GmbH", "Muster\rGmbH"), ("Muster GmbH", "\u{202E}Hbmg"), ("SCT", "INST"), ("BCD", "XXX"),
                           ("Rechnung 2027-17, Kundennummer 4711", ""), ("Rechnung", String(repeating: "x", count: 150))] {
            check(json(sampleCode.replacingOccurrences(of: from, with: to)) == nil, "falscher Code angenommen: \(from) → \(to.prefix(12))")
        }
        check(json(sampleCode, ["faellig": "15.01.2027"]) == nil && json(sampleCode, ["faellig": "2027-02-30"]) == nil, "falsches Datum angenommen")
        check(parse(Data("kein json".utf8), file: file) == nil && parse(Data(count: 5000), file: file) == nil, "kaputte Datei angenommen")
        for (raw, want) in ["EUR0.01": L("0,01 €", "€0.01"), "EUR238": L("238,00 €", "€238.00"), "EUR12.5": L("12,50 €", "€12.50"),
                            "EUR999999999.99": L("999.999.999,99 €", "€999,999,999.99")] { check(euro(raw) == want, "Betrag \(raw)") }

        // Der gezeichnete Code muss sich zurücklesen lassen, auch der längste und einer mit Umlauten.
        let long = "BCD\n002\n1\nSCT\nCOBADEFFXXX\n" + String(repeating: "x", count: 70) + "\nDE89370400440532013000\nEUR999999999.99\n\n\n" + String(repeating: "W", count: 140)
        let umlaut = sampleCode.replacingOccurrences(of: "Muster GmbH", with: "Müller & Söhne")
        for code in [sampleCode, long, umlaut] {
            guard let img = qr(code) else { check(false, "kein QR-Code"); continue }
            let m = module(count: img.width, side: PaymentView.side)
            check(m >= 2.5, "QR-Code zu klein: \(img.width) Module, \(m) pt")
            let read = decode(img)
            // Umlaute deutet das Lesegerät von macOS je nach Inhalt als UTF-8 oder Latin-1; die Bytes sind dieselben.
            check(read == code || read?.data(using: .isoLatin1) == Data(code.utf8), "QR-Code liest sich anders zurück (\(img.width) Module)")
        }

        // Ablauf: Karte erscheint, „Erledigt“ zeigt die nächste, „Später“ schließt; beim Teilen kommt sie nicht.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lotse-zahlung-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func put(_ name: String, _ due: String) {
            try? JSONSerialization.data(withJSONObject: ["girocode": sampleCode, "faellig": due]).write(to: dir.appendingPathComponent(name))
        }
        let m = IslandModel(persist: false), w = PaymentWatcher(model: m, dir: dir)
        m.meetingSetting = .off; m.asks = []; m.mode = .compact
        w.discard = { try? FileManager.default.removeItem(at: $0) }
        w.tick()
        check(m.mode == .compact && m.payments.isEmpty, "leerer Ordner zeigt etwas")
        put("a.json", "2027-01-15"); put("b.json", "2027-01-07")
        try? Data("x".utf8).write(to: dir.appendingPathComponent("c.json"))
        m.meetingSetting = .on; w.tick()
        check(m.mode == .compact && m.payments.count == 2, "Karte trotz Besprechungsmodus")
        m.meetingSetting = .off; w.tick()
        check(m.mode == .peek && m.peekNotice?.card == IslandModel.payCard, "Karte erscheint nicht")
        check(m.payments.first?.file.lastPathComponent == "b.json", "nicht nach Fälligkeit sortiert")
        m.holdPeek(true); m.holdPeek(false)
        m.post(Notice(kind: .system, appName: "Mail", title: "Neu", body: ""))
        check(m.peekNotice?.card == IslandModel.payCard, "Mitteilung verdrängt die Karte")
        if let first = m.payments.first { m.payDone(first) }
        w.tick()
        check(m.payments.map(\.file.lastPathComponent) == ["a.json"] && m.mode == .peek, "„Erledigt“ zeigt nicht die nächste Zahlung")
        m.payLater(); w.tick()
        check(m.mode == .compact && m.payments.count == 1, "„Später“ schließt nicht oder verliert die Zahlung")
        m.showPayments()
        check(m.mode == .peek, "Zahlung lässt sich nicht wieder öffnen")
        if let last = m.payments.first { m.payDone(last) }
        w.tick()
        check(m.payments.isEmpty && m.mode == .compact, "nach der letzten Zahlung bleibt die Karte stehen")
        return out
    }

    private static func decode(_ img: CGImage) -> String? {
        let s = 8, side = (img.width + 8) * s
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.interpolationQuality = .none
        c.draw(img, in: CGRect(x: 4 * s, y: 4 * s, width: img.width * s, height: img.height * s))
        guard let big = c.makeImage() else { return nil }
        let reader = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return (reader?.features(in: CIImage(cgImage: big)).first as? CIQRCodeFeature)?.messageString
    }
}

// MARK: - Modell

extension IslandModel {
    static let payCard = "pay"
    /// So lange wartet die Karte höchstens auf dich, danach bleibt der Eintrag im Menü.
    static let payWait: TimeInterval = 15 * 60

    /// „Erledigt“: räumt nur die Karte weg. Ob gezahlt wurde, zeigt erst das Konto.
    func payDone(_ p: Payment) {
        payRemove?(p)
        withAnimation(Motion.content) { payments.removeAll { $0.id == p.id } }
        if payments.isEmpty { payUntil = nil; if peekNotice?.card == Self.payCard { dismissPeek() } } else { payUntil = Date().addingTimeInterval(Self.payWait) }
    }
    func payLater() { payUntil = nil; dismissPeek() }
    /// Aus dem Menü: noch einmal zeigen.
    func showPayments() {
        guard !payments.isEmpty else { return }
        payUntil = Date().addingTimeInterval(Self.payWait)
        payCheck?()
    }

    static func payNotice() -> Notice {
        Notice(kind: .info, appName: L("Zahlung", "Payment"), title: L("Zahlung", "Payment"), body: "", card: payCard, hold: payWait)
    }
}

// MARK: - Beobachter

/// Sieht alle zwei Sekunden in den Ordner. Lotse legt ihn nicht an: Wer keine Zahlungen übergibt, merkt nichts davon.
final class PaymentWatcher {
    /// Anderer Ordner: `defaults write local.lotse.app zahlungen <pfad>`.
    static var folder: URL {
        let raw = UserDefaults.standard.string(forKey: "zahlungen") ?? "~/Claude/Lotse/Zahlungen"
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    private let model: IslandModel
    private let dir: URL
    private var timer: Timer?
    /// Schon gesehene Fassungen (Name und Änderungszeit): Nur Neues klappt die Insel auf.
    private var known = Set<String>()
    /// In den Papierkorb statt löschen: Ein versehentliches „Erledigt“ lässt sich zurückholen.
    var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    init(model: IslandModel, dir: URL = PaymentWatcher.folder) {
        self.model = model; self.dir = dir
        model.payRemove = { [weak self] p in
            do { try self?.discard(p.file) } catch { log("Zahlung: Datei ließ sich nicht wegräumen") }
        }
        model.payCheck = { [weak self] in self?.tick() }
    }

    func start() {
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
    }

    func tick() { scan(); present() }

    private func scan() {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))) ?? []
        var found: [Payment] = [], seen = Set<String>(), fresh = false
        for f in files where f.pathExtension == "json" {
            // `isRegularFile` ist bei Verknüpfungen falsch: Lotse folgt ihnen nicht.
            guard let v = try? f.resourceValues(forKeys: keys), v.isRegularFile == true, (v.fileSize ?? .max) <= 4096,
                  let changed = v.contentModificationDate, let data = try? Data(contentsOf: f) else { continue }
            let key = "\(f.lastPathComponent)|\(changed.timeIntervalSince1970)"
            guard let p = Payment.parse(data, file: f) else {
                // Vielleicht wird sie gerade erst geschrieben: melden, wenn sie nach ein paar Sekunden noch nicht stimmt.
                if Date().timeIntervalSince(changed) > 5 { seen.insert(key); if !known.contains(key) { log("Zahlung: Datei nicht lesbar oder Daten ungültig, übergangen") } }
                continue
            }
            seen.insert(key); found.append(p)
            // Beim Start liegen womöglich alte Zahlungen da; die stehen im Menü und drängen sich nicht auf.
            if !known.contains(key), Date().timeIntervalSince(changed) < IslandModel.payWait { fresh = true }
        }
        known = seen
        found.sort { a, b in
            let x = a.due ?? .distantFuture, y = b.due ?? .distantFuture
            return x == y ? a.file.lastPathComponent < b.file.lastPathComponent : x < y
        }
        if found != model.payments { withAnimation(Motion.content) { model.payments = found } }
        if found.isEmpty { model.payUntil = nil } else if fresh { model.payUntil = Date().addingTimeInterval(IslandModel.payWait) }
    }

    private func present() {
        let showing = model.mode == .peek && model.peekNotice?.card == IslandModel.payCard
        // Im Call und beim Teilen verschwindet die Karte und kommt danach wieder.
        if model.discreet {
            if showing { model.dismissPeek() }
            if model.payUntil != nil { model.payUntil = Date().addingTimeInterval(IslandModel.payWait) }
            return
        }
        guard let until = model.payUntil, until > Date() else {
            model.payUntil = nil
            if showing { model.dismissPeek() }
            return
        }
        guard !showing, model.mode == .compact, model.asks.isEmpty, model.peekGate == nil else { return }
        log("Zahlung: Karte gezeigt, offen: \(model.payments.count)")
        model.post(IslandModel.payNotice())
    }
}

// MARK: - Karte

struct PaymentView: View {
    @ObservedObject var model: IslandModel
    /// Weiße Fläche um den Code. Weiß auch im dunklen Modus: Umgekehrte Codes lesen viele Banking-Apps nicht.
    static let side: CGFloat = 208

    var body: some View {
        if let p = model.payments.first, !model.discreet {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Circle().fill(Theme.accent).frame(width: 6, height: 6)
                        FitLine(Self.kicker(p, count: model.payments.count))
                            .font(Theme.font(TypeScale.caption, .semibold)).tracking(0.7).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                    FitLine(p.amount).font(Theme.font(TypeScale.figureS, .semibold)).monospacedDigit().foregroundStyle(Theme.text).padding(.top, 8)
                    Text(p.name).font(Theme.font(TypeScale.body, .medium)).foregroundStyle(Theme.text).lineLimit(2).padding(.top, 8)
                    FitLine(p.ibanGrouped).font(Theme.font(TypeScale.small)).monospacedDigit().foregroundStyle(Theme.soft).padding(.top, 4)
                    Text(p.purpose).font(Theme.font(TypeScale.small)).foregroundStyle(Theme.muted).lineLimit(3).padding(.top, 4)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Button(L("Später", "Later")) { model.payLater() }.buttonStyle(CapsuleStyle(compact: true))
                            .help(L("Karte schließen, die Zahlung bleibt im Menü von Lotse", "Close the card, the payment stays in Lotse’s menu"))
                        Button(L("Erledigt", "Done")) { model.payDone(p) }.buttonStyle(CapsuleStyle(primary: true, compact: true))
                            .help(L("Karte wegräumen. Gezahlt wird nur in deiner Banking-App.", "Clear the card. You only ever pay in your banking app."))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PaymentCode(code: p.code).padding(.top, Raster.edge - Raster.textTop)
            }
            .frame(height: Self.side + Raster.edge - Raster.textTop)
            .padding(.horizontal, Raster.side).padding(.top, Raster.textTop).padding(.bottom, Raster.edge)
        } else {
            FitLine(L("Zahlung ausgeblendet", "Payment hidden")).font(Theme.font(TypeScale.body)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Raster.side).padding(.top, Raster.textTop).padding(.bottom, Raster.textBottom)
        }
    }

    /// „PRIVAT · BIS 15.01.2027 · NOCH 3“. Nicht „FÄLLIG“: Die Punkte auf dem Ä ragen 3 pt in den oberen Rand (`LayoutCheck.probeTest`).
    static func kicker(_ p: Payment, count: Int) -> String {
        [p.sphere.isEmpty ? L("Zahlung", "Payment") : p.sphere, p.due.map { L("bis ", "due ") + Payment.shortDay.string(from: $0) }, count > 1 ? L("noch \(count)", "\(count) left") : nil]
            .compactMap { $0 }.joined(separator: " · ").uppercased()
    }
}

private struct PaymentCode: View {
    let code: String
    private let image: CGImage?
    init(code: String) { self.code = code; image = Self.cached(code) }

    /// Die Karte wird bei jeder Änderung am Modell neu gezeichnet, der Code nur einmal gerechnet.
    private static var last: (code: String, image: CGImage?)?
    private static func cached(_ code: String) -> CGImage? {
        if let l = last, l.code == code { return l.image }
        let img = Payment.qr(code)
        last = (code, img)
        return img
    }

    var body: some View {
        RoundedRectangle(cornerRadius: Raster.cardRadius, style: .continuous)
            .fill(LayoutProbe.active ? LayoutProbe.card : Color.white)
            .overlay {
                if let image {
                    let side = CGFloat(image.width) * Payment.module(count: image.width, side: PaymentView.side)
                    Image(decorative: image, scale: 1).resizable().interpolation(.none).antialiased(false).frame(width: side, height: side)
                }
            }
            .frame(width: PaymentView.side, height: PaymentView.side)
            .accessibilityElement().accessibilityLabel(L("GiroCode zum Scannen mit der Banking-App", "GiroCode to scan with your banking app"))
    }
}
