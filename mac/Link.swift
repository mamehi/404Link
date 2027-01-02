// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CryptoKit
import Network

struct Song: Equatable {
    var title = "", artist = "", album = ""
    var duration = 0.0
    var cover: Data?
    /// Buttons that work besides play and pause: "seek", "next", "previous".
    var can: [String] = []

    var coverId: Int32 { cover.map { SHA256.hash(data: $0).prefix(4).reduce(Int32(0)) { $0 << 8 | Int32($1) } | 1 } ?? 0 }
}

/// Where the song is: at `position` seconds at `since`, going on at `speed` while it plays.
struct Place {
    var playing = false, speed = 1.0, position = 0.0, since = Date()
    var now: Double { max(0, position + (playing ? Date().timeIntervalSince(since) * speed : 0)) }
}

/// The hub in this network: finds it, pairs with it and tells it what plays. Everything on the main queue.
final class Link: ObservableObject {
    struct Hub: Identifiable, Equatable {
        let name: String, endpoint: NWEndpoint
        var id: String { name }
    }
    struct Paired: Codable {
        var id: String, hub: String, key: Data
        /// Where it was last, for names are sometimes slow to be found again.
        var host: String?, port: UInt16?
    }
    enum Pairing: Equatable { case none, asking, code, checking, wrong(left: Int), closed, failed }

    static let suits = ["♠", "♦", "♥", "♣"], codeLength = 4
    private static let piece = 1200, silent = 8.0, tick = 2.0

    @Published private(set) var hubs: [Hub] = []
    @Published private(set) var paired: Paired?
    @Published private(set) var isConnected = false
    @Published private(set) var isStranger = false
    @Published private(set) var pairing = Pairing.none
    /// What a button on the hub asks for: "play", "pause", "next", "previous", "seek" (seconds).
    var pressed: (String, Double) -> Void = { _, _ in }

    private let store: URL
    private var browser: NWBrowser?
    private var connection: NWConnection?, pairConnection: NWConnection?
    private var pairHub: Hub?, pairKeys: P256.KeyAgreement.PrivateKey?, hubKey = Data(), pairKey = Data(), pairCode = ""
    private var nonce = Data(), keyOut: Data?, keyIn = Data(), lastOut: Int64 = 0, lastIn: Int64 = 0
    private var heard = Date.distantPast, greeted = Date.distantPast, tries = 0, isByName = false
    private var song: Song?, place = Place(), usage: Usage.Report?
    private var sendingCover = 0
    let sound = Sound(), apps = Apps(), backups: Backups
    private var ticks = 0
    private let load = Load(), loadQueue = DispatchQueue(label: "load", qos: .utility)

    init(store: URL) {
        self.store = store
        backups = Backups(root: store.deletingLastPathComponent().appending(path: "Backups"))
        paired = (try? Data(contentsOf: store)).flatMap { try? JSONDecoder().decode(Paired.self, from: $0) }
    }

    func start() {
        browse()
        sound.heard = { [weak self] low, levels in DispatchQueue.main.async { self?.tell(low, levels) } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lose()
            self?.look()
        }
        Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            self?.look()
            self?.tellLoad()
            self?.tellAppsAgain()
            self?.tellControls()
        }
        apps.changed = { [weak self] in
            self?.tellApps()
            self?.tellControls()
        }
    }

    private func browse() {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_osc._udp", domain: nil), using: .udp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.hubs = results.compactMap { result in // other programs announce _osc._udp too
                guard case .bonjour(let text) = result.metadata, text["hub"] == "1", case .service(let name, _, _, _) = result.endpoint else { return nil }
                return Hub(name: name, endpoint: result.endpoint)
            }.sorted { $0.name < $1.name }
            self?.look()
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard case .failed = state else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.tick) { self?.browse() }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    // MARK: Music

    func tell(_ song: Song?, _ place: Place) {
        let isOther = song != self.song
        self.song = song
        self.place = place
        guard song != nil else { return send("/hub/quiet") }
        if isOther { tellSong() }
        tellPlace()
    }

    private func tell(_ low: Float, _ levels: [UInt8]) {
        if isConnected { send("/hub/sound", [.float(low), .blob(Data(levels))]) }
    }

    /// The hub shows the words over its whole screen.
    func showLyrics() { send("/hub/lyrics") }

    /// Nil: no more from now on.
    func tell(_ usage: Usage.Report?) {
        self.usage = usage
        tellUsage()
    }

    private func tellUsage() {
        guard let usage else { return }
        send("/hub/usage", [.text("Claude"), .int(usage.requests), .int(Int32(usage.meters.count))]
            + usage.meters.flatMap { [.text($0.kind), .text($0.name), .int($0.percent), .int($0.resets)] })
        for share in usage.shares {
            send("/hub/usage/share", [.text(share.period), .int(share.requests), .int(share.sessions)] + [share.habits, share.users].flatMap { parts in
                [.int(Int32(parts.count))] + parts.flatMap { [.int($0.percent), .text($0.name), .text($0.more)] }
            })
        }
    }

    private func tellLoad() {
        guard isConnected else { return }
        loadQueue.async { [weak self] in
            guard let self, let now = load.report() else { return }
            DispatchQueue.main.async {
                self.send("/hub/computer", [.text(self.cut(now.name)), .int(now.cpu), .int(now.gpu), .int(now.memory.used), .int(now.memory.all),
                                            .int(now.disk.used), .int(now.disk.all), .int(now.received), .int(now.sent),
                                            .int(Load.cores.fast), .int(Load.cores.efficient), .int(Load.gpuCores), .int(now.read), .int(now.written)])
            }
        }
    }

    private func tellApps() {
        send("/hub/apps", [.int(Int32(apps.all.count))] + apps.all.flatMap { one -> [Osc.Value] in
            [.int(one.key), .text(String(one.name.prefix(24))), .int(apps.icons[one.id].map(Apps.number) ?? 0)]
        })
    }

    /// What is muted and where the sound comes out, for the hub to show on its controls.
    private func tellControls() {
        if apps.all.contains(where: { $0.control != nil }) { send("/hub/controls", Control.state) }
    }

    /// Now and then, for packets get lost.
    private func tellAppsAgain() {
        ticks += 1
        if ticks % 5 == 0 { tellApps() }
    }

    /// From this piece on. An icon is so small that all of it goes at once.
    private func tellIcon(_ id: Int, from first: Int) {
        guard let icon = apps.icons.values.first(where: { Int(Apps.number($0)) == id }) else { return }
        let count = (icon.count + Self.piece - 1) / Self.piece
        for one in max(0, first)..<max(first, count, 0) {
            send("/hub/app/icon", [.int(Int32(id)), .int(Int32(one)), .int(Int32(count)), .blob(Data(icon.dropFirst(one * Self.piece).prefix(Self.piece)))])
        }
    }

    private func tellSong() {
        guard let song else { return }
        send("/hub/song", [.text(cut(song.title)), .text(cut(song.artist)), .text(cut(song.album)), .int(millis(song.duration)),
                           .int(song.coverId), .text(song.can.joined(separator: ","))])
    }

    private func tellPlace() {
        guard song != nil else { return }
        send("/hub/place", [.text(place.playing ? "playing" : "paused"), .float(Float(place.speed)), .int(millis(place.now)), .int(Volume.now)])
    }

    /// From this piece on, a few at a time: all at once some would get lost.
    private func tellCover(_ id: Int, from first: Int) {
        guard let song, let cover = song.cover, Int(song.coverId) == id else { return }
        sendingCover += 1
        let turn = sendingCover, count = (cover.count + Self.piece - 1) / Self.piece
        func next(_ index: Int) {
            guard turn == sendingCover, index < count else { return }
            for one in index..<min(count, index + 8) {
                send("/hub/cover", [.int(Int32(id)), .int(Int32(one)), .int(Int32(count)),
                                    .blob(Data(cover.dropFirst(one * Self.piece).prefix(Self.piece)))])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { next(index + 8) }
        }
        next(max(0, first))
    }

    private func cut(_ text: String) -> String { String(text.prefix(200)) }
    private func millis(_ seconds: Double) -> Int32 { seconds.isFinite ? Int32(max(0, min(seconds * 1000, 2e9))) : 0 }

    // MARK: Connection

    private func look() {
        guard let paired else { return }
        if isConnected, Date().timeIntervalSince(heard) > Self.silent { lose() }
        if isConnected {
            send("/hub/alive")
            tellPlace()
            return
        }
        guard Date().timeIntervalSince(greeted) >= 1 else { return }
        // Its name, where it was last, then every other hub: one that was started anew may be called "… (2)". Only the paired one can answer.
        var places = hubs.filter { $0.name == paired.hub }.map(\.endpoint)
        let named = places.count
        if let host = paired.host, let port = paired.port.flatMap(NWEndpoint.Port.init(rawValue:)) { places.append(.hostPort(host: .init(host), port: port)) }
        places += hubs.filter { $0.name != paired.hub }.map(\.endpoint)
        guard !places.isEmpty else { return }
        greeted = Date()
        isByName = tries % places.count < named
        connection?.cancel()
        connection = open(places[tries % places.count]) { [weak self] in self?.take($0) } failed: { [weak self] in if self?.connection === $0 { self?.lose() } }
        tries += 1
        nonce = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        connection?.send(content: Osc.sign(paired.key, 0, "/hub/hello", [.text(paired.id), .blob(nonce)]), completion: .idempotent)
    }

    private func lose() {
        connection?.cancel()
        connection = nil
        keyOut = nil
        isConnected = false
    }

    private func open(_ endpoint: NWEndpoint, _ take: @escaping (Data) -> Void, failed: @escaping (NWConnection) -> Void) -> NWConnection {
        // Over IPv6 the hub may answer from another of its addresses, and such an answer is dropped.
        let udp = NWParameters.udp
        (udp.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: udp)
        func receive() {
            connection.receiveMessage { data, _, _, error in
                if let data { take(data) }
                if error == nil { receive() } else { failed(connection) } // nobody listens there now; this one stays deaf
            }
        }
        connection.stateUpdateHandler = { if case .failed = $0 { failed(connection) } }
        connection.start(queue: .main)
        receive()
        return connection
    }

    private func send(_ address: String, _ values: [Osc.Value] = []) {
        guard let keyOut else { return }
        lastOut += 1
        connection?.send(content: Osc.sign(keyOut, lastOut, address, values), completion: .idempotent)
    }

    private func take(_ data: Data) {
        guard let message = try? Osc(data), let paired else { return }
        switch message.address {
        case "/hub/again": // the hub was started anew and does not know the session
            keyOut = nil
            isConnected = false
            look()
            return
        case "/hub/stranger":
            if isByName { isStranger = !isConnected }
            return
        case "/hub/welcome":
            guard Osc.isSigned(paired.key, data), let theirs = message.blob(0), message.blob(1) == nonce else { return }
            let session = Osc.mac(paired.key, Data("session".utf8), nonce, theirs)
            keyOut = Osc.mac(session, Data("to hub".utf8))
            keyIn = Osc.mac(session, Data("to computer".utf8))
            lastOut = 0
            lastIn = 0
            heard = Date()
            isConnected = true
            isStranger = false
            tries = 0
            if case .hostPort(let host, let port)? = connection?.currentPath?.remoteEndpoint {
                let address = "\(host)".components(separatedBy: "%")[0]
                if address != paired.host || port.rawValue != paired.port { save(Paired(id: paired.id, hub: paired.hub, key: paired.key, host: address, port: port.rawValue)) }
            }
            send("/hub/alive")
            tellSong()
            tellPlace()
            tellUsage()
            tellApps()
            tellControls()
            return
        default: break
        }
        guard isConnected, Osc.isSigned(keyIn, data), let count = message.count, count > lastIn else { return }
        lastIn = count
        heard = Date()
        switch message.address {
        case "/hub/song/need": tellSong(); tellPlace()
        case "/hub/cover/need": tellCover(message.int(0) ?? 0, from: message.int(1) ?? 0)
        case "/hub/app/need": tellIcon(message.int(0) ?? 0, from: message.int(1) ?? 0)
        case "/hub/app/open": if let key = message.int(0), let press = message.int(1) { 
            apps.open(key, press: press, choice: message.int(2) ?? 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.tellControls() } // it takes a moment
        }
        case "/hub/backup":
            guard let name = message.text(0), let at = place(message.int(1), message.text(2)), let size = message.int(3), let sum = message.blob(4) else { return }
            backups.fetch(name, size: size, sum: sum, hub: paired.hub, from: at.url) { [weak self] in self?.send("/hub/backup/kept", [.text(name)]) }
        case "/hub/backup/list":
            let names = backups.all().prefix(Backups.most).map(\.lastPathComponent.precomposedStringWithCanonicalMapping) // the disk may take letters apart
            send("/hub/backup/all", [.int(Int32(names.count))] + names.map { .text($0) })
        case "/hub/backup/give":
            guard let name = message.text(0), let at = place(message.int(1), message.text(2)) else { return }
            backups.give(name, to: at.url, origin: at.origin)
        case "/hub/sound/need": if place.playing { sound.want() }
        case "/hub/do" where message.text(0) == "volume": if let percent = message.int(1) { Volume.set(percent) }
        case "/hub/do": pressed(message.text(0) ?? "", Double(message.int(1) ?? 0) / 1000)
        default: break
        }
    }

    /// Where the hub gives or takes one file: always the hub itself, whatever the message says.
    private func place(_ port: Int?, _ secret: String?) -> (url: URL, origin: String)? {
        guard let port, (1...65535).contains(port), let secret, secret.allSatisfy(\.isHexDigit),
              case .hostPort(let host, _)? = connection?.currentPath?.remoteEndpoint else { return nil }
        let origin = "http://\("\(host)".components(separatedBy: "%")[0]):\(port)"
        return URL(string: origin + "/" + secret).map { ($0, origin) }
    }

    // MARK: Pairing

    func pair(_ hub: Hub) {
        endPairing()
        pairing = .asking
        pairHub = hub
        pairKeys = P256.KeyAgreement.PrivateKey()
        pairConnection = open(hub.endpoint) { [weak self] in self?.takePairing($0) } failed: { [weak self] in if self?.pairConnection === $0 { self?.pairing = .failed } }
        ask(Osc.pack("/hub/pair/start"), while: .asking)
    }

    func pairAgain() { if let hub = pairHub { pair(hub) } }

    func endPairing() {
        pairConnection?.cancel()
        pairConnection = nil
        pairKeys = nil
        pairing = .none
    }

    /// Four of `suits`, as the hub shows them.
    func enter(_ code: String) {
        guard let pairKeys, let theirs = try? P256.KeyAgreement.PublicKey(derRepresentation: hubKey),
              let shared = try? pairKeys.sharedSecretFromKeyAgreement(with: theirs) else { return pairing = .failed }
        let ours = pairKeys.publicKey.derRepresentation
        pairCode = code
        pairKey = Osc.mac(shared.withUnsafeBytes { Data($0) }, Data("hub pair".utf8), hubKey, ours)
        pairing = .checking
        ask(Osc.pack("/hub/pair/enter", [.blob(ours), .text(ownId), .text(Host.current().localizedName ?? "Mac"), .blob(proof("computer"))]), while: .checking)
    }

    private lazy var ownId = paired?.id ?? UUID().uuidString

    private func proof(_ who: String) -> Data { Osc.mac(pairKey, Data(who.utf8), Data(pairCode.utf8)) }

    /// Again and again until there is an answer: packets get lost. The hub counts the same one only once.
    private func ask(_ data: Data, while state: Pairing, times: Int = 12) {
        guard times > 0 else { return pairing = .failed }
        let connection = pairConnection
        connection?.send(content: data, completion: .idempotent)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if let self, pairing == state, pairConnection === connection { ask(data, while: state, times: times - 1) }
        }
    }

    private func takePairing(_ data: Data) {
        guard let message = try? Osc(data), let hub = pairHub else { return }
        switch message.address {
        case "/hub/pair/key":
            guard pairing == .asking, let key = message.blob(0) else { return }
            hubKey = key
            pairing = .code
        case "/hub/pair/wrong":
            guard pairing == .checking, let left = message.int(0) else { return }
            pairing = left > 0 ? .wrong(left: left) : .closed
        case "/hub/pair/closed":
            guard pairing == .asking || pairing == .checking else { return }
            pairing = .closed
        case "/hub/pair/done":
            guard pairing == .checking, message.blob(0) == proof("hub") else { return pairing = .failed }
            save(Paired(id: ownId, hub: hub.name, key: proof("key")))
            endPairing()
            lose()
            greeted = .distantPast
            look()
        default: break
        }
    }

    private func save(_ new: Paired?) {
        paired = new
        isStranger = false
        guard let new, let data = try? JSONEncoder().encode(new) else {
            try? FileManager.default.removeItem(at: store)
            return
        }
        try? FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: store.path, contents: data, attributes: [.posixPermissions: 0o600])
    }

    func forget() {
        send("/hub/bye")
        lose()
        save(nil)
    }
}
