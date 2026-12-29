import Foundation

public enum Quality: Int, Codable, Sendable, Comparable {
    case unknown = 0, sd, hd, fhd, uhd
    public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    public var label: String {
        switch self {
        case .unknown: return ""
        case .sd: return "SD"
        case .hd: return "720p"
        case .fhd: return "1080p"
        case .uhd: return "4K"
        }
    }
}

/// One live channel from a playlist.
public struct Channel: Identifiable, Hashable, Sendable {
    public var id: String
    public var playlist: String
    public var name: String
    public var group: String
    public var logo: String
    /// Id used by the TV guide.
    public var guideID: String
    /// Direct address, for M3U playlists. Empty for Xtream.
    public var url: String
    /// Stream number, for Xtream playlists.
    public var streamID: Int
    /// Empty when the name and group carry no label.
    public var language: String
    public var country: String
    public var quality: Quality

    public init(id: String, playlist: String, name: String, group: String, logo: String = "",
                guideID: String = "", url: String = "", streamID: Int = 0) {
        self.id = id; self.playlist = playlist; self.name = name; self.group = group
        self.logo = logo; self.guideID = guideID; self.url = url; self.streamID = streamID
        let label = ChannelLabel.detect(name: name, group: group)
        language = label.language; country = label.country
        quality = ChannelLabel.quality(name)
    }

    init(id: String, playlist: String, name: String, group: String, logo: String, guideID: String,
         url: String, streamID: Int, language: String, country: String, quality: Quality) {
        self.id = id; self.playlist = playlist; self.name = name; self.group = group
        self.logo = logo; self.guideID = guideID; self.url = url; self.streamID = streamID
        self.language = language; self.country = country; self.quality = quality
    }

    public var hasLabel: Bool { !language.isEmpty || !country.isEmpty }
}

/// Which channels the app may use.
public struct ChannelFilter: Codable, Equatable, Sendable {
    /// Empty means every language.
    public var languages: Set<String> = []
    /// Empty means every country.
    public var countries: Set<String> = []
    public var keepUnlabelled = true
    public var hideAdult = true
    public init() {}

    public func allows(_ c: Channel) -> Bool {
        if hideAdult && ChannelLabel.isAdult(c) { return false }
        if languages.isEmpty && countries.isEmpty { return true }
        if !c.hasLabel { return keepUnlabelled }
        // A channel can name only one of the two. The missing one never rules it out.
        if !languages.isEmpty && !c.language.isEmpty && !languages.contains(c.language) { return false }
        if !countries.isEmpty && !c.country.isEmpty && !countries.contains(c.country) { return false }
        return true
    }
}
