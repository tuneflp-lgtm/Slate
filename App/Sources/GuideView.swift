import SwiftUI
import SlateCore

/// On now and next, under the player.
struct NowNext: View {
    let now: Programme?
    let next: Programme?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let now {
                Text(now.title).font(.body(16, .semibold)).foregroundStyle(Color.ink).lineLimit(2)
                let part = min(1, max(0, Date().timeIntervalSince(now.start) / max(1, now.end.timeIntervalSince(now.start))))
                ProgressView(value: part).tint(.accent)
                Text("Until \(now.end.formatted(date: .omitted, time: .shortened))").font(.body(13)).foregroundStyle(Color.soft)
            }
            if let next { Text("\(next.start.formatted(date: .omitted, time: .shortened))  \(next.title)").font(.body(14)).foregroundStyle(Color.soft).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Color.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Channels down the side, time across the top.
struct GuideGrid: View {
    @Environment(AppModel.self) private var app
    let channels: [Channel]
    /// Which list this is, so the rows are only worked out again when it changes.
    let list: String

    struct Row: Identifiable, Equatable, Sendable {
        let channel: Channel
        let items: [Programme]
        var id: String { channel.id }
    }
    struct Span: Hashable { let name: String; let from: Date; let hours: Int
        var to: Date { from.addingTimeInterval(TimeInterval(hours) * 3600) }
    }
    private struct Key: Equatable { let list: String, count: Int, guide: Int, span: Int }

    static let side: CGFloat = 104, minute: CGFloat = 4, height: CGFloat = 60
    @State private var pick = 0
    @State private var spans: [Span] = []
    @State private var rows: [Row] = []
    @State private var ready = false
    @State private var now = Date()
    @State private var later: (channel: Channel, item: Programme)?

    static func makeSpans(_ now: Date, days: Int) -> [Span] {
        let cal = Calendar.current
        let half = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 1800).rounded(.down) * 1800)
        var out = [Span(name: "Now", from: half, hours: 8)]
        let today = cal.startOfDay(for: now)
        if let six = cal.date(bySettingHour: 18, minute: 0, second: 0, of: now), six > now { out.append(Span(name: "Tonight", from: six, hours: 8)) }
        for d in 1...max(1, days) {
            guard let day = cal.date(byAdding: .day, value: d, to: today), let from = cal.date(bySettingHour: 8, minute: 0, second: 0, of: day) else { continue }
            out.append(Span(name: d == 1 ? "Tomorrow" : day.formatted(.dateTime.weekday(.wide)), from: from, hours: 18))
        }
        return out
    }

    var body: some View {
        let span = spans.indices.contains(pick) ? spans[pick] : nil
        VStack(alignment: .leading, spacing: 10) {
            if !spans.isEmpty { Chips(items: Array(spans.indices), label: { spans[$0].name }, pick: $pick) }
            if let span, !rows.isEmpty {
                ScrollView([.horizontal, .vertical], showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(rows) { r in
                                GuideRow(row: r, span: span, now: now) { p in tap(r.channel, p) }.equatable()
                            }
                            Text("\(rows.count.formatted()) of \(channels.count.formatted()) channels have a guide").font(.body(14)).foregroundStyle(Color.soft).padding(16).stuck()
                        } header: { TimeBar(span: span, now: now) }
                    }
                    .frame(width: Self.side + CGFloat(span.hours * 60) * Self.minute, alignment: .topLeading)
                }
                .defaultScrollAnchor(.topLeading)
                .id(pick)
            } else if ready {
                Note(app.guideLoading ? "Loading the TV guide." : !app.guideError.isEmpty ? app.guideError :
                        "No TV guide for these channels. You can add a guide link of your own under Settings, Playlists, Edit.").padding(.horizontal, 16)
                Spacer()
            } else { Spacer() }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: Key(list: list, count: channels.count, guide: app.guideStamp, span: pick)) { await build() }
        .task {
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); now = Date() }
        }
        .confirmationDialog(later?.item.title ?? "", isPresented: Binding(get: { later != nil }, set: { if !$0 { later = nil } }), titleVisibility: .visible, presenting: later) { l in
            Button("Watch \(l.channel.name) now") { app.player.play(l.channel, game: nil, options: [l.channel]) }
        } message: { l in Text("\(l.channel.name), \(l.item.start.formatted(date: .abbreviated, time: .shortened)) to \(l.item.end.formatted(date: .omitted, time: .shortened))") }
    }

    private func tap(_ c: Channel, _ p: Programme?) {
        if let p, p.start > Date() { later = (c, p) } else { app.player.play(c, game: nil, options: [c]) }
    }

    private func build() async {
        now = Date()
        let s = Self.makeSpans(now, days: app.prefs.guideDays)
        if s.first != spans.first || s.count != spans.count { spans = s }
        guard spans.indices.contains(pick) else { pick = 0; return }
        let span = spans[pick], all = channels, guide = app.schedule
        // The chosen networks come first, then other sport, then the rest.
        var order: [String: Int] = [:]
        for (i, n) in app.myNetworks.enumerated() { if let c = n.channels.first, order[c.id] == nil { order[c.id] = i } }
        let first = order
        let r = await Task.detached(priority: .userInitiated) { () -> [Row] in
            let shown = all.enumerated().compactMap { i, c -> (Int, Int, Row)? in
                let p = guide.of(c, from: span.from, to: span.to)
                return p.isEmpty ? nil : (first[c.id] ?? (c.isSport ? 1000 : 2000), i, Row(channel: c, items: p))
            }
            return shown.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        }.value
        guard !Task.isCancelled else { return }
        rows = r; ready = true
    }
}

private extension View {
    /// Stays at the left edge while the guide scrolls sideways.
    func stuck() -> some View {
        visualEffect { c, p in c.offset(x: max(0, -p.frame(in: .scrollView).minX)) }
    }
}

private struct TimeBar: View {
    let span: GuideGrid.Span
    let now: Date
    var body: some View {
        HStack(spacing: 0) {
            Text(span.from.formatted(.dateTime.weekday(.abbreviated).day())).font(.body(14, .semibold)).foregroundStyle(Color.ink)
                .frame(width: GuideGrid.side, height: 32).background(Color.ground).stuck().zIndex(1)
            ForEach(0..<(span.hours * 2), id: \.self) { i in
                Text(span.from.addingTimeInterval(TimeInterval(i) * 1800).formatted(date: .omitted, time: .shortened)).font(.body(13)).foregroundStyle(Color.soft)
                    .frame(width: 30 * GuideGrid.minute, alignment: .leading)
            }
        }
        .frame(height: 32).background(Color.ground)
    }
}

private struct GuideRow: View, Equatable {
    let row: GuideGrid.Row
    let span: GuideGrid.Span
    let now: Date
    let tap: (Programme?) -> Void
    static func == (a: GuideRow, b: GuideRow) -> Bool { a.row == b.row && a.span == b.span && a.now == b.now }

    private func x(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(span.from) / 60) * GuideGrid.minute }

    var body: some View {
        HStack(spacing: 0) {
            Button { tap(nil) } label: {
                VStack(spacing: 2) {
                    if !row.channel.logo.isEmpty { Picture(url: row.channel.logo, size: 24) { Color.clear } }
                    Text(row.channel.name).font(.body(12, .semibold)).foregroundStyle(Color.ink).lineLimit(row.channel.logo.isEmpty ? 3 : 2).minimumScaleFactor(0.85).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 6).frame(width: GuideGrid.side - 4, height: GuideGrid.height).background(Color.chip, in: RoundedRectangle(cornerRadius: 10))
                .frame(width: GuideGrid.side, alignment: .leading).background(Color.ground)
            }
            .buttonStyle(.plain).accessibilityLabel("Watch \(row.channel.name)").stuck().zIndex(1)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(row.items, id: \.start) { p in
                    let a = max(span.from, p.start), b = min(span.to, p.end)
                    let live = p.start <= now && p.end > now
                    Button { tap(p) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title).font(.body(14, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                            Text(p.start.formatted(date: .omitted, time: .shortened)).font(.body(12)).foregroundStyle(Color.soft).lineLimit(1)
                        }
                        .padding(.horizontal, 10).frame(width: max(2, x(b) - x(a) - 3), height: GuideGrid.height, alignment: .leading)
                        .background(live ? Color(hex: 0x39434A) : Color.card).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain).offset(x: x(a))
                }
                if now > span.from && now < span.to {
                    Color.accent.frame(width: 2, height: GuideGrid.height + 4).offset(x: x(now)).allowsHitTesting(false)
                }
            }
            .frame(width: CGFloat(span.hours * 60) * GuideGrid.minute, height: GuideGrid.height)
        }
    }
}
