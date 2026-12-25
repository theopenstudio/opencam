import Foundation

/// Something to put over the picture while recording: a banner, a logo, a picture, or an overlay as large as the frame. Or a sound to play.
/// It is on nobody's recording. What was shown, and when, is saved with the take as ordinary layers.
package struct OnScreenItem: Codable, Equatable, Identifiable {
    package enum Kind: String, Codable, CaseIterable { case banner, logo, overlay, picture, sound }

    package var id = UUID().uuidString
    package var kind: Kind
    /// A banner's words. A `*word*` in stars has the second color.
    package var text = ""
    /// A picture's file, in the kit's folder, and what it is called.
    package var file: String?, name: String?
    /// How long it shows. nil: until it is hidden.
    package var seconds: Double?
    /// A sound's own: how loud, 0 to 1, and whether it starts again at its end. nil: all of it, and no.
    package var volume: Double?, repeats: Bool?

    package init(_ kind: Kind, text: String = "", file: String? = nil, name: String? = nil, seconds: Double? = nil) {
        (self.kind, self.text, self.file, self.name, self.seconds) = (kind, text, file, name, seconds)
    }

    package var label: String { kind == .banner ? text.replacingOccurrences(of: "*", with: "") : name ?? "Picture" }
}

/// Your banners, watermarks, backgrounds and pictures for the Studio, and how banners look. One for all projects.
package struct OnScreenKit: Codable, Equatable {
    package enum Corner: String, Codable, CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
        package var name: String { ["Top left", "Top right", "Bottom left", "Bottom right"][Self.allCases.firstIndex(of: self)!] }
    }

    package var items: [OnScreenItem] = []
    /// The banners' style, one of the caption styles, and its colors as `#RRGGBB`. nil: the style's own.
    package var style = "Clean", textColor: String?, accentColor: String?
    package var corner = Corner.topRight
    /// Where the watermark is when it isn't in a corner. `corner` then has the nearest one, for versions that only know those.
    package private(set) var middle: Spot?
    /// The watermark that was on, and the background, by id: they are there again the next time.
    package var logo: String?, background: String?
    /// The pictures to have behind the tiles. Not in `items`: an older version would take them for pictures to show.
    package var backgrounds: [OnScreenItem] = []

    /// Where the watermark can be.
    package enum Spot: String, Codable, CaseIterable {
        case topLeft, top, topRight, bottomLeft, bottom, bottomRight
        package var name: String {
            switch self {
            case .topLeft: "Top left"
            case .top: "Top middle"
            case .topRight: "Top right"
            case .bottomLeft: "Bottom left"
            case .bottom: "Bottom middle"
            case .bottomRight: "Bottom right"
            }
        }
        package var isTop: Bool { [.topLeft, .top, .topRight].contains(self) }
    }

    package var spot: Spot {
        get { middle ?? Spot(rawValue: corner.rawValue) ?? .topRight }
        set {
            corner = Corner(rawValue: newValue.rawValue) ?? (newValue.isTop ? .topRight : .bottomRight)
            middle = Corner(rawValue: newValue.rawValue) == nil ? newValue : nil
        }
    }

    package init() {}

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([OnScreenItem].self, forKey: .items) ?? []
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? "Clean"
        textColor = try c.decodeIfPresent(String.self, forKey: .textColor)
        accentColor = try c.decodeIfPresent(String.self, forKey: .accentColor)
        corner = try c.decodeIfPresent(Corner.self, forKey: .corner) ?? .topRight
        // One this version doesn't know is left out, and the rest is still read.
        middle = try? c.decodeIfPresent(Spot.self, forKey: .middle)
        logo = try? c.decodeIfPresent(String.self, forKey: .logo)
        background = try? c.decodeIfPresent(String.self, forKey: .background)
        backgrounds = (try? c.decodeIfPresent([OnScreenItem].self, forKey: .backgrounds)) ?? []
    }

    /// How it lies on the picture. The times and the file are filled in by who shows it.
    /// `shape`: how wide the watermark's picture is for its height, both as shares of the frame, so it sits right in its corner. nil: not known, and it is in the middle of its box.
    package func layer(_ item: OnScreenItem, shape: Double? = nil) -> Layer {
        var l = Layer(item.kind == .banner ? .caption : item.kind == .sound ? .sound : .picture, start: 0, end: 0)
        if item.kind == .sound {
            (l.name, l.volume) = (item.label, item.volume ?? 1)
            return l
        }
        l.enter = .fade
        switch item.kind {
        case .banner:
            (l.words, l.style, l.textColor, l.accentColor, l.enter) = (item.text, style, textColor, accentColor, .slide)
            l.box = .init(x: 0.1, y: 0.8, width: 0.8, height: 0.12)
        case .logo:
            let most = 0.12, edge = 0.03, w = min(most, most * (shape ?? 1)), h = min(most, most / (shape ?? 1))
            let x = switch spot {
            case .topLeft, .bottomLeft: edge
            case .top, .bottom: 0.5 - w / 2
            case .topRight, .bottomRight: 1 - edge - w
            }
            l.box = .init(x: x, y: spot.isTop ? edge : 1 - edge - h, width: w, height: h)
        case .overlay: l.box = .whole
        case .picture: l.box = .init(x: 0.15, y: 0.1, width: 0.7, height: 0.66)
        case .sound: break
        }
        if item.kind != .banner { l.name = item.label }
        return l
    }
}

extension Timeline {
    /// What was shown while recording, as layers. Doing it again adds nothing twice.
    package mutating func addShown(_ shown: [Layer]) {
        let there = Set((layers ?? []).map(\.id)), new = shown.filter { !there.contains($0.id) }
        if !new.isEmpty { layers = (layers ?? []) + new }
    }
}
