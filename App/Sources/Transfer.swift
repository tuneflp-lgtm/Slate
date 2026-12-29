import SwiftUI
import UniformTypeIdentifiers
import UIKit
import CryptoKit
import CommonCrypto
import SlateCore

/// Locks an export with a passcode: PBKDF2 turns it into a key, and AES-GCM does the rest.
enum Locker {
    private struct Box: Codable { var slate = 1; var salt: Data; var rounds: Int; var box: Data }

    private static func key(_ passcode: String, _ salt: Data, _ rounds: Int) -> SymmetricKey? {
        let p = Array(passcode.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        let s = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let r = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, p.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        return r == Int32(kCCSuccess) ? SymmetricKey(data: out) : nil
    }

    static func lock(_ t: Transfer, _ passcode: String) -> Data? {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let rounds = 600_000
        guard let plain = try? JSONEncoder().encode(t), let small = try? (plain as NSData).compressed(using: .zlib) as Data,
              let k = key(passcode, salt, rounds), let box = try? AES.GCM.seal(small, using: k).combined else { return nil }
        return try? JSONEncoder().encode(Box(salt: salt, rounds: rounds, box: box))
    }

    /// Nil when the passcode is wrong or the file is damaged. The two look the same.
    static func open(_ data: Data, _ passcode: String) -> Transfer? {
        guard let b = try? JSONDecoder().decode(Box.self, from: data), (1...5_000_000).contains(b.rounds), let k = key(passcode, b.salt, b.rounds),
              let sealed = try? AES.GCM.SealedBox(combined: b.box), let small = try? AES.GCM.open(sealed, using: k),
              let plain = try? (small as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(Transfer.self, from: plain)
    }
}

/// A file the user picked, or opened with Slate from another app.
struct Incoming: Identifiable {
    let id = UUID()
    let name: String
    let kind: ImportFile.Kind
    let data: Data
    init(name: String, kind: ImportFile.Kind, data: Data) { self.name = name; self.kind = kind; self.data = data }
    init?(_ u: URL) {
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u) else { return nil }
        let name = u.lastPathComponent
        var kind = ImportFile.read(d, name: name)
        // Rich text keeps its links between formatting codes.
        if d.starts(with: Data("{\\rtf".utf8)), let t = try? NSAttributedString(data: d, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            let l = ImportFile.links(t.string)
            kind = l.playlists.isEmpty ? .nothing : .found(l)
        } else if let t = Self.word(d) {
            let l = ImportFile.links(t)
            kind = l.playlists.isEmpty ? .nothing : .found(l)
        }
        self.init(name: name, kind: kind, data: d)
    }

    /// The text of a Word document.
    private static func word(_ d: Data) -> String? {
        guard let part = ZipPart.find("word/document.xml", in: d) else { return nil }
        let xml = part.deflated ? (try? (part.data as NSData).decompressed(using: .zlib)) as Data? : part.data
        return xml.map(ImportFile.wordText)
    }
}

extension AppModel {
    func export() -> Transfer {
        var t = Transfer()
        t.playlists = playlists.map { p in
            var i = Transfer.Item()
            i.id = p.id; i.name = p.name; i.on = p.on; i.guide = p.guide
            if p.kind == .xtream { i.server = p.login?.server ?? p.server; i.user = p.login?.user ?? p.user; i.password = p.secret }
            else if p.isFile { i.file = Disk.read(p.fileName) }
            else { i.link = p.secret }
            return i
        }
        t.settings = try? JSONEncoder().encode(prefs)
        return t
    }

    private func item(_ p: Playlist) -> Transfer.Item {
        var i = Transfer.Item()
        i.id = p.id
        if p.kind == .xtream { i.server = p.login?.server ?? p.server; i.user = p.login?.user ?? p.user } else if p.isFile { i.file = Data() } else { i.link = p.secret }
        return i
    }

    /// Adds playlists. One that is already here is updated instead.
    func take(_ t: Transfer, settings: Bool) async {
        var ids: [String: String] = [:]
        var list = playlists
        var fresh: [String] = []
        for i in t.playlists {
            let at = list.firstIndex { item($0).same(i) }
            var p = at.map { list[$0] } ?? Playlist()
            if at == nil, !i.id.isEmpty, UUID(uuidString: i.id) != nil, !list.contains(where: { $0.id == i.id }) { p.id = i.id }
            if !i.id.isEmpty { ids[i.id] = p.id }
            if !i.name.isEmpty { p.name = i.name } else if p.name.isEmpty { p.name = list.isEmpty ? "Main" : "Playlist \(list.count + 1)" }
            p.on = i.on; p.synced = nil; p.error = ""
            if i.isLogin { p.kind = .xtream; p.server = i.server; p.user = i.user; p.secret = i.password }
            else if let f = i.file { p.kind = .m3u; Disk.write(p.fileName, f); p.secret = Playlist.fileMark + p.id }
            else { p.kind = .m3u; p.secret = i.link }
            if !i.guide.isEmpty { p.guide = i.guide }
            fresh.append(p.id)
            if let at { list[at] = p } else { list.append(p) }
        }
        if settings, var s = t.settings.flatMap(Prefs.read) {
            // Chosen channels carry the id of their playlist in front.
            s.networks = s.networks.mapValues { c in
                for (old, new) in ids where c.hasPrefix(old + ":") { return new + c.dropFirst(old.count) }
                return c
            }
            // An old settings file from before 0.3 does not know these sports.
            s.women = true
            prefs = s
        }
        guard !t.playlists.isEmpty else { return }
        playlists = list
        seed()
        while syncing { try? await Task.sleep(for: .milliseconds(300)) }
        // The import page has to be gone before another page can open.
        try? await Task.sleep(for: .milliseconds(700))
        showNetworks = true
        for id in fresh { await sync(only: id) }
        await refreshGames(force: true)
    }
}

/// The Files picker. It hands over a copy, which also works for sideloaded apps:
/// opening a file in place asks for rights that some ways of signing leave out.
@MainActor final class FilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = FilePicker()
    private var done: ((URL) -> Void)?

    static var top: UIViewController? {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        var c = w?.rootViewController
        while let n = c?.presentedViewController, !n.isBeingDismissed { c = n }
        return c
    }

    func pick(_ done: @escaping (URL) -> Void) {
        self.done = done
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.item, .data, .content], asCopy: true)
        p.delegate = self
        p.allowsMultipleSelection = false
        Self.top?.present(p, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let go = done
        done = nil
        guard let u = urls.first else { return }
        // The next page can only open once the picker has closed.
        Task { try? await Task.sleep(for: .milliseconds(600)); go?(u) }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done = nil }
}

/// Opens the import page, from a file or from pasted links.
struct ImportButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    @State private var ask = false
    @State private var file: Incoming?
    @State private var bad = false
    var body: some View {
        Button { ask = true } label: { label() }.buttonStyle(.press)
            .confirmationDialog("Import playlists", isPresented: $ask, titleVisibility: .visible) {
                Button("Choose a file") {
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        FilePicker.shared.pick { u in if let f = Incoming(u) { file = f } else { bad = true } }
                    }
                }
                Button("Paste logins or links") { file = Incoming(name: "Pasted text", kind: .nothing, data: Data()) }
            }
            .sheet(item: $file) { ImportSheet(file: $0) }
            .alert("That file could not be opened.", isPresented: $bad) {}
    }
}

struct ImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let file: Incoming
    @State private var opened: Transfer?
    @State private var passcode = ""
    @State private var settings = true
    @State private var error = ""
    @State private var busy = false
    @State private var pasted = ""

    private var found: Transfer? {
        if let opened { return opened }
        if case .found(let t) = file.kind { return t }
        if case .settings = file.kind { var t = Transfer(); t.settings = file.data; return t }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Import").font(.head(34)).foregroundStyle(Color.ink)
                Text(file.name).font(.body(15)).foregroundStyle(Color.soft)
                if let t = found {
                    if !t.playlists.isEmpty {
                        Block(title: t.playlists.count == 1 ? "1 playlist" : "\(t.playlists.count) playlists", note: "A playlist you already have is updated, not added twice.") {
                            ForEach(Array(t.playlists.enumerated()), id: \.offset) { _, p in
                                RowText(title: p.name.isEmpty ? (p.isLogin ? "Login for \(p.user)" : "Playlist") : p.name, detail: detail(p)).padding(.vertical, 11)
                            }
                        }
                    }
                    if t.settings != nil {
                        Block { Switch("Use the settings in this file", "Teams, leagues, filters and networks. They replace the ones on this phone", $settings) }
                    }
                    button(t.playlists.isEmpty ? "Use these settings" : "Import", ready: !t.playlists.isEmpty || settings) {
                        dismiss()
                        Task { await app.take(t, settings: settings) }
                    }
                } else if file.kind == .locked {
                    Field(label: "Passcode for this file", text: $passcode, secure: true)
                    if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF9A5C)) }
                    button("Open", ready: !passcode.isEmpty) {
                        busy = true; error = ""
                        let d = file.data, p = passcode
                        Task {
                            opened = await Task.detached(priority: .userInitiated) { Locker.open(d, p) }.value
                            busy = false
                            if opened == nil { error = "That passcode does not open this file." }
                        }
                    }
                } else if file.data.isEmpty {
                    Text("Paste your logins or links here. Logins go as Server, Username and Password on their own lines, with the name above. Links go one per line.").font(.body(15)).foregroundStyle(Color.soft)
                    TextField("", text: $pasted, prompt: Text("My playlist\nServer: http://example.com\nUsername: me\nPassword: secret").foregroundStyle(Color.soft), axis: .vertical)
                        .lineLimit(5...12).font(.body(16, .medium)).foregroundStyle(Color.ink).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(14).background(Color.chip, in: RoundedRectangle(cornerRadius: 12)).accessibilityLabel("Links")
                    if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF9A5C)) }
                    button("Continue", ready: !pasted.isEmpty) {
                        let t = ImportFile.links(pasted)
                        if t.playlists.isEmpty { error = "No login or link was found in that text. A login needs a Server, a Username and a Password line." } else { opened = t }
                    }
                } else {
                    Note("Slate found no playlist in this file. It can read a Slate export, an M3U file, or a text or Word file with logins or links in it. You can also go back and paste them.")
                }
            }
            .padding(20).padding(.top, 10)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity).background(Color.ground.ignoresSafeArea())
        .presentationDragIndicator(.visible).preferredColorScheme(.dark).tint(.accent)
    }

    private func detail(_ p: Transfer.Item) -> String {
        let what = p.isLogin ? "Xtream login, " + (URL(string: p.server)?.host ?? p.server) : p.file != nil ? "M3U file" : "M3U link, " + (URL(string: p.link)?.host ?? "")
        return p.guide.isEmpty ? what : what + "\nWith its own TV guide link"
    }
    private func button(_ t: String, ready: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(Color.onAccent) }
                Text(busy ? "Opening" : t).font(.body(17, .semibold))
            }
            .foregroundStyle(Color.onAccent).frame(maxWidth: .infinity).frame(height: 54).background(Color.accent.opacity(ready ? 1 : 0.45), in: Capsule())
        }.buttonStyle(.press).disabled(!ready || busy)
    }
}

/// Settings, "Export and import".
struct TransferPage: View {
    @Environment(AppModel.self) private var app
    @State private var passcode = ""
    @State private var again = ""
    @State private var busy = false
    @State private var file: URL?
    @State private var error = ""

    var body: some View {
        let ready = passcode.count >= 6 && passcode == again
        VStack(alignment: .leading, spacing: 14) {
            Text("Export").font(.head(26)).foregroundStyle(Color.ink)
            Text("One file with your playlists, logins, M3U links, guide links, filters, teams, leagues and networks. The passcode locks it. If you forget the passcode, nobody can open the file, and that includes Slate.")
                .font(.body(15)).foregroundStyle(Color.soft)
            if let file {
                ShareLink(item: file) {
                    Text("Save to Files or AirDrop").font(.body(17, .semibold)).foregroundStyle(Color.onAccent).frame(maxWidth: .infinity).frame(height: 54).background(Color.accent, in: Capsule())
                }.buttonStyle(.press)
                Button("Start over") { clear() }.font(.body(16, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Field(label: "Passcode, at least 6 characters", text: $passcode, secure: true)
                Field(label: "The same passcode again", text: $again, secure: true)
                if !again.isEmpty && again.count >= passcode.count && again != passcode { Text("The two passcodes are not the same.").font(.body(15)).foregroundStyle(Color(hex: 0xFF9A5C)) }
                if !error.isEmpty { Text(error).font(.body(15)).foregroundStyle(Color(hex: 0xFF9A5C)) }
                Button { make() } label: {
                    HStack(spacing: 10) {
                        if busy { ProgressView().tint(Color.onAccent) }
                        Text(busy ? "Locking the file" : "Make the file").font(.body(17, .semibold))
                    }
                    .foregroundStyle(Color.onAccent).frame(maxWidth: .infinity).frame(height: 54).background(Color.accent.opacity(ready ? 1 : 0.45), in: Capsule())
                }.buttonStyle(.press).disabled(!ready || busy)
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            Text("Import").font(.head(26)).foregroundStyle(Color.ink)
            Text("Opens a Slate export, a text or Word file with logins or links, or an M3U file.").font(.body(15)).foregroundStyle(Color.soft)
            ImportButton { Text("Choose a file").font(.body(17, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 52).background(Color.chip, in: Capsule()) }
        }
        .onDisappear { clear() }
        #if targetEnvironment(simulator)
        .onAppear { if Demo.wants("Export") { passcode = "demo passcode"; again = passcode; make() } }
        #endif
    }

    private func make() {
        busy = true; error = ""
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let t = app.export(), p = passcode
        Task {
            let u = await Task.detached(priority: .userInitiated) { () -> URL? in
                // Only hand over a file that opens again with the same passcode.
                guard let d = Locker.lock(t, p), Locker.open(d, p) == t, Locker.open(d, p + "x") == nil else { return nil }
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("Slate export.slate")
                return (try? d.write(to: u, options: .atomic)) == nil ? nil : u
            }.value
            busy = false; passcode = ""; again = ""
            if let u { file = u } else { error = "The file could not be made." }
        }
    }
    private func clear() {
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil; passcode = ""; again = ""
    }
}
