# ADR-004: Native Android app sharing the Swift core

- **Status:** Accepted (supersedes the Android rows of ADR-001)
- **Date:** 2026-11-29

## Context

ADR-001 chose Expo/React Native for Android, mainly as a cheap path to iOS, with the text rules, merge
and sync decisions re-implemented in TypeScript. Since then: the app is Android-only for now; the
mobile editor must match the Mac (markers hidden off the caret, tag pills, tappable checkboxes); and
the priorities are one source of truth, editor quality and UI polish. Swift 6.3 ships an official
Android SDK with Foundation, GRDB 7.10 supports Android, and `swift-java` generates Kotlin-callable
JNI bindings.

## Decision

- **Android app in Kotlin + Jetpack Compose** (`apps/android/`), in Shuin's own look, with drawer,
  note list and editor screens.
- **Editor: platform `EditText` hosted in Compose**, styled only by spans. Style spans live in a mirror
  shown through a `TransformationMethod`, never in the Editable (see the Spike 2 notes). Compose's text
  field lacks custom drawing and struggles with long text.
- **Shared core in Swift:** `ShuinCore`, `ShuinStore` (GRDB, bundled SQLite with FTS5) and the sync
  engine compile for Android and are called from Kotlin. Kotlin owns UI only. The shared targets live
  in the top-level `core/` package, which both apps depend on.
- **JNI: a narrow, hand-written facade** (`apps/android/swift/Sources/ShuinJNI`): a few coarse calls,
  stores held as opaque handles, records as JSON, the per-keystroke line syntax as an int array.
- **Sync on mobile:** long-poll the changes feed while open (spec change), sync on launch, return and
  after edits, and push pending edits from a WorkManager job when backgrounded.
- Gate: Spike 1 (Swift core on a device: fixtures, store checks, sync round-trip, APK < 60 MB, cold
  start cost) must pass before the app shell is built.

## Rejected

- **Expo / React Native**: needs a TypeScript port of every rule and decision (drift risk), and no RN
  editor found can hide markers. Its iOS advantage is weak once the core is Swift.
- **Kotlin port of the core**: simplest build, but two implementations of every rule.
- **Rust core via UniFFI**: mature, but replaces a working Swift core.
- **Compose `BasicTextField` editor**: see above; revisit when it gains custom drawing.
- **`swift-java` generated bindings (for now)**: pre-1.0 (0.7.0), and its runtime library must be built
  with JDK 25 and published to a local Maven repo on every build machine. Revisit at 1.0 or once
  SwiftKitCore is on Maven Central.

## Consequences

- APK grows by the Swift runtime and Foundation/ICU (~30 MB per ABI until `ShuinCore` moves to
  `FoundationEssentials`). F-Droid builds with a Swift toolchain are unproven.
- Platform-neutral line styling moves from `ShuinEditor` into `ShuinCore` so both editors render the
  same ranges.
- A native iOS app later reuses the whole Swift core and needs only a UIKit editor port.
