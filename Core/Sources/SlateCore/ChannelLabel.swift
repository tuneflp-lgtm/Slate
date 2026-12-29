import Foundation

/// Reads language, country and quality from names such as "UK| SKY SPORTS FHD" or groups such as "USA SPORTS".
public enum ChannelLabel {
    struct Place { let country: String; let language: String }

    static let codes: [String: Place] = {
        var d: [String: Place] = [:]
        func add(_ keys: String, _ country: String, _ language: String) {
            for k in keys.split(separator: " ") { d[String(k)] = Place(country: country, language: language) }
        }
        add("uk gb gbr england britain english:uk", "UK", "English")
        add("us usa america american", "USA", "English")
        add("ca can canada canadian", "Canada", "English")
        add("au aus australia", "Australia", "English")
        add("nz", "New Zealand", "English")
        add("ie irl ireland", "Ireland", "English")
        add("za sa:za southafrica", "South Africa", "English")
        add("es esp spain espana", "Spain", "Spanish")
        add("mx mex mexico", "Mexico", "Spanish")
        add("ar:arg arg argentina", "Argentina", "Spanish")
        add("colombia", "Colombia", "Spanish")
        add("chile", "Chile", "Spanish")
        add("peru", "Peru", "Spanish")
        add("fr fra france", "France", "French")
        add("be bel belgium", "Belgium", "French")
        add("sn senegal", "Senegal", "French")
        add("de ger deu germany deutschland", "Germany", "German")
        add("at aut austria", "Austria", "German")
        add("ch sui switzerland", "Switzerland", "German")
        add("it ita italy italia", "Italy", "Italian")
        add("pt por portugal", "Portugal", "Portuguese")
        add("br bra brazil brasil", "Brazil", "Portuguese")
        add("nl ned netherlands holland", "Netherlands", "Dutch")
        add("tr tur turkey turkiye", "Turkey", "Turkish")
        add("pl pol poland polska", "Poland", "Polish")
        add("ro rou romania", "Romania", "Romanian")
        add("gr gre greece", "Greece", "Greek")
        add("al alb albania", "Albania", "Albanian")
        add("se swe sweden", "Sweden", "Swedish")
        add("no nor norway", "Norway", "Norwegian")
        add("dk den denmark", "Denmark", "Danish")
        add("fi fin finland", "Finland", "Finnish")
        add("ru rus russia", "Russia", "Russian")
        add("ua ukr ukraine", "Ukraine", "Ukrainian")
        add("in ind india", "India", "Hindi")
        add("pk pak pakistan", "Pakistan", "Urdu")
        add("qa qatar", "Qatar", "Arabic")
        add("ksa saudi", "Saudi Arabia", "Arabic")
        add("uae", "UAE", "Arabic")
        add("eg egy egypt", "Egypt", "Arabic")
        add("ma mar morocco maroc", "Morocco", "Arabic")
        add("dz algeria", "Algeria", "Arabic")
        add("tn tunisia", "Tunisia", "Arabic")
        add("ar ara arab arabic", "", "Arabic")
        add("en eng english", "", "English")
        add("lat latino latin latam spanish", "", "Spanish")
        add("french", "", "French")
        add("german", "", "German")
        add("italian", "", "Italian")
        add("portuguese", "", "Portuguese")
        return d
    }()

    /// Two letter words that are also ordinary words: only trusted right before a separator.
    static let weak: Set<String> = ["in", "no", "it", "at", "be", "de", "es", "al", "us", "se", "fi", "ma", "ch", "ar",
                                    "in", "lat", "can", "den", "fin", "mar", "por", "sn", "tn", "ca", "la", "en", "pt", "ro", "br"]

    public static func detect(name: String, group: String) -> (language: String, country: String) {
        var found = leading(name)
        if found == nil { found = leading(group) }
        if found == nil { found = anywhere(group) }
        // "CA| FR: RDS" and "CA FRENCH" are French channels from Canada.
        if let f = found, f.country == "Canada" {
            let words = Set(Words.words(name + " " + group))
            if words.contains("fr") || words.contains("french") || words.contains("rds") || words.contains("tva") {
                return ("French", "Canada")
            }
        }
        if let f = found, f.country == "USA" {
            let words = Set(Words.words(name + " " + group))
            if !words.isDisjoint(with: ["deportes", "latino", "latin", "spanish", "espanol", "universo", "telemundo", "unimas", "tudn", "univision"]) {
                return ("Spanish", "USA")
            }
        }
        return (found?.language ?? "", found?.country ?? "")
    }

    /// "UK| ", "US: ", "[DE] ", "|FR| ", "(ES) ", "NL - ".
    static func leading(_ s: String) -> Place? {
        var word = ""
        var opened = false
        for u in s.unicodeScalars.prefix(24) {
            if Words.isLetter(u) { word.unicodeScalars.append(u); continue }
            if word.isEmpty {
                if u == "[" || u == "(" || u == "|" { opened = true }
                continue
            }
            let key = Words.fold(word)
            guard let place = codes[key] else { return nil }
            if u == " " {
                // Needs a separator next, or a word that can only be a place.
                let rest = s.unicodeScalars.drop { !Words.isLetter($0) }.dropFirst(word.unicodeScalars.count)
                let next = rest.first { $0 != " " }
                if let next, "|:-]).•★".unicodeScalars.contains(next) { return place }
                return !weak.contains(key) && (opened || key.count > 1) ? place : nil
            }
            if "|:-])/•★._".unicodeScalars.contains(u) { return place }
            return nil
        }
        if !word.isEmpty, word.unicodeScalars.count == s.unicodeScalars.filter(Words.isLetter).count {
            return codes[Words.fold(word)]
        }
        return nil
    }

    static func anywhere(_ s: String) -> Place? {
        for w in Words.words(s) where !weak.contains(w) {
            if let p = codes[w] { return p }
        }
        return nil
    }

    public static func quality(_ name: String) -> Quality {
        let w = Words.words(name)
        var best = Quality.unknown
        for t in w {
            let q: Quality
            switch t {
            case "4k", "uhd", "8k", "2160p", "3840p": q = .uhd
            case "fhd", "1080p", "1080", "1080i": q = .fhd
            case "hd", "720p", "720": q = .hd
            case "sd", "480p", "576p": q = .sd
            default: continue
            }
            if q > best { best = q }
        }
        return best
    }

    static func isAdult(_ c: Channel) -> Bool {
        let words = Words.words(c.group)
        return words.contains { ["xxx", "adult", "adults", "18", "porn", "erotic"].contains($0) } || Words.words(c.name).contains("xxx")
    }
}
