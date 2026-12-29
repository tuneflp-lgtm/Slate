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

    /// Where this channel's programmes are kept. Without a guide id, its name is used.
    public var guideKey: String {
        guideID.isEmpty ? "name:" + Matcher.core(Words.words(name)) + ":" + country : Words.fold(guideID)
    }
}

/// Which channels the app may use. A channel has to pass every filter that is set.
public struct ChannelFilter: Codable, Equatable, Sendable {
    /// Empty means every language.
    public var languages: Set<String> = []
    /// Empty means every country.
    public var countries: Set<String> = []
    /// Groups of a playlist that the user switched off.
    public var hiddenGroups: Set<String> = []
    public var hideAdult = true
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        languages = try c.decodeIfPresent(Set<String>.self, forKey: .languages) ?? []
        countries = try c.decodeIfPresent(Set<String>.self, forKey: .countries) ?? []
        hiddenGroups = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenGroups) ?? []
        hideAdult = try c.decodeIfPresent(Bool.self, forKey: .hideAdult) ?? true
    }

    /// Why a channel is left out.
    public enum Reason: String, Sendable, CaseIterable {
        case unsure = "No language or country in the name"
        case language = "Other language"
        case country = "Other country"
        case group = "Group switched off"
        case adult = "Adult"
    }

    /// Nil when the channel may be used. Without a label a channel stays out,
    /// unless its name is on the list of (English) channels known to show sport.
    public func hides(_ c: Channel) -> Reason? {
        if hideAdult && ChannelLabel.isAdult(c) { return .adult }
        if hiddenGroups.contains(c.group) { return .group }
        if !c.language.isEmpty && !languages.isEmpty && !languages.contains(c.language) { return .language }
        if !c.country.isEmpty && !countries.isEmpty && !countries.contains(c.country) { return .country }
        let noLanguage = !languages.isEmpty && c.language.isEmpty, noCountry = !countries.isEmpty && c.country.isEmpty
        guard noLanguage || noCountry else { return nil }
        guard SportNetwork.knows(c) else { return .unsure }
        return noLanguage && !languages.contains("English") ? .language : nil
    }

    public func allows(_ c: Channel) -> Bool { hides(c) == nil }
}
