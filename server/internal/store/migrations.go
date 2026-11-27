package store

import (
	"context"
	"database/sql"
	"fmt"
)

// Migrations are applied in order; the number of applied migrations is kept in PRAGMA user_version.
// Never edit a released migration: append a new one.
var migrations = []string{
	// 1: initial schema
	`
CREATE TABLE users (
    id            TEXT PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE COLLATE NOCASE,
    password_hash TEXT NOT NULL,
    seq           INTEGER NOT NULL DEFAULT 0, -- per-user change counter, drives the changes feed
    created_at    TEXT NOT NULL
);

CREATE TABLE devices (
    id           TEXT PRIMARY KEY,
    user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name         TEXT NOT NULL,
    token_hash   TEXT NOT NULL UNIQUE, -- sha256 of the bearer token; the token itself is never stored
    created_at   TEXT NOT NULL,
    last_seen_at TEXT NOT NULL
);
CREATE INDEX devices_user ON devices(user_id);

-- body is opaque to the server (plain markdown today, an encrypted blob when body_format = 'e2ee-v1').
CREATE TABLE notes (
    user_id     TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id          TEXT NOT NULL,
    body        TEXT NOT NULL,
    body_format TEXT NOT NULL,
    pinned      INTEGER NOT NULL,
    archived    INTEGER NOT NULL,
    trashed     INTEGER NOT NULL,
    deleted     INTEGER NOT NULL, -- tombstone
    created_at  TEXT NOT NULL,
    updated_at  TEXT NOT NULL,
    trashed_at  TEXT,
    rev         INTEGER NOT NULL, -- per-note revision, +1 per accepted write
    seq         INTEGER NOT NULL, -- users.seq at the last write; orders the changes feed
    PRIMARY KEY (user_id, id)
);
CREATE INDEX notes_user_seq ON notes(user_id, seq);
`,
}

func migrate(ctx context.Context, db *sql.DB) error {
	var current int
	if err := db.QueryRowContext(ctx, `PRAGMA user_version`).Scan(&current); err != nil {
		return err
	}
	if current > len(migrations) {
		return fmt.Errorf("database schema version %d is newer than this server supports (%d)", current, len(migrations))
	}
	for i := current; i < len(migrations); i++ {
		tx, err := db.BeginTx(ctx, nil)
		if err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, migrations[i]); err != nil {
			tx.Rollback()
			return fmt.Errorf("migration %d: %w", i+1, err)
		}
		// PRAGMA does not accept bound parameters.
		if _, err := tx.ExecContext(ctx, fmt.Sprintf(`PRAGMA user_version = %d`, i+1)); err != nil {
			tx.Rollback()
			return err
		}
		if err := tx.Commit(); err != nil {
			return err
		}
	}
	return nil
}
