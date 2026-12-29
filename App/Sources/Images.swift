import SwiftUI
import ImageIO
import CryptoKit
import SlateCore

/// Small pictures, kept in memory and on the phone, so a logo is only downloaded once.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()
    let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("logos")
    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    private var running: [String: Task<UIImage?, Never>] = [:]
    private var failed: [String: Date] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12
        c.urlCache = nil
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    init() {
        memory.countLimit = 600
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func ready(_ url: String) -> UIImage? { memory.object(forKey: url as NSString) }

    func load(_ url: String) async -> UIImage? {
        if let i = ready(url) { return i }
        return await task(url).value
    }

    private func task(_ url: String) -> Task<UIImage?, Never> {
        lock.lock(); defer { lock.unlock() }
        if let t = running[url] { return t }
        if let f = failed[url], f.timeIntervalSinceNow > -300 { return Task { nil } }
        let t = Task.detached(priority: .utility) { [self] in
            let image = await fetch(url)
            finish(url, image)
            return image
        }
        running[url] = t
        return t
    }

    private func finish(_ url: String, _ image: UIImage?) {
        lock.lock(); defer { lock.unlock() }
        running[url] = nil
        if let image { memory.setObject(image, forKey: url as NSString) } else { failed[url] = Date() }
    }

    private func fetch(_ url: String) async -> UIImage? {
        let name = SHA256.hash(data: Data(url.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        if let d = try? Data(contentsOf: file) { return UIImage(data: d, scale: 3)?.preparingForDisplay() }
        guard let u = URL(string: url), u.scheme?.hasPrefix("http") == true, let (data, r) = try? await session.data(from: u),
              (r as? HTTPURLResponse)?.statusCode ?? 200 < 400,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                      kCGImageSourceCreateThumbnailWithTransform: true,
                                                                      kCGImageSourceThumbnailMaxPixelSize: 168] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: small, scale: 3, orientation: .up)
        try? image.pngData()?.write(to: file)
        return image.preparingForDisplay() ?? image
    }

    func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        lock.lock(); failed = [:]; lock.unlock()
    }
}

struct Picture<Empty: View>: View {
    let url: String
    let size: CGFloat
    @ViewBuilder let empty: () -> Empty
    @State private var image: UIImage?
    @State private var shown = ""

    var body: some View {
        ZStack {
            if let i = (shown == url ? image : nil) ?? ImageStore.shared.ready(url) {
                Image(uiImage: i).resizable().scaledToFit()
            } else {
                empty()
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            guard !url.isEmpty else { return }
            let i = await ImageStore.shared.load(url)
            if !Task.isCancelled { image = i; shown = url }
        }
        .accessibilityHidden(true)
    }
}

/// A team's badge on a light disc, so dark badges stay visible.
struct TeamLogo: View {
    let team: Team
    let size: CGFloat
    var body: some View {
        Circle().fill(Color(hex: 0xEDEFF2)).frame(width: size, height: size)
            .overlay {
                Picture(url: team.logo.isEmpty ? team.logoDark : team.logo, size: size * 0.74) {
                    Text((team.abbr.isEmpty ? team.short : team.abbr).prefix(3).uppercased()).font(.head(size * 0.34)).foregroundStyle(Color.onAccent).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
    }
}

struct LeagueLogo: View {
    let league: League
    let size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22).fill(Color(hex: 0x303235)).frame(width: size, height: size)
            .overlay { Picture(url: league.logo, size: size * 0.78) { Text(league.kind.emoji).font(.system(size: size * 0.5)) } }
    }
}
