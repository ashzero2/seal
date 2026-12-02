# Seal

Open-source, self-hostable, tag-first markdown notes. A Bear-class experience on macOS and Android, with your own sync server.

> Status: the macOS app, the Android app and the sync server work and sync with each other; pre-1.0.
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

### On your own server (VPS)

You need a Debian or Ubuntu server and a domain (or subdomain) whose DNS **A record** points at it.
Then, on the server:

```sh
curl -fsSL https://raw.githubusercontent.com/ashzero2/seal/main/deploy/get.sh | sudo bash
```

It asks for the domain and whether to back up nightly, then installs Docker, gets an HTTPS
certificate (Caddy), and starts Seal. Sign in from the apps with `https://your-domain` and choose
**Create Account** the first time; only that first account can sign up. Afterwards:

| Command | |
|---|---|
| `seal status` | is it up, latest backup |
| `seal update` | back up, pull the latest Seal, restart |
| `seal backup` | copy the database now (safe while running; the last 14 are kept in `/opt/seal/deploy/backups`) |
| `seal restore <file>` | put a backup back (backs up the current state first) |
| `seal accounts open\|first\|closed` | who may create accounts |
| `seal logs` | follow the logs |

### Locally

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
| `SEAL_TRUST_PROXY` | unset | `1` behind a reverse proxy that appends `X-Forwarded-For` (the deploy kit sets it) |

Put it behind a TLS-terminating reverse proxy for anything beyond localhost: the server speaks plain
HTTP and bearer tokens must not cross the network unencrypted. Only set `SEAL_TRUST_PROXY` when
something in front of the server appends the client address, or clients could spoof it.

## macOS app (Phase 2, in progress)

Needs macOS 15 or later. Install or update it from the latest release with:

```sh
curl -fsSL https://raw.githubusercontent.com/ashzero2/seal/main/deploy/mac.sh | bash
```

Downloaded this way the app isn't quarantined, so macOS opens it without the Privacy & Security
step that an un-notarized browser download needs. Settings (Cmd-,) covers appearance, the editor's
font and spacing, sync, and exporting every note as a zip of Markdown files.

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

## Releases

Push a tag and [`release.yml`](.github/workflows/release.yml) does the rest. It runs every CI check,
builds a universal `Seal-<version>.dmg` and a signed `Seal-<version>.apk`, and publishes them to
GitHub Releases with `SHA256SUMS.txt` and notes built from the commit subjects.

```sh
git tag -a v0.2.0 -m "Short headline" -m "A paragraph of highlights for the top of the notes."
git push origin v0.2.0               # or v0.2.0-beta.1 for a pre-release
```

- **Tags** are `vMAJOR.MINOR.PATCH`, optionally `-alpha.N`, `-beta.N` or `-rc.N` (N up to 32).
  [`scripts/version.sh`](scripts/version.sh) turns them into the app versions, and Android's
  version code always increases from alpha to beta to rc to final.
- **Notes** come from [`scripts/release-notes.sh`](scripts/release-notes.sh). Preview them with
  `scripts/release-notes.sh v0.2.0` after tagging locally.
- **Android signing** needs four repository secrets: `ANDROID_KEYSTORE_BASE64`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. Without them the
  release fails rather than ship an APK that can't update the last one. Keep the keystore backed up.
- **macOS** builds are ad-hoc signed. Add `MACOS_CERTIFICATE_P12`, `MACOS_CERTIFICATE_PASSWORD`,
  `MACOS_SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` to sign with a
  Developer ID and notarize. The notes then drop the first-launch step.
- **Local packaging**: `apps/macos/scripts/package.sh 0.2.0 dist` builds `Seal.app` and the DMG for
  this Mac's architecture (`ARCHS="arm64 x86_64"` needs full Xcode).

## Contributing to the spec

Tag parsing, title and preview rules are defined in [`spec/RULES.md`](spec/RULES.md) and pinned by
the fixtures in `spec/fixtures/`. If you change a rule, change the fixtures in the same PR.

Validate locally:

```sh
python3 scripts/validate_fixtures.py
npx @redocly/cli@1 lint spec/openapi.yaml
```
