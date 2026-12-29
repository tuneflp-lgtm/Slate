import SwiftUI
import SlateCore

struct TablesView: View {
    @Environment(AppModel.self) private var app
    @State private var pick = ""
    @State private var showForm = false

    private var leagues: [TableLeague] {
        let l = TableLeague.all.filter { app.prefs.sports.contains($0.sport) }
        return l.isEmpty ? TableLeague.all : l
    }

    var body: some View {
        let league = leagues.first { $0.path == pick } ?? leagues[0]
        let groups = app.tables[league.path] ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Header(title: "Tables").padding(.top, 8)
                Chips(items: leagues.map(\.path), label: { p in leagues.first { $0.path == p }?.name ?? "" },
                      pick: Binding(get: { league.path }, set: { pick = $0 })).padding(.vertical, 14)
                Group {
                    Pills(items: ["Table", "Form"], pick: Binding(get: { showForm ? "Form" : "Table" }, set: { showForm = $0 == "Form" })).padding(.bottom, 14)
                    if groups.isEmpty { Note("Loading the table.") }
                    ForEach(groups) { g in
                        if groups.count > 1 { Text(g.name).font(.head(24)).foregroundStyle(Color.ink).padding(.top, 10).padding(.bottom, 6) }
                        TableHead(league: league, form: showForm)
                        ForEach(g.rows) { TableRow(row: $0, league: league, form: showForm) }
                        Zones(rows: g.rows).padding(.vertical, 12)
                    }
                    if showForm { Text("Last five results, newest on the right.").font(.body(14)).foregroundStyle(Color.soft) }
                    else { Text("Yellow scores are games on now. Tap one to watch.").font(.body(14)).foregroundStyle(Color.soft) }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .task(id: league.path) { await app.loadTable(league) }
        .task(id: league.path + "\(showForm)") { if showForm { await app.loadForm(league) } }
    }
}

struct TableHead: View {
    let league: TableLeague
    let form: Bool
    var body: some View {
        HStack(spacing: 6) {
            Text("Team").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 70)
            if !form { ForEach(league.columns, id: \.self) { Text($0).frame(width: 42) } }
        }
        .font(.body(13)).foregroundStyle(Color.soft).padding(.bottom, 8)
    }
}

struct TableRow: View {
    @Environment(AppModel.self) private var app
    let row: TableGroup.Row
    let league: TableLeague
    var form = false

    var body: some View {
        let g = app.games.first { $0.state == .live && ($0.a?.id == row.team.id || $0.b?.id == row.team.id) }
        Button { if let g { watch(g, app) } } label: {
            HStack(spacing: 6) {
                Capsule().fill(row.note.isEmpty ? Color.clear : Zones.color(row)).frame(width: 4, height: 24)
                Text("\(row.rank)").font(.body(15)).foregroundStyle(Color.soft).frame(width: 26)
                TeamLogo(team: row.team, size: 26)
                Text(row.team.short).font(.body(15, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
                if let g {
                    Text(app.prefs.hideScores ? "Live" : g.a?.id == row.team.id ? "\(g.scoreA)–\(g.scoreB)" : "\(g.scoreB)–\(g.scoreA)")
                        .font(.head(17)).foregroundStyle(Color.accent)
                }
                Spacer(minLength: 0)
                if form {
                    let f = app.form[league.path]?[row.team.id] ?? []
                    ForEach(Array(f.enumerated()), id: \.offset) { _, r in
                        Text(String(r)).font(.body(15, .semibold)).foregroundStyle(r == "W" ? Color(hex: 0x6FB1FF) : r == "L" ? Color(hex: 0xFF9A5C) : Color(hex: 0xC6CDD1)).frame(width: 22)
                    }
                } else {
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { i, c in
                        Text(c).font(.body(15, i == row.cells.count - 1 ? .semibold : .regular)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8).frame(width: 42)
                    }
                }
            }
            .frame(height: 50)
            .background(app.follows(row.team) ? Color(hex: 0x1D242A) : .clear)
            .overlay(alignment: .bottom) { Color.rule.frame(height: 1) }
        }
        .buttonStyle(.press)
        .contextMenu { Button { app.toggle(row.team) } label: { Label(app.follows(row.team) ? "Stop following" : "Follow", systemImage: "star") } }
    }
}

struct Zones: View {
    let rows: [TableGroup.Row]
    static func color(_ r: TableGroup.Row) -> Color { CardColor.rgb(r.noteColor).map { Color(rgb: $0) } ?? .zone }
    var body: some View {
        let unique = rows.reduce(into: [TableGroup.Row]()) { l, r in if !r.note.isEmpty && !l.contains(where: { $0.note == r.note }) { l.append(r) } }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(unique) { r in
                HStack(spacing: 8) {
                    Capsule().fill(Self.color(r)).frame(width: 4, height: 18)
                    Text(r.note).font(.body(14)).foregroundStyle(Color.soft)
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
            Header(title: "Channels").padding(.top, 8)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.soft)
                TextField("", text: $query, prompt: Text("Search \(app.allowed.count.formatted()) channels").foregroundStyle(Color.soft))
                    .font(.body(16, .medium)).foregroundStyle(Color.ink).autocorrectionDisabled().textInputAutocapitalization(.never).focused($typing).submitLabel(.search)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.soft) }.accessibilityLabel("Clear search") }
            }
            .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16)
            if searched.isEmpty { Chips(items: ["Sports", "On a game now", "All"], label: { $0 }, pick: $kind) }
            if l.isEmpty {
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
                let w = Text2.words(q)
                return Array(all.lazy.filter { c in
                    let n = Text2.fold(c.name)
                    return w.allSatisfy { n.contains($0) }
                }.prefix(500))
            }.value
            if !Task.isCancelled { found = r; searched = q }
        }
    }
}

/// The core's text helpers. SwiftUI also has a type called Text.
enum Text2 {
    static func words(_ s: String) -> [String] { SlateCore.Text.words(s) }
    static func fold(_ s: String) -> String { SlateCore.Text.fold(s) }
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

struct TeamsView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        let q = Text2.fold(query)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Header(title: "My teams").padding(.top, 8)
                Group {
                    Text("Games with teams you follow go to the top of the list.").font(.body(15)).foregroundStyle(Color.soft).padding(.vertical, 12)
                    TextField("", text: $query, prompt: Text("Find a team").foregroundStyle(Color.soft))
                        .font(.body(16, .medium)).foregroundStyle(Color.ink).autocorrectionDisabled()
                        .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 12)).padding(.bottom, 8)
                    if q.isEmpty { ForEach(app.prefs.follows) { FollowRow(team: $0) } }
                    ForEach(TableLeague.all.filter { app.tables[$0.path] != nil && app.prefs.sports.contains($0.sport) }) { l in
                        let t = teams(l, q)
                        if !t.isEmpty {
                            Text(l.name).font(.head(24)).foregroundStyle(Color.ink).padding(.top, 18).padding(.bottom, 4)
                            ForEach(t) { FollowRow(team: $0) }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task { await app.loadAllTables() }
    }

    private func teams(_ l: TableLeague, _ q: String) -> [Team] {
        (app.tables[l.path] ?? []).flatMap(\.rows).map(\.team)
            .filter { q.isEmpty ? !app.follows($0) : Text2.fold($0.name).contains(q) }
            .sorted { $0.name < $1.name }
    }
}
