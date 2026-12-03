import AppKit
import ShuinCore
import ShuinEditor

extension SelfTest {
    static func themes(_ model: AppModel) async {
        step("themes")
        func hex(_ color: NSColor?, dark: Bool = false) -> UInt32? {
            var out: UInt32?
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                guard let c = color?.usingColorSpace(.sRGB) else { return }
                out =
                    UInt32((c.redComponent * 255).rounded()) << 16 | UInt32((c.greenComponent * 255).rounded()) << 8
                    | UInt32((c.blueComponent * 255).rounded())
            }
            return out
        }
        func foreground(_ line: String, at index: Int) -> NSColor? {
            MarkdownStyler.style(paragraph: line, fence: .none).attribute(
                .foregroundColor, at: index, effectiveRange: nil)
                as? NSColor
        }

        expect(Set(Themes.all.map(\.id)).count == Themes.all.count, "theme ids are unique")
        expect(Themes.theme(id: "gone").id == "default", "an unknown saved theme falls back to Default")
        expect(model.themeID == "default", "Default is the theme out of the box")
        expect(hex(.shuinEditor, dark: true) == 0x1E1E1E, "Default keeps the neutral editor surface")
        expect(foreground("plain", at: 0) == NSColor.labelColor, "Default text is the system label colour")

        let before = model.colors.key
        model.themeID = "paper"
        expect(model.colors.key != before, "a theme change reaches SwiftUI through the colours key")
        expect(
            hex(.shuinSidebar) == 0xEFEBE4 && hex(.shuinSidebar, dark: true) == 0x201E1B,
            "Paper's sidebar, light and dark")
        expect(hex(foreground("plain", at: 0)) == 0x1D1B18, "Paper's ink in the editor")
        expect(hex(foreground("x #idea", at: 3)) == 0xB4412C, "Paper tints tags with shuin red")
        expect(
            hex(model.activeEditor?.textView.insertionPointColor) == 0xB4412C,
            "the open editor's caret follows the theme")
        expect(model.defaults.string(forKey: "theme") == "paper", "the theme is saved")

        model.setCustomAccent(NSColor(srgbRed: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        expect(hex(foreground("x #idea", at: 3)) == 0x33994D, "a custom accent overrides the theme's")
        expect(
            AppModel.savedTheme(model.defaults).accent == ThemeColor(0x33994D, 0x33994D), "the custom accent is saved")
        model.customAccent = nil
        expect(hex(foreground("x #idea", at: 3)) == 0xB4412C, "clearing the custom accent restores the theme's")

        model.themeID = "nord"
        expect(hex(.shuinEditor, dark: true) == 0x323946, "Nord's dark editor surface")
        model.themeID = "default"
        expect(foreground("plain", at: 0) == NSColor.labelColor, "back to Default restores the system colours")
    }
}
