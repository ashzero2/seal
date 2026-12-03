import Foundation

/// An sRGB colour for light and dark appearance, as 0xRRGGBB.
public struct ThemeColor: Equatable, Hashable, Sendable {
    public let light: UInt32
    public let dark: UInt32
    public init(_ light: UInt32, _ dark: UInt32) { self.light = light; self.dark = dark }
}

/// A colour theme shared by both apps (ADR-008). Surfaces are always set; a nil text, accent or link
/// colour means the platform's own (the Mac's label colours and system accent).
public struct ShuinTheme: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let sidebar: ThemeColor
    public let list: ThemeColor
    public let editor: ThemeColor
    public let divider: ThemeColor
    public let text: ThemeColor?
    public let secondaryText: ThemeColor?
    public let tertiaryText: ThemeColor?
    public let accent: ThemeColor?
    public let link: ThemeColor?
    /// Tag capsules and their text take the accent; otherwise they stay neutral.
    public let tintsTags: Bool
    /// Bullets and list numbers take the accent; otherwise they use the secondary text colour.
    public let tintsListMarkers: Bool
}

public enum Themes {
    /// Ids are stored per device, so never rename one.
    public static let all: [ShuinTheme] = [standard, paper, graphite, contrast, nord, solarized, forest]

    public static func theme(id: String) -> ShuinTheme { all.first { $0.id == id } ?? standard }

    public static let standard = ShuinTheme(
        id: "default", name: "Default",
        sidebar: .init(0xEEEEEF, 0x2A2A2C), list: .init(0xF7F7F7, 0x242425), editor: .init(0xFFFFFF, 0x1E1E1E),
        divider: .init(0xDEDEE0, 0x141415),
        text: nil, secondaryText: nil, tertiaryText: nil, accent: nil, link: nil,
        tintsTags: false, tintsListMarkers: true)

    /// ADR-006's warm paper and shuin red, Android's look.
    public static let paper = ShuinTheme(
        id: "paper", name: "Paper",
        sidebar: .init(0xEFEBE4, 0x201E1B), list: .init(0xF5F2EC, 0x1D1C19), editor: .init(0xFAF8F4, 0x1A1917),
        divider: .init(0xE2DCD2, 0x2B2925),
        text: .init(0x1D1B18, 0xECE8E1), secondaryText: .init(0x6F6A62, 0xA39D93),
        tertiaryText: .init(0xA39E94, 0x6D685F), accent: .init(0xB4412C, 0xE0705A), link: .init(0x8E3A26, 0xD9A58F),
        tintsTags: true, tintsListMarkers: false)

    public static let graphite = ShuinTheme(
        id: "graphite", name: "Graphite",
        sidebar: .init(0xE9EAEC, 0x1F2023), list: .init(0xF3F4F5, 0x1B1C1E), editor: .init(0xFBFBFC, 0x17181A),
        divider: .init(0xD9DBDF, 0x2A2C30),
        text: .init(0x1C1D20, 0xE6E7EA), secondaryText: .init(0x6B6E75, 0x9A9DA4),
        tertiaryText: .init(0xA0A3AA, 0x63666D), accent: .init(0x5C6470, 0xA7AFBC), link: .init(0x3F5F8A, 0x8FB0DA),
        tintsTags: false, tintsListMarkers: true)

    /// Pure white and pure black (OLED); the system accent.
    public static let contrast = ShuinTheme(
        id: "contrast", name: "Contrast",
        sidebar: .init(0xF2F2F4, 0x0B0B0C), list: .init(0xFAFAFA, 0x050505), editor: .init(0xFFFFFF, 0x000000),
        divider: .init(0xDCDCE0, 0x1C1C1E),
        text: .init(0x000000, 0xF5F5F7), secondaryText: .init(0x4A4A4F, 0xA1A1A6),
        tertiaryText: .init(0x8E8E93, 0x636366), accent: nil, link: nil,
        tintsTags: false, tintsListMarkers: true)

    public static let nord = ShuinTheme(
        id: "nord", name: "Nord",
        sidebar: .init(0xE5E9F0, 0x2B303B), list: .init(0xECEFF4, 0x2E3440), editor: .init(0xF6F8FB, 0x323946),
        divider: .init(0xD8DEE9, 0x3B4252),
        text: .init(0x2E3440, 0xECEFF4), secondaryText: .init(0x4C566A, 0xAEB6C4),
        tertiaryText: .init(0x8C96A8, 0x6C7689), accent: .init(0x5E81AC, 0x88C0D0), link: .init(0x5E81AC, 0x81A1C1),
        tintsTags: true, tintsListMarkers: true)

    public static let solarized = ShuinTheme(
        id: "solarized", name: "Solarized",
        sidebar: .init(0xEEE8D5, 0x00252F), list: .init(0xF6F0DD, 0x01313D), editor: .init(0xFDF6E3, 0x002B36),
        divider: .init(0xE2DBC3, 0x0D3D4A),
        text: .init(0x586E75, 0x93A1A1), secondaryText: .init(0x839496, 0x748A91),
        tertiaryText: .init(0xA9B4B1, 0x52666D), accent: .init(0x268BD2, 0x2AA0E8), link: .init(0x268BD2, 0x2AA0E8),
        tintsTags: true, tintsListMarkers: true)

    public static let forest = ShuinTheme(
        id: "forest", name: "Forest",
        sidebar: .init(0xEFEBD4, 0x232A2E), list: .init(0xF4F0D9, 0x293136), editor: .init(0xFDF6E3, 0x2D353B),
        divider: .init(0xE0DCC7, 0x3D484D),
        text: .init(0x5C6A72, 0xD3C6AA), secondaryText: .init(0x829181, 0x9DA9A0),
        tertiaryText: .init(0xA6B0A0, 0x7A8478), accent: .init(0x6F8F00, 0xA7C080), link: .init(0x3A94C5, 0x7FBBB3),
        tintsTags: true, tintsListMarkers: true)
}
