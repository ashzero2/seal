package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"
)

// Note is a stored note. Body is opaque to the server.
type Note struct {
	ID         string
	Body       string
	BodyFormat string
	Pinned     bool
	Archived   bool
	Trashed    bool
	Deleted    bool // tombstone
	CreatedAt  time.Time
	UpdatedAt  time.Time
	TrashedAt  *time.Time
	Rev        int64
}

// NoteWrite is a client write. BaseRev is the server revision the edit was based on (0 = create).
type NoteWrite struct {
	ID         string
	BaseRev    int64
	Body       string
	BodyFormat string
	Pinned     bool
	Archived   bool
	Trashed    bool
	Deleted    bool
	CreatedAt  time.Time
	UpdatedAt  time.Time
	TrashedAt  *time.Time
}

// ConflictError is returned by PutNote when BaseRev is stale. Nothing was written.
type ConflictError struct{ Server Note }

func (e *ConflictError) Error() string {
	return fmt.Sprintf("revision conflict on note %s (server rev %d)", e.Server.ID, e.Server.Rev)
}

const noteColumns = `id, body, body_format, pinned, archived, trashed, deleted, created_at, updated_at, trashed_at, rev`

type scanner interface{ Scan(dest ...any) error }

func scanNote(row scanner, extra ...any) (Note, error) {
	var (
		n                                  Note
		pinned, archived, trashed, deleted int
		createdAt, updatedAt               string
		trashedAt                          sql.NullString
	)
	dest := append([]any{&n.ID, &n.Body, &n.BodyFormat, &pinned, &archived, &trashed, &deleted,
		&createdAt, &updatedAt, &trashedAt, &n.Rev}, extra...)
	if err := row.Scan(dest...); err != nil {
		return Note{}, err
	}
	n.Pinned, n.Archived, n.Trashed, n.Deleted = pinned != 0, archived != 0, trashed != 0, deleted != 0
	var err error
	if n.CreatedAt, err = parseTime(createdAt); err != nil {
		return Note{}, err
	}
	if n.UpdatedAt, err = parseTime(updatedAt); err != nil {
		return Note{}, err
	}
	if trashedAt.Valid {
		t, err := parseTime(trashedAt.String)
		if err != nil {
			return Note{}, err
		}
		n.TrashedAt = &t
	}
	return n, nil
}

func (s *Store) GetNote(ctx context.Context, userID, id string) (Note, error) {
	n, err := scanNote(s.db.QueryRowContext(ctx,
		`SELECT `+noteColumns+` FROM notes WHERE user_id = ? AND id = ?`, userID, id))
	if errors.Is(err, sql.ErrNoRows) {
		return Note{}, ErrNotFound
	}
	return n, err
}

// sameContent reports whether a write would leave the note's synced content unchanged.
// Timestamps are deliberately ignored: a retried request carries the same content.
func sameContent(cur Note, w NoteWrite) bool {
	return cur.Body == w.Body && cur.BodyFormat == w.BodyFormat &&
		cur.Pinned == w.Pinned && cur.Archived == w.Archived &&
		cur.Trashed == w.Trashed && cur.Deleted == w.Deleted
}

// PutNote applies a write under optimistic concurrency.
//
//   - New note: BaseRev must be 0. A non-zero BaseRev for an unknown note returns ErrNotFound.
//   - Existing note: BaseRev must equal the stored rev, otherwise *ConflictError carrying the
//     server's copy. Exception: if the stale write has exactly the stored content (a retry whose
//     response was lost) the stored note is returned unchanged, so retries are idempotent.
//
// On success rev increases by one and the note moves to the head of the changes feed.
func (s *Store) PutNote(ctx context.Context, userID string, w NoteWrite) (Note, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return Note{}, err
	}
	defer tx.Rollback()

	cur, err := scanNote(tx.QueryRowContext(ctx,
		`SELECT `+noteColumns+` FROM notes WHERE user_id = ? AND id = ?`, userID, w.ID))
	exists := true
	if errors.Is(err, sql.ErrNoRows) {
		exists = false
	} else if err != nil {
		return Note{}, err
	}

	rev := int64(1)
	switch {
	case !exists && w.BaseRev != 0:
		return Note{}, ErrNotFound
	case exists && w.BaseRev != cur.Rev:
		if sameContent(cur, w) {
			return cur, nil
		}
		return Note{}, &ConflictError{Server: cur}
	case exists:
		rev = cur.Rev + 1
	}

	var seq int64
	if err := tx.QueryRowContext(ctx,
		`UPDATE users SET seq = seq + 1 WHERE id = ? RETURNING seq`, userID).Scan(&seq); err != nil {
		return Note{}, err
	}

	var trashedAt any
	if w.TrashedAt != nil {
		trashedAt = formatTime(*w.TrashedAt)
	}
	_, err = tx.ExecContext(ctx, `
		INSERT INTO notes (user_id, id, body, body_format, pinned, archived, trashed, deleted,
		                   created_at, updated_at, trashed_at, rev, seq)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT (user_id, id) DO UPDATE SET
		    body = excluded.body, body_format = excluded.body_format,
		    pinned = excluded.pinned, archived = excluded.archived,
		    trashed = excluded.trashed, deleted = excluded.deleted,
		    created_at = excluded.created_at, updated_at = excluded.updated_at,
		    trashed_at = excluded.trashed_at, rev = excluded.rev, seq = excluded.seq`,
		userID, w.ID, w.Body, w.BodyFormat,
		boolInt(w.Pinned), boolInt(w.Archived), boolInt(w.Trashed), boolInt(w.Deleted),
		formatTime(w.CreatedAt), formatTime(w.UpdatedAt), trashedAt, rev, seq)
	if err != nil {
		return Note{}, err
	}
	if err := tx.Commit(); err != nil {
		return Note{}, err
	}
	return Note{
		ID: w.ID, Body: w.Body, BodyFormat: w.BodyFormat,
		Pinned: w.Pinned, Archived: w.Archived, Trashed: w.Trashed, Deleted: w.Deleted,
		CreatedAt: w.CreatedAt.UTC(), UpdatedAt: w.UpdatedAt.UTC(), TrashedAt: utcPtr(w.TrashedAt), Rev: rev,
	}, nil
}

func utcPtr(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	u := t.UTC()
	return &u
}

// Changes returns up to limit notes (tombstones included) whose seq is greater than since, oldest
// first, plus the seq to resume from and whether more remain. With nothing new, the returned seq
// equals since.
func (s *Store) Changes(ctx context.Context, userID string, since int64, limit int) (notes []Note, next int64, more bool, err error) {
	rows, err := s.db.QueryContext(ctx,
		`SELECT `+noteColumns+`, seq FROM notes WHERE user_id = ? AND seq > ? ORDER BY seq ASC LIMIT ?`,
		userID, since, limit+1)
	if err != nil {
		return nil, 0, false, err
	}
	defer rows.Close()

	next = since
	notes = []Note{}
	for rows.Next() {
		var seq int64
		n, err := scanNote(rows, &seq)
		if err != nil {
			return nil, 0, false, err
		}
		if len(notes) == limit {
			more = true
			break
		}
		notes = append(notes, n)
		next = seq
	}
	return notes, next, more, rows.Err()
}
