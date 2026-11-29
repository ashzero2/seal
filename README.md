# Seal

Open-source, self-hostable, tag-first markdown notes. A Bear-class experience on macOS and Android, with your own sync server.

> Status: the macOS app and the sync server work; the Android app is at the editor-spike stage.
> Decisions are recorded in [docs/adr/](docs/adr/).

## Layout

| Path | What |
|---|---|
| `docs/` | Plan, design notes, ADRs (`docs/adr/`) |
| `spec/openapi.yaml` | Sync protocol — the contract for all clients |
| `spec/fixtures/` | Shared test fixtures every client implementation must pass |
| `server/` | Go sync server (Phase 3) |
| `core/` | Shared Swift core: text rules, storage, sync (macOS and Android) |
| `apps/macos/` | SwiftUI + AppKit app (Phases 1–2) |
| `apps/android/` | Native Android app, Kotlin + Compose (Phase 4; editor spike so far) |
| `scripts/` | Repo tooling (fixture validation, etc.) |

## Server (Phase 3)

```sh
docker compose up -d --build        # http://localhost:8080, data in the `seal-data` volume
cd server && go test -race ./...    # includes validating every response against spec/openapi.yaml
cd server && go run ./cmd/seald     # run without Docker (SEAL_DB defaults to ./data/seal.db)
```

| Variable | Default | |
|---|---|---|
| `SEAL_ADDR` | `:8080` | listen address |
| `SEAL_DB` | `./data/seal.db` | SQLite file (created `0600`) |
| `SEAL_REGISTRATION` | `first` | `first` = only the first account, `open`, or `closed` |
| `SEAL_MAX_BODY_BYTES` | `5242880` | per-note body limit |

Put it behind a TLS-terminating reverse proxy for anything beyond localhost: the server speaks plain
HTTP and bearer tokens must not cross the network unencrypted. Login rate limiting keys on the
socket address, so behind a proxy all clients currently share one limit.

## macOS app (Phase 2, in progress)

```sh
cd apps/macos
swift run -c release SealApp --demo               # 3-column shell on in-memory demo notes
swift run -c release SealApp                      # your notes (~/Library/Application Support/Seal/seal.db)
swift run SealApp --demo --selftest               # drive the model through the main flows
SEAL_SERVER_BIN=/path/to/seald swift run SealApp --demo --selftest   # ...including sign-in and sync
swift run SealApp --demo --snapshot out.png       # render the window to a PNG
```

## macOS editor spike (Phase 1)

```sh
cd apps/macos
swift run -c release SealSpike                     # open the editor on a generated ~5k-word note
swift run -c release SealSpike --file note.md      # or your own markdown
swift run -c release SealSpike --snapshot out.png  # render to PNG and exit (--light / --dark)
swift run -c release SealSpike --bench             # time keystrokes on the 5k-word note
```

## Shared core (`core/`, used by macOS and Android)

```sh
cd core
swift run SealFixtureCheck                         # shared fixtures against SealCore
swift run -c release SealStoreCheck                # SealStore behaviour, sync rules + 10k-note perf budgets
swift run SealSyncCheck                            # two simulated devices syncing via the real Go server (needs Go)
```

For Android, `apps/android/swift/build.sh` cross-compiles the core with the swift.org toolchain and
the Swift SDK for Android; `jni.sh` builds the library the Android app loads.

## Sync

Sync is pull-then-push against the server in `server/`. The client never loses an edit:

| Situation | Result |
|---|---|
| Both devices edited different words | merged automatically (`spec/RULES.md` section 5) |
| Both edited the same words | server version stays; yours is saved as a *Conflicted copy* note |
| One device deleted, the other edited | the edit wins and the note comes back |
| Server unreachable / signed out | edits stay queued; nothing is touched |
| Server lost a note | the client recreates it |

The engine is `Sources/SealSync` (HTTP + orchestration); every decision lives in
`SealStore/NoteStore+Sync.swift`, applied atomically per page of changes.

In the app, click the cloud icon in the toolbar to sign in (or create the first account on your
server). Your token is kept in the macOS Keychain. It syncs at launch, when you switch back to the
app, every minute, and a couple of seconds after you stop editing. If a sync changes the note you
are typing in, the editor takes the change in place (caret kept) and your keystrokes are merged,
never overwritten.

## Contributing to the spec

Tag parsing, title and preview rules are defined in [`spec/RULES.md`](spec/RULES.md) and pinned by
the fixtures in `spec/fixtures/`. If you change a rule, change the fixtures in the same PR.

Validate locally:

```sh
python3 scripts/validate_fixtures.py
npx @redocly/cli@1 lint spec/openapi.yaml
```
