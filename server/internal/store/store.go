// Package store is the SQLite persistence layer: users, devices and notes.
package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"net/url"
	"strings"
	"time"

	_ "modernc.org/sqlite" // pure-Go driver: no CGO, so the server stays a single static binary
)

var (
	ErrNotFound      = errors.New("not found")
	ErrUsernameTaken = errors.New("username taken")
)

// Store is safe for concurrent use.
type Store struct {
	db *sql.DB
}

func Open(ctx context.Context, path string) (*Store, error) {
	return openWith(ctx, path, true)
}

// OpenExisting opens a database without migrating it. `shuind backup` uses it so a newer binary
// cannot change the schema under an older server that is still running.
func OpenExisting(ctx context.Context, path string) (*Store, error) {
	return openWith(ctx, path, false)
}

func openWith(ctx context.Context, path string, migrateSchema bool) (*Store, error) {
	q := url.Values{}
	q.Add("_pragma", "busy_timeout(5000)")
	q.Add("_pragma", "journal_mode(WAL)")
	q.Add("_pragma", "synchronous(NORMAL)")
	q.Add("_pragma", "foreign_keys(1)")
	// Read-then-write transactions must take the write lock up front: a deferred transaction that
	// upgrades after another writer committed fails with SQLITE_BUSY instead of reading the new state.
	q.Add("_txlock", "immediate")
	db, err := sql.Open("sqlite", "file:"+path+"?"+q.Encode())
	if err != nil {
		return nil, err
	}
	// One connection serialises access (SQLite has one writer); the transaction mode keeps the
	// revision check race-free even if this limit is ever raised.
	db.SetMaxOpenConns(1)
	if err := db.PingContext(ctx); err != nil {
		db.Close()
		return nil, fmt.Errorf("open database %q: %w", path, err)
	}
	if migrateSchema {
		if err := migrate(ctx, db); err != nil {
			db.Close()
			return nil, err
		}
	}
	return &Store{db: db}, nil
}

func (s *Store) Close() error { return s.db.Close() }

// Backup writes a consistent copy of the database to dest, which must not exist yet. VACUUM INTO reads
// one snapshot, so it is safe while another process (the running server) keeps writing.
func (s *Store) Backup(ctx context.Context, dest string) error {
	_, err := s.db.ExecContext(ctx, `VACUUM INTO ?`, dest)
	return err
}

func (s *Store) Ping(ctx context.Context) error { return s.db.PingContext(ctx) }

func formatTime(t time.Time) string { return t.UTC().Format(time.RFC3339Nano) }

func parseTime(s string) (time.Time, error) { return time.Parse(time.RFC3339Nano, s) }

func isUniqueViolation(err error) bool {
	return err != nil && strings.Contains(err.Error(), "UNIQUE constraint failed")
}

func boolInt(b bool) int {
	if b {
		return 1
	}
	return 0
}
