# ADR-002: Sync model

- **Status:** Accepted (protocol v0 draft in `spec/openapi.yaml`)
- **Date:** 2026-11-27

## Context

Notes are edited offline on several devices and synced through a self-hosted server. Data loss is
the highest-impact failure. CRDTs would be heavier than v1 needs.

## Decision

- **Revision-based, server-authoritative.** Each note has a server-assigned integer `rev`.
- **Pull:** `GET /v1/changes?since=<opaque cursor>`, paginated, includes tombstones.
- **Push:** `PUT /v1/notes/{id}` with `base_rev`. Matching `base_rev` → accepted, `rev + 1`. Stale →
  `409` with `server_note`; nothing is written.
- **Client conflict handling:** 3-way merge of (base, local, server) with diff-match-patch. If the
  merge is unclean, keep the server version and create a "Conflicted copy" note. Never drop an edit.
- **Deletes are tombstones** (`deleted: true`), so deletions propagate.
- **Wire format carries only `body` + flags.** Title, tags and preview are derived on each client.
  This keeps `body` opaque so E2EE (`body_format: e2ee-v1`) needs no protocol change.
- **Auth:** username/password exchanged for a long-lived per-device bearer token; multiple devices
  per user.
- Clients choose note IDs (UUID) so notes can be created offline.

## Consequences

- Clients must keep the base version of each note locally to run the 3-way merge.
- E2EE means the server can never merge; merging stays client-side by design.
- Server-side full-text search is impossible under E2EE; search is local on each device.

## Open

- How password auth interacts with E2EE key derivation (v0.2). Settle before the protocol is frozen.
- Attachment sync (v0.2): content-addressed blobs by `sha256`, separate endpoints.
- Rate limiting / registration policy for public servers.
