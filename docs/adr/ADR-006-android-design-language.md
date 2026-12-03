# ADR-006: Android design language

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The first Android build used stock Material 3 with the Mac's system palette: Roboto, a default blue
accent and flat grey surfaces. It worked but had no identity. Early direction mocks went the other
way, skinning the app with decoration (gradient buttons, offset shadows, a colour on every element)
and read as generic. The best notes apps (Bear, iA Writer, Things, Apple Notes, Craft) share a few
traits: neutral surfaces, one accent with one meaning, hierarchy from type rather than containers,
capture in one tap, silent sync, and states written in plain words.

## Decision

- **Colour:** warm paper neutrals (light `#FAF8F4`, dark `#1A1917`) with three text tones. The shuin
  red accent (`#B4412C`, dark `#E0705A`) marks only tags, the caret and selection, the new-note button
  and destructive actions. Checkboxes, bullets and list markers stay neutral. Tokens live in
  `ui/theme/Color.kt` and the editor's `EditorTheme`.
- **Type:** one family, Source Sans 3 (OFL), bundled as six static TTFs in `res/font` with the licence
  in `assets/licenses`. Hierarchy comes from weight and tone. Sizes run about 1sp larger than Roboto
  would, because Source Sans sets small.
- **List:** sections as in Apple Notes (Pinned, then Today, Yesterday, Previous 7 Days, Previous 30 Days,
  then months), a time or date right-aligned on the title line, a two-line preview, hairline rules, no
  cards. Search is always visible. Swipe right pins (or restores in the Trash) and swipe left trashes
  (or deletes, with a confirm). Long press keeps the menu.
- **Drawer:** a brand mark, the smart lists, the tag tree with a red `#` instead of an icon, Trash last,
  and a single sync line with a status dot that speaks up only when something is wrong.
- **Empty states:** text only, each saying what fills that place.

## Rejected

- **Serif display faces or a monospace-everywhere look:** these are personality used as decoration.
  Literata, a reading serif for note text, may return later as a setting.
- **Dynamic colour:** it would erase the identity this ADR sets.
- **Tag chips on list rows:** they are noise for scanning, and previews strip tags (RULES.md §3).

## Consequences

The APK grows by about 1 MB of fonts. Every new screen draws from the tokens, and colour stays
semantic. The Mac app keeps its own palette until a matching pass is decided.
