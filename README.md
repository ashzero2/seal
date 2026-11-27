# Seal

Open-source, self-hostable, tag-first markdown notes. A Bear-class experience on macOS and Android, with your own sync server.

> Status: **Phase 0 — Foundations.** Nothing is runnable yet. See [docs/PLAN.md](docs/PLAN.md).

## Layout

| Path | What |
|---|---|
| `docs/` | Plan, design notes, ADRs (`docs/adr/`) |
| `spec/openapi.yaml` | Sync protocol — the contract for all clients |
| `spec/fixtures/` | Shared test fixtures every client implementation must pass |
| `server/` | Go sync server (Phase 3) |
| `apps/macos/` | SwiftUI + AppKit app (Phases 1–2) |
| `apps/mobile/` | Expo app, Android first (Phase 4) |
| `scripts/` | Repo tooling (fixture validation, etc.) |

## macOS app (Phase 2, in progress)

```sh
cd apps/macos
swift run -c release SealApp --demo               # 3-column shell on in-memory demo notes
swift run -c release SealApp                      # your notes (~/Library/Application Support/Seal/seal.db)
swift run SealApp --demo --selftest               # drive the model through the main flows
swift run SealApp --demo --snapshot out.png       # render the window to a PNG
```

## macOS editor spike (Phase 1)

```sh
cd apps/macos
swift run -c release SealSpike                     # open the editor on a generated ~5k-word note
swift run -c release SealSpike --file note.md      # or your own markdown
swift run -c release SealSpike --snapshot out.png  # render to PNG and exit (--light / --dark)
swift run -c release SealSpike --bench             # time keystrokes on the 5k-word note
swift run SealFixtureCheck                         # shared fixtures against SealCore
swift run -c release SealStoreCheck                # SealStore behaviour + 10k-note perf budgets
```

## Contributing to the spec

Tag parsing, title and preview rules are defined in [`spec/RULES.md`](spec/RULES.md) and pinned by
the fixtures in `spec/fixtures/`. If you change a rule, change the fixtures in the same PR.

Validate locally:

```sh
python3 scripts/validate_fixtures.py
npx @redocly/cli@1 lint spec/openapi.yaml
```
