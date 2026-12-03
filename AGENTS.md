# AGENTS.md

Shuin: self-hostable, tag-first markdown notes. Bear-class macOS app, native Android app, Go sync server.

## Architecture (binding decisions)
- `spec/` is the source of truth. `RULES.md` defines tags, title, preview, todo, fences, merge and
  formatting commands; `openapi.yaml` is the sync contract. Change behaviour there first, add a
  fixture in `spec/fixtures/`, then make every implementation pass, all in the same commit.
- Sync is revision-based and server-authoritative: `base_rev` on push, `409` on conflict, 3-way
  merge on the client, never drop an edit (conflicted copy instead). The server stores `body` as
  opaque text; title, tags and preview are derived on each client.
- Swift targets, dependencies only point down this list. The first three are the shared core
  (`core/Package.swift`, also built for Android); the rest are the macOS app (`apps/macos/Package.swift`):
  - `ShuinCore`: pure Foundation text rules (`TextRules`, `TextFormat`, `TextMerge`, `Fence`) and
    `MarkdownSyntax`, which parses a line into `LineSyntax` for every editor. No AppKit, no I/O.
  - `ShuinStore`: GRDB + FTS5 persistence and every merge/apply decision. Depends on `ShuinCore` only.
  - `ShuinSync`: HTTP client and sync engine; moves data, decides nothing. Depends on `ShuinStore`.
  - `ShuinEditor`: AppKit/TextKit 2 editor. Depends on `ShuinCore` only; knows nothing about notes or storage.
  - `ShuinApp`: SwiftUI + AppKit shell. `AppModel` is the single owner of app state; views read it.
- The window is AppKit (`MainWindow.swift`, `NSSplitViewController` hosting SwiftUI columns).
  Do not reintroduce `NavigationSplitView`.
- Editor text is plain markdown in storage. What is syntax is decided once, per line, by
  `MarkdownSyntax` in `ShuinCore`; editors only draw it. On the Mac `MarkdownStyler` hides syntax with
  zero-width kerning and `DecorationLayoutFragment` redraws it. Never mutate text to style it.
- Sync state is bound to one server account (`user_id`); a library bound elsewhere never syncs
  until the user picks upload or start fresh at sign-in. Note flags merge per field against their base.
- Android (`apps/android/`, ADR-004): Kotlin + Compose shell, `EditText` editor whose style spans live
  in a mirror shown via a `TransformationMethod` (never in the Editable), hidden syntax squashed with
  `textScaleX = 0` (no `ReplacementSpan`). Kotlin calls the shared Swift core through JNI
  (`apps/android/swift`, `app.shuin.core.ShuinCore`); `LineSyntaxDecoder` draws its `LineSyntax`.
- Android modules (ADR-005): `:bridge` (JNI facade + `libShuinJNI.so`) ← `:editor` ← `:app`. In `:app`,
  `data` holds repositories (all store calls off the main thread; a `changes` flow tells readers to
  re-query) and `ui/<screen>` holds a stateless screen plus a `ViewModel` with one `StateFlow` UI
  state. Manual DI in `AppContainer`, Navigation 3, Shuin tokens in `ui/theme` (no dynamic colour),
  Material Symbols as vector drawables, all user-facing text in `strings.xml`.
- Android look (ADR-006): paper neutrals, Source Sans 3 only, shuin red solely for tags, caret, the
  new-note button and destructive actions; hierarchy by type, not cards; empty states are words.
- Themes (ADR-008): presets live in `ShuinCore.Themes` for both apps, plus a custom accent, per device;
  a nil colour is the platform's own. The Mac defaults to Default (system colours), Android to Paper.
- Name (ADR-009): the project was Seal until v0.2; "Seal" may appear only in the one-time migration code.
- Settings (ADR-007): one short set on both apps (appearance, editor, sync, data); Source Sans 3 is the
  editor default everywhere; export names and Trash purging live in the shared core. Mac needs macOS 15.
- Server (`server/`): `cmd/shuind` entry point, `internal/{api,auth,config,store}`. Handlers stay
  thin; SQL lives in `internal/store`. `deploy/` is the self-host kit: `get.sh` bootstraps, `shuin`
  manages (install, update, backup via `shuind backup`, restore); Caddy terminates TLS.
- New decisions that change any of the above get an ADR in `docs/adr/ADR-NNN-title.md`
  (Context, Decision, Rejected, Consequences, max one page) and a one-line update here.

## Code style
- Swift: `swift format` with the repo `.swift-format` (4 spaces, 120 columns). Go: `gofmt`.
  Format only the files you touch; no drive-by reformatting in feature commits.
- Comments only where code is critical or surprising: a platform quirk, a spec rule, a
  non-obvious invariant. One line, saying *why*. No doc comments that restate a name or signature,
  no narration, no commented-out code, no `// MARK` for files under ~150 lines.
- Prefer small files with one responsibility; split a type when it passes ~400 lines.
- Name things for what they are (`fenceRole`, not `getInfo`). No abbreviations except UTF-16, URL, ID.
- Swift 6 language mode in `ShuinCore`, `ShuinStore`, `ShuinSync`; AppKit targets stay on Swift 5 mode.
- `@State` and other Xcode-only macro plugins are unavailable (Command Line Tools only): hold view
  state in `AppModel` or an AppKit view. `@Observable` works.
- No new dependencies without an ADR.

## Testing (no Xcode, so no XCTest: checks are executables)
```sh
python3 scripts/validate_fixtures.py                 # fixture schema
cd core && swift run ShuinFixtureCheck                # ShuinCore against spec/fixtures
cd core && swift run -c release ShuinStoreCheck       # store, smart views, perf budgets
cd core && swift run ShuinSyncCheck                   # two devices against the real Go server
cd apps/macos && swift run ShuinApp --demo --selftest # app, editor, window shell (must exit 0)
cd apps/macos && SHUIN_DRIVE=all swift run ShuinApp --demo --drive /tmp/out   # types into the real window, saves screenshots
cd server && gofmt -l . && go vet ./... && go test -race ./...
apps/android/swift/run-on-device.sh "$(apps/android/swift/build.sh core ShuinFixtureCheck | tail -1)" \
    --push spec/fixtures -- /data/local/tmp/shuin/fixtures    # the same fixtures on an Android device
apps/android/swift/jni.sh && cd apps/android && ./gradlew :app:testDebugUnitTest :app:lintDebug :editor:lintDebug :app:assembleRelease
```
- Android: no lint errors, no Kotlin warnings; check the release (minified) build on a device or emulator.
- Every bug fix adds a check that fails without the fix. Behaviour defined in `spec/` gets a fixture.
- UI changes: run `--drive` or `--snapshot` and look at the image before calling it done.

## Workflow
- Read the relevant `spec/RULES.md` section and target before editing.
- Keep commits focused: conventional subject (`feat(editor): …`, `fix(server): …`), body of two
  lines or fewer, no co-author trailers. Commit only when asked.
- `docs/` is local-only (gitignored) except `docs/adr/`, which is committed. `.cide_bin` is not ours.
- Never commit secrets, `.env`, databases, or `.build/`.
- Releases: push a `vX.Y.Z[-beta.N]` tag; `release.yml` runs CI, then ships the DMG and APK with
  generated notes (README "Releases"). The Android release key lives only in repository secrets.
