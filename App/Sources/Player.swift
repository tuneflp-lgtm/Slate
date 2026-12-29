import SwiftUI
import AVKit
@preconcurrency import MobileVLCKit
import SlateCore

/// Plays a channel. Apple's player comes first because it starts fast, saves battery and supports AirPlay and the small window.
/// VLC takes over for streams that Apple's player cannot read.
@MainActor @Observable
final class PlayerModel: NSObject {
    enum Phase: Equatable { case idle, loading, playing, paused, failed(String) }

    private(set) var phase = Phase.idle
    private(set) var channel: Channel?
    private(set) var game: Game?
    private(set) var options: [Channel] = []
    private(set) var engine = Engine.apple
    private(set) var note = ""
    var open: Bool { channel != nil }
    /// The small window inside the app.
    var mini = false { didSet { if mini != oldValue && open { Orientation.allow(mini ? .portrait : .allButUpsideDown) } } }
    /// The iPhone's own small window is showing the video.
    private(set) var floating = false
    let cast = Caster()
    var casting: Bool { cast.tv != nil }
    var canFloat: Bool { !casting && surface.pip != nil && tries.contains { $0.engine == .apple } }

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored let av = AVPlayer()
    @ObservationIgnored let surface = VideoSurface()
    @ObservationIgnored private var vlc: VLCMediaPlayer?
    @ObservationIgnored private var tries: [(engine: Engine, url: URL)] = []
    @ObservationIgnored private var tryIndex = 0
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var asked = Date()
    @ObservationIgnored private var lastTime = -1.0
    @ObservationIgnored private var lastMove = Date()
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var dead = Set<String>()
    @ObservationIgnored private var wantFloat = false
    @ObservationIgnored private var warmed: (id: String, item: AVPlayerItem)?

    override init() {
        super.init()
        av.allowsExternalPlayback = true
        av.usesExternalPlaybackWhileExternalScreenIsActive = true
        surface.playerLayer.player = av
        surface.makePiP()
        surface.pip?.delegate = self
        cast.changed = { [weak self] in self?.castChanged() }
    }

    // MARK: Small window outside the app

    /// Only Apple's player can leave the app, so a VLC stream moves to it first when it can.
    func float() {
        guard canFloat else { return }
        if engine == .apple, phase == .playing { surface.pip?.startPictureInPicture(); return }
        guard let i = tries.firstIndex(where: { $0.engine == .apple }) else { return }
        wantFloat = true
        tries.insert(tries.remove(at: i), at: 0)
        tryIndex = 0
        let id = run
        phase = .loading
        Task { await attempt(id) }
    }

    /// Back in the app: the picture returns to it.
    func cameBack() {
        if floating { surface.pip?.stopPictureInPicture() }
    }

    // MARK: TV

    func cast(to tv: Caster.TV) {
        wasCasting = false
        cast.connect(tv)
        wasCasting = true
        if let c = channel { start(c) }
    }
    @ObservationIgnored private var wasCasting = false

    private func castChanged() {
        guard casting else {
            guard wasCasting else { return }
            wasCasting = false
            guard let c = channel else { return }
            note = cast.problem
            // Carries on here, but never out loud from a locked phone.
            if UIApplication.shared.applicationState == .active { asked = Date(); start(c) } else { phase = .paused }
            return
        }
        guard channel != nil else { return }
        switch cast.media {
        case .idle: break
        case .loading: phase = .loading
        case .playing: phase = .playing
        case .paused: phase = .paused
        case .failed(let why): phase = .failed(why)
        }
    }

    // MARK: Start and stop

    func play(_ c: Channel, game: Game?, options: [Channel]) {
        dead = []
        self.game = game
        self.options = options.isEmpty ? [c] : options
        note = ""
        mini = false
        asked = Date()
        start(c)
    }

    private func start(_ c: Channel) {
        run += 1
        let id = run
        channel = c
        phase = .loading
        tries = attempts(c)
        tryIndex = 0
        wantFloat = false
        if casting {
            watch?.cancel(); watch = nil; warmed = nil
            av.pause(); av.replaceCurrentItem(with: nil)
            let old = dropVLC()
            UIApplication.shared.isIdleTimerDisabled = false
            guard let hls = tries.first(where: { $0.engine == .apple })?.url else {
                cast.halt()
                phase = .failed("This channel has no stream that a TV can play. Try another channel.")
                return
            }
            Task {
                await Self.end(old)
                guard run == id, casting else { return }
                cast.load(hls, title: game?.name ?? c.name, detail: game == nil ? "" : c.name)
            }
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        surface.allowPiP(app?.prefs.pip ?? true)
        watch?.cancel()
        watch = Task { [weak self] in
            await self?.attempt(id)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.run == id else { return }
                await self.tick(id)
            }
        }
    }

    func stop() {
        run += 1
        if casting { cast.halt() }
        if surface.pip?.isPictureInPictureActive == true { surface.pip?.stopPictureInPicture() }
        wantFloat = false
        watch?.cancel(); watch = nil
        av.pause(); av.replaceCurrentItem(with: nil)
        warmed = nil
        let old = dropVLC()
        Task { await Self.end(old) }
        channel = nil; game = nil; options = []; phase = .idle; note = ""
        mini = false
        UIApplication.shared.isIdleTimerDisabled = false
        Orientation.allow(.portrait)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func toggle() {
        switch phase {
        case .playing:
            if casting { cast.pause(); return }
            if engine == .apple { av.pause() } else { vlc?.pause() }
            phase = .paused
        case .paused:
            // Live video moves on, so start again at the live picture.
            if let c = channel { asked = Date(); start(c) }
        case .failed:
            if let c = channel { dead = []; asked = Date(); start(c) }
        default: break
        }
    }

    // MARK: Attempts

    private func attempts(_ c: Channel) -> [(engine: Engine, url: URL)] {
        var hls: URL?, raw: URL?
        if c.url.isEmpty {
            let x = app?.playlists.first { $0.id == c.playlist }?.login
            hls = x?.stream(c.streamID, .hls); raw = x?.stream(c.streamID, .ts)
        } else if let u = URL(string: c.url) ?? c.url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)) {
            raw = u
            let ext = u.pathExtension.lowercased()
            if ext == "m3u8" || ext == "mp4" { hls = u }
            else if u.pathComponents.count >= 4, Int(u.deletingPathExtension().lastPathComponent) != nil, ext == "ts" || ext.isEmpty {
                // The usual address of an Xtream server, which also offers HLS.
                hls = u.deletingPathExtension().appendingPathExtension("m3u8")
            }
        }
        var list: [(engine: Engine, url: URL)] = []
        if let hls { list.append((.apple, hls)) }
        if let raw { list.append((.vlc, raw)) }
        // Begin with what worked last time, for this channel or this playlist.
        let first = app?.starts[c.id]?.engine ?? app?.hosts[c.playlist]
        if let first, let i = list.firstIndex(where: { $0.engine == first }), i > 0 { list.swapAt(0, i) }
        return list
    }

    private func attempt(_ id: Int) async {
        guard run == id else { return }
        guard tryIndex < tries.count, let c = channel else { await nextChannel(id, "This channel did not start."); return }
        let t = tries[tryIndex]
        // Many accounts allow one connection, so the old one closes first.
        await Self.end(dropVLC())
        guard run == id else { return }
        began = Date(); lastTime = -1; lastMove = Date()
        engine = t.engine
        phase = .loading
        let hold = app?.prefs.buffer.seconds ?? 4
        if t.engine == .apple {
            let item: AVPlayerItem
            if let w = warmed, w.id == c.id, w.item.status != .failed, tryIndex == 0 { item = w.item } else { item = AVPlayerItem(url: t.url) }
            warmed = nil
            item.preferredForwardBufferDuration = hold
            let cap = (Path.shared.onCellular ? app?.prefs.cellQuality : app?.prefs.wifiQuality) ?? .best
            switch cap {
            case .best: item.preferredMaximumResolution = .zero
            case .fhd: item.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
            case .hd: item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
            }
            av.automaticallyWaitsToMinimizeStalling = hold > 2
            av.isMuted = false
            if av.currentItem !== item { av.replaceCurrentItem(with: item) }
            surface.show(.apple)
            av.play()
        } else {
            av.pause(); av.replaceCurrentItem(with: nil)
            let p = VLCMediaPlayer()
            let m = VLCMedia(url: t.url)
            m.addOption(":network-caching=\(Int(hold * 700))")
            m.addOption(":http-reconnect")
            p.media = m
            p.drawable = surface.freshVLCView()
            surface.show(.vlc)
            vlc = p
            p.play()
        }
    }

    private func dropVLC() -> VLCMediaPlayer? {
        let p = vlc
        vlc = nil
        return p
    }

    /// Stopping VLC can take a while when a server is slow, so it never happens on the main thread.
    private static func end(_ p: VLCMediaPlayer?) async {
        guard let p else { return }
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
            let once = Once { k.resume() }
            DispatchQueue.global(qos: .userInitiated).async { p.stop(); once.run() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { once.run() }
        }
    }

    // MARK: Watching over the stream

    private func tick(_ id: Int) async {
        switch phase {
        case .loading:
            var on = false, broken = false
            if engine == .apple {
                broken = av.currentItem?.status == .failed || av.currentItem?.error != nil
                on = av.timeControlStatus == .playing && av.currentTime().seconds > 0 && av.currentItem?.status == .readyToPlay
            } else if let v = vlc {
                broken = v.state == .error || (v.state == .ended || v.state == .stopped) && began.timeIntervalSinceNow < -2
                on = v.isPlaying && v.hasVideoOut && v.time.intValue > 0
            }
            if on {
                phase = .playing
                lastMove = Date(); lastTime = -1
                if wantFloat {
                    wantFloat = false
                    if engine == .apple { Task { try? await Task.sleep(for: .milliseconds(400)); surface.pip?.startPictureInPicture() } }
                    else { note = "This channel cannot leave the app, so it plays in the small window here."; mini = true }
                }
                if let c = channel { app?.started(c, ms: Int(-began.timeIntervalSinceNow * 1000), engine: engine) }
            } else if broken || began.timeIntervalSinceNow < (engine == .apple ? -7 : -11) {
                tryIndex += 1
                await attempt(id)
            }
        case .playing:
            if engine == .apple {
                // Paused from the lock screen or the small window.
                if av.timeControlStatus == .paused && av.currentItem?.status == .readyToPlay && av.currentItem?.error == nil { phase = .paused; return }
                // Sound without a picture: a video format only VLC reads.
                if let i = av.currentItem, i.presentationSize == .zero, !av.isExternalPlaybackActive, lastTime >= 0, began.timeIntervalSinceNow < -5,
                   i.tracks.contains(where: { $0.assetTrack?.mediaType == .audio }), let k = tries.firstIndex(where: { $0.engine == .vlc }), k > tryIndex {
                    tryIndex = k
                    await attempt(id)
                    return
                }
            }
            let t = engine == .apple ? av.currentTime().seconds : Double(vlc?.time.intValue ?? 0) / 1000
            if abs(t - lastTime) > 0.05 { lastTime = t; lastMove = Date() }
            else if lastMove.timeIntervalSinceNow < -8 {
                if app?.prefs.swap ?? true { await nextChannel(id, "The stream froze.") }
                else { tryIndex = 0; await attempt(id) }
            }
        default: break
        }
    }

    private func nextChannel(_ id: Int, _ why: String) async {
        guard run == id, let c = channel else { return }
        dead.insert(c.id)
        app?.failed(c)
        if let n = options.first(where: { !dead.contains($0.id) }), app?.prefs.swap ?? true {
            note = "\(why) Switched to \(n.name)."
            start(n)
            return
        }
        av.pause(); av.replaceCurrentItem(with: nil)
        await Self.end(dropVLC())
        guard run == id else { return }
        phase = .failed(options.count > 1 ? "None of the \(options.count) channels started. The provider may be down, or your account may already be in use on another device."
                                          : "This channel did not start. It may be offline, or your account may already be in use on another device.")
    }

    /// Connects ahead of time, so a tap starts at once. Only for accounts that allow several connections,
    /// because otherwise it could cut off a TV that uses the same account.
    func warm(_ c: Channel) {
        guard phase == .idle, !casting, warmed?.id != c.id, (app?.playlists.first { $0.id == c.playlist }?.maxConnections ?? 1) > 1,
              let t = attempts(c).first, t.engine == .apple else { return }
        let item = AVPlayerItem(url: t.url)
        item.preferredForwardBufferDuration = 1
        warmed = (c.id, item)
        av.replaceCurrentItem(with: item)
    }

    func updateGame(_ games: [Game]) {
        if let g = game, let n = games.first(where: { $0.id == g.id }), n != g { game = n }
    }
}

extension PlayerModel: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        floating = true
        // Started with the button, so the app is free to browse.
        if UIApplication.shared.applicationState == .active { mini = true }
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { floating = false }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        floating = false
        note = "The iPhone did not allow the small window."
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        floating = false
        mini = false
        done(true)
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var f: (() -> Void)?
    init(_ f: @escaping () -> Void) { self.f = f }
    func run() {
        lock.lock(); let g = f; f = nil; lock.unlock()
        g?()
    }
}

/// Holds the picture. One view for the life of the app, so turning the phone never restarts the video.
final class VideoSurface: UIView {
    private final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    private let apple = LayerView()
    private var vlcView = UIView()
    private(set) var pip: AVPictureInPictureController?
    var playerLayer: AVPlayerLayer { apple.layer as! AVPlayerLayer }

    init() {
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
        addSubview(apple)
        addSubview(vlcView)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        apple.frame = bounds
        vlcView.frame = bounds
    }

    func makePiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pip = AVPictureInPictureController(playerLayer: playerLayer)
    }
    func allowPiP(_ on: Bool) { pip?.canStartPictureInPictureAutomaticallyFromInline = on }

    func freshVLCView() -> UIView {
        vlcView.removeFromSuperview()
        vlcView = UIView(frame: bounds)
        vlcView.backgroundColor = .black
        addSubview(vlcView)
        return vlcView
    }

    func show(_ e: Engine) {
        apple.isHidden = e != .apple
        vlcView.isHidden = e != .vlc
    }
}

struct VideoView: UIViewRepresentable {
    let surface: VideoSurface
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {
        guard surface.superview !== v else { return }
        surface.frame = v.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(surface)
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Color.accent)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// The app stays upright, except while a video is open.
enum Orientation {
    static var mask = UIInterfaceOrientationMask.portrait
    @MainActor static func allow(_ m: UIInterfaceOrientationMask, turn: UIInterfaceOrientationMask? = nil) {
        mask = m
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
            s.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
            if let t = turn ?? (m == .portrait ? .portrait : nil) { s.requestGeometryUpdate(.iOS(interfaceOrientations: t)) { _ in } }
        }
    }
}
