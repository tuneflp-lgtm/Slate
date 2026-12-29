import SwiftUI
import AVFoundation
import Network
import SlateCore

/// Plays a stream on a Chromecast, through the player that every Chromecast has.
@MainActor @Observable
final class Caster {
    struct TV: Identifiable { let id: String, name: String, endpoint: NWEndpoint }
    enum Media: Equatable { case idle, loading, playing, paused, failed(String) }

    private(set) var tvs: [TV] = []
    private(set) var denied = false
    /// The chosen TV, from the moment it is tapped.
    private(set) var tv: TV?
    private(set) var ready = false
    private(set) var media = Media.idle { didSet { if media != oldValue { changed?() } } }
    private(set) var problem = ""
    private(set) var volume = 0.5
    @ObservationIgnored var changed: (() -> Void)?

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var line: NWConnection?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var heard = Date()
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var loadID = 0
    @ObservationIgnored private var session = ""
    @ObservationIgnored private var transport = ""
    @ObservationIgnored private var item = 0
    @ObservationIgnored private var want: (url: URL, title: String, detail: String)?
    @ObservationIgnored private var relayed = false
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var relay: Relay?
    @ObservationIgnored private let quiet = Quiet()

    private static let player = "CC1AD845"
    private static let link = "urn:x-cast:com.google.cast.tp.connection", pulse = "urn:x-cast:com.google.cast.tp.heartbeat"
    private static let receiver = "urn:x-cast:com.google.cast.receiver", mediaSpace = "urn:x-cast:com.google.cast.media"

    // MARK: Finding TVs

    func search() {
        guard browser == nil else { return }
        denied = false
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.tvs = results.compactMap { r in
                    guard case .bonjour(let t) = r.metadata else { return nil }
                    // Speakers have no screen.
                    if let c = t["ca"].flatMap({ Int($0) }), c & 1 == 0 { return nil }
                    var name = t["fn"] ?? ""
                    if name.isEmpty, case .service(let n, _, _, _) = r.endpoint { name = n }
                    return TV(id: t["id"] ?? name, name: name, endpoint: r.endpoint)
                }.sorted { $0.name < $1.name }
            }
        }
        b.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                switch s {
                case .waiting(.dns(let e)) where e == -65570: self?.denied = true   // the local network permission is off
                case .ready: self?.denied = false
                case .failed: self?.endSearch()
                default: break
                }
            }
        }
        b.start(queue: .main)
        browser = b
    }
    func endSearch() { browser?.cancel(); browser = nil }

    // MARK: The connection

    func connect(_ t: TV) {
        close()
        tv = t; problem = ""; heard = Date()
        // Chromecasts sign their own certificate, so there is none to check against.
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, done in done(true) }, .main)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 8
        let p = NWParameters(tls: tls, tcp: tcp)
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let c = NWConnection(to: t.endpoint, using: p)
        line = c
        c.stateUpdateHandler = { [weak self, weak c] s in
            MainActor.assumeIsolated {
                guard let self, let c, self.line === c else { return }
                switch s {
                case .ready:
                    self.send(Self.link, ["type": "CONNECT"])
                    self.send(Self.receiver, ["type": "LAUNCH", "appId": Self.player, "requestId": self.nextID()])
                    self.read(c)
                case .waiting, .failed: self.lost("Could not reach \(t.name).")
                default: break
                }
            }
        }
        c.start(queue: .main)
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                if self.heard.timeIntervalSinceNow < -20 { self.lost("The connection to \(t.name) was lost."); return }
                if self.line?.state == .ready { self.send(Self.pulse, ["type": "PING"]) }
            }
        }
    }

    /// Ends casting and gives the TV back.
    func disconnect() {
        if ready { send(Self.receiver, ["type": "STOP", "sessionId": session, "requestId": nextID()]) }
        let c = line
        line = nil
        // Leaves a moment for the last message.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { c?.cancel() }
        close()
        changed?()
    }

    private func lost(_ why: String) {
        problem = why
        close()
        changed?()
    }

    private func close() {
        turn += 1
        beat?.cancel(); limit?.cancel()
        line?.cancel(); line = nil
        buffer = Data(); session = ""; transport = ""; item = 0; want = nil
        relay?.stop(); relay = nil
        quiet.stop()
        tv = nil; ready = false
        media = .idle
    }

    private func nextID() -> Int { request += 1; return request }

    private func send(_ space: String, to target: String = "receiver-0", _ body: [String: Any]) {
        guard let line, let d = try? JSONSerialization.data(withJSONObject: body) else { return }
        line.send(content: CastMessage(source: "slate", target: target, space: space, text: String(decoding: d, as: UTF8.self)).packed, completion: .idempotent)
    }

    private func read(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak c] d, _, end, error in
            MainActor.assumeIsolated {
                guard let self, let c, self.line === c, let name = self.tv?.name else { return }
                if let d { self.buffer.append(d); self.heard = Date() }
                do {
                    while let m = try CastMessage.next(&self.buffer) {
                        self.got(m)
                        guard self.line === c else { return }
                    }
                } catch { self.lost("\(name) sent something Slate does not understand."); return }
                if end || error != nil { self.lost("The connection to \(name) was lost."); return }
                self.read(c)
            }
        }
    }

    private func got(_ m: CastMessage) {
        guard let j = (try? JSONSerialization.jsonObject(with: Data(m.text.utf8))) as? [String: Any], let type = j["type"] as? String else { return }
        switch type {
        case "PING": send(Self.pulse, to: m.source, ["type": "PONG"])
        case "LAUNCH_ERROR": lost("\(tv?.name ?? "The TV") could not start its player.")
        case "CLOSE": if m.source == transport { lost("") }
        case "RECEIVER_STATUS":
            let s = j["status"] as? [String: Any]
            if let l = (s?["volume"] as? [String: Any])?["level"] as? Double { volume = l }
            let apps = s?["applications"] as? [[String: Any]] ?? []
            if let a = apps.first(where: { $0["appId"] as? String == Self.player }), let t = a["transportId"] as? String {
                guard t != transport else { return }
                transport = t; session = a["sessionId"] as? String ?? ""; ready = true
                send(Self.link, to: t, ["type": "CONNECT"])
                if let w = want { load(w.url, title: w.title, detail: w.detail) }
            } else if ready { lost("") }                    // someone started another app on the TV
        case "MEDIA_STATUS":
            guard let s = (j["status"] as? [[String: Any]])?.first, want != nil else { return }
            item = s["mediaSessionId"] as? Int ?? item
            switch s["playerState"] as? String {
            case "PLAYING": limit?.cancel(); media = .playing
            case "PAUSED": limit?.cancel(); media = .paused
            case "BUFFERING", "LOADING": if media != .playing { media = .loading }
            case "IDLE":
                switch s["idleReason"] as? String {
                case "ERROR": refused()
                case "FINISHED": media = .failed("The stream ended.")
                default: break
                }
            default: break
            }
        case "LOAD_FAILED", "LOAD_CANCELLED", "INVALID_REQUEST":
            if j["requestId"] as? Int == loadID, type != "LOAD_CANCELLED" { refused() }
        default: break
        }
    }

    // MARK: Playing

    func load(_ url: URL, title: String, detail: String) {
        want = (url, title, detail)
        media = .loading
        quiet.start()
        guard ready else { return }
        turn += 1
        let t = turn
        Task {
            // The TV's player is a web page. It only reads streams from servers that allow web pages, and most
            // providers do not, so then the stream passes through the phone.
            guard url.pathExtension.lowercased() != "mp4" else { open(url, relay: false); return }
            guard let open = await Relay.check(url) else {
                if turn == t { media = .failed("This channel has no stream that a TV can play. Try another channel.") }
                return
            }
            guard turn == t else { return }
            await start(url, relay: !open, turn: t)
        }
    }

    private func start(_ url: URL, relay through: Bool, turn t: Int) async {
        guard through else { open(url, relay: false); return }
        guard let host = host else { media = .failed("Slate could not find this phone on the Wi-Fi."); return }
        relay?.stop()
        let r = Relay()
        let port = await r.start()
        guard turn == t else { r.stop(); return }
        guard let port else { media = .failed("Slate could not pass the stream on to the TV."); return }
        r.base = "http://\(host):\(port)"
        relay = r
        guard let u = URL(string: r.wrap(url)) else { return }
        open(u, relay: true)
    }

    private func open(_ url: URL, relay through: Bool) {
        guard let w = want else { return }
        relayed = through
        loadID = nextID()
        let film = w.url.pathExtension.lowercased() == "mp4"
        send(Self.mediaSpace, to: transport, [
            "type": "LOAD", "requestId": loadID, "sessionId": session, "autoplay": true,
            "media": ["contentId": url.absoluteString, "streamType": film ? "BUFFERED" : "LIVE", "contentType": film ? "video/mp4" : "application/x-mpegURL",
                      "metadata": ["metadataType": 0, "title": w.title, "subtitle": w.detail] as [String: Any]] as [String: Any],
        ])
        limit?.cancel()
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            if !Task.isCancelled, self?.media == .loading { self?.refused() }
        }
    }

    private func refused() {
        limit?.cancel()
        guard let w = want else { return }
        if relayed || w.url.pathExtension.lowercased() == "mp4" { media = .failed("The TV could not play this channel. Try another channel."); return }
        relayed = true
        media = .loading
        turn += 1
        let t = turn
        Task { await start(w.url, relay: true, turn: t) }
    }

    func pause() { command("PAUSE") }
    func halt() {
        turn += 1
        limit?.cancel()
        if want != nil { command("STOP") }
        want = nil
        relay?.stop(); relay = nil
        quiet.stop()
        media = .idle
    }
    private func command(_ type: String) {
        guard ready, item > 0 else { return }
        send(Self.mediaSpace, to: transport, ["type": type, "mediaSessionId": item, "requestId": nextID()])
    }
    func setVolume(_ v: Double) {
        volume = v
        send(Self.receiver, ["type": "SET_VOLUME", "volume": ["level": v], "requestId": nextID()])
    }

    /// This phone's address on the network the TV is on.
    private var host: String? {
        guard case .hostPort(let h, _) = line?.currentPath?.localEndpoint else { return nil }
        return "\(h)".split(separator: "%").first.map(String.init)
    }
}

/// A small web server on the phone that fetches the stream and hands it to the TV.
/// Its addresses hold a random word, so nothing else on the network can use it.
final class Relay: @unchecked Sendable {
    private let queue = DispatchQueue(label: "slate.relay")
    private let key = UUID().uuidString
    private var listener: NWListener?
    private var waiting: CheckedContinuation<UInt16?, Never>?
    var base = ""
    private static let web: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 40
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// True when a TV can read the address itself, false when it needs the relay, nil when it is not an HLS stream.
    static func check(_ url: URL) async -> Bool? {
        guard let (d, r) = try? await web.data(from: url), let h = r as? HTTPURLResponse, h.statusCode < 300,
              String(decoding: d.prefix(64), as: UTF8.self).contains("#EXTM3U") else { return nil }
        return h.value(forHTTPHeaderField: "Access-Control-Allow-Origin") == "*"
    }

    func start() async -> UInt16? {
        await withCheckedContinuation { k in
            queue.async {
                guard let l = try? NWListener(using: .tcp) else { k.resume(returning: nil); return }
                self.waiting = k
                self.listener = l
                l.newConnectionHandler = { [weak self] c in
                    guard let self else { c.cancel(); return }
                    c.start(queue: self.queue)
                    self.read(c, Data())
                }
                l.stateUpdateHandler = { [weak self, weak l] s in
                    switch s {
                    case .ready: self?.answer(l?.port?.rawValue)
                    case .failed, .cancelled: self?.answer(nil)
                    default: break
                    }
                }
                l.start(queue: self.queue)
            }
        }
    }
    private func answer(_ p: UInt16?) { waiting?.resume(returning: p); waiting = nil }
    func stop() { queue.async { self.listener?.cancel() } }

    func wrap(_ u: URL) -> String {
        let code = Data(u.absoluteString.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let ext = u.pathExtension.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return "\(base)/\(key)/\(code)/v" + (ext.isEmpty ? "" : ".\(ext)")
    }
    private func unwrap(_ path: String) -> URL? {
        let p = path.split(separator: "/").map(String.init)
        guard p.count == 3, p[0] == key else { return nil }
        var s = p[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 > 0 { s += "=" }
        guard let u = Data(base64Encoded: s).flatMap({ URL(string: String(decoding: $0, as: UTF8.self)) }), u.scheme == "http" || u.scheme == "https" else { return nil }
        return u
    }

    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, end, error in
            guard let self, let d, error == nil else { c.cancel(); return }
            let all = had + d
            if let e = all.range(of: Data("\r\n\r\n".utf8)) { self.serve(c, String(decoding: all[..<e.lowerBound], as: UTF8.self)) }
            else if end || all.count > 16384 { c.cancel() } else { self.read(c, all) }
        }
    }

    private func serve(_ c: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ").map(String.init)
        guard first.count > 1 else { c.cancel(); return }
        if first[0] == "OPTIONS" { reply(c, 204, "text/plain", Data()); return }
        guard first[0] == "GET" || first[0] == "HEAD", let url = unwrap(first[1]) else { reply(c, 404, "text/plain", Data()); return }
        var q = URLRequest(url: url)
        if let r = lines.first(where: { $0.lowercased().hasPrefix("range:") }) { q.setValue(r.dropFirst(6).trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "Range") }
        Self.web.dataTask(with: q) { [weak self] d, r, _ in
            guard let self else { c.cancel(); return }
            guard let d, let h = r as? HTTPURLResponse else { self.reply(c, 502, "text/plain", Data()); return }
            let bare = first[0] == "HEAD"
            if d.starts(with: Data("#EXTM3U".utf8)) {
                let text = HLS.rewrite(String(decoding: d, as: UTF8.self), base: h.url ?? url) { self.wrap($0) }
                self.reply(c, 200, "application/x-mpegURL", Data(text.utf8), bare: bare)
            } else {
                let ts = url.pathExtension.lowercased() == "ts"
                self.reply(c, h.statusCode, ts ? "video/mp2t" : h.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream", d, range: h.value(forHTTPHeaderField: "Content-Range"), bare: bare)
            }
        }.resume()
    }

    private func reply(_ c: NWConnection, _ status: Int, _ type: String, _ body: Data, range: String? = nil, bare: Bool = false) {
        var h = "HTTP/1.1 \(status) \(status < 300 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n"
        h += "Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Headers: *\r\nAccess-Control-Expose-Headers: *\r\nAccess-Control-Allow-Private-Network: true\r\n"
        if let range { h += "Content-Range: \(range)\r\n" }
        c.send(content: Data((h + "\r\n").utf8) + (bare ? Data() : body), isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }
}

/// Silence, so iOS lets the app keep feeding the TV while the phone is locked. It leaves music from other apps alone.
@MainActor private final class Quiet {
    private var player: AVAudioPlayer?
    func start() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        if player == nil {
            func word(_ n: UInt32) -> [UInt8] { (0..<4).map { UInt8(n >> ($0 * 8) & 255) } }
            let size: UInt32 = 16000                        // one second, 8 kHz, 16 bit
            var d = Data("RIFF".utf8)
            d.append(contentsOf: word(36 + size)); d.append(Data("WAVEfmt ".utf8))
            d.append(contentsOf: word(16)); d.append(contentsOf: [1, 0, 1, 0]); d.append(contentsOf: word(8000)); d.append(contentsOf: word(16000)); d.append(contentsOf: [2, 0, 16, 0])
            d.append(Data("data".utf8)); d.append(contentsOf: word(size)); d.append(Data(count: Int(size)))
            player = try? AVAudioPlayer(data: d)
            player?.numberOfLoops = -1
        }
        player?.play()
    }
    func stop() { player?.stop() }
}

// MARK: - Screens

/// A screen with waves in its corner.
struct CastIcon: View {
    var on = false
    var size: CGFloat = 20
    var body: some View {
        Canvas { g, s in
            let w = s.width, h = s.height, l = StrokeStyle(lineWidth: w * 0.1, lineCap: .round, lineJoin: .round)
            var box = SwiftUI.Path()
            box.move(to: CGPoint(x: w * 0.06, y: h * 0.3)); box.addLine(to: CGPoint(x: w * 0.06, y: h * 0.14)); box.addLine(to: CGPoint(x: w * 0.94, y: h * 0.14))
            box.addLine(to: CGPoint(x: w * 0.94, y: h * 0.86)); box.addLine(to: CGPoint(x: w * 0.62, y: h * 0.86))
            g.stroke(box, with: .foreground, style: l)
            let c = CGPoint(x: w * 0.06, y: h * 0.86)
            for r in [0.2, 0.4] {
                var p = SwiftUI.Path(); p.addArc(center: c, radius: w * r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
                g.stroke(p, with: .foreground, style: l)
            }
            if on { g.fill(SwiftUI.Path(CGRect(x: w * 0.6, y: h * 0.32, width: w * 0.18, height: h * 0.36)), with: .foreground) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct CastSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let cast = app.player.cast
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !cast.problem.isEmpty { Note(cast.problem) }
                    if let tv = cast.tv {
                        HStack(spacing: 14) {
                            CastIcon(on: true, size: 26).foregroundStyle(Color.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tv.name).font(.head(20)).foregroundStyle(Color.ink)
                                Text(cast.ready ? "Connected" : "Connecting…").font(.body(14)).foregroundStyle(Color.soft)
                            }
                        }.padding(.vertical, 8)
                        if cast.ready {
                            HStack(spacing: 12) {
                                Image(systemName: "speaker.fill").foregroundStyle(Color.soft).accessibilityHidden(true)
                                Slider(value: Binding(get: { cast.volume }, set: { cast.setVolume($0) })).tint(.accent).accessibilityLabel("TV volume")
                                Image(systemName: "speaker.wave.3.fill").foregroundStyle(Color.soft).accessibilityHidden(true)
                            }.frame(height: 48)
                        }
                        Button { cast.disconnect(); dismiss() } label: {
                            Text("Stop casting").font(.body(17, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 50).background(Color.chip, in: Capsule())
                        }.buttonStyle(.press)
                    } else {
                        ForEach(cast.tvs) { tv in
                            Button { app.player.cast(to: tv); dismiss() } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "tv").font(.system(size: 20, weight: .semibold)).accessibilityHidden(true)
                                    Text(tv.name).font(.body(17, .semibold)).lineLimit(1)
                                    Spacer()
                                }.foregroundStyle(Color.ink).padding(.horizontal, 16).frame(height: 56).background(Color.card, in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.press)
                        }
                        if cast.denied {
                            Note("Slate may not look for devices on your Wi-Fi. Allow Local Network for Slate in the iPhone's Settings app.")
                            Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: {
                                Text("Open Settings").font(.body(16, .semibold)).foregroundStyle(Color.ink).outlined(true)
                            }.buttonStyle(.press)
                        } else {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(cast.tvs.isEmpty ? "Looking for TVs with Chromecast. The phone and the TV need to be on the same Wi-Fi." : "Still looking").font(.body(15)).foregroundStyle(Color.soft)
                            }.padding(.top, 6)
                        }
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .page("Play on a TV")
            .toolbar { Button("Done") { dismiss() }.font(.body(17, .semibold)) }
        }
        .tint(.accent)
        .presentationDetents([.medium, .large])
        .onAppear { cast.search() }
        .onDisappear { cast.endSearch() }
    }
}
