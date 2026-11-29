# ADR-003: Licensing

- **Status:** Proposed — needs a decision before the first public commit
- **Date:** 2026-11-27

## Context

PLAN.md proposes AGPL-3.0 for the server to discourage closed SaaS forks, and leaves the client
license (MIT or AGPL) open. Until this is decided the repo has no `LICENSE` file.

## Options

| Option | Pros | Cons |
|---|---|---|
| Server AGPL-3.0, clients MIT | Permissive clients, easy contributions and store distribution | A closed fork of the apps could point at a proprietary server |
| Server AGPL-3.0, clients AGPL-3.0 | Strongest copyleft across the whole product | AGPL on App Store builds is contentious; deters some contributors |
| Everything MIT/Apache-2.0 | Simplest, maximum adoption | Allows closed hosted forks; weakens the optional paid-hosting story |

## Decision

_Pending._ Leaning: server AGPL-3.0, clients MIT — decide before adding a `LICENSE` and updating
`spec/openapi.yaml` `info.license`. The spec itself should be permissively licensed so third-party
clients can implement it.
