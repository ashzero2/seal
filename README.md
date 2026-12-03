# Shuin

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
curl -fsSL https://raw.githubusercontent.com/ashzero2/shuin/main/deploy/get.sh | sudo bash
```

It asks for the domain and whether to back up nightly, then installs Docker, gets an HTTPS
certificate (Caddy), and starts Shuin. Sign in from the apps with `https://your-domain` and choose
**Create Account** the first time; only that first account can sign up. Afterwards:

| Command | |
|---|---|
| `shuin status` | is it up, latest backup |
| `shuin update` | back up, pull the latest Shuin, restart |
| `shuin backup` | copy the database now (safe while running; the last 14 are kept in `/opt/shuin/deploy/backups`) |
| `shuin restore <file>` | put a backup back (backs up the current state first) |
| `shuin accounts open\|first\|closed` | who may create accounts |
| `shuin logs` | follow the logs |

### Coming from Seal

Shuin was called Seal until v0.2 ([ADR-009](docs/adr/ADR-009-rename-to-shuin.md)). Existing installs move across:

- **Server:** run `sudo /opt/seal/deploy/shuin update` (or the `get.sh` line above). It copies the
  notes, accounts and certificates into Shuin's volumes and renames the settings and backups. The old
  `seal_*` volumes stay until you remove them.
- **Mac:** install Shuin (the `mac.sh` line in the release notes removes Seal.app). On first launch it
  moves your notes, settings and sync login across; macOS may ask once to let it read the old login.
- **Android:** Shuin is a new app ID, so install it, sign in, and your notes sync down. Then uninstall Seal.
- **Docker quickstart:** the volume is now `shuin-data`; copy the old one across before the first start.

### Locally

```sh
docker compose up -d --build        # http://localhost:8080, data in the `shuin-data` volume
cd server && go test -race ./...    # includes validating every response against spec/openapi.yaml
cd server && go run ./cmd/shuind     # run without Docker (SHUIN_DB defaults to ./data/shuin.db)
```

| Variable | Default | |
|---|---|---|
| `SHUIN_ADDR` | `:8080` | listen address |
| `SHUIN_DB` | `./data/shuin.db` | SQLite file (created `0600`) |
| `SHUIN_REGISTRATION` | `first` | `first` = only the first account, `open`, or `closed` |
| `SHUIN_MAX_BODY_BYTES` | `5242880` | per-note body limit |
| `SHUIN_TRUST_PROXY` | unset | `1` behind a reverse proxy that appends `X-Forwarded-For` (the deploy kit sets it) |

Put it behind a TLS-terminating reverse proxy for anything beyond localhost: the server speaks plain
HTTP and bearer tokens must not cross the network unencrypted. Only set `SHUIN_TRUST_PROXY` when
something in front of the server appends the client address, or clients could spoof it.

## macOS app (Phase 2, in progress)

Needs macOS 15 or later. Install or update it from the latest release with:

```sh
curl -fsSL https://raw.githubusercontent.com/ashzero2/shuin/main/deploy/mac.sh | bash
```

Downloaded this way the app isn't quarantined, so macOS opens it without the Privacy & Security
step that an un-notarized browser download needs. Settings (Cmd-,) covers appearance, the editor's
font and spacing, sync, and exporting every note as a zip of Markdown files.

```sh
cd apps/macos
swift run -c release ShuinApp --demo               # 3-column shell on in-memory demo notes
swift run -c release ShuinApp                      # your notes (~/Library/Application Support/Shuin/shuin.db)
swift run ShuinApp --demo --selftest               # drive the model through the main flows
SHUIN_SERVER_BIN=/path/to/shuind swift run ShuinApp --demo --selftest   # ...including sign-in and sync
swift run ShuinApp --demo --snapshot out.png       # render the window to a PNG
```

## macOS editor spike (Phase 1)

```sh
cd apps/macos
swift run -c release ShuinSpike                     # open the editor on a generated ~5k-word note
swift run -c release ShuinSpike --file note.md      # or your own markdown
swift run -c release ShuinSpike --snapshot out.png  # render to PNG and exit (--light / --dark)
swift run -c release ShuinSpike --bench             # time keystrokes on the 5k-word note
```

## Shared core (`core/`, used by macOS and Android)

```sh
cd core
swift run ShuinFixtureCheck                         # shared fixtures against ShuinCore
swift run -c release ShuinStoreCheck                # ShuinStore behaviour, sync rules + 10k-note perf budgets
swift run ShuinSyncCheck                            # two simulated devices syncing via the real Go server (needs Go)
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

The engine is `Sources/ShuinSync` (HTTP + orchestration); every decision lives in
`ShuinStore/NoteStore+Sync.swift`, applied atomically per page of changes.

In the app, click the cloud icon in the toolbar to sign in (or create the first account on your
server). Your token is kept in the macOS Keychain. It syncs at launch, when you switch back to the
app, every minute, and a couple of seconds after you stop editing. If a sync changes the note you
are typing in, the editor takes the change in place (caret kept) and your keystrokes are merged,
never overwritten.

## Releases

Push a tag and [`release.yml`](.github/workflows/release.yml) does the rest. It runs every CI check,
builds a universal `Shuin-<version>.dmg` and a signed `Shuin-<version>.apk`, and publishes them to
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
- **Local packaging**: `apps/macos/scripts/package.sh 0.2.0 dist` builds `Shuin.app` and the DMG for
  this Mac's architecture (`ARCHS="arm64 x86_64"` needs full Xcode).

## Contributing to the spec

Tag parsing, title and preview rules are defined in [`spec/RULES.md`](spec/RULES.md) and pinned by
the fixtures in `spec/fixtures/`. If you change a rule, change the fixtures in the same PR.

Validate locally:

```sh
python3 scripts/validate_fixtures.py
npx @redocly/cli@1 lint spec/openapi.yaml
```
