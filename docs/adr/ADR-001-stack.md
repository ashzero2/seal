# ADR-001: Technology stack

- **Status:** Accepted; Android rows superseded by ADR-004 (native Android sharing the Swift core)
- **Date:** 2026-11-27

## Context

Shuin needs Bear-level editing quality on macOS, a first-class Android app, and a self-hostable sync
server. The editor is the product, so native text-editing quality outweighs code sharing.

## Decision

| Layer | Choice |
|---|---|
| macOS shell | SwiftUI (`NavigationSplitView`, `.toolbar`, `.glassEffect`) |
| macOS editor | AppKit `NSTextView` on TextKit 2 via `NSViewRepresentable` |
| macOS storage | GRDB.swift + SQLite FTS5 |
| Android | Expo (React Native New Architecture), Expo Router |
| Android editor | `@expensify/react-native-live-markdown`; fallback CodeMirror 6 in a WebView |
| Android storage | expo-sqlite + FTS5 |
| Server | Go + SQLite (Postgres optional), single static binary / Docker image |
| Crypto (v0.2) | libsodium |

Tag parsing, title extraction and preview generation are implemented separately in Swift and
TypeScript and held together by shared fixtures (`spec/fixtures/`, rules in `spec/RULES.md`), run
in CI by both clients.

## Rejected

- **GPUI** — no native glass or controls.
- **Flutter / Compose Desktop** — emulated glass, weak text editing.
- **Tauri / Electron** — blur-only "glass" (private API), heavier runtime.
- **Mac Catalyst** — iPad feel.

## Consequences

- Two native codebases; v1 scope must stay small. Expo gives a path to iOS later.
- Editor risk is front-loaded into the Phase 1 spike. Fallback: CodeMirror 6 in `WKWebView` behind
  the same editor interface.
- Logic drift between Swift and TS is a standing risk, mitigated by fixtures.
- Only public SwiftUI/AppKit glass APIs are used (App Store safe).
