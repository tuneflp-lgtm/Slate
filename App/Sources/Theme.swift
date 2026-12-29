import SwiftUI
import SlateCore

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    init(rgb c: [Double]) { self.init(.sRGB, red: c[0], green: c[1], blue: c[2]) }

    static let ground = Color(hex: 0x0C0F12)
    static let card = Color(hex: 0x171C20)
    static let chip = Color(hex: 0x1B2126)
    static let raised = Color(hex: 0x252C32)
    static let bar = Color(hex: 0x12161A)
    static let rule = Color(hex: 0x20272C)
    static let ink = Color(hex: 0xF3F5F6)
    static let soft = Color(hex: 0xA3ADB4)
    static let accent = Color(hex: 0xFFD23F)
    static let onAccent = Color(hex: 0x14181B)
    static let zone = Color(hex: 0x5B9BFF)
    static let switchOn = Color(hex: 0x2F7DF0)
}

extension Font {
    static func body(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name = weight == .semibold ? "Barlow-SemiBold" : weight == .medium ? "Barlow-Medium" : "Barlow-Regular"
        return .custom(name, size: size, relativeTo: .body)
    }
    static func head(_ size: CGFloat, _ weight: Weight = .bold) -> Font {
        .custom(weight == .semibold ? "BarlowCondensed-SemiBold" : "BarlowCondensed-Bold", size: size, relativeTo: .title)
    }
}

/// Buttons that dip slightly when pressed.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == Press { static var press: Press { Press() } }

struct Chips<T: Hashable>: View {
    let items: [T]
    let label: (T) -> String
    @Binding var pick: T
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.self) { i in
                        let on = i == pick
                        Button { pick = i } label: {
                            Text(label(i)).font(.body(15, .semibold)).foregroundStyle(on ? Color.onAccent : Color(hex: 0xD5DADD))
                                .padding(.horizontal, 16).frame(height: 44)
                                .background(on ? Color.ink : Color.chip, in: Capsule())
                        }
                        .buttonStyle(.press).id(i)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            .onChange(of: pick) { _, new in withAnimation { proxy.scrollTo(new, anchor: .center) } }
        }
    }
}

struct Header: View {
    @Environment(AppModel.self) private var app
    let title: String
    var extra: AnyView?
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.head(40)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let extra { extra }
            Button { app.showSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 19, weight: .medium)).foregroundStyle(Color.ink)
                    .frame(width: 44, height: 44).background(Color.chip, in: Circle())
            }
            .buttonStyle(.press).accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.body(15)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 18).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PlayDisc: View {
    var size: CGFloat = 48
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: size * 0.4)).foregroundStyle(Color.onAccent).offset(x: size * 0.03)
            .frame(width: size, height: size).background(Color.accent, in: Circle())
    }
}

/// The gradient of both teams' colors.
struct TeamGradient: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var body: some View {
        if app.prefs.teamColors, let a = game.a, let b = game.b {
            let l = Color(rgb: CardColor.pick(a.color, a.alt)), r = Color(rgb: CardColor.pick(b.color, b.alt))
            LinearGradient(stops: [.init(color: l, location: 0), .init(color: l, location: 0.18), .init(color: .card, location: 0.5),
                                   .init(color: r, location: 0.82), .init(color: r, location: 1)],
                           startPoint: UnitPoint(x: 0, y: 0.35), endPoint: UnitPoint(x: 1, y: 0.65))
        } else {
            Color.chip
        }
    }
}
