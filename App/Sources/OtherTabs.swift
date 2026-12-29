import SwiftUI
import SlateCore

struct TablesView: View {
    @Environment(AppModel.self) private var app
    @State private var side = TableSide.all
    @State private var grouping = TableGrouping.conference

    private var leagues: [TableLeague] {
        var l = app.prefs.leagues.compactMap(TableLeague.of)
        for x in TableLeague.all where app.prefs.sports.contains(x.sport) && !l.contains(x) { l.append(x) }
        if let p = (TableLeague.all + TableLeague.more).first(where: { $0.path == app.tablePick }), !l.contains(p) { l.insert(p, at: 0) }
        return l.isEmpty ? TableLeague.all : l
    }

    var body: some View {
        let league = leagues.first { $0.path == app.tablePick } ?? leagues[0]
        let by = league.groupings.contains(grouping) ? grouping : .conference
        let whole = ESPN.group(app.tables[league.path] ?? [], by: by, league: league)
        let half = side == .home || side == .away
        let groups = half ? ESPN.side(whole, home: side == .home, league: league, season: app.seasons[league.path] ?? []) ?? [] : whole
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Header(title: "Tables").padding(.top, 8)
                Chips(items: leagues.map(\.path), label: { p in leagues.first { $0.path == p }?.name ?? "" },
                      pick: Binding(get: { league.path }, set: { app.tablePick = $0 })).padding(.vertical, 14)
                VStack(spacing: 10) {
                    Pills(items: TableSide.allCases.map(\.rawValue), pick: Binding(get: { side.rawValue }, set: { side = TableSide(rawValue: $0) ?? .all }))
                    if !league.groupings.isEmpty {
                        Pills(items: league.groupings.map(\.rawValue), pick: Binding(get: { by.rawValue }, set: { grouping = TableGrouping(rawValue: $0) ?? .conference }))
                    }
                }.padding(.horizontal, 16).padding(.bottom, 14)
                if side == .form && !groups.isEmpty && app.form[league.path] == nil { Note("Loading the last games.").padding(.horizontal, 16).padding(.bottom, 12) }
                if groups.isEmpty {
                    Note(half && !whole.isEmpty && (!league.isSoccer || app.seasonLoaded(league)) ? "The scores feed has no home and away numbers for this league." : "Loading the table.").padding(.horizontal, 16)
                }
                ForEach(groups) { g in
                    TableCard(group: g, league: league, side: side, titled: groups.count > 1).padding(.horizontal, 10).padding(.bottom, 14)
                }
                Text(side == .form ? (league.isSoccer ? "Last five league games, newest on the right, and the next opponent." : "Last five games, newest on the right, then the record of the last ten and the streak.") : "Yellow scores are games on now. Tap one to watch.")
                    .font(.body(14)).foregroundStyle(Color.soft).padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .task(id: league.path) { await app.loadTable(league) }
        .task(id: league.path + side.rawValue) {
            if side == .all { return }
            if league.isSoccer { await app.loadSeason(league) } else if side == .form { await app.loadForm(league) }
        }
        #if targetEnvironment(simulator)
        .onAppear { if Demo.wants("Tables form") { side = .form } }
        #endif
    }
}

/// One table on a card, with what the colors mean below it.
struct TableCard: View {
    let group: TableGroup
    let league: TableLeague
    var side = TableSide.all
    var titled = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if titled { Text(group.name).font(.head(18)).foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4) }
            TableHead(league: league, side: side)
            ForEach(group.rows) { TableRow(row: $0, league: league, side: side) }
            if side == .all { Zones(rows: group.rows, dots: !league.isSoccer).padding(12) } else { Color.clear.frame(height: 8) }
        }
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct TableHead: View {
    let league: TableLeague
    var side = TableSide.all
    var body: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: 34)
            Text("Team").frame(maxWidth: .infinity, alignment: .leading)
            if side == .form { Text(league.isSoccer ? "Form" : "Last 5").frame(width: 128) }
            ForEach(league.columns(side), id: \.key) { c in Text(c.title == "GOALS" ? "GF-GA" : c.title).frame(width: c.width) }
            if side == .form && league.isSoccer { Text("Next").frame(width: 44) }
        }
        .font(.body(12)).foregroundStyle(Color.soft).lineLimit(1).padding(.trailing, 8).frame(height: 36)
    }
}

struct TableRow: View {
    @Environment(AppModel.self) private var app
    let row: TableGroup.Row
    let league: TableLeague
    var side = TableSide.all

    var body: some View {
        let g = app.games.first { $0.state == .live && ($0.a?.id == row.team.id || $0.b?.id == row.team.id) }
        Button { if let g { watch(g, app) } } label: {
            HStack(spacing: 0) {
                place
                TeamLogo(team: row.team, size: 24).padding(.trailing, 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.team.short).font(.body(14, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.75)
                    if let g {
                        Text(app.prefs.hideScores ? "Live" : g.a?.id == row.team.id ? "\(g.scoreA)–\(g.scoreB)" : "\(g.scoreB)–\(g.scoreA)")
                            .font(.body(12, .semibold)).foregroundStyle(Color.accent)
                    }
                }
                Spacer(minLength: 4)
                if side == .form { form }
                ForEach(league.columns(side), id: \.key) { c in
                    Text(row[c.key]).font(.body(13, c.strong ? .semibold : .regular)).monospacedDigit().foregroundStyle(c.strong ? Color.ink : Color(hex: 0xC6CDD1))
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: c.width)
                }
                if side == .form && league.isSoccer {
                    Group { if let t = app.upNext[league.path]?[row.team.id] { TeamLogo(team: t, size: 24).accessibilityLabel("Next: \(t.name)") } else { Text("–").foregroundStyle(Color.soft) } }.frame(width: 44)
                }
            }
            .padding(.trailing, 8)
            .frame(height: 46)
            .background(app.follows(row.team) ? Color.white.opacity(0.07) : .clear)
        }
        .buttonStyle(.press)
        .contextMenu { Button { app.toggle(row.team) } label: { Label(app.follows(row.team) ? "Stop following" : "Follow", systemImage: "star") } }
    }

    /// FotMob marks a place with a bar at the edge, Sofascore with a colored disc.
    @ViewBuilder private var place: some View {
        let zone = side == .all && !row.note.isEmpty
        if league.isSoccer {
            Text("\(row.rank)").font(.body(13)).monospacedDigit().foregroundStyle(Color(hex: 0xC6CDD1)).frame(width: 34)
                .overlay(alignment: .leading) { if zone { Zones.color(row).frame(width: 3, height: 32) } }
        } else {
            Text("\(row.rank)").font(.body(12, .semibold)).monospacedDigit().foregroundStyle(zone ? Color.black : Color(hex: 0xC6CDD1))
                .frame(width: 22, height: 22).background(zone ? Zones.color(row) : .clear, in: Circle()).frame(width: 34)
        }
    }

    private var form: some View {
        HStack(spacing: 3) {
            ForEach(Array((app.form[league.path]?[row.team.id] ?? []).enumerated()), id: \.offset) { _, r in
                Text(String(r)).font(.body(12, .semibold)).foregroundStyle(.white).frame(width: 22, height: 22)
                    .background(r == "W" ? Color(hex: 0x1E8E5A) : r == "L" ? Color(hex: 0xC93B45) : Color(hex: 0x6B747A), in: RoundedRectangle(cornerRadius: 6))
            }
        }.frame(width: 128, alignment: .trailing)
    }
}

struct Zones: View {
    let rows: [TableGroup.Row]
    var dots = false
    static func color(_ r: TableGroup.Row) -> Color { CardColor.rgb(r.noteColor).map { Color(rgb: $0) } ?? .zone }
    var body: some View {
        let unique = rows.reduce(into: [TableGroup.Row]()) { l, r in if !r.note.isEmpty && !l.contains(where: { $0.note == r.note }) { l.append(r) } }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(unique) { r in
                HStack(spacing: 8) {
                    Capsule().fill(Self.color(r)).frame(width: dots ? 10 : 3, height: dots ? 10 : 16)
                    Text(r.note).font(.body(13)).foregroundStyle(Color.soft)
                }
            }
        }
    }
}

struct Pills: View {
    let items: [String]
    @Binding var pick: String
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { i in
                Button { withAnimation(.easeOut(duration: 0.15)) { pick = i } } label: {
                    Text(i).font(.body(15, .semibold)).foregroundStyle(i == pick ? Color.ink : Color(hex: 0xC6CDD1)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(i == pick ? Color(hex: 0x39434A) : .clear, in: RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.press).accessibilityAddTraits(i == pick ? .isSelected : [])
            }
        }
        .padding(4).background(Color.chip, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ChannelsView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var kind = "Sports"
    @State private var found: [Channel] = []
    @State private var searched = ""
    @FocusState private var typing: Bool

    private var list: [Channel] {
        if !searched.isEmpty { return found }
        switch kind {
        case "On a game now":
            var seen = Set<String>()
            return app.games.filter { $0.state == .live }.flatMap { app.streams($0) }.filter { seen.insert($0.id).inserted }
        case "All": return app.allowed
        default: return app.sports
        }
    }

    var body: some View {
        let l = list
        VStack(spacing: 14) {
            Header(title: "Live TV").padding(.top, 8)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.soft)
                TextField("", text: $query, prompt: Text("Search \(app.allowed.count.formatted()) channels").foregroundStyle(Color.soft))
                    .font(.body(16, .medium)).foregroundStyle(Color.ink).autocorrectionDisabled().textInputAutocapitalization(.never).focused($typing).submitLabel(.search)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.soft) }.accessibilityLabel("Clear search") }
            }
            .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16)
            Pills(items: ["Channels", "Guide"], pick: Binding(get: { app.showGuide ? "Guide" : "Channels" }, set: { app.showGuide = $0 == "Guide" })).padding(.horizontal, 16)
            if searched.isEmpty { Chips(items: ["Sports", "On a game now", "All"], label: { $0 }, pick: $kind) }
            if app.showGuide && !l.isEmpty {
                GuideGrid(channels: l, list: searched.isEmpty ? kind : searched)
            } else if l.isEmpty {
                Note(app.syncing ? "\(app.syncStep)." : !searched.isEmpty ? "No channel matches “\(searched)”." : "No channels here. Check your filters in Settings.").padding(.horizontal, 16)
                Spacer()
            } else {
                List(l) { c in
                    ChannelRow(channel: c).listRowBackground(Color.ground).listRowSeparatorTint(Color.rule).listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                .listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately).environment(\.defaultMinListRowHeight, 60)
            }
        }
        .task(id: query) {
            let q = query
            if q.trimmingCharacters(in: .whitespaces).isEmpty { searched = ""; found = []; return }
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
            let all = app.allowed
            let r = await Task.detached(priority: .userInitiated) { () -> [Channel] in
                let w = Words.words(q)
                return Array(all.lazy.filter { c in
                    let n = Words.fold(c.name)
                    return w.allSatisfy { n.contains($0) }
                }.prefix(500))
            }.value
            if !Task.isCancelled { found = r; searched = q }
        }
    }
}

struct ChannelRow: View {
    @Environment(AppModel.self) private var app
    let channel: Channel
    var body: some View {
        Button { app.player.play(channel, game: nil, options: [channel]) } label: {
            HStack(spacing: 12) {
                Picture(url: channel.logo, size: 38) {
                    RoundedRectangle(cornerRadius: 8).fill(Color.chip).overlay(Image(systemName: "tv").font(.system(size: 15)).foregroundStyle(Color.soft))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    Text(app.now(channel)).font(.body(14)).foregroundStyle(Color.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(channel.quality.label).font(.body(13)).foregroundStyle(Color.soft)
            }
            .frame(minHeight: 60)
        }.buttonStyle(.press)
    }
}

