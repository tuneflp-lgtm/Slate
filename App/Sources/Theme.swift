import SwiftUI
import SlateCore

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    init(rgb c: [Double]) { self.init(.sRGB, red: c[0], green: c[1], blue: c[2]) }

    static let ground = Color(hex: 0x0D0D0D)
    static let card = Color(hex: 0x1B1B1C)
    static let chip = Color(hex: 0x222223)
    static let raised = Color(hex: 0x2C2C2E)
    static let bar = Color(hex: 0x141414)
    static let rule = Color(hex: 0x262627)
    static let ink = Color(hex: 0xF5F5F5)
    static let soft = Color(hex: 0x9A9EA3)
    static let accent = Color(hex: 0xFFD23F)
    static let onAccent = Color(hex: 0x14181B)
    static let zone = Color(hex: 0x5B9BFF)
    static let switchOn = Color(hex: 0x2F7DF0)
}

extension Font {
    static func body(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom(weight == .semibold ? "InstrumentSans-SemiBold" : "InstrumentSans-Medium", size: size, relativeTo: .body)
    }
    static func head(_ size: CGFloat, _ weight: Weight = .bold) -> Font {
        .custom(weight == .semibold ? "InstrumentSans-SemiBold" : "InstrumentSans-Bold", size: size * 0.86, relativeTo: .title)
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
                            Text(label(i)).font(.body(16, .semibold)).foregroundStyle(on ? Color.ink : Color.soft).outlined(on)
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

extension View {
    /// The outlined look of every filter chip.
    func outlined(_ on: Bool) -> some View {
        padding(.horizontal, 14).frame(height: 40)
            .background(on ? Color(hex: 0x333335) : .clear, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Color(hex: 0xBDBDC0) : Color(hex: 0x3A3A3C), lineWidth: 1.3))
            .padding(.vertical, 2)
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    let go: () -> Void
    init(_ icon: String, _ label: String, _ go: @escaping () -> Void) { self.icon = icon; self.label = label; self.go = go }
    var body: some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 44, height: 44) }
            .buttonStyle(.press).accessibilityLabel(label)
    }
}

struct Header: View {
    @Environment(AppModel.self) private var app
    let title: String
    var extra: AnyView?
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.head(34)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let extra { extra }
            IconButton("slider.horizontal.3", "Settings") { app.showSettings = true }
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

/// The gradient of both teams' colors. The big card is brighter and darkens toward the bottom.
struct TeamGradient: View {
    @Environment(AppModel.self) private var app
    let game: Game
    var big = false
    var body: some View {
        if app.prefs.teamColors, let a = game.a, let b = game.b {
            let l = app.color(a), r = app.color(b)
            if big {
                ZStack {
                    LinearGradient(stops: [.init(color: l, location: 0), .init(color: l.opacity(0.55), location: 0.4), .init(color: r.opacity(0.75), location: 1)], startPoint: .topLeading, endPoint: .topTrailing)
                    LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: UnitPoint(x: 0.5, y: 0.25), endPoint: .bottom)
                }.background(Color.ground)
            } else {
                LinearGradient(stops: [.init(color: l, location: 0), .init(color: .card, location: 0.55), .init(color: .card, location: 0.72), .init(color: r.opacity(0.55), location: 1)], startPoint: .leading, endPoint: .trailing)
            }
        } else {
            Color.card
        }
    }
}
