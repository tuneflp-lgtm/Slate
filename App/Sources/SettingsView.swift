import SwiftUI
import UniformTypeIdentifiers
import SlateCore

enum Folder: String, CaseIterable, Identifiable {
    case playlists = "Playlists", filters = "Channel filters", storage = "Sync and storage", playback = "Playback", linking = "Game linking",
         scores = "Scores and spoilers", remind = "Reminders", look = "Look", transfer = "Export and import", privacy = "Privacy"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .playlists: return "list.bullet.rectangle"
        case .filters: return "line.3.horizontal.decrease.circle"
        case .storage: return "externaldrive"
        case .playback: return "play.rectangle"
        case .linking: return "link"
        case .scores: return "eye.slash"
        case .remind: return "bell"
        case .look: return "circle.lefthalf.filled"
        case .transfer: return "square.and.arrow.up"
        case .privacy: return "lock"
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private func detail(_ f: Folder) -> String {
        switch f {
        case .playlists: return "\(app.playlists.count) playlist\(app.playlists.count == 1 ? "" : "s"), \(app.playlists.filter(\.on).count) on"
        case .filters: return "\(app.allowed.count.formatted()) channels used"
        case .storage: return app.lastSync.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Not synced yet"
        case .playback: return "Quality, buffer, commentary language"
        case .linking: return "How channels are matched to games"
        case .scores: return "Hide or delay scores"
        case .remind: return "Alerts before the start"
        case .look: return "Start screen, sports and card style"
        case .transfer: return "Playlists, logins and settings in one file"
        case .privacy: return "Face ID, adult channels"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Folder.allCases) { f in
                        NavigationLink(value: f) {
                            HStack(spacing: 14) {
                                Image(systemName: f.icon).font(.system(size: 20)).foregroundStyle(Color.accent).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.rawValue).font(.body(16, .semibold)).foregroundStyle(Color.ink)
                                    Text(detail(f)).font(.body(14)).foregroundStyle(Color.soft)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.soft)
                            }
                            .frame(minHeight: 66).contentShape(Rectangle())
                            .overlay(alignment: .top) { if f != .playlists { Color(hex: 0x262E34).frame(height: 1) } }
                        }.buttonStyle(.press)
                    }
                }
                .padding(.horizontal, 14).background(Color.card, in: RoundedRectangle(cornerRadius: 18)).padding(16)
            }
            .page("Settings")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.font(.body(17, .semibold)) } }
            .navigationDestination(for: Folder.self) { FolderView(folder: $0) }
            .navigationDestination(for: HiddenPage.Pick.self) { HiddenPage(pick: $0) }
            #if targetEnvironment(simulator)
            .navigationDestination(isPresented: .constant(Demo.wants("Filters"))) { FolderView(folder: .filters) }
            .navigationDestination(isPresented: .constant(Demo.wants("Export"))) { FolderView(folder: .transfer) }
            #endif
        }
        .preferredColorScheme(.dark).tint(.accent)
        .sheet(isPresented: Binding(get: { app.showNetworks }, set: { app.showNetworks = $0 })) { NetworkPicker() }
    }
}

extension View {
    func page(_ title: String) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ground.ignoresSafeArea()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

/// A group of rows with a title above and a note below.
struct Block<Content: View>: View {
    var title = ""
    var note = ""
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.body(15, .semibold)).foregroundStyle(Color.soft) }
            VStack(spacing: 0) { content() }.padding(.horizontal, 14).background(Color.card, in: RoundedRectangle(cornerRadius: 18))
            if !note.isEmpty { Text(note).font(.body(14)).foregroundStyle(Color.soft) }
        }
    }
}

struct RowText: View {
    let title: String
    var detail = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body(16, .semibold)).foregroundStyle(Color.ink)
            if !detail.isEmpty { Text(detail).font(.body(14)).foregroundStyle(Color.soft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Switch: View {
    let title: String
    var detail = ""
    @Binding var on: Bool
    init(_ title: String, _ detail: String = "", _ on: Binding<Bool>) { self.title = title; self.detail = detail; _on = on }
    var body: some View {
        Toggle(isOn: $on) { RowText(title: title, detail: detail) }.tint(.switchOn).padding(.vertical, 11).frame(minHeight: 56)
    }
}

struct Pick<T: Hashable>: View {
    let title: String
    let detail: String
    let items: [(String, T)]
    @Binding var value: T
    init(_ title: String, _ detail: String = "", _ items: [(String, T)], _ value: Binding<T>) { self.title = title; self.detail = detail; self.items = items; _value = value }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowText(title: title, detail: detail)
            Pills(items: items.map(\.0), pick: Binding(get: { items.first { $0.1 == value }?.0 ?? "" }, set: { s in if let i = items.first(where: { $0.0 == s }) { value = i.1 } }))
        }
        .padding(.vertical, 12)
    }
}

struct Act: View {
    let title: String
    let detail: String
    let button: String
    let go: () -> Void
    init(_ title: String, _ detail: String, _ button: String, _ go: @escaping () -> Void) { self.title = title; self.detail = detail; self.button = button; self.go = go }
    var body: some View {
        HStack {
            RowText(title: title, detail: detail)
            Button(action: go) {
                Text(button).font(.body(14, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 16).frame(height: 40).background(Color(hex: 0x39434A), in: Capsule())
            }.buttonStyle(.press)
        }
        .padding(.vertical, 11).frame(minHeight: 56)
    }
}

struct FolderView: View {
    let folder: Folder
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                switch folder {
                case .playlists: PlaylistsPage()
                case .filters: FiltersPage()
                case .storage: StoragePage()
                case .transfer: TransferPage()
                default: SimplePage(folder: folder)
                }
            }
            .padding(16)
        }
        .page(folder.rawValue)
    }
}

private struct PlaylistsPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Block(note: "Playlists that are on are combined. If a game is on several, the best stream comes first.") {
            ForEach(app.playlists) { p in
                HStack(spacing: 12) {
                    NavigationLink { EditPlaylist(playlist: p, new: false) } label: {
                        RowText(title: p.name, detail: (p.kind == .xtream ? "Xtream login, " : p.isFile ? "M3U file, " : "M3U link, ") + (p.count > 0 ? "\(p.count.formatted()) channels" : "not synced yet")
                                + (p.error.isEmpty ? "" : "\n\(p.error)") + (p.expires.map { "\nAccount runs until \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""))
                        Text("Edit").font(.body(14, .semibold)).foregroundStyle(Color.accent)
                    }.buttonStyle(.press)
                    Toggle("Use \(p.name)", isOn: Binding(get: { p.on }, set: { _ in app.toggle(p) })).labelsHidden().tint(.switchOn)
                }
                .padding(.vertical, 12)
            }
        }
        NavigationLink { EditPlaylist(playlist: Playlist(), new: true) } label: {
            Text("Add a playlist").font(.body(17, .semibold)).foregroundStyle(Color.onAccent).frame(maxWidth: .infinity).frame(height: 52).background(Color.accent, in: Capsule())
        }.buttonStyle(.press)
        ImportButton { Text("Import from a file").font(.body(17, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 52).background(Color.chip, in: Capsule()) }
    }
}

private struct EditPlaylist: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    let new: Bool
    @State private var ask = false
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                PlaylistForm(playlist: playlist, action: new ? "Add playlist" : "Save") { EmptyView() } done: { dismiss() }
                if !new {
                    Button("Delete playlist") { ask = true }.font(.body(16, .semibold)).foregroundStyle(Color(hex: 0xFF9A5C)).frame(height: 44)
                        .confirmationDialog("Delete \(playlist.name)?", isPresented: $ask, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { app.delete(playlist); dismiss() }
                        } message: { Text("Its login and saved channels are removed from this phone.") }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .page(new ? "Add a playlist" : "Edit playlist")
    }
}

private struct FiltersPage: View {
    @Environment(AppModel.self) private var app
    private func flip(_ s: inout Set<String>, _ i: String) { if s.contains(i) { s.remove(i) } else { s.insert(i) } }
    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: 2) {
            Text(app.allowed.count.formatted()).font(.head(34)).foregroundStyle(Color.ink).contentTransition(.numericText())
            Text("of \(app.channels.count.formatted()) channels are used").font(.body(15)).foregroundStyle(Color.soft)
        }
        if !app.languages.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(app.prefs.filter.languages.isEmpty ? "Languages: all" : "Languages").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                Flow(items: app.languages.map(\.name), on: { app.prefs.filter.languages.contains($0) },
                     detail: { n in app.languages.first { $0.name == n }?.count.formatted() ?? "" }) { flip(&app.prefs.filter.languages, $0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(app.prefs.filter.countries.isEmpty ? "Countries: all" : "Countries").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                Flow(items: app.countries.map(\.name), on: { app.prefs.filter.countries.contains($0) },
                     detail: { n in app.countries.first { $0.name == n }?.count.formatted() ?? "" }) { flip(&app.prefs.filter.countries, $0) }
            }
        } else {
            Note("Your channels carry no language or country in their names, so there is nothing to filter.")
        }
        Block(note: "Pick nothing to use everything. Once you pick, a channel has to match every filter. One that names no language or country is left out, unless it is one of the \(SportNetwork.all.count) sports channels Slate knows.") {
            NavigationLink(value: HiddenPage.Pick.groups) { row("Playlist groups", app.prefs.filter.hiddenGroups.isEmpty ? "All on" : "\(app.prefs.filter.hiddenGroups.count) switched off") }
            ForEach(app.hidden, id: \.reason) { h in
                NavigationLink(value: HiddenPage.Pick.why(h.reason)) { row(h.reason.rawValue, "\(h.channels.count.formatted()) left out") }
            }
        }
        .onAppear { if start == nil { start = app.prefs.filter } }
        .onDisappear {
            // Channels that came back need their guide too.
            if let s = start, s != app.prefs.filter, app.prefs.useGuide { start = app.prefs.filter; Task { await app.syncGuide() } }
        }
    }
    @State private var start: ChannelFilter?
    private func row(_ t: String, _ d: String) -> some View {
        HStack {
            RowText(title: t, detail: d)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.soft)
        }.padding(.vertical, 11).frame(minHeight: 56).contentShape(Rectangle())
    }
}

/// The channels a filter leaves out, or the playlist groups with a switch each.
struct HiddenPage: View {
    enum Pick: Hashable { case groups, why(ChannelFilter.Reason) }
    @Environment(AppModel.self) private var app
    let pick: Pick
    @State private var query = ""

    private var title: String { if case .why(let r) = pick { return r.rawValue } else { return "Playlist groups" } }
    var body: some View {
        let q = Words.fold(query)
        VStack(spacing: 0) {
            TextField("", text: $query, prompt: Text("Search").foregroundStyle(Color.soft)).font(.body(16, .medium)).foregroundStyle(Color.ink).autocorrectionDisabled()
                .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 12)).padding(16)
            List {
                if case .why(let r) = pick {
                    ForEach((app.hidden.first { $0.reason == r }?.channels ?? []).filter { q.isEmpty || Words.fold($0.name).contains(q) }) { c in
                        RowText(title: c.name, detail: c.group).listRowBackground(Color.ground).listRowSeparatorTint(Color.rule)
                    }
                } else {
                    ForEach(app.groups.filter { q.isEmpty || Words.fold($0.name).contains(q) }, id: \.name) { g in
                        Toggle(isOn: Binding(get: { !app.prefs.filter.hiddenGroups.contains(g.name) }, set: { on in
                            if on { app.prefs.filter.hiddenGroups.remove(g.name) } else { app.prefs.filter.hiddenGroups.insert(g.name) }
                        })) { RowText(title: g.name, detail: "\(g.count.formatted()) channels") }
                        .tint(.switchOn).listRowBackground(Color.ground).listRowSeparatorTint(Color.rule)
                    }
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .page(title)
    }
}

private struct StoragePage: View {
    @Environment(AppModel.self) private var app
    @State private var sizes: [(String, Int, Color)] = []
    private func measure() {
        sizes = [("Channels", Disk.size(Disk.folder, prefix: "channels-"), .zone), ("Guide", Disk.size(Disk.folder, prefix: "guide"), .accent), ("Logos", Disk.size(ImageStore.shared.folder), .ink)]
    }
    private func mb(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
    private func size(_ n: String) -> String { mb(sizes.first { $0.0 == n }?.1 ?? 0) }

    var body: some View {
        @Bindable var app = app
        let total = sizes.reduce(0) { $0 + $1.1 }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Used on this phone").font(.body(16, .semibold)).foregroundStyle(Color.ink)
                Spacer()
                Text(mb(total)).font(.head(28)).foregroundStyle(Color.ink)
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    ForEach(sizes.filter { $0.1 > 0 }, id: \.0) { s in s.2.frame(width: max(3, (g.size.width - 6) * CGFloat(s.1) / CGFloat(max(1, total)))) }
                }
            }
            .frame(height: 14).background(Color.chip).clipShape(Capsule())
            HStack(spacing: 14) {
                ForEach(sizes, id: \.0) { s in
                    HStack(spacing: 6) { Circle().fill(s.2).frame(width: 9, height: 9); Text(s.0).font(.body(14)).foregroundStyle(Color(hex: 0xC6CDD1)) }
                }
            }
        }
        .task(id: app.syncing) { measure() }
        Block(title: "Sync") {
            Act("Last synced", app.syncing ? app.syncStep : app.lastSync?.formatted(date: .abbreviated, time: .shortened) ?? "Not yet", app.syncing ? "Syncing" : "Sync now") { Task { await app.sync() } }
            Switch("Refresh when the app opens", "Shows saved games first, then updates them", $app.prefs.refreshOnOpen)
            Pick("Refresh in the background", "iOS picks the exact moment", [("6 hours", 6), ("12 hours", 12), ("24 hours", 24)], $app.prefs.everyHours)
            Switch("Sync on Wi-Fi only", "", $app.prefs.wifiOnly)
        }
        Block(title: "Faster start") {
            Switch("Remember the fastest stream", "Opens the channel that started quickest last time", $app.prefs.fastest)
            Switch("Get my team's game ready", "Connects before you tap. Only used when your account allows more than one connection", $app.prefs.warm)
        }
        Block(title: "Saved on this phone", note: "Channels, guide and logos are saved so the app opens right away. Live video can't be saved ahead of time.") {
            Pick("Keep the TV guide for", "", [("1 day", 1), ("3 days", 3), ("7 days", 7)], $app.prefs.guideDays)
            Act("TV guide", size("Guide"), "Clear") { app.clearGuide(); measure() }
            Act("Logos", size("Logos"), "Clear") { ImageStore.shared.clear(); measure() }
        }
    }
}

private struct SimplePage: View {
    @Environment(AppModel.self) private var app
    let folder: Folder

    var body: some View {
        @Bindable var app = app
        switch folder {
        case .playback:
            let caps = Prefs.Cap.allCases.map { ($0.rawValue, $0) }
            Block(title: "Quality", note: "Channels above this quality move down the list.") {
                Pick("On Wi-Fi", "", caps, $app.prefs.wifiQuality)
                Pick("On cellular", "", caps, $app.prefs.cellQuality)
            }
            Block(title: "Stream") {
                Pick("Buffer", "Longer is steadier. Shorter is closer to live", Prefs.Buffer.allCases.map { ($0.rawValue, $0) }, $app.prefs.buffer)
                Switch("Switch if a stream freezes", "Moves to the next channel showing the same game", $app.prefs.swap)
                Switch("Keep playing in a small window", "When you leave the app. Works for most streams, not all", $app.prefs.pip)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("First choice for commentary").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                Flow(items: app.languages.isEmpty ? ["English", "Spanish", "French", "German"] : app.languages.prefix(8).map(\.name), on: { $0 == app.prefs.commentary }) { app.prefs.commentary = $0 }
            }
        case .linking:
            Block(note: "Automatic linking plays the best channel when you tap the play button. Turn it off to always choose the channel yourself.") {
                Switch("Link clear matches for me", "Uses team names and start times", $app.prefs.autoLink)
                Switch("Check the TV guide too", "Helps when the channel name has no teams", $app.prefs.useGuide)
            }
        case .scores:
            Block(note: "Streams usually run behind the live score, so a delay keeps the two together.") {
                Switch("Hide all scores", "Until you ask to see them", $app.prefs.hideScores)
                Pick("Delay scores", "So a goal doesn't show before you see it", [("None", 0), ("30 sec", 30), ("60 sec", 60)], $app.prefs.delay)
            }
        case .remind:
            Block {
                Switch("My teams, automatically", "No need to tap the bell for each game", $app.prefs.remindMine)
                Pick("Tell me before the start", "", [("5 min", 5), ("15 min", 15), ("30 min", 30)], $app.prefs.remindBefore)
            }
            .onChange(of: app.prefs.remindMine) { _, on in if on { Reminders.ask() } }
        case .look:
            VStack(alignment: .leading, spacing: 8) {
                Text("Sports you watch").font(.body(15, .semibold)).foregroundStyle(Color.soft)
                SportPicker(picked: $app.prefs.sports)
            }
            Block {
                Pick("Open the app on", "", Prefs.Tab.shown.map { ($0.title, $0) }, $app.prefs.firstTab)
                Switch("Team colors on cards", "Turn off for plain cards", $app.prefs.teamColors)
            }
        default:
            Block {
                Switch("Face ID to open", "", $app.prefs.faceID)
                Switch("Hide adult channels", "", $app.prefs.filter.hideAdult)
            }
        }
    }
}
