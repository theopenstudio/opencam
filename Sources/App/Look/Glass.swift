import AppKit
import SwiftUI

/// The sizes everything is made from. A screen never makes up its own.
enum Kit {
    /// Around the window's panels, and between them.
    static let edge = 12.0, gap = 12.0
    enum Corner { static let panel = 22.0, sidebar = 24.0, card = 14.0, tile = 12.0, small = 8.0 }
    enum Space { static let xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0 }

    static let line = Color.white.opacity(0.22), fill = Color.white.opacity(0.12), on = Color.white.opacity(0.28)
    static let green = Color(hex: 0x7be0a0), amber = Color(hex: 0xffc46b), red = Color(hex: 0xff5d6c), stop = Color(hex: 0xe9556b)
    /// Presenter mode's green: its button, with white on it, and with black on the brighter one while it is on.
    static let present = Color(hex: 0x17804a), presentOn = Color(hex: 0x4fdd8d)
    /// Green that can be read as words on glass.
    static let presentWords = Color(hex: 0x8ff0b8)
    /// Red that can be read as words on glass.
    static let warn = Color(hex: 0xffb0b8)
    /// Words that matter less. Still easy to read on glass.
    static let quiet = Color.white.opacity(0.88)

    /// What fills a button.
    static func button(on: Bool, over: Bool, icy: Bool) -> Color {
        if icy { return on ? .white.opacity(0.18) : over ? .white.opacity(0.1) : .black.opacity(0.08) }
        return on ? self.on : over ? .white.opacity(0.19) : fill
    }

    /// Answers a click. Nothing moves by itself, and nothing bounces.
    static let quick = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.18)
    static let move = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)
}

extension Font {
    enum Kit {
        case hero, room, title, row, body, small, tag, label, words

        var font: Font {
            switch self {
            case .hero: return .system(size: 54, weight: .light)
            case .room: return .system(size: 40, weight: .light)
            case .title: return .system(size: 14.5, weight: .semibold)
            case .row: return .system(size: 13.5, weight: .medium)
            case .body: return .system(size: 13)
            case .small: return .system(size: 12)
            case .tag: return .system(size: 11, weight: .semibold)
            case .label: return .system(size: 10.5, weight: .medium, design: .monospaced)
            case .words: return .system(size: 16.5)
            }
        }
    }

    static func kit(_ k: Kit) -> Font { k.font }
}

// MARK: The wallpaper behind it all

private struct WindowSizeKey: EnvironmentKey { static let defaultValue = CGSize.zero }

extension EnvironmentValues {
    /// The whole window, which the wallpaper fills. Zero outside the main window.
    var windowSize: CGSize {
        get { self[WindowSizeKey.self] }
        set { self[WindowSizeKey.self] = newValue }
    }
}

enum WindowSpace { static let name = "window" }

/// Fills the window with a picture, the same way every time, so a panel can show its own part of the blurred one.
private struct Filling: View {
    let image: CGImage, size: CGSize

    static func frame(_ image: CGImage, _ size: CGSize) -> CGSize {
        let w = Double(image.width), h = Double(image.height), k = max(size.width / max(w, 1), size.height / max(h, 1))
        return CGSize(width: w * k, height: h * k)
    }

    var body: some View {
        let full = Self.frame(image, size)
        Image(decorative: image, scale: 1).resizable().interpolation(.medium).frame(width: full.width, height: full.height)
            .frame(width: size.width, height: size.height)
    }
}

struct WallpaperView: View {
    @ObservedObject private var look = Look.shared
    @Environment(\.windowSize) private var size
    @Environment(\.accessibilityReduceMotion) private var still
    /// Words are straight on it.
    var quiet = false

    var body: some View {
        ZStack {
            look.wallpaper.solid
            if let pictures = look.pictures {
                Filling(image: pictures.plain, size: size)
                Filling(image: pictures.quiet, size: size).opacity(quiet ? 1 : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(still ? nil : Kit.move, value: quiet)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Glass

/// The one glass surface.
private struct GlassBack: View {
    enum Kind {
        case panel
        /// Over other things, like the How to card: nothing under it shows through.
        case floating
    }

    let corner: Double, kind: Kind
    @ObservedObject private var look = Look.shared
    @Environment(\.windowSize) private var size
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous), strong = contrast == .increased
        ZStack {
            if solid || size == .zero || look.pictures == nil {
                look.wallpaper.solid
            } else if let pictures = look.pictures {
                GeometryReader { geo in
                    let at = geo.frame(in: .named(WindowSpace.name))
                    Filling(image: strong || kind == .floating ? pictures.strong : pictures.glass, size: size).offset(x: -at.minX, y: -at.minY)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(strong ? 0.7 : 0.36), .white.opacity(strong ? 0.6 : 0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

/// Crisp icy glass for what floats over other apps while you present: the pill, what opens from it and its notices.
/// What is behind is blurred and lightly darkened, so white words read over a white page, with a bright hairline edge and no soft one.
private struct IcyBack: View {
    let corner: Double
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.icyStandIn) private var standIn

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous), strong = contrast == .increased
        ZStack {
            if solid || strong {
                Color(red: 0.1, green: 0.12, blue: 0.16).opacity(0.97)
            } else {
                if let standIn {
                    GeometryReader { geo in
                        let at = geo.frame(in: .named(Icy.desk))
                        Image(decorative: standIn, scale: 2).offset(x: -at.minX, y: -at.minY).frame(width: at.width, height: at.height, alignment: .topLeading)
                    }
                } else {
                    IcyBlur(corner: corner)
                }
                Icy.tint
            }
            // The gloss: only along the top, above where words start.
            VStack(spacing: 0) {
                LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Icy.gloss)
                Spacer(minLength: 0)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(strong ? 0.9 : 0.62), .white.opacity(strong ? 0.7 : 0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
        // Only around it: nothing is under the glass.
        .background {
            shape.fill(.black).shadow(color: .black.opacity(0.32), radius: 5, y: 2)
                .mask { Rectangle().padding(-24).overlay { shape.blendMode(.destinationOut) }.compositingGroup() }
        }
        .allowsHitTesting(false)
    }
}

/// macOS's own blur of what is behind the window, cut to the block's corners.
private struct IcyBlur: NSViewRepresentable {
    let corner: Double

    func makeNSView(context: Context) -> NSVisualEffectView {
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        // The app is never in front while it shows.
        blur.state = .active
        blur.appearance = NSAppearance(named: .vibrantDark)
        blur.maskImage = Self.mask(corner)
        return blur
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// Stretches to any size from its middle.
    static func mask(_ corner: Double) -> NSImage {
        let cap = (corner * 1.6).rounded(.up), side = cap * 2 + 1
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { all in
            NSColor.black.setFill()
            NSBezierPath(cgPath: RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: all).cgPath).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        image.resizingMode = .stretch
        return image
    }
}

enum Icy {
    /// As light as white words allow. macOS's material under it already darkens: a 0.157 grey at 40 percent over the blur.
    /// With this on top, white on it has a contrast of about 4.8 over a pure white page.
    static let tint = Color(red: 0.04, green: 0.16, blue: 0.30).opacity(0.43)
    static let gloss = 10.0
    /// Room around a block in its window, for its shadow.
    static let shadow = 12.0
    /// Where a picture's stand-in for the blur is counted from.
    static let desk = "icyDesk"
}

private struct OnIcyKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// On the light icy glass, where a button's white fill would leave its white words too faint.
    var onIcy: Bool {
        get { self[OnIcyKey.self] }
        set { self[OnIcyKey.self] = newValue }
    }
}

private struct IcyStandInKey: EnvironmentKey { static let defaultValue: CGImage? = nil }

extension EnvironmentValues {
    /// For pictures drawn in memory, where there is no blur: what is behind, blurred already, at two pixels a point.
    var icyStandIn: CGImage? {
        get { self[IcyStandInKey.self] }
        set { self[IcyStandInKey.self] = newValue }
    }
}

extension View {
    /// Puts this on the icy glass of what floats over other apps.
    func icy(_ corner: Double) -> some View { environment(\.onIcy, true).background { IcyBack(corner: corner) } }
}

struct SheetBack: View {
    @ObservedObject private var look = Look.shared
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack {
            look.wallpaper.solid
            if !solid, let pictures = look.pictures { GeometryReader { geo in Filling(image: pictures.strong, size: geo.size) } }
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Puts this on glass.
    func glass(_ corner: Double = Kit.Corner.panel) -> some View { background { GlassBack(corner: corner, kind: .panel) } }

    /// On glass that hides what is under it, for cards drawn over the window.
    func floatingGlass(_ corner: Double = Kit.Corner.panel) -> some View {
        background { GlassBack(corner: corner, kind: .floating).shadow(color: .black.opacity(0.35), radius: 24, y: 10) }
    }

    /// For a sheet or a popover, which macOS draws in a window of its own: the same dark glass, and the kit's buttons and boxes.
    func kitSheet() -> some View {
        foregroundStyle(.white).buttonStyle(.pill).textFieldStyle(.kitBox).presentationBackground { SheetBack() }
    }

    /// A lighter piece on a panel: a card, a field, a tile.
    func plate(_ corner: Double = Kit.Corner.tile, on: Bool = false) -> some View {
        background(on ? Kit.on : Kit.fill, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

}

extension ShapeStyle where Self == Color {
    /// Words that matter less, in place of `.secondary`, which is too faint to read on glass.
    static var quiet: Color { Kit.quiet }
}

// MARK: Words

/// A room's name, big and thin.
struct RoomTitle: View {
    let text: String
    @Environment(\.fit) private var fit

    init(_ text: String) { self.text = text }

    var body: some View {
        let size = 40 * max(fit, 0.7)
        Text(text).font(.system(size: size, weight: .light)).tracking(-0.02 * size).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
}

/// Small spaced capitals, for what a number or a group is.
struct KitLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text.uppercased()).font(.kit(.label)).tracking(1.5).foregroundStyle(.quiet).lineLimit(1).accessibilityLabel(text) }
}

// MARK: Pills and buttons

/// A capsule to press. Filled a little more while it's on.
struct PillStyle: ButtonStyle {
    var on = false
    var tint: Color?
    /// White, for the one thing a sheet is for.
    var main = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, on: on, tint: main ? .white : tint, main: main) }

    private struct Face: View {
        let configuration: Configuration, on: Bool, tint: Color?, main: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var controls
        @Environment(\.accessibilityReduceMotion) private var still
        @Environment(\.onIcy) private var icy

        var body: some View {
            let small = controls == .small || controls == .mini, large = controls == .large
            configuration.label.font(.system(size: small ? 11.5 : large ? 14 : 12, weight: .medium)).lineLimit(1).foregroundStyle(main ? Color(hex: 0x1a1c22) : .white)
                .padding(.horizontal, small ? 10 : large ? 16 : 12).frame(height: small ? 24 : large ? 34 : 28)
                .background(tint ?? Kit.button(on: on, over: over, icy: icy), in: Capsule())
                .overlay(Capsule().strokeBorder(on ? .white.opacity(0.55) : Kit.line))
                .contentShape(Capsule())
                .opacity(enabled ? configuration.isPressed ? 0.8 : 1 : 0.45)
                .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
                .animation(Kit.quick, value: configuration.isPressed)
                .onHover { over = $0 }
        }
    }
}

extension ButtonStyle where Self == PillStyle {
    static var pill: PillStyle { PillStyle() }
    static var pillMain: PillStyle { PillStyle(main: true) }
    static func pill(on: Bool) -> PillStyle { PillStyle(on: on) }
    static func pill(tint: Color) -> PillStyle { PillStyle(tint: tint) }
}

/// Words to click, underlined. The blue of a standard link can't be read on glass.
struct LinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.underline(color: .white.opacity(0.5)).foregroundStyle(.white.opacity(configuration.isPressed ? 0.7 : 1)).contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == LinkStyle { static var kitLink: LinkStyle { LinkStyle() } }

/// The look of a pill, for a menu or a picker, which draw themselves.
struct PillFace<Content: View>: View {
    var arrow = true
    @ViewBuilder let content: Content
    @State private var over = false

    var body: some View {
        HStack(spacing: 6) {
            content
            if arrow { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.8) }
        }
        .font(.system(size: 12, weight: .medium)).lineLimit(1)
        .padding(.horizontal, 12).frame(height: 28)
        .background(over ? .white.opacity(0.19) : Kit.fill, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line))
        .contentShape(Capsule())
        .onHover { over = $0 }
    }
}

/// A menu that looks like a pill.
struct PillMenu<Items: View, Face: View>: View {
    var arrow = true
    @ViewBuilder let items: Items
    @ViewBuilder let face: Face

    var body: some View {
        Menu { items } label: { PillFace(arrow: arrow) { face } }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}

/// A round button with only a picture.
struct RoundStyle: ButtonStyle {
    var size = 28.0
    var on = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, size: size, on: on) }

    private struct Face: View {
        let configuration: Configuration, size: Double, on: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.onIcy) private var icy
        @Environment(\.accessibilityReduceMotion) private var still

        var body: some View {
            configuration.label.font(.system(size: size * 0.43, weight: .medium)).frame(width: size, height: size)
                .background(Kit.button(on: on, over: over, icy: icy), in: Circle()).overlay(Circle().strokeBorder(Kit.line))
                .contentShape(Circle())
                .opacity(enabled ? configuration.isPressed ? 0.8 : 1 : 0.45)
                .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
                .animation(Kit.quick, value: configuration.isPressed)
                .onHover { over = $0 }
        }
    }
}

extension ButtonStyle where Self == RoundStyle {
    static var round: RoundStyle { RoundStyle() }
    static func round(_ size: Double) -> RoundStyle { RoundStyle(size: size) }
}

/// A few choices, one picked, in a capsule. Too narrow for the words, they are icons, and each says its name under the mouse.
struct KitTabs<Tag: Hashable>: View {
    let tabs: [(tag: Tag, name: String, icon: String)]
    @Binding var picked: Tag

    var body: some View {
        // Smaller words first, then icons with the picked one's name, then only icons. Nothing is ever cut off.
        ViewThatFits(in: .horizontal) {
            row(12, 11)
            row(11.5, 7)
            row(11.5, 8, words: { $0 == picked })
            row(11.5, 8, words: { _ in false })
            row(11.5, 4, words: { _ in false })
        }
    }

    private func row(_ size: Double, _ side: Double, words: ((Tag) -> Bool)? = nil) -> some View {
        HStack(spacing: 1) {
            ForEach(tabs, id: \.tag) { tab in
                let on = tab.tag == picked
                Button { picked = tab.tag } label: {
                    HStack(spacing: 5) {
                        if words != nil { Image(systemName: tab.icon).frame(minWidth: 16) }
                        if words?(tab.tag) != false { Text(tab.name).lineLimit(1) }
                    }
                        .font(.system(size: size, weight: .medium)).fixedSize()
                        .padding(.horizontal, side).frame(height: 26)
                        .background(.white.opacity(on ? 0.26 : 0), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false).modifier(TabName(name: words?(tab.tag) == false ? tab.name : nil))
                .accessibilityLabel(tab.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(.black.opacity(0.18), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.16)).allowsHitTesting(false))
    }
}

/// A tab's name under the mouse, where the tab doesn't show it.
private struct TabName: ViewModifier {
    let name: String?

    func body(content: Content) -> some View { if let name { content.help(name) } else { content } }
}

/// A small button that keeps its words while they fit, and is its icon when they don't. Put a few in a `ViewThatFits`, or one `ShortRow`.
struct ShortLabel: View {
    let name: String, icon: String
    var words = true

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            if words { Text(name) }
        }
        .fixedSize().accessibilityLabel(name)
    }
}

/// Where to type, with what it's for in front.
struct KitField: ViewModifier {
    var icon: String?

    func body(content: Content) -> some View {
        HStack(spacing: 7) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(.quiet) }
            content.textFieldStyle(.plain).font(.kit(.body))
        }
        .padding(.horizontal, 12).frame(height: 30)
        .background(.black.opacity(0.18), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
    }
}

extension View {
    func kitField(_ icon: String? = nil) -> some View { modifier(KitField(icon: icon)) }
}

/// A box to type in, in a form or a list.
struct KitBoxStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return configuration.textFieldStyle(.plain).padding(.horizontal, 9).padding(.vertical, 5)
            .background(.black.opacity(0.2), in: shape).overlay(shape.strokeBorder(Kit.line).allowsHitTesting(false))
    }
}

extension TextFieldStyle where Self == KitBoxStyle {
    static var kitBox: KitBoxStyle { KitBoxStyle() }
}

/// A thin line between groups on a panel.
struct KitLine: View {
    var body: some View { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
}

/// How many there are.
struct CountPill: View {
    let count: Int
    init(_ count: Int) { self.count = count }

    var body: some View { Text("\(count)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.quiet) }
}

/// Sits in the corner of a picture. Flat and dark, never glass, so a picture is never blurred or tinted.
struct CornerPill: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.kit(.tag)).monospacedDigit().lineLimit(1).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 2.5)
            .background(.black.opacity(0.58), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line))
    }
}
