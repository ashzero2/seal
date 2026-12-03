# ADR-005: Android app architecture and dependencies

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

ADR-004 settled the stack (Kotlin + Compose shell, `EditText` editor, shared Swift core over a JNI
facade). The real app needs a structure that stays small and testable as features land, follows
current Android guidance (layered, unidirectional data flow, state holders), and keeps every rule in
the Swift core.

## Decision

- **Modules** (`apps/android`): `:bridge` (`app.shuin.core`, the typed JNI facade and the packaged
  `libShuinJNI.so`), `:editor` (`app.shuin.editor`, the markdown `EditText`), `:app` (`app.shuin.android`,
  the application). `:spike` stays as the device benchmark and check harness, never shipped.
- **Layers in `:app`:** `data` (repositories over `ShuinStore`/`ShuinSync`, preferences, credentials,
  sync scheduling) and `ui` (one package per screen: a stateless screen composable plus a `ViewModel`
  exposing one `StateFlow<…UiState>` and taking events as method calls). Data flows down, events flow up.
- **Change propagation:** the store has no observation across JNI; repositories emit on a
  `changes` flow after every write and every sync, and ViewModels re-query on it, off the main thread.
- **Dependency injection:** manual, one `AppContainer` built in `Application`. No Hilt/Dagger: the
  graph is a handful of singletons and annotation processing would cost more than it saves.
- **Navigation 3** (`NavDisplay` over a back stack the app owns) with typed keys; the tag drawer is a
  modal drawer around the note list.
- **Design system:** Material 3 components themed entirely with Shuin tokens (the Mac palette, type
  scale and spacing); no dynamic colour. Icons are Material Symbols vector drawables in the repo, not
  the icon libraries.
- **Credentials:** the server token is encrypted with an Android Keystore AES-GCM key and stored in
  DataStore. Plain `http://` is refused except for localhost and private addresses the user confirms
  (native networking bypasses the network security config, see docs/android-core-spike.md).
- **Dependencies:** Compose BOM, Material 3, activity-compose, lifecycle (runtime, ViewModel, process,
  Nav3 integration), Navigation 3 with kotlinx-serialization (saved back stack keys),
  kotlinx-coroutines, DataStore preferences, WorkManager; for tests
  JUnit 4 and kotlinx-coroutines-test. Versions live in `gradle/libs.versions.toml`.

## Rejected

- **Hilt/Koin:** see above. **Room:** storage is the shared Swift store. **Navigation Compose (Nav2):**
  Nav3 is the current recommendation and keeps back-stack state in our hands.
- **`material-icons-extended`:** a large, unmaintained catalogue for ~20 icons.
- **EncryptedSharedPreferences:** deprecated.

## Consequences

- ViewModels are JVM-testable against fake repositories; the JNI path is covered by the device checks.
- The app owns re-query timing; if lists get large, the store gains change notifications later.
