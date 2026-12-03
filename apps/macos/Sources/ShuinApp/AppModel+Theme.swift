import AppKit
import ShuinCore
import ShuinEditor

extension AppModel {
    private enum ThemeKeys {
        static let theme = "theme", accent = "accentColor"
    }

    var theme: ShuinTheme { Themes.theme(id: themeID) }

    static func savedTheme(_ defaults: UserDefaults) -> (id: String, accent: ThemeColor?) {
        let id = defaults.string(forKey: ThemeKeys.theme) ?? Themes.standard.id
        let accent = (defaults.object(forKey: ThemeKeys.accent) as? Int).map { ThemeColor(UInt32($0), UInt32($0)) }
        return (Themes.theme(id: id).id, accent)
    }

    func applyTheme() {
        defaults.set(themeID, forKey: ThemeKeys.theme)
        if let customAccent {
            defaults.set(Int(customAccent.light), forKey: ThemeKeys.accent)
        } else {
            defaults.removeObject(forKey: ThemeKeys.accent)
        }
        AppTheme.apply(theme, accent: customAccent)
        colors = ShuinColors(AppTheme.surfaces)
        activeEditor?.apply(theme: theme, accent: customAccent)
    }

    /// One colour for both appearances, from the colour well.
    func setCustomAccent(_ color: NSColor?) {
        guard let rgb = color?.usingColorSpace(.sRGB) else { customAccent = nil; return }
        let hex =
            UInt32((rgb.redComponent * 255).rounded()) << 16 | UInt32((rgb.greenComponent * 255).rounded()) << 8
            | UInt32((rgb.blueComponent * 255).rounded())
        customAccent = ThemeColor(hex, hex)
    }
}
