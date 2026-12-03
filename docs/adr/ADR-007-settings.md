# ADR-007: Settings

- **Status:** Accepted
- **Date:** 2026-11-30

## Context

The Mac app's Settings held only editor typography, and as the app's only SwiftUI scene it opened at
every launch. Android had none. Competitors split two ways: Bear, iA Writer and Apple Notes keep a
short list, while Obsidian's sprawl is the most common complaint in forums. Users ask most for
typography, a theme choice and getting their notes out. Apple's HIG also says sort order and pane
toggles belong in the view they affect, not in Settings.

## Decision

- **One set on both platforms**, about a dozen items: Appearance (system, light, dark); Editor (font,
  text size, line spacing, spelling, plus smart punctuation and line width on the Mac only); Sync
  (account, pause on this device, sync now); Data (empty Trash after 30 days or never, export all).
- **Source Sans 3 is the editor's default font on both platforms.** The Mac bundles the same TTFs as
  Android (`ShuinEditor/Fonts`), and `package.sh` copies the SwiftPM resource bundles into the app.
- **Export** writes a zip with a `Shuin Notes` folder of `.md` files, one per note outside Trash. File
  names follow `spec/RULES.md` section 7, implemented once in `ShuinCore.ExportNames` and reached by
  both apps through `NoteStore.exportNotes()`.
- **Empty Trash after 30 days** uses `NoteStore.purgeTrash(trashedBefore:)`, which deletes as Empty
  Trash does (synced notes become tombstones). It runs at launch and on each return to the app, and
  the default is Never, so nothing is deleted without being asked.
- **Pause sync** is per device: edits keep queueing locally and go out when sync resumes.
- **The Mac app requires macOS 15**, for `defaultLaunchBehavior(.suppressed)`, which stops Settings
  opening at launch.
- Storage is `UserDefaults` on the Mac and `SharedPreferences` on Android; no new dependencies.

## Rejected

- **Themes, accent colours, custom CSS, a shortcut editor:** too much for v1; macOS already
  customises shortcuts in System Settings.
- **"New notes start with the current tag":** one behaviour (an empty note) instead of a setting.
- **Closing the Settings window after launch on macOS 14:** it would flash on screen every time.

## Consequences

- macOS 14 users stay on 0.1.x.
- Each new setting needs a real reason; the list is meant to stay short.
