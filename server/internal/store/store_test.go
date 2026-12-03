package store

import (
	"context"
	"errors"
	"path/filepath"
	"testing"
	"time"
)

func open(t *testing.T, path string) *Store {
	t.Helper()
	s, err := Open(context.Background(), path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func TestMigrationsAreIdempotentAndDataSurvivesReopen(t *testing.T) {
	ctx := context.Background()
	path := filepath.Join(t.TempDir(), "shuin.db")

	s := open(t, path)
	u, err := s.CreateUser(ctx, "alice", "hash")
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Truncate(time.Millisecond)
	if _, err := s.PutNote(ctx, u.ID, NoteWrite{ID: "n1", Body: "hello", BodyFormat: "markdown", CreatedAt: now, UpdatedAt: now}); err != nil {
		t.Fatal(err)
	}
	s.Close()

	s2 := open(t, path)
	n, err := s2.GetNote(ctx, u.ID, "n1")
	if err != nil || n.Body != "hello" || n.Rev != 1 || !n.CreatedAt.Equal(now) {
		t.Fatalf("after reopen: %+v, %v", n, err)
	}
	var version int
	if err := s2.db.QueryRowContext(ctx, `PRAGMA user_version`).Scan(&version); err != nil || version != len(migrations) {
		t.Fatalf("user_version = %d, want %d (%v)", version, len(migrations), err)
	}
}

func TestBackupIsACompleteCopyWhileTheStoreStaysOpen(t *testing.T) {
	ctx := context.Background()
	dir := t.TempDir()
	live := open(t, filepath.Join(dir, "shuin.db"))
	u, err := live.CreateUser(ctx, "alice", "hash")
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Truncate(time.Millisecond)
	if _, err := live.PutNote(ctx, u.ID, NoteWrite{ID: "n1", Body: "kept", BodyFormat: "markdown", CreatedAt: now, UpdatedAt: now}); err != nil {
		t.Fatal(err)
	}

	// A second handle, as `shuind backup` is a second process beside the server.
	other := open(t, filepath.Join(dir, "shuin.db"))
	dest := filepath.Join(dir, "backup.db")
	if err := other.Backup(ctx, dest); err != nil {
		t.Fatal(err)
	}
	if err := other.Backup(ctx, dest); err == nil {
		t.Fatal("backup overwrote an existing file")
	}

	copied := open(t, dest)
	n, err := copied.GetNote(ctx, u.ID, "n1")
	if err != nil || n.Body != "kept" {
		t.Fatalf("note in backup: %+v, %v", n, err)
	}
	if _, err := copied.UserByUsername(ctx, "alice"); err != nil {
		t.Fatalf("user in backup: %v", err)
	}
}

func TestRefusesNewerSchema(t *testing.T) {
	ctx := context.Background()
	path := filepath.Join(t.TempDir(), "shuin.db")
	s := open(t, path)
	if _, err := s.db.ExecContext(ctx, `PRAGMA user_version = 999`); err != nil {
		t.Fatal(err)
	}
	s.Close()

	if _, err := Open(ctx, path); err == nil {
		t.Fatal("a database from a newer server must not be opened (and silently downgraded)")
	}
}

func TestChangesNextCursorNeverSkips(t *testing.T) {
	ctx := context.Background()
	s := open(t, filepath.Join(t.TempDir(), "shuin.db"))
	u, _ := s.CreateUser(ctx, "alice", "hash")
	now := time.Now().UTC()
	put := func(id string, base int64) {
		if _, err := s.PutNote(ctx, u.ID, NoteWrite{ID: id, BaseRev: base, Body: "b", BodyFormat: "markdown", CreatedAt: now, UpdatedAt: now}); err != nil {
			t.Fatal(err)
		}
	}
	put("a", 0)
	put("b", 0)
	put("c", 0)

	notes, next, more, err := s.Changes(ctx, u.ID, 0, 2)
	if err != nil || len(notes) != 2 || !more {
		t.Fatalf("page 1: %d notes, more=%v, %v", len(notes), more, err)
	}
	// A write lands between pages. It must show up after the cursor, never before it.
	put("a", 1)
	notes, next2, more, err := s.Changes(ctx, u.ID, next, 10)
	if err != nil || more {
		t.Fatalf("page 2: %v more=%v", err, more)
	}
	var ids []string
	for _, n := range notes {
		ids = append(ids, n.ID)
	}
	if len(ids) != 2 || ids[0] != "c" || ids[1] != "a" {
		t.Fatalf("page 2 ids = %v, want [c a]", ids)
	}
	if next2 <= next {
		t.Fatalf("cursor must advance: %d -> %d", next, next2)
	}
}

func TestPutNoteErrors(t *testing.T) {
	ctx := context.Background()
	s := open(t, filepath.Join(t.TempDir(), "shuin.db"))
	u, _ := s.CreateUser(ctx, "alice", "hash")
	now := time.Now().UTC()
	w := NoteWrite{ID: "n", Body: "b", BodyFormat: "markdown", CreatedAt: now, UpdatedAt: now}

	w.BaseRev = 3
	if _, err := s.PutNote(ctx, u.ID, w); !errors.Is(err, ErrNotFound) {
		t.Fatalf("unknown note with base_rev>0: %v", err)
	}
	w.BaseRev = 0
	if _, err := s.PutNote(ctx, u.ID, w); err != nil {
		t.Fatal(err)
	}
	w.Body = "different"
	var c *ConflictError
	if _, err := s.PutNote(ctx, u.ID, w); !errors.As(err, &c) || c.Server.Body != "b" {
		t.Fatalf("create over existing: %v", err)
	}
	if _, err := s.CreateUser(ctx, "ALICE", "h"); !errors.Is(err, ErrUsernameTaken) {
		t.Fatalf("case-insensitive username uniqueness: %v", err)
	}
}
