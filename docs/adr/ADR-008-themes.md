# ADR-008: Themes

- **Status:** Accepted
- **Date:** 2026-12-02
- **Amends:** ADR-006 (one palette), ADR-007 (themes rejected for v1)

## Context

Bear's themes are among the things its users praise most, and its most common theme complaints are
that the good ones are paid, that there is no custom accent, and that there is no true black for
OLED screens. Shuin's Mac app briefly switched to ADR-006's warm paper palette and lost the neutral,
system-accent look its users had chosen, so one fixed palette does not suit everyone.

## Decision

- **A small, curated set of free presets**, each with light and dark: Default, Paper, Graphite,
  Contrast (pure white and pure black), Nord, Solarized and Forest. They are data in
  `ShuinCore.Themes` (sRGB hex per appearance), so both apps draw the same colours.
- **A theme sets surfaces always** (sidebar, list, editor, divider) and optionally text tones, accent
  and link. A nil colour is the platform's own: Default keeps the Mac's label colours and system
  accent, the look before this ADR. Two flags say whether tags and list markers take the accent.
- **One custom accent** may override any theme's, for both appearances.
- **Per device**, like Appearance: `UserDefaults` on the Mac, `SharedPreferences` on Android. Not synced.
- **Defaults:** Default on the Mac, Paper on Android, so neither app changes look on upgrade. ADR-006's
  meaning of the accent still holds within each theme.
- On the Mac, SwiftUI reads the colours from an environment value set at each window root, and
  AppKit views refresh on a `shuinThemeChanged` notification; the editor takes a palette through
  `EditorController.apply(theme:accent:)`.

## Rejected

- **User theme files or CSS:** a format to support forever, and the sprawl users complain about in
  Obsidian. A token file may come later if people ask.
- **A theme per tag or per note:** colour would stop meaning anything.
- **Theme fonts:** typography stays in Editor settings.

## Consequences

Every new colour on either platform must come from the theme, not a literal. Android has to map
`ShuinTheme` onto its `ShuinColors` before it offers the choice.
