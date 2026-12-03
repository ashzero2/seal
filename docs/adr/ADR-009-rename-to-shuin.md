# ADR-009: Rename Seal to Shuin

- **Status:** Accepted
- **Date:** 2026-12-03

## Context

"Seal" was picked in an instant and collides with a large GitHub project, so the app is hard to find
and its name is not its own. Candidates were checked against GitHub, the App Store, existing notes apps
and domains; Selah, Tertius, Kotoba, Shiori, Hanko, Cairn and Folio were taken by notes, writing or
developer tools. v0.1.1 had already shipped on macOS, Android and servers under the old identifiers.

## Decision

- **The project is Shuin** (朱印, the red seal stamp collected in a temple notebook). It keeps the red
  seal identity of ADR-006; "seal red" becomes "shuin red".
- **Everything is renamed**, not just the display name: Swift modules (`ShuinCore`, `ShuinStore`,
  `ShuinSync`, `ShuinEditor`, `ShuinApp`), the server binary `shuind`, `SHUIN_*` settings, the Kotlin
  package `app.shuin.*`, the app IDs `dev.shuin.app`, and the repository `ashzero2/shuin`.
- **Existing installs migrate once:**
  - Mac: on first launch `Application Support/Seal/seal.db` moves to `Shuin/shuin.db`, and settings and
    the Keychain login are copied from the `dev.seal.app` domain and service (`SealMigration`).
  - Server: `SEAL_*` settings are still read when the `SHUIN_*` one is unset, and a `seal.db` beside
    the configured `shuin.db` is renamed on start. `deploy/shuin` copies the `seal` compose project's
    volumes, settings, backups and cron to Shuin's and keeps the old volumes; `deploy/seal` forwards to it.
  - Android: a new application ID cannot read the old app's data; users sign in and sync down.

## Rejected

- **Keeping the old IDs inside:** nothing would break, but "seal" would stay in paths and IDs forever.
- **A clean break:** cheaper, but it would strand settings, logins and server data for existing users.

## Consequences

The migration code (`SealMigration`, the `SEAL_` fallback, `migrate_from_seal`, `deploy/seal`) is the only
place the old name may appear, and can be removed once no v0.1 installs are left.
