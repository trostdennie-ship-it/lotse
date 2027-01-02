import AppKit
import CryptoKit
import Network
import Security

// MARK: - Spotify Connect: Musik in einen anderen Raum schicken

/// Ein Gerät, auf dem Spotify spielen kann (Sonos-Raum, dieser Mac, Handy …).
struct SpotifyDevice: Identifiable, Equatable {
    let id: String
    var name: String
    var type: String
    var active: Bool
    /// Lautstärke 0…100, soweit Spotify sie meldet, und ob sie sich von hier stellen lässt.
    var volume: Int? = nil
    var adjustable = true
    /// Spotify nimmt für dieses Gerät keine Befehle von Lotse an (Sonos). Tasten gehen dann direkt an den Lautsprecher.
    var restricted = false

    var symbol: String {
        switch type.lowercased() {
        case "computer": return "laptopcomputer"
        case "smartphone": return "iphone"
        case "tv": return "tv"
        case "tablet": return "ipad"
        default: return "hifispeaker.fill"
        }
    }
}

/// Anmeldung bei Spotify (PKCE, ohne Geheimnis) und das Umschalten des Geräts über die Web-API.
/// Die Client-ID legt die Person selbst auf developer.spotify.com an; das Token liegt als Datei (`TokenFile`).
@MainActor
final class SpotifyConnect {
    static let shared = SpotifyConnect()
    static let port: UInt16 = 43821
    static var redirect: String { "http://127.0.0.1:\(port)/callback" }
    static let scopes = "user-read-playback-state user-modify-playback-state"

    weak var model: IslandModel?
    private var access: (token: String, until: Date)?
    private var listener: NWListener?
    private var verifier = ""
    private var state = ""

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "spotifyClientID") }
    }

    /// Beim Start nur aus den Einstellungen geschätzt, ohne Schlüsselbund: Ein Zugriff darauf kann nach einem Neubau
    /// ein macOS-Fenster öffnen und den Start blockieren. Der Token wird erst gelesen, wenn die Raumwahl ihn braucht.
    var likelyConnected: Bool { Self.startGuess(clientID: clientID, signedOut: UserDefaults.standard.bool(forKey: "spotifySignedOut")) }
    nonisolated static func startGuess(clientID: String, signedOut: Bool) -> Bool { !clientID.isEmpty && !signedOut }

    private var refreshToken: String?
    /// Liest den Token einmal, und zwar nicht auf dem Hauptthread.
    private func storedRefresh() async -> String? {
        if let r = refreshToken { return r }
        let r = await Task.detached(priority: .utility) { TokenFile.loadOrMigrate("spotify-refresh") }.value
        refreshToken = r
        if r == nil, model?.spotifyConnected == true { model?.spotifyConnected = false }
        return r
    }

    // MARK: Anmelden

    /// Öffnet die Spotify-Anmeldung im Browser und wartet auf 127.0.0.1 auf die Rückmeldung.
    func signIn() {
        guard !clientID.isEmpty else { return }
        verifier = Self.randomString(64)
        state = Self.randomString(16)
        startListener()
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect), .init(name: "scope", value: Self.scopes),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: Self.challenge(verifier)),
            .init(name: "state", value: state),
        ]
        if let u = c.url { NSWorkspace.shared.open(u) }
        log("Spotify: Anmeldung im Browser geöffnet")
    }

    func signOut() {
        TokenFile.delete("spotify-refresh")
        refreshToken = nil
        UserDefaults.standard.set(true, forKey: "spotifySignedOut")
        access = nil
        model?.spotifyDevices = []
        model?.spotifyConnected = false
        log("Spotify: abgemeldet")
    }

    private func startListener() {
        listener?.cancel()
        // Nur auf diesem Mac erreichbar, nicht im WLAN.
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        guard let l = try? NWListener(using: parameters) else {
            log("Spotify: Port \(Self.port) belegt"); return
        }
        l.stateUpdateHandler = { if case .failed(let error) = $0 { log("Spotify: Rückmeldung nicht möglich – \(error)") } }
        let expected = state
        l.newConnectionHandler = { [weak self] conn in
            conn.start(queue: .main)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let req = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let reply = SpotifyCallback.read(req, state: expected)
                var code: String?
                if case .code(let c) = reply { code = c }
                let body = code != nil ? L("Lotse ist mit Spotify verbunden. Du kannst dieses Fenster schließen.", "Lotse is connected to Spotify. You can close this window.")
                              : L("Anmeldung nicht abgeschlossen. Versuch es in den Lotse-Einstellungen noch einmal.", "Sign-in not completed. Try again in Lotse’s settings.")
                let html = "<html><meta charset=utf-8><body style='font:16px -apple-system;padding:40px'>\(body)</body></html>"
                let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n" + html
                conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                if case .ignore = reply { return }
                Task { @MainActor [weak self] in
                    self?.listener?.cancel(); self?.listener = nil
                    if let code { await self?.exchange(code) } else { log("Spotify: Anmeldung abgebrochen") }
                }
            }
        }
        l.start(queue: .main)
        listener = l
        // Nach fünf Minuten ohne Rückmeldung wieder zumachen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self, weak l] in
            if let l, self?.listener === l { l.cancel(); self?.listener = nil }
        }
    }

    private func exchange(_ code: String) async {
        let form = ["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                    "client_id": clientID, "code_verifier": verifier]
        if await token(form) { log("Spotify: verbunden"); await refreshDevices() }
    }

    /// Holt ein Zugangs-Token; speichert ein neues Refresh-Token als Datei (`TokenFile`).
    private func token(_ form: [String: String]) async -> Bool {
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Self.formBody(form).data(using: .utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = j["access_token"] as? String else {
            log("Spotify: Token abgelehnt"); return false
        }
        access = (t, Date().addingTimeInterval(TimeInterval((j["expires_in"] as? Int ?? 3600) - 60)))
        if let rt = j["refresh_token"] as? String {
            if !TokenFile.write("spotify-refresh", rt) { log("Spotify: Token ließ sich nicht speichern") }
            refreshToken = rt
        }
        UserDefaults.standard.set(false, forKey: "spotifySignedOut")
        model?.spotifyConnected = true
        return true
    }

    private func bearer() async -> String? {
        if let a = access, a.until > Date() { return a.token }
        guard !clientID.isEmpty, let rt = await storedRefresh() else { return nil }
        return await token(["grant_type": "refresh_token", "refresh_token": rt, "client_id": clientID]) ? access?.token : nil
    }

    // MARK: Geräte

    func refreshDevices() async {
        guard let t = await bearer() else { return }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/devices")!)
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: r),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = j["devices"] as? [[String: Any]] else { return }
        let devices = Self.sorted(list.compactMap { d -> SpotifyDevice? in
            Self.device(d)
        })
        if devices != model?.spotifyDevices { model?.spotifyDevices = devices }
    }

    nonisolated static func device(_ d: [String: Any]) -> SpotifyDevice? {
        guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
        return SpotifyDevice(id: id, name: name, type: d["type"] as? String ?? "", active: d["is_active"] as? Bool ?? false,
                             volume: d["volume_percent"] as? Int, adjustable: (d["supports_volume"] as? Bool ?? true) && !(d["is_restricted"] as? Bool ?? false),
                             restricted: d["is_restricted"] as? Bool ?? false)
    }

    // MARK: Spielt woanders

    /// Was Spotify auf einem anderen Gerät spielt.
    struct Remote { var device: SpotifyDevice; var track: Track }
    enum Player { case failed, here, remote(Remote) }

    /// Lässt sich das Token lesen, ohne dass macOS nach dem Schlüsselbund fragt? Vorher fragt Lotse nicht von selbst an.
    var silent: Bool { refreshToken != nil || UserDefaults.standard.bool(forKey: TokenFile.migratedKey) }

    private var lastSaid = ""
    /// Die Antwort fürs Protokoll, ohne Titel und Gerätenamen.
    nonisolated static func describe(code: Int, _ data: Data) -> String {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "Wiedergabe-Abfrage: Antwort \(code)" }
        guard let d = j["device"] as? [String: Any] else { return "Wiedergabe-Abfrage: Antwort \(code), kein Gerät" }
        return "Wiedergabe-Abfrage: \(d["type"] as? String ?? "–")\(d["id"] is String ? "" : ", ohne Kennung")\(d["is_restricted"] as? Bool == true ? ", gesperrt" : "")\(j["item"] is [String: Any] ? "" : ", ohne Titel")"
    }

    /// Fragt Spotify, was gerade wo spielt.
    func player() async -> Player {
        guard let t = await bearer() else { return .failed }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!, timeoutInterval: 5)
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return .failed }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let said = Self.describe(code: code, data)
        if said != lastSaid { lastSaid = said; log("Spotify: \(said)") }
        return Self.player(code: code, data)
    }

    nonisolated static func player(code: Int, _ data: Data) -> Player {
        if code == 204 { return .here }        // nirgends aktiv
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var raw = j["device"] as? [String: Any] else { return .failed }
        // Gesperrte Lautsprecher kommen ohne Kennung: Das aktive Gerät ist auch ohne sie eindeutig.
        if !(raw["id"] is String) { raw["id"] = "" }
        guard let d = device(raw) else { return .failed }
        guard d.type.lowercased() != "computer" else { return .here }
        guard let item = j["item"] as? [String: Any], let title = item["name"] as? String else { return .failed }
        let artists = (item["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: ", ")
        let show = item["show"] as? [String: Any]      // Podcast
        let images = ((item["album"] as? [String: Any]) ?? item)["images"] as? [[String: Any]]
        return .remote(Remote(device: d, track: Track(
            title: title, artist: artists.isEmpty ? show?["name"] as? String ?? "" : artists, isPlaying: j["is_playing"] as? Bool ?? false,
            artworkURL: images?.first?["url"] as? String,
            position: (j["progress_ms"] as? Double).map { $0 / 1000 }, duration: (item["duration_ms"] as? Double).map { $0 / 1000 })))
    }

    /// Methode und Pfad für eine Taste; `playing` ist der Zustand vor dem Druck.
    nonisolated static func route(_ cmd: String, playing: Bool) -> (method: String, path: String)? {
        switch cmd {
        case "playpause": return ("PUT", playing ? "pause" : "play")
        case "pause": return ("PUT", "pause")
        case "next track": return ("POST", "next")
        case "previous track": return ("POST", "previous")
        default: return nil
        }
    }

    /// Eine Taste für das aktive Spotify-Gerät. false, wenn Spotify ablehnt.
    func command(_ cmd: String, playing: Bool) async -> Bool {
        guard let c = Self.route(cmd, playing: playing), let t = await bearer() else { return false }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/\(c.path)")!, timeoutInterval: 5)
        r.httpMethod = c.method
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        r.httpBody = Data()
        let code = ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) { log("Spotify: \(c.path) abgelehnt (Antwort \(code))") }
        return (200..<300).contains(code)
    }

    /// Schickt die laufende Wiedergabe auf das Gerät und spielt dort weiter.
    func play(on device: SpotifyDevice) async {
        guard let t = await bearer() else { return }
        // Spielt gerade ein Sonos-Raum, den Lotse gestartet hat, wird er angehalten – die Musik zieht ja um.
        if let m = model, let id = m.sonosActive, let room = m.sonosRooms.first(where: { $0.id == id }) {
            await Sonos.soap(room.host, "AVTransport", "Pause", "<InstanceID>0</InstanceID>")
            m.sonosActive = nil
        }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!)
        r.httpMethod = "PUT"
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["device_ids": [device.id], "play": true])
        let code = ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode ?? 0
        log("Spotify: Wiedergabe umgeschaltet (\(device.type), Antwort \(code))")
        if let m = model { m.spotifyDevices = m.spotifyDevices.map { var d = $0; d.active = d.id == device.id; return d } }
        if (200..<300).contains(code) { model?.land(L("Wiedergabe gewechselt", "Playback switched"), device.name, at: .lip) }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await refreshDevices()
        model?.musicPoll?()
    }

    /// Lautstärke eines Geräts stellen (0…1). false, wenn Spotify ablehnt (Gerät weg, nicht regelbar, zu viele Anfragen).
    func setVolume(_ device: SpotifyDevice, _ v: Double) async -> Bool {
        guard let t = await bearer(), let r = Self.volumeRequest(device.id, v, token: t) else { return false }
        let code = ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) { log("Spotify: Lautstärke abgelehnt (\(device.type), Antwort \(code))") }
        return (200..<300).contains(code)
    }

    nonisolated static func volumeRequest(_ id: String, _ v: Double, token: String) -> URLRequest? {
        var c = URLComponents(string: "https://api.spotify.com/v1/me/player/volume")
        c?.queryItems = [.init(name: "volume_percent", value: "\(Int((min(1, max(0, v)) * 100).rounded()))")]
        if !id.isEmpty { c?.queryItems?.append(.init(name: "device_id", value: id)) }   // ohne Kennung: das aktive Gerät
        guard let url = c?.url else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 5)
        r.httpMethod = "PUT"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    /// Was gerade in Spotify läuft – für die Übergabe an Sonos.
    func playing() async -> Sonos.Playing? {
        guard let t = await bearer() else { return nil }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!)
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: r),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let item = j["item"] as? [String: Any], let uri = item["uri"] as? String, uri.hasPrefix("spotify:track:") else { return nil }
        let ctx = (j["context"] as? [String: Any])?["uri"] as? String
        return Sonos.Playing(track: uri, context: ctx, seconds: (j["progress_ms"] as? Int ?? 0) / 1000)
    }

    /// Sonos-Räume im WLAN, höchstens alle 30 Sekunden neu gesucht.
    /// Eine leere Suche löscht nichts, solange ein Raum spielt: Sonst verlören Tasten und Regler ihr Ziel.
    private var roomsAt: Date?
    private var searching = false
    /// Direkt nach dem Start geht die Suche meist leer aus, kurz darauf klappt sie: nach einer leeren Suche von selbst nachfassen.
    nonisolated static let retryAfter: [Double] = [5, 20, 60]
    private var retries = 0
    func refreshRooms() async {
        if let a = roomsAt, Date().timeIntervalSince(a) < 30, !(model?.sonosRooms.isEmpty ?? true) { return }
        guard !searching else { return }
        searching = true
        defer { searching = false }
        roomsAt = Date()
        let rooms = await Sonos.discover()
        if !rooms.isEmpty || model?.sonosActive == nil { model?.sonosRooms = rooms }
        log("Sonos: \(rooms.count) Räume gefunden")
        guard rooms.isEmpty else { retries = 0; return }
        guard retries < Self.retryAfter.count else { return }
        let wait = Self.retryAfter[retries]
        retries += 1
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            await self?.refreshRooms()
        }
    }

    /// Liest nur die Gruppen neu, ohne Suche: Wer spielt mit wem, ändert sich jederzeit in der Sonos- oder Spotify-App.
    /// Vor Regler und Tasten nötig, sonst gehen sie an eine Gruppe, die es nicht mehr gibt.
    private var grouping: Task<Void, Never>?
    func regroup() async {
        if let g = grouping { return await g.value }
        let g = Task { @MainActor in
            let now = self.model?.sonosRooms.map(\.host) ?? []
            let known = UserDefaults.standard.stringArray(forKey: "sonosHosts") ?? []
            for h in Sonos.searchOrder(found: now, known: known) {
                guard let rooms = await Sonos.groups(from: h) else { continue }
                if rooms != self.model?.sonosRooms { self.model?.sonosRooms = rooms; log("Sonos: Gruppen geändert, \(rooms.count) Räume") }
                return
            }
            await self.refreshRooms()
        }
        grouping = g
        await g.value
        grouping = nil
    }

    /// Übergibt die laufende Musik an einen Sonos-Raum und hält Spotify auf dem Mac an.
    func play(on room: SonosRoom) async {
        // Spotify läuft dort schon: keine zweite Wiedergabe daneben starten, höchstens weiterspielen.
        if let m = model, m.sonosActive == nil, let d = m.spotifyRemote, Sonos.room(for: d, in: m.sonosRooms)?.id == room.id {
            if m.track?.isPlaying == false { m.musicCommand("playpause") }
            return
        }
        guard let p = await playing() else { log("Sonos: In Spotify läuft gerade nichts"); return }
        let ok = await Sonos.play(p, on: room)
        log("Sonos: Übergabe \(ok ? "gelungen" : "fehlgeschlagen") (\(p.context == nil ? "Titel" : "mit Playlist/Album"))")
        if ok {
            // Erst Spotify auf dem Mac anhalten, dann gehören die Tasten dem Raum.
            model?.musicAction?("pause")
            try? await Task.sleep(nanoseconds: 300_000_000)
            model?.spotifyRemote = nil
            model?.sonosActive = room.id
            model?.land(L("Wiedergabe gewechselt", "Playback switched"), room.name, at: .lip)
        }
    }

    // MARK: Reine Rechnung

    /// Lautsprecher zuerst, dann der Rest, jeweils nach Name.
    nonisolated static func sorted(_ d: [SpotifyDevice]) -> [SpotifyDevice] {
        d.sorted { a, b in
            let sa = a.type.lowercased() == "speaker", sb = b.type.lowercased() == "speaker"
            return sa != sb ? sa : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    nonisolated static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }

    nonisolated static func formBody(_ f: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return f.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
    }

    nonisolated static func selfTest() -> [String] {
        var bad: [String] = []
        // Start ohne Schlüsselbund: die Schätzung liest ihn nicht.
        let before = Keychain.reads
        if !startGuess(clientID: "abc", signedOut: false) || startGuess(clientID: "", signedOut: false) || startGuess(clientID: "abc", signedOut: true) {
            bad.append("Spotify: Startschätzung falsch")
        }
        if Keychain.reads != before { bad.append("Spotify: Startschätzung liest den Schlüsselbund") }
        // Gegengerechnet mit openssl (SHA-256, Base64url ohne „=“).
        if challenge("dBjftJeZ4CVP-mJ92K9ehv7S7Qb7Fe8qDmY_CKwUiZqQ") != "FOqum1LbL5TA1c37ZuJGL2hRpV2lnaJRdSXsl0yYUcw" {
            bad.append("Spotify: PKCE-Prüfwert falsch")
        }
        let s = sorted([SpotifyDevice(id: "1", name: "Mac", type: "Computer", active: true),
                    SpotifyDevice(id: "2", name: "Wohnzimmer", type: "Speaker", active: false),
                    SpotifyDevice(id: "3", name: "Bad", type: "Speaker", active: false)]).map(\.id)
        if s != ["3", "2", "1"] { bad.append("Spotify: Reihenfolge der Geräte \(s)") }
        if formBody(["a": "x y+z"]) != "a=x%20y%2Bz" { bad.append("Spotify: Formular-Kodierung") }
        let vr = volumeRequest("a b", 0.355, token: "x")
        if vr?.httpMethod != "PUT" || vr?.url?.absoluteString != "https://api.spotify.com/v1/me/player/volume?volume_percent=36&device_id=a%20b" {
            bad.append("Spotify: Lautstärke-Anfrage \(vr?.url?.absoluteString ?? "–")")
        }
        let json = #"{"device":{"id":"1","name":"Kino","type":"Speaker","is_active":true,"volume_percent":26,"supports_volume":true},"is_playing":true,"progress_ms":61000,"item":{"name":"Lied","duration_ms":200000,"artists":[{"name":"A"},{"name":"B"}],"album":{"images":[{"url":"https://x/1"}]}}}"#
        if case .remote(let r) = player(code: 200, Data(json.utf8)) {
            if r.device.volume != 26 || r.track.title != "Lied" || r.track.artist != "A, B" || r.track.position != 61 || r.track.duration != 200
                || !r.track.isPlaying || r.track.artworkURL != "https://x/1" { bad.append("Spotify: anderes Gerät falsch gelesen") }
        } else { bad.append("Spotify: anderes Gerät nicht erkannt") }
        if case .remote(let r) = player(code: 200, Data(json.replacingOccurrences(of: "\"id\":\"1\"", with: "\"id\":null").utf8)), r.device.name == "Kino" {} else { bad.append("Spotify: Gerät ohne Kennung verworfen") }
        if case .here = player(code: 200, Data(json.replacingOccurrences(of: "Speaker", with: "Computer").utf8)) {} else { bad.append("Spotify: Computer gilt als anderes Gerät") }
        if case .here = player(code: 204, Data()) {} else { bad.append("Spotify: nichts aktiv") }
        if case .failed = player(code: 429, Data()) {} else { bad.append("Spotify: Fehler gilt als Antwort") }
        if route("playpause", playing: true)?.path != "pause" || route("playpause", playing: false)?.path != "play"
            || route("next track", playing: true)?.method != "POST" || route("x", playing: true) != nil { bad.append("Spotify: Tasten für andere Geräte") }
        bad += SpotifyCallback.selfTest()
        bad += TokenFile.selfTest()
        return bad
    }
}

/// Das Spotify-Token liegt als Datei (Rechte 0600, Ordner 0700) in Application Support statt im Schlüsselbund.
/// Grund: Lotse ist selbst signiert und hat keine Team-ID. Der Schlüsselbund bindet den Eintrag dann an die Prüfsumme
/// (cdhash) des Builds – jeder Neubau fragt neu, und das Überschreiben beim Token-Wechsel verlangt das Passwort,
/// egal wie oft „Immer erlauben“ gedrückt wurde. Den Token kann man bei Spotify jederzeit widerrufen.
enum TokenFile {
    nonisolated(unsafe) static var dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Lotse", isDirectory: true)
    /// Nach der einmaligen Übernahme fasst Lotse den Schlüsselbund nicht mehr an.
    nonisolated(unsafe) static var migratedKey = "spotifyKeychainMigrated"
    nonisolated(unsafe) static var defaults = UserDefaults.standard
    /// Im Selbsttest nichts ins echte Protokoll schreiben.
    nonisolated(unsafe) static var quiet = false
    private static func note(_ s: String) { if !quiet { log(s) } }

    private static func url(_ key: String) -> URL { dir.appendingPathComponent("\(key).token") }

    static func read(_ key: String) -> String? {
        guard let d = try? Data(contentsOf: url(key)), let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    /// Atomar: in eine neue Datei mit 0600 schreiben, dann umbenennen. Ordner 0700.
    @discardableResult
    static func write(_ key: String, _ value: String) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        chmod(dir.path, 0o700)
        let tmp = dir.appendingPathComponent(".\(key).\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return false }
        let bytes = Array(value.utf8)
        let ok = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) } == bytes.count && fsync(fd) == 0
        close(fd)
        guard ok, rename(tmp.path, url(key).path) == 0 else { unlink(tmp.path); return false }
        chmod(url(key).path, 0o600)
        return true
    }

    static func delete(_ key: String) { unlink(url(key).path) }

    /// Liest die Datei. Fehlt sie und ist noch nichts übernommen, einmal aus dem Schlüsselbund holen, in die Datei schreiben
    /// und erst danach den alten Eintrag löschen. Danach nie wieder Schlüsselbund.
    static func loadOrMigrate(_ key: String,
                              keychainRead: (String) -> String? = Keychain.read,
                              keychainDelete: (String) -> Bool = Keychain.deleteQuietly) -> String? {
        if let v = read(key) { return v }
        guard !defaults.bool(forKey: migratedKey) else { return nil }
        defaults.set(true, forKey: migratedKey)
        guard let v = keychainRead(key) else { note("Spotify: kein Token im Schlüsselbund, nichts zu übernehmen"); return nil }
        guard write(key, v) else { note("Spotify: Token-Datei ließ sich nicht schreiben, Schlüsselbund bleibt"); defaults.set(false, forKey: migratedKey); return v }
        note(keychainDelete(key) ? "Spotify: Token aus dem Schlüsselbund in die Datei übernommen, alter Eintrag gelöscht"
                                : "Spotify: Token in die Datei übernommen; alten Schlüsselbund-Eintrag „local.lotse.app“ ließ macOS nicht ohne Nachfrage löschen – er wird nicht mehr benutzt")
        return v
    }

    /// Prüft mit Testdaten in einem eigenen Ordner; liest nie die echte Token-Datei.
    static func selfTest() -> [String] {
        var bad: [String] = []
        let (oldDir, oldKey, oldDefaults) = (dir, migratedKey, defaults)
        let suite = "lotse-selftest-\(UUID().uuidString)"
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        defaults = UserDefaults(suiteName: suite)!
        quiet = true
        defer { quiet = false; try? FileManager.default.removeItem(at: dir); defaults.removePersistentDomain(forName: suite)
                dir = oldDir; migratedKey = oldKey; defaults = oldDefaults }
        let reads = Keychain.reads
        if !write("probe", "eins") || read("probe") != "eins" { bad.append("Token-Datei: schreiben/lesen") }
        let mode = { (p: String) in ((try? FileManager.default.attributesOfItem(atPath: p))?[.posixPermissions] as? Int) ?? -1 }
        if mode(dir.appendingPathComponent("probe.token").path) != 0o600 { bad.append("Token-Datei: Rechte nicht 0600") }
        if mode(dir.path) != 0o700 { bad.append("Token-Datei: Ordner nicht 0700") }
        write("probe", "zwei")
        if read("probe") != "zwei" { bad.append("Token-Datei: überschreiben") }
        if ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).contains(where: { $0.hasSuffix(".tmp") }) { bad.append("Token-Datei: Zwischendatei bleibt liegen") }
        delete("probe")
        if read("probe") != nil { bad.append("Token-Datei: abmelden löscht nicht") }
        // Übernahme: einmal aus dem (hier gespielten) Schlüsselbund, gelöscht erst nach dem Schreiben.
        var deleted = false, asked = 0
        let v = loadOrMigrate("alt", keychainRead: { _ in asked += 1; return "aus-schluesselbund" },
                              keychainDelete: { _ in deleted = read("alt") == "aus-schluesselbund"; return true })
        if v != "aus-schluesselbund" || read("alt") != "aus-schluesselbund" || !deleted { bad.append("Token-Datei: Übernahme") }
        delete("alt")
        _ = loadOrMigrate("alt", keychainRead: { _ in asked += 1; return "x" }, keychainDelete: { _ in true })
        if asked != 1 { bad.append("Token-Datei: fragt den Schlüsselbund nach der Übernahme erneut") }
        if Keychain.reads != reads { bad.append("Token-Datei: Test hat den echten Schlüsselbund gelesen") }
        return bad
    }
}

/// Nur noch für die einmalige Übernahme alter Installationen.
enum Keychain {
    private static let service = "local.lotse.app"

    /// Zählt Lesezugriffe, damit der Selbsttest prüfen kann, dass der Start ohne Schlüsselbund auskommt.
    nonisolated(unsafe) static var reads = 0

    static func read(_ key: String) -> String? {
        reads += 1
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }


    /// Löscht nur, wenn macOS dafür kein Fenster zeigen muss.
    static func deleteQuietly(_ key: String) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]
        return SecItemDelete(q as CFDictionary) == errSecSuccess
    }
}
