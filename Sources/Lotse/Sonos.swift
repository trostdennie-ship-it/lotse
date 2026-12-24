import Foundation

// MARK: - Sonos direkt im WLAN

/// Ein Sonos-Raum (oder eine Gruppe von Räumen), angesprochen über seinen Koordinator.
struct SonosRoom: Identifiable, Equatable {
    let id: String          // UUID des Koordinators, z. B. RINCON_…
    var name: String        // „Sonos Kino + Wohnzimmer Mobil“
    var host: String        // IP des Koordinators
}

/// Spielt, was gerade in Spotify läuft (Playlist oder Album samt Titel und Stelle), auf einem Sonos-Raum weiter.
/// Spotify meldet Sonos-Lautsprecher über die Web-API nicht zuverlässig, deshalb geht Lotse den lokalen Weg:
/// Räume per SSDP finden, die Warteschlange über UPnP füllen. Am Lautsprecher stellt Lotse nur die Lautstärke, und nur per Regler.
enum Sonos {
    /// Spotify ist auf Sonos als Dienst 9 hinterlegt (Europa); die Kontonummer kommt aus den Sonos-Favoriten.
    static let sid = 9
    static let serviceType = 2311

    // MARK: Räume finden

    /// Sucht per SSDP einen Sonos-Lautsprecher und liest von ihm die Gruppen aller Räume.
    /// Die Suche geht im WLAN manchmal leer aus, obwohl alle Räume da sind. Dann fragt Lotse die zuletzt bekannten
    /// Lautsprecher direkt – einer genügt, er kennt alle Gruppen.
    static func discover() async -> [SonosRoom] {
        let found = await ssdp()
        let known = UserDefaults.standard.stringArray(forKey: "sonosHosts") ?? []
        for h in searchOrder(found: found, known: known) {
            guard let xml = await soap(h, "ZoneGroupTopology", "GetZoneGroupState", "", timeout: found.contains(h) ? 5 : 2) else { continue }
            let list = rooms(fromZoneGroupState: xml)
            guard !list.isEmpty else { continue }
            if found.isEmpty { log("Sonos: Suche leer, Räume über bekannten Lautsprecher gelesen") }
            UserDefaults.standard.set(list.map(\.host), forKey: "sonosHosts")
            return list
        }
        return []
    }

    static func searchOrder(found: [String], known: [String]) -> [String] { found + known.filter { !found.contains($0) } }

    /// Aus GetZoneGroupState: je Gruppe ein Raum, unsichtbare Geräte (Boost, Bridge) zählen nicht.
    static func rooms(fromZoneGroupState raw: String) -> [SonosRoom] {
        let s = unescape(raw)
        var out: [SonosRoom] = []
        for g in matches(#"<ZoneGroup Coordinator="([^"]+)"[^>]*>(.*?)</ZoneGroup>"#, s) {
            let coord = g[1]
            var names: [String] = [], host = ""
            for m in matches(#"<ZoneGroupMember ([^>]*)>"#, g[2]) {
                let attrs = m[1]
                if attrs.contains(#"Invisible="1""#) || attrs.contains(#"IsZoneBridge="1""#) { continue }
                guard let uuid = first(#"UUID="([^"]+)""#, attrs), let name = first(#"ZoneName="([^"]+)""#, attrs) else { continue }
                if uuid == coord { host = first(#"Location="http://([^:/"]+)"#, attrs) ?? ""; names.insert(name, at: 0) } else { names.append(name) }
            }
            if !host.isEmpty, !names.isEmpty { out.append(SonosRoom(id: coord, name: names.joined(separator: " + "), host: host)) }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func ssdp() async -> [String] {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                var hosts: [String] = []
                let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
                guard fd >= 0 else { cont.resume(returning: []); return }
                defer { close(fd) }
                var tv = timeval(tv_sec: 0, tv_usec: 300_000)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                var addr = sockaddr_in()
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = in_port_t(1900).bigEndian
                addr.sin_addr.s_addr = inet_addr("239.255.255.250")
                let msg = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: urn:schemas-upnp-org:device:ZonePlayer:1\r\n\r\n"
                for _ in 0..<2 {
                    _ = msg.withCString { p in withUnsafePointer(to: &addr) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, p, strlen(p), 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                    } }
                }
                let end = Date().addingTimeInterval(1.5)
                var buf = [UInt8](repeating: 0, count: 2048)
                while Date() < end {
                    let n = recv(fd, &buf, buf.count, 0)
                    guard n > 0 else { continue }
                    let text = String(decoding: buf[0..<n], as: UTF8.self)
                    if let h = first(#"(?i)LOCATION:\s*http://([^:/\s]+)"#, text), !hosts.contains(h) { hosts.append(h) }
                }
                cont.resume(returning: hosts)
            }
        }
    }

    // MARK: Abspielen

    /// Was Spotify gerade spielt: Titel, Zusammenhang (Playlist/Album) und Stelle in Sekunden.
    struct Playing: Equatable {
        var track: String          // spotify:track:ID
        var context: String?       // spotify:playlist:ID oder spotify:album:ID
        var seconds: Int
    }

    /// Kontonummern, unter denen Spotify auf den Sonos hinterlegt ist – die zuletzt gemerkte zuerst.
    static func accounts(_ host: String) async -> [(sn: String, token: String)] {
        let body = "<ObjectID>FV:2</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter><StartingIndex>0</StartingIndex><RequestedCount>100</RequestedCount><SortCriteria></SortCriteria>"
        let xml = unescape(unescape(await soap(host, "ContentDirectory", "Browse", body, path: "/MediaServer/ContentDirectory/Control") ?? ""))
        return accounts(fromFavorites: xml, remembered: UserDefaults.standard.string(forKey: "sonosSpotifySN"))
    }

    static func accounts(fromFavorites xml: String, remembered: String?) -> [(sn: String, token: String)] {
        var seen: [(sn: String, token: String, count: Int)] = []
        for item in matches(#"<item .*?</item>"#, xml) {
            guard let sn = first(#"sid=\#(sid)[^"<]*?sn=(\d+)"#, item[0]),
                  let token = first(#"SA_RINCON\#(serviceType)_X_#Svc\#(serviceType)-([0-9a-f]+)-Token"#, item[0]) else { continue }
            if let i = seen.firstIndex(where: { $0.sn == sn }) { seen[i].count += 1 } else { seen.append((sn, token, 1)) }
        }
        var list: [(sn: String, token: String)] = seen.sorted { $0.count > $1.count }.map { (sn: $0.sn, token: $0.token) }
        if let r = remembered, let i = list.firstIndex(where: { $0.sn == r }) { list.insert(list.remove(at: i), at: 0) }
        return list
    }

    /// Füllt die Warteschlange des Raums mit Playlist/Album (sonst dem einzelnen Titel), springt an Titel und Stelle
    /// und spielt. Gibt true zurück, wenn der Raum danach spielt.
    static func play(_ p: Playing, on room: SonosRoom) async -> Bool {
        let accts = await accounts(room.host)
        let tries = accts.isEmpty ? [("1", "0")] : accts
        for (sn, token) in tries {
            if await attempt(p, on: room, sn: sn, token: token) {
                UserDefaults.standard.set(sn, forKey: "sonosSpotifySN")
                return true
            }
        }
        return false
    }

    private static func attempt(_ p: Playing, on room: SonosRoom, sn: String, token: String) async -> Bool {
        let h = room.host
        _ = await soap(h, "AVTransport", "RemoveAllTracksFromQueue", "<InstanceID>0</InstanceID>")
        let (uri, meta) = enqueueItem(p, sn: sn, token: token)
        let add = "<InstanceID>0</InstanceID><EnqueuedURI>\(esc(uri))</EnqueuedURI><EnqueuedURIMetaData>\(esc(meta))</EnqueuedURIMetaData><DesiredFirstTrackNumberEnqueued>0</DesiredFirstTrackNumberEnqueued><EnqueueAsNext>0</EnqueueAsNext>"
        guard await soap(h, "AVTransport", "AddURIToQueue", add) != nil else { return false }
        _ = await soap(h, "AVTransport", "SetAVTransportURI", "<InstanceID>0</InstanceID><CurrentURI>x-rincon-queue:\(room.id)#0</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>")
        if p.context != nil, let n = await queueIndex(h, track: p.track), n > 1 {
            _ = await soap(h, "AVTransport", "Seek", "<InstanceID>0</InstanceID><Unit>TRACK_NR</Unit><Target>\(n)</Target>")
        }
        guard await soap(h, "AVTransport", "Play", "<InstanceID>0</InstanceID><Speed>1</Speed>") != nil else { return false }
        if p.seconds > 3 {
            try? await Task.sleep(nanoseconds: 700_000_000)
            _ = await soap(h, "AVTransport", "Seek", "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>\(clock(p.seconds))</Target>")
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let state = await soap(h, "AVTransport", "GetTransportInfo", "<InstanceID>0</InstanceID>") ?? ""
        return state.contains("PLAYING") || state.contains("TRANSITIONING")
    }

    /// URI und Beschreibung, wie die Sonos-App sie für Spotify in die Warteschlange legt.
    static func enqueueItem(_ p: Playing, sn: String, token: String) -> (uri: String, meta: String) {
        let desc = "SA_RINCON\(serviceType)_X_#Svc\(serviceType)-\(token)-Token"
        if let c = p.context, c.hasPrefix("spotify:playlist:") || c.hasPrefix("spotify:album:") {
            let album = c.hasPrefix("spotify:album:")
            let id = (album ? "1004206c" : "1006206c") + enc(c)
            let cls = album ? "object.container.album.musicAlbum" : "object.container.playlistContainer"
            return ("x-rincon-cpcontainer:\(id)?sid=\(sid)&flags=8300&sn=\(sn)", didl(id: id, cls: cls, desc: desc))
        }
        let id = "00032020" + enc(p.track)
        return ("x-sonos-spotify:\(enc(p.track))?sid=\(sid)&flags=8224&sn=\(sn)", didl(id: id, cls: "object.item.audioItem.musicTrack", desc: desc))
    }

    /// Stelle des Titels in der Warteschlange (1-basiert), gesucht in Seiten zu 500.
    private static func queueIndex(_ host: String, track: String) async -> Int? {
        let needle = enc(track).lowercased()
        var start = 0
        while start < 3000 {
            let body = "<ObjectID>Q:0</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>res</Filter><StartingIndex>\(start)</StartingIndex><RequestedCount>500</RequestedCount><SortCriteria></SortCriteria>"
            let xml = unescape(unescape(await soap(host, "ContentDirectory", "Browse", body, path: "/MediaServer/ContentDirectory/Control") ?? ""))
            let items = matches(#"<item .*?</item>"#, xml)
            if items.isEmpty { return nil }
            if let i = items.firstIndex(where: { $0[0].lowercased().contains(needle) }) { return start + i + 1 }
            start += items.count
        }
        return nil
    }

    // MARK: Steuern und Zustand

    struct Status: Equatable { var playing: Bool; var title: String; var artist: String; var art: String? }

    /// Was der Raum gerade spielt: Zustand, Titel, Künstler und Cover-Adresse.
    static func status(_ room: SonosRoom) async -> Status? {
        guard let t = await soap(room.host, "AVTransport", "GetTransportInfo", "<InstanceID>0</InstanceID>"),
              let p = await soap(room.host, "AVTransport", "GetPositionInfo", "<InstanceID>0</InstanceID>") else { return nil }
        return status(transport: t, position: p, host: room.host)
    }

    static func status(transport: String, position: String, host: String) -> Status {
        let meta = unescape(first(#"<TrackMetaData>(.*?)</TrackMetaData>"#, position) ?? "")
        let art = first(#"<upnp:albumArtURI>(.*?)</upnp:albumArtURI>"#, meta).map(unescape)
        return Status(playing: transport.contains("PLAYING") || transport.contains("TRANSITIONING"),
                      title: unescape(first(#"<dc:title>(.*?)</dc:title>"#, meta) ?? ""),
                      artist: unescape(first(#"<dc:creator>(.*?)</dc:creator>"#, meta) ?? ""),
                      art: art.map { $0.hasPrefix("http") ? $0 : "http://\(host):1400\($0)" })
    }

    /// Tasten des Widgets auf den Raum umleiten.
    static func control(_ room: SonosRoom, _ cmd: String, playing: Bool) async {
        let action: String
        switch cmd {
        case "next track": action = "Next"
        case "previous track": action = "Previous"
        case "pause": action = "Pause"
        case "play": action = "Play"
        default: action = playing ? "Pause" : "Play"
        }
        await soap(room.host, "AVTransport", action, action == "Play" ? "<InstanceID>0</InstanceID><Speed>1</Speed>" : "<InstanceID>0</InstanceID>")
    }

    /// Der Raum hinter einem Spotify-Gerät: gleicher Name, auch als Teil einer Gruppe.
    static func room(for device: SpotifyDevice, in rooms: [SonosRoom]) -> SonosRoom? {
        rooms.first { $0.name.components(separatedBy: " + ").contains(device.name) }
    }

    /// Räume, die Spotify nicht selbst anbietet (der gerade über Sonos spielende bleibt immer stehen).
    static func missing(in devices: [SpotifyDevice], rooms: [SonosRoom], active: String?) -> [SonosRoom] {
        let names = Set(devices.map(\.name))
        return rooms.filter { $0.id == active || names.isDisjoint(with: $0.name.components(separatedBy: " + ")) }
    }

    // MARK: Lautstärke

    private static let groupVolume = "/MediaRenderer/GroupRenderingControl/Control"

    /// Lautstärke der ganzen Gruppe (ein einzelner Raum ist eine Gruppe mit einem Mitglied).
    static func volume(_ room: SonosRoom) async -> RoomVolume.Reading? {
        guard let v = await soap(room.host, "GroupRenderingControl", "GetGroupVolume", "<InstanceID>0</InstanceID>", path: groupVolume),
              let m = await soap(room.host, "GroupRenderingControl", "GetGroupMute", "<InstanceID>0</InstanceID>", path: groupVolume) else { return nil }
        return volume(volume: v, mute: m)
    }

    static func volume(volume v: String, mute m: String) -> RoomVolume.Reading? {
        guard let n = first(#"<CurrentVolume>(\d+)</CurrentVolume>"#, v).flatMap({ Int($0) }) else { return nil }
        return .init(level: Double(min(100, n)) / 100, muted: first(#"<CurrentMute>(\d)</CurrentMute>"#, m) == "1")
    }

    /// Stellt die Gruppe (0…1). Beim ersten Wert eines Griffs merkt sich Sonos das Verhältnis der Räume
    /// (`SnapshotGroupVolume`) und behält es, auch wenn der Regler zwischendurch auf 0 steht; stumme Räume werden wieder laut.
    static func setVolume(_ room: SonosRoom, _ v: Double, first: Bool) async -> Bool {
        if first {
            await soap(room.host, "GroupRenderingControl", "SnapshotGroupVolume", "<InstanceID>0</InstanceID>", path: groupVolume)
            await soap(room.host, "GroupRenderingControl", "SetGroupMute", "<InstanceID>0</InstanceID><DesiredMute>0</DesiredMute>", path: groupVolume)
        }
        return await soap(room.host, "GroupRenderingControl", "SetGroupVolume", volumeBody(v), path: groupVolume) != nil
    }

    static func volumeBody(_ v: Double) -> String {
        "<InstanceID>0</InstanceID><DesiredVolume>\(Int((min(1, max(0, v)) * 100).rounded()))</DesiredVolume>"
    }

    // MARK: UPnP

    @discardableResult
    static func soap(_ host: String, _ service: String, _ action: String, _ args: String, path: String? = nil, timeout: TimeInterval = 5) async -> String? {
        let ns = service == "ContentDirectory" ? "urn:schemas-upnp-org:service:ContentDirectory:1" : "urn:schemas-upnp-org:service:\(service):1"
        let p = path ?? (service == "AVTransport" ? "/MediaRenderer/AVTransport/Control" : "/\(service)/Control")
        guard let url = URL(string: "http://\(host):1400\(p)") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        r.setValue("\"\(ns)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        r.httpBody = """
        <?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:\(action) xmlns:u="\(ns)">\(args)</u:\(action)></s:Body></s:Envelope>
        """.data(using: .utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 { log("Sonos: \(action) abgelehnt (\(code))"); return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Hilfen

    private static func didl(id: String, cls: String, desc: String) -> String {
        #"<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"><item id="\#(id)" restricted="true"><dc:title></dc:title><upnp:class>\#(cls)</upnp:class><desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">\#(desc)</desc></item></DIDL-Lite>"#
    }

    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s).replacingOccurrences(of: "%3A", with: "%3a")
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func clock(_ s: Int) -> String { String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }

    private static func matches(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    private static func first(_ pattern: String, _ s: String) -> String? { matches(pattern, s).first.map { $0[1] } }

    static func selfTest() -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Sonos: \(what)") } }
        let zgs = #"<ZoneGroups><ZoneGroup Coordinator="RINCON_B" ID="x"><ZoneGroupMember UUID="RINCON_A" Location="http://10.0.0.2:1400/xml/device_description.xml" ZoneName="Wohnzimmer"/><ZoneGroupMember UUID="RINCON_B" Location="http://10.0.0.3:1400/xml/device_description.xml" ZoneName="Kino"/></ZoneGroup><ZoneGroup Coordinator="RINCON_C" ID="y"><ZoneGroupMember UUID="RINCON_C" Location="http://10.0.0.4:1400/x" ZoneName="Boost" Invisible="1" IsZoneBridge="1"/></ZoneGroup></ZoneGroups>"#
        let r = rooms(fromZoneGroupState: esc(zgs))
        check(r == [SonosRoom(id: "RINCON_B", name: "Kino + Wohnzimmer", host: "10.0.0.3")], "Gruppen falsch gelesen: \(r)")
        let fav = #"<item id="1"><res>x-rincon-cpcontainer:x?sid=9&flags=8300&sn=15</res><r:resMD><desc>SA_RINCON2311_X_#Svc2311-2c8440c0-Token</desc></r:resMD></item><item id="2"><res>x?sid=9&flags=1&sn=1</res><desc>SA_RINCON2311_X_#Svc2311-0-Token</desc></item><item id="3"><res>x?sid=9&flags=1&sn=1</res><desc>SA_RINCON2311_X_#Svc2311-0-Token</desc></item>"#
        check(accounts(fromFavorites: fav, remembered: nil).map(\.sn) == ["1", "15"], "Konten nach Häufigkeit")
        check(accounts(fromFavorites: fav, remembered: "15").map(\.sn) == ["15", "1"], "gemerktes Konto zuerst")
        let pl = enqueueItem(Playing(track: "spotify:track:T1", context: "spotify:playlist:P1", seconds: 0), sn: "15", token: "ab")
        check(pl.uri == "x-rincon-cpcontainer:1006206cspotify%3aplaylist%3aP1?sid=9&flags=8300&sn=15", "Playlist-URI \(pl.uri)")
        let tr = enqueueItem(Playing(track: "spotify:track:T1", context: nil, seconds: 0), sn: "1", token: "0")
        check(tr.uri == "x-sonos-spotify:spotify%3atrack%3aT1?sid=9&flags=8224&sn=1", "Titel-URI \(tr.uri)")
        check(tr.meta.contains("SA_RINCON2311_X_#Svc2311-0-Token"), "Beschreibung ohne Konto")
        check(searchOrder(found: [], known: ["a", "b"]) == ["a", "b"] && searchOrder(found: ["b"], known: ["a", "b"]) == ["b", "a"], "bekannte Lautsprecher nach der Suche")
        check(volume(volume: "<CurrentVolume>35</CurrentVolume>", mute: "<CurrentMute>1</CurrentMute>") == .init(level: 0.35, muted: true), "Lautstärke gelesen")
        check(volume(volume: "", mute: "") == nil, "fehlende Lautstärke wird zu einem Wert")
        check(volumeBody(0.355) == "<InstanceID>0</InstanceID><DesiredVolume>36</DesiredVolume>" && volumeBody(3).contains(">100<"), "Lautstärke-Auftrag")
        let bad1 = SonosRoom(id: "B", name: "Bad", host: ""), kino = SonosRoom(id: "K", name: "Kino", host: "")
        let speaker = [SpotifyDevice(id: "1", name: "Kino", type: "Speaker", active: false)]
        check(missing(in: speaker, rooms: [bad1, kino], active: nil) == [bad1], "Raum steht doppelt in der Raumwahl")
        check(missing(in: speaker, rooms: [bad1, kino], active: "K") == [bad1, kino], "spielender Sonos-Raum fehlt in der Raumwahl")
        check(clock(3725) == "1:02:05", "Zeitformat")
        let pos = "<TrackMetaData>" + esc(#"<DIDL-Lite><item><dc:title>Song &amp; Co</dc:title><dc:creator>Band</dc:creator><upnp:albumArtURI>/getaa?s=1&amp;u=x</upnp:albumArtURI></item></DIDL-Lite>"#) + "</TrackMetaData>"
        let st = status(transport: "<CurrentTransportState>PAUSED_PLAYBACK</CurrentTransportState>", position: pos, host: "10.0.0.3")
        check(st == Status(playing: false, title: "Song & Co", artist: "Band", art: "http://10.0.0.3:1400/getaa?s=1&u=x"), "Zustand gelesen: \(st)")
        return bad
    }
}
