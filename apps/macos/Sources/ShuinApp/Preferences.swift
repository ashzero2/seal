import AppKit
import ShuinEditor

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static func saved() -> Appearance {
        UserDefaults.standard.string(forKey: "appearance").flatMap(Appearance.init(rawValue:)) ?? .system
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: "appearance") }

    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum TrashRetention: String, CaseIterable, Identifiable {
    case never, thirtyDays

    var id: String { rawValue }
    var label: String { self == .never ? "Never" : "After 30 days" }
    var days: Int? { self == .never ? nil : 30 }

    static func saved() -> TrashRetention {
        UserDefaults.standard.string(forKey: "trashRetention").flatMap(TrashRetention.init(rawValue:)) ?? .never
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: "trashRetention") }
}

extension LineSpacing {
    var label: String {
        switch self {
        case .tight: "Compact"
        case .normal: "Normal"
        case .relaxed: "Spacious"
        }
    }
}

extension EditorSettings {
    private enum Keys {
        static let font = "editorFont", size = "editorFontSize", width = "editorLineWidth"
        static let spacing = "editorLineSpacing", spelling = "editorChecksSpelling", smart = "editorSmartPunctuation"
        static let fontsMigrated = "editorFontSourceSansDefault"
        static let tagIcons = "editorShowsTagIcons"
    }

    static func saved() -> EditorSettings {
        let d = UserDefaults.standard
        var s = EditorSettings()
        // Before 0.2 System was the default and was saved with any change, so it wasn't a choice.
        if d.object(forKey: Keys.fontsMigrated) == nil {
            if d.string(forKey: Keys.font) == "system" { d.removeObject(forKey: Keys.font) }
            d.set(true, forKey: Keys.fontsMigrated)
        }
        switch d.string(forKey: Keys.font) {
        case "system": s.font = .system
        case "serif": s.font = .serif
        case "mono": s.font = .monospaced
        case let v? where v.hasPrefix("family:"): s.font = .family(String(v.dropFirst("family:".count)))
        default: s.font = .sourceSans
        }
        if d.object(forKey: Keys.size) != nil { s.size = min(28, max(12, CGFloat(d.double(forKey: Keys.size)))) }
        if d.object(forKey: Keys.width) != nil {
            s.lineWidth = min(1200, max(480, CGFloat(d.double(forKey: Keys.width))))
        }
        s.lineSpacing = d.string(forKey: Keys.spacing).flatMap(LineSpacing.init(rawValue:)) ?? .normal
        if d.object(forKey: Keys.spelling) != nil { s.checksSpelling = d.bool(forKey: Keys.spelling) }
        s.smartPunctuation = d.bool(forKey: Keys.smart)
        if d.object(forKey: Keys.tagIcons) != nil { s.showsTagIcons = d.bool(forKey: Keys.tagIcons) }
        return s
    }

    func save() {
        let d = UserDefaults.standard
        let name: String
        switch font {
        case .sourceSans: name = "sourceSans"
        case .system: name = "system"
        case .serif: name = "serif"
        case .monospaced: name = "mono"
        case .family(let family): name = "family:" + family
        }
        d.set(name, forKey: Keys.font)
        d.set(Double(size), forKey: Keys.size)
        d.set(Double(lineWidth), forKey: Keys.width)
        d.set(lineSpacing.rawValue, forKey: Keys.spacing)
        d.set(checksSpelling, forKey: Keys.spelling)
        d.set(smartPunctuation, forKey: Keys.smart)
        d.set(showsTagIcons, forKey: Keys.tagIcons)
    }
}
