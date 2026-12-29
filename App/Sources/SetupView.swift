import SwiftUI
import SlateCore

/// First run: add a playlist, choose sports.
struct SetupView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Add your playlist").font(.head(40)).foregroundStyle(Color.ink).padding(.top, 24)
                ImportButton {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.accent)
                        RowText(title: "Import from a file", detail: "A Slate export, a list of logins or links, or an M3U file")
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.soft)
                    }
                    .padding(14).background(Color.card, in: RoundedRectangle(cornerRadius: 18))
                }
                Text("Or type it in").font(.head(26)).foregroundStyle(Color.ink)
                PlaylistForm(playlist: Playlist(), action: "Find my games") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("What do you watch?").font(.head(26)).foregroundStyle(Color.ink)
                        SportPicker(picked: $app.prefs.sports)
                    }
                } done: {}
                Text("Your login stays on this phone.").font(.body(14)).foregroundStyle(Color.soft)
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

struct SportPicker: View {
    @Binding var picked: [Sport]
    var body: some View {
        Flow(items: Sport.allCases.map(\.rawValue), on: { s in picked.contains { $0.rawValue == s } }) { s in
            guard let sport = Sport(rawValue: s) else { return }
            if let i = picked.firstIndex(of: sport) { if picked.count > 1 { picked.remove(at: i) } } else { picked.append(sport) }
        }
    }
}

/// Chips that wrap over several lines.
struct Flow: View {
    let items: [String]
    let on: (String) -> Bool
    var detail: (String) -> String = { _ in "" }
    let tap: (String) -> Void
    var body: some View {
        Wrap(spacing: 8) {
            ForEach(items, id: \.self) { i in
                let yes = on(i)
                Button { tap(i) } label: {
                    HStack(spacing: 6) {
                        Text(i).font(.body(15, .semibold))
                        if !detail(i).isEmpty { Text(detail(i)).font(.body(13)).opacity(0.7) }
                    }
                    .foregroundStyle(yes ? Color.onAccent : Color(hex: 0xD5DADD)).padding(.horizontal, 16).frame(height: 44)
                    .background(yes ? Color.ink : Color.chip, in: Capsule())
                }.buttonStyle(.press).accessibilityAddTraits(yes ? .isSelected : [])
            }
        }
    }
}

struct Wrap: Layout {
    var spacing: CGFloat = 8
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0
        var at: [CGPoint] = []
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > width { x = 0; y += h + spacing; h = 0 }
            at.append(CGPoint(x: x, y: y))
            x += z.width + spacing; h = max(h, z.height)
        }
        return (CGSize(width: width, height: y + h), at)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { rows(proposal.width ?? 350, subviews).0 }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, rows(bounds.width, subviews).1) { s.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

struct PlaylistForm<Extra: View>: View {
    @Environment(AppModel.self) private var app
    @State var playlist: Playlist
    var action = "Save"
    @ViewBuilder var extra: () -> Extra
    let done: () -> Void
    @State private var secret = ""
    @State private var guide = ""
    @State private var error = ""
    @State private var busy = false

    private var ready: Bool {
        playlist.kind == .xtream ? !playlist.server.isEmpty && !playlist.user.isEmpty && !secret.isEmpty : secret.contains("://")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Pills(items: ["Login", "M3U link"], pick: Binding(get: { playlist.kind == .xtream ? "Login" : "M3U link" }, set: { k in
                let kind: Playlist.Kind = k == "Login" ? .xtream : .m3u
                if kind != playlist.kind { playlist.kind = kind; secret = "" }
            }))
            if playlist.kind == .xtream {
                Field(label: "Server", text: $playlist.server, hint: "http://example.com:8080", kind: .URL)
                Field(label: "Username", text: $playlist.user)
                Field(label: "Password", text: $secret, secure: true)
            } else if playlist.isFile {
                Text("This playlist came from a file. To change its channels, import a newer file and delete this one.").font(.body(15)).foregroundStyle(Color.soft)
            } else {
                Field(label: "Link", text: $secret, hint: "http://example.com/get.php?…", kind: .URL)
            }
            Field(label: "Name (optional)", text: $playlist.name)
            Field(label: "TV guide link (optional)", text: $guide, hint: "Leave empty to use the playlist's own", kind: .URL)
            extra()
            if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF9A5C)) }
            Button { go() } label: {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(Color.onAccent) }
                    Text(busy ? "Loading channels" : action).font(.body(17, .semibold))
                }
                .foregroundStyle(Color.onAccent).frame(maxWidth: .infinity).frame(height: 54).background(Color.accent.opacity(ready ? 1 : 0.45), in: Capsule())
            }
            .buttonStyle(.press).disabled(!ready || busy)
        }
        .onAppear { if secret.isEmpty { secret = playlist.secret; guide = playlist.guide } }
    }

    private func go() {
        busy = true; error = ""
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            let e = await app.save(playlist, secret: secret.trimmingCharacters(in: .whitespacesAndNewlines), guide: guide.trimmingCharacters(in: .whitespacesAndNewlines))
            busy = false
            if let e { error = e } else { done(); await app.refreshGames(force: true) }
        }
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var hint = ""
    var kind: UIKeyboardType = .default
    var secure = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.body(13)).foregroundStyle(Color.soft)
            Group {
                if secure { SecureField("", text: $text) } else { TextField("", text: $text, prompt: Text(hint).foregroundStyle(Color.soft.opacity(0.7))) }
            }
            .font(.body(16, .medium)).foregroundStyle(Color.ink).keyboardType(kind).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 14).frame(height: 48).background(Color.chip, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel(label)
        }
    }
}
