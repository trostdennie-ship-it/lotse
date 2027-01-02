import Combine
import SwiftUI

// MARK: - Lautstärke des Raums, in dem die Musik läuft

/// Was der Regler im Musik-Menü verstellt.
enum VolumeTarget: Equatable {
    /// Sonos-Raum oder ganze Gruppe (über den Koordinator).
    case sonos(SonosRoom)
    /// Anderes Gerät über Spotify Connect (iPhone, Fernseher, Lautsprecher).
    case spotify(SpotifyDevice)
    /// Der Mac selbst: dieselbe Lautstärke wie die Lautstärketasten.
    case mac
    /// Ein Sonos-Raum spielt, Lotse findet ihn im WLAN gerade nicht.
    case lost

    /// Reihenfolge: ein über Lotse gewählter Sonos-Raum, dann das aktive Spotify-Gerät, sonst der Mac.
    /// Nur wenn Spotify die Lautstärke eines Lautsprechers nicht stellen kann, geht es direkt an den gleichnamigen Sonos-Raum.
    static func pick(sonosActive: String?, rooms: [SonosRoom], devices: [SpotifyDevice]) -> VolumeTarget {
        if let id = sonosActive { return rooms.first { $0.id == id }.map(VolumeTarget.sonos) ?? .lost }
        guard let d = devices.first(where: { $0.active && $0.type.lowercased() != "computer" }) else { return .mac }
        if !(d.adjustable && d.volume != nil), let r = Sonos.room(for: d, in: rooms) { return .sonos(r) }
        return .spotify(d)
    }

    /// Hängt das Ziel an den Sonos-Gruppen? Dann müssen sie frisch gelesen sein.
    var needsGroups: Bool {
        switch self {
        case .sonos, .lost: return true
        case .spotify(let d): return !(d.adjustable && d.volume != nil)
        case .mac: return false
        }
    }

    /// Bleibt es dasselbe Ziel, auch wenn sich Name, Adresse oder gemeldete Lautstärke ändern?
    var key: String {
        switch self {
        case .sonos(let r): return "sonos:\(r.id)"
        case .spotify(let d): return "spotify:\(d.id)"
        case .mac: return "mac"
        case .lost: return "lost"
        }
    }
}

/// Zustand des Reglers. Beim Ziehen gilt sofort der Wunsch (`wish`); nach dem Loslassen bestätigt die Quelle
/// oder der Regler geht auf ihren Wert zurück. Eigenes Objekt, damit beim Ziehen nicht die ganze Insel neu zeichnet.
final class RoomVolume: ObservableObject {
    struct Reading: Equatable { var level: Double; var muted: Bool }

    /// Zuletzt von der Quelle gelesen; nil = unbekannt oder nicht regelbar.
    @Published private(set) var reading: Reading?
    @Published private(set) var wish: Double?
    /// Der Griff ist gedrückt: Das Menü bleibt offen, auch wenn die Maus herausrutscht.
    @Published private(set) var held = false

    /// Verbindung zur Quelle (`RoomVolumeSource`), im Selbsttest ersetzt. `first`: erster Wert dieses Griffs.
    var target: () -> VolumeTarget = { .mac }
    var send: ((VolumeTarget, Double, _ first: Bool) async -> Bool)?
    var read: ((VolumeTarget) async -> Reading?)?

    private var grip: VolumeTarget?          // Ziel dieses Griffs: bleibt, auch wenn die Musik mittendrin umzieht
    private var pending: Double?
    private var sending = false, first = true, failed = false
    private var turn = 0                     // zählt Griffe und Zielwechsel; alte Antworten zählen nicht mehr
    private var shownKey: String?

    /// Was der Regler zeigt (0…1); nil = kein Wert.
    var level: Double? { wish ?? reading.map { $0.muted ? 0 : $0.level } }
    var muted: Bool { wish == nil && reading?.muted == true }

    /// Der Griff bewegt sich.
    func set(_ v: Double, held on: Bool = true) {
        guard reading != nil else { return }
        if grip == nil { grip = target(); first = true; failed = false; turn += 1 }
        if held != on { held = on }
        let v = (min(1, max(0, v)) * 100).rounded() / 100
        guard v != wish else { return }
        wish = v
        pending = v
        pump()
    }

    /// Griff gefasst, noch nicht bewegt.
    func hold() { if reading != nil, !held { held = true } }

    /// Losgelassen: die letzten Werte gehen noch hinaus, dann gilt, was die Quelle meldet.
    func release() {
        if held { held = false }
        if grip != nil, !sending { settle() }
    }

    /// Ein Schritt ohne Griff (Bedienungshilfen).
    func step(_ by: Double) {
        guard let l = level else { return }
        set(l + by, held: false)
        release()
    }

    /// Immer nur eine Anfrage unterwegs; was sich dazwischen ändert, fasst die nächste zusammen.
    private func pump() {
        guard !sending, let v = pending, let g = grip else { return }
        pending = nil
        sending = true
        let f = first
        first = false
        Task { @MainActor in
            let ok = await self.send?(g, v, f) ?? false
            self.sending = false
            self.failed = !ok
            if self.pending != nil { self.pump() } else if !self.held { self.settle() }
        }
    }

    private func settle() {
        guard let g = grip else { return }
        grip = nil
        let mine = turn, asked = wish, bad = failed
        Task { @MainActor in
            // Nur Sonos meldet den neuen Wert sofort. Spotify und macOS brauchen einen Moment: Haben sie angenommen,
            // gilt der Wunsch, sonst spränge der Griff kurz zurück.
            var r: Reading?
            if bad { r = await self.read?(g) } else if case .sonos = g { r = await self.read?(g) }
            guard self.turn == mine, self.grip == nil else { return }
            // Meldet die Quelle nichts, gilt der angenommene Wunsch; ging er nicht hinaus, der alte Wert.
            if let r { self.reading = r } else if !bad, let asked { self.reading = Reading(level: asked, muted: false) }
            self.wish = nil
            // Ist die Musik beim Ziehen umgezogen, gehört der Wert zum alten Raum.
            if self.target().key != g.key { self.reading = nil; await self.refresh() }
        }
    }

    /// Liest die Quelle, solange niemand zieht. Bei neuem Ziel verschwindet der alte Wert sofort.
    @MainActor func refresh() async {
        let t = target()
        if t.key != shownKey {
            shownKey = t.key
            if !held {
                turn += 1; grip = nil; pending = nil
                wish = nil; reading = nil
            }
        }
        guard grip == nil, !held else { return }
        let mine = turn
        let r = await read?(t)
        guard turn == mine, grip == nil, !held, wish == nil else { return }
        if r != reading { reading = r }
    }

    /// Fester Wert für Probebilder.
    func demo(_ r: Reading?) { reading = r }

    static func selfTest() -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Raumlautstärke: \(what)") } }
        func spin(_ s: Double = 0.1) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

        // Ziel: Sonos vor Spotify-Gerät vor Mac.
        let wz = SonosRoom(id: "A", name: "Kino + Wohnzimmer", host: "10.0.0.2")
        let tv = SpotifyDevice(id: "1", name: "Fernseher", type: "TV", active: true, volume: 20)
        let mac = SpotifyDevice(id: "2", name: "Mac", type: "Computer", active: true)
        check(VolumeTarget.pick(sonosActive: "A", rooms: [wz], devices: [tv]) == .sonos(wz), "spielender Sonos-Raum nicht zuerst")
        check(VolumeTarget.pick(sonosActive: "A", rooms: [], devices: [tv]) == .lost, "nicht gefundener Raum fällt auf ein anderes Gerät")
        check(VolumeTarget.pick(sonosActive: nil, rooms: [wz], devices: [tv]) == .spotify(tv), "Spotify-Gerät nicht gewählt")
        check(VolumeTarget.pick(sonosActive: nil, rooms: [wz], devices: [mac]) == .mac, "Mac nicht gewählt")
        check(VolumeTarget.pick(sonosActive: nil, rooms: [wz], devices: []) == .mac, "ohne Geräte nicht der Mac")
        let viaSpotify = SpotifyDevice(id: "3", name: "Wohnzimmer", type: "Speaker", active: true)
        check(VolumeTarget.pick(sonosActive: nil, rooms: [wz], devices: [viaSpotify]) == .sonos(wz), "Sonos-Raum springt nicht ein, wenn Spotify nicht regeln kann")
        let regelbar = SpotifyDevice(id: "3", name: "Wohnzimmer", type: "Speaker", active: true, volume: 26)
        check(VolumeTarget.pick(sonosActive: nil, rooms: [wz], devices: [regelbar]) == .spotify(regelbar), "Spotify hat nicht Vorrang vor Sonos")

        // Ablauf mit nachgestellter Quelle.
        let v = RoomVolume()
        var where_ = VolumeTarget.sonos(wz), real = 0.3, muted = false, accept = true
        var sent: [(Double, Bool)] = []
        v.target = { where_ }
        v.read = { _ in Reading(level: real, muted: muted) }
        v.send = { _, x, first in
            sent.append((x, first))
            try? await Task.sleep(nanoseconds: 30_000_000)
            if accept { real = x; muted = false }
            return accept
        }
        v.set(0.5)
        check(v.wish == nil && !v.held, "ohne gelesenen Wert lässt sich ziehen")
        Task { await v.refresh() }; spin()
        check(v.level == 0.3, "Wert der Quelle nicht übernommen")
        for x in [0.31, 0.35, 0.4, 0.5, 0.62] { v.set(x) }
        check(v.level == 0.62 && v.held, "Regler folgt der Hand nicht sofort")
        spin(0.2)
        check(sent.count == 2 && sent.last?.0 == 0.62, "Zwischenwerte nicht zusammengefasst: \(sent.map(\.0))")
        check(sent.first?.1 == true && sent.last?.1 == false, "erster Wert des Griffs nicht markiert")
        check(v.held, "Griff löst sich ohne Loslassen")
        real = 0.1; Task { await v.refresh() }; spin()
        check(v.level == 0.62, "Nachlesen verschiebt den Regler unter der Hand")
        real = 0.6; v.release(); spin()
        check(!v.held && v.wish == nil && v.level == 0.6, "nach dem Loslassen gilt nicht der Wert der Quelle")
        accept = false; v.set(0.9); v.release()
        check(v.level == 0.9, "letzter Wert springt vor der Antwort zurück")
        spin(0.2)
        check(v.level == 0.6, "Quelle folgt nicht, Regler bleibt trotzdem stehen")
        accept = true; v.set(1.7); check(v.level == 1, "über 100 %")
        v.set(-1); check(v.level == 0, "unter 0 %")
        v.release(); spin(0.2)
        real = 0.4; muted = true; Task { await v.refresh() }; spin()
        check(v.muted && v.level == 0, "stumm nicht gezeigt")
        v.step(0.05); spin(0.2)
        check(!v.muted && v.level == 0.05 && !v.held, "Schritt über die Bedienungshilfen")
        // Zieht die Musik um, zählt der alte Wert nicht mehr.
        where_ = .mac; v.read = { _ in nil }
        Task { await v.refresh() }; spin()
        check(v.level == nil, "alter Raumwert steht noch beim neuen Ziel")

        // Gruppe inzwischen aufgelöst: Name und Wert gehören dem Raum, der spielt (gesehen 02.01.2027).
        let m = IslandModel(persist: false)
        m.sonosRooms = [SonosRoom(id: "S", name: "Küche + Wohnzimmer", host: "10.0.0.5")]
        m.spotifyRemote = SpotifyDevice(id: "", name: "Wohnzimmer", type: "Speaker", active: true, volume: 15, adjustable: false, restricted: true)
        m.room.target = { [weak m] in m?.volumeTarget ?? .mac }
        m.room.read = { t in t.key == "sonos:W" ? Reading(level: 0.15, muted: false) : Reading(level: 0, muted: false) }
        let source = RoomVolumeSource(model: m)
        source.regroup = { @MainActor [weak m] in
            m?.sonosRooms = [SonosRoom(id: "S", name: "Küche", host: "10.0.0.5"), SonosRoom(id: "W", name: "Wohnzimmer", host: "10.0.0.6")]
        }
        source.menu(open: true); spin()
        check(m.volumeName == "Wohnzimmer" && m.room.level == 0.15, "aufgelöste Gruppe steht noch da: \(m.volumeName), \(m.room.level ?? -1)")
        source.menu(open: false)
        return bad
    }
}

/// Liest und stellt die Lautstärke am jeweiligen Ziel, solange das Musik-Menü offen ist.
final class RoomVolumeSource {
    private let model: IslandModel
    private var timer: Timer?
    private var ticks = 0
    private var bag: Set<AnyCancellable> = []
    /// Liest die Sonos-Gruppen neu, im Selbsttest ersetzt.
    var regroup: () async -> Void = { await SpotifyConnect.shared.regroup() }

    init(model: IslandModel) { self.model = model }

    /// Erst die Gruppen, dann die Lautstärke: Sonst stünde eine aufgelöste Gruppe mit dem Wert des falschen Raums da.
    @MainActor private func refresh(groups: Bool) async {
        if groups, model.volumeTarget.needsGroups { await regroup() }
        await model.room.refresh()
    }

    func start() {
        let room = model.room
        room.target = { [weak model] in model?.volumeTarget ?? .mac }
        room.read = { [weak model] t in
            guard let model else { return nil }
            switch t {
            case .sonos(let r): return await Sonos.volume(r)
            case .spotify(let d):
                await SpotifyConnect.shared.refreshDevices()
                guard let now = model.spotifyDevices.first(where: { $0.id == d.id }) ?? (model.spotifyRemote?.id == d.id ? model.spotifyRemote : nil), now.adjustable, let p = now.volume else { return nil }
                return .init(level: Double(p) / 100, muted: false)
            case .mac: return model.volumeAdjustable ? .init(level: model.volume, muted: model.muted) : nil
            case .lost: return nil
            }
        }
        room.send = { [weak self, weak model] t, v, first in
            switch t {
            case .sonos(let r):
                let ok = await Sonos.setVolume(r, v, first: first)
                try? await Task.sleep(nanoseconds: 60_000_000)
                return ok
            case .spotify(let d):
                let ok = await SpotifyConnect.shared.setVolume(d, v)
                // Spotify begrenzt die Zahl der Anfragen und meldet den neuen Wert erst kurz danach: das Nachsehen beginnt neu zu zählen.
                await MainActor.run { [weak self] in self?.ticks = 0 }
                try? await Task.sleep(nanoseconds: 300_000_000)
                return ok
            case .mac:
                guard let model, model.volumeAdjustable else { return false }
                await MainActor.run { model.setVolume?(v) }
                try? await Task.sleep(nanoseconds: 30_000_000)
                return true
            case .lost: return false
            }
        }
        model.$dockMusicShown.removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] on in self?.menu(open: on) }.store(in: &bag)
        // Lautstärketasten bei offenem Menü: gleich mitziehen.
        model.$volume.map { _ in () }.merge(with: model.$muted.map { _ in () }).receive(on: RunLoop.main)
            .sink { [weak self] in
                guard let self, self.timer != nil, self.model.volumeTarget == .mac else { return }
                Task { @MainActor in await self.model.room.refresh() }
            }.store(in: &bag)
    }

    /// Menü auf: sofort lesen, danach alle zwei Sekunden nachsehen (jemand dreht am Lautsprecher oder in der Sonos-App).
    func menu(open: Bool) {
        timer?.invalidate(); timer = nil
        guard open else { model.room.release(); return }
        ticks = 0
        Task { @MainActor in
            self.model.musicPoll?()
            if self.model.spotifyConnected { await SpotifyConnect.shared.refreshDevices() }
            await self.refresh(groups: true)
        }
        Task { @MainActor in await self.refresh(groups: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.ticks += 1
            let third = self.ticks % 3 == 0
            if case .spotify = self.model.volumeTarget, !third { return }
            Task { @MainActor in await self.refresh(groups: third) }
        }
    }

    deinit { timer?.invalidate() }
}

extension IslandModel {
    var volumeTarget: VolumeTarget { .pick(sonosActive: sonosActive, rooms: sonosRooms, devices: spotifyRemote.map { [$0] } ?? spotifyDevices) }

    /// Name über dem Regler.
    var volumeName: String {
        switch volumeTarget {
        case .sonos(let r): return r.name
        case .spotify(let d): return d.name
        case .mac: return outputName.isEmpty ? "Mac" : outputName
        case .lost: return L("Raum nicht erreichbar", "Room not reachable")
        }
    }
}

// MARK: - Ansicht

/// Rechnung des Reglers: Der Griff bleibt an beiden Enden ganz auf der Leiste.
enum KnobTrack {
    /// Mitte des Griffs bei `level`.
    static func center(_ level: Double, width: CGFloat, knob: CGFloat) -> CGFloat { knob / 2 + (width - knob) * CGFloat(level) }
    static func level(at x: CGFloat, width: CGFloat, knob: CGFloat) -> Double {
        width > knob ? Double(min(1, max(0, (x - knob / 2) / (width - knob)))) : 0
    }
    /// Auf dem Griff (mit 4 pt Zugabe) wird gegriffen, daneben springt er zur Maus.
    static func grabs(_ x: CGFloat, level: Double, width: CGFloat, knob: CGFloat) -> Bool {
        abs(x - center(level, width: width, knob: knob)) <= knob / 2 + 4
    }

    static func selfTest() -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("Regler: \(what)") } }
        check(center(0, width: 218, knob: 16) == 8 && center(1, width: 218, knob: 16) == 210, "Griff ragt über die Leiste")
        check(level(at: 109, width: 218, knob: 16) == 0.5, "Mitte ist nicht 50 %")
        check(level(at: -20, width: 218, knob: 16) == 0 && level(at: 400, width: 218, knob: 16) == 1, "über das Ende hinaus")
        check(grabs(109 + 11, level: 0.5, width: 218, knob: 16) && !grabs(109 + 13, level: 0.5, width: 218, knob: 16), "Greiffläche")
        return bad
    }
}

/// Raumname und Prozent, darunter die Leiste mit rundem Griff. Hat in jedem Zustand dieselbe Größe.
struct RoomVolumeRow: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var room: RoomVolume
    @State private var hovered = false
    /// Abstand Maus–Griffmitte beim Zufassen; der Griff springt so nicht unter die Maus.
    @State private var grab: CGFloat?
    /// Ab der ersten Bewegung folgt der Griff der Hand ohne Animation.
    @State private var follows = false
    /// Stand schon ein Wert da? Der erste blendet an seinem Platz ein, statt von links heranzurutschen.
    @State private var known = false

    var body: some View {
        let level = room.level, lit = hovered || room.held
        let glide = follows || !known ? nil : Motion.small
        VStack(spacing: LipSpot.roomToKnob) {
            HStack(spacing: 8) {
                Text(model.volumeName).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(value(level)).monospacedDigit().foregroundStyle(lit ? LipInk.title : LipInk.second).fixedSize()
            }
            .font(Theme.font(TypeScale.caption, .medium)).foregroundStyle(LipInk.second)
            .frame(height: LipSpot.roomHeight)
            GeometryReader { g in
                let w = g.size.width, k = LipSpot.knobSize
                let x = KnobTrack.center(level ?? 0, width: w, knob: k)
                ZStack(alignment: .leading) {
                    Capsule().fill(DockInk.raised).frame(height: LipSpot.barHeight)
                    Capsule().fill(DockInk.primary).frame(width: x, height: LipSpot.barHeight)
                        .animation(glide, value: level).opacity(level == nil ? 0 : 1)
                    Circle().fill(Color.white)
                        .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                        .frame(width: k, height: k)
                        .scaleEffect(lit && !Motion.reduced ? 1.12 : 1)
                        .animation(.easeOut(duration: Motion.pressDuration), value: lit)
                        .offset(x: x - k / 2)
                        .animation(glide, value: level)
                        .opacity(level == nil ? 0 : 1)
                }
                .frame(maxHeight: .infinity)
                .opacity(level == nil ? 0.4 : 1)
                .contentShape(Rectangle().inset(by: -(LipSpot.knobHit - k) / 2))
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in drag(d, width: w) }.onEnded { _ in letGo() })
            }
            .frame(height: LipSpot.knobSize)
            .animation(Motion.fade, value: level == nil)
            .onHover { hovered = $0 && room.level != nil }
        }
        .onAppear { known = level != nil }
        .onChange(of: level == nil) { _, none in known = !none }
        .onChange(of: room.held) { _, on in if !on { grab = nil; follows = false } }
        .help(level == nil ? L("Hier lässt sich die Lautstärke gerade nicht regeln", "The volume can’t be changed here right now") : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Lautstärke \(model.volumeName)", "Volume \(model.volumeName)"))
        .accessibilityValue(value(level))
        .accessibilityAdjustableAction { room.step($0 == .increment ? 0.05 : -0.05) }
    }

    private func value(_ level: Double?) -> String {
        guard let level else { return L("– %", "–%") }
        return room.muted ? L("stumm", "muted") : L("\(Int((level * 100).rounded())) %", "\(Int((level * 100).rounded()))%")
    }

    private func drag(_ d: DragGesture.Value, width w: CGFloat) {
        guard let level = room.level else { return }
        let k = LipSpot.knobSize
        if grab == nil {
            room.hold()
            if KnobTrack.grabs(d.startLocation.x, level: level, width: w, knob: k) {
                grab = d.startLocation.x - KnobTrack.center(level, width: w, knob: k)
            } else {
                // Klick auf die Leiste: Der Griff gleitet zur Maus und lässt sich von dort weiterziehen.
                grab = 0
                room.set(KnobTrack.level(at: d.startLocation.x, width: w, knob: k))
            }
        }
        guard follows || abs(d.translation.width) >= 2 else { return }
        follows = true
        room.set(KnobTrack.level(at: d.location.x - (grab ?? 0), width: w, knob: k))
    }

    private func letGo() {
        room.release()
        grab = nil; follows = false
    }
}
