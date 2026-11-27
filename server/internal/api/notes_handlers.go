package api

import (
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"

	"seal/server/internal/store"
)

type noteJSON struct {
	ID         string     `json:"id"`
	Body       string     `json:"body"`
	BodyFormat string     `json:"body_format"`
	Pinned     bool       `json:"pinned"`
	Archived   bool       `json:"archived"`
	Trashed    bool       `json:"trashed"`
	Deleted    bool       `json:"deleted"`
	CreatedAt  time.Time  `json:"created_at"`
	UpdatedAt  time.Time  `json:"updated_at"`
	TrashedAt  *time.Time `json:"trashed_at"`
	Rev        int64      `json:"rev"`
}

func toJSON(n store.Note) noteJSON {
	return noteJSON{
		ID: n.ID, Body: n.Body, BodyFormat: n.BodyFormat,
		Pinned: n.Pinned, Archived: n.Archived, Trashed: n.Trashed, Deleted: n.Deleted,
		CreatedAt: n.CreatedAt, UpdatedAt: n.UpdatedAt, TrashedAt: n.TrashedAt, Rev: n.Rev,
	}
}

// noteWriteJSON uses pointers for required fields so a missing field is distinguishable from zero.
type noteWriteJSON struct {
	BaseRev    *int64     `json:"base_rev"`
	Body       *string    `json:"body"`
	BodyFormat string     `json:"body_format"`
	Pinned     bool       `json:"pinned"`
	Archived   bool       `json:"archived"`
	Trashed    bool       `json:"trashed"`
	Deleted    bool       `json:"deleted"`
	CreatedAt  *time.Time `json:"created_at"`
	UpdatedAt  *time.Time `json:"updated_at"`
	TrashedAt  *time.Time `json:"trashed_at"`
}

// Body formats the server accepts. The server never interprets the body in either format.
var bodyFormats = map[string]bool{"markdown": true, "e2ee-v1": true}

func (s *Server) toWrite(id string, in noteWriteJSON) (store.NoteWrite, string) {
	switch {
	case in.BaseRev == nil || *in.BaseRev < 0:
		return store.NoteWrite{}, "base_rev is required and must be >= 0"
	case in.Body == nil:
		return store.NoteWrite{}, "body is required"
	case int64(len(*in.Body)) > s.cfg.MaxBodyBytes:
		return store.NoteWrite{}, "" // handled by caller as 413
	case !bodyFormats[in.BodyFormat]:
		return store.NoteWrite{}, "body_format must be one of: markdown, e2ee-v1"
	case in.CreatedAt == nil || in.UpdatedAt == nil:
		return store.NoteWrite{}, "created_at and updated_at are required (RFC 3339)"
	}
	return store.NoteWrite{
		ID: id, BaseRev: *in.BaseRev, Body: *in.Body, BodyFormat: in.BodyFormat,
		Pinned: in.Pinned, Archived: in.Archived, Trashed: in.Trashed, Deleted: in.Deleted,
		CreatedAt: *in.CreatedAt, UpdatedAt: *in.UpdatedAt, TrashedAt: in.TrashedAt,
	}, ""
}

// noteID parses the {id} path value into canonical (lower-case) UUID form.
func noteID(w http.ResponseWriter, r *http.Request) (string, bool) {
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_id", "note id must be a UUID")
		return "", false
	}
	return id.String(), true
}

func (s *Server) handleGetNote(w http.ResponseWriter, r *http.Request) {
	id, ok := noteID(w, r)
	if !ok {
		return
	}
	n, err := s.store.GetNote(r.Context(), deviceFrom(r.Context()).UserID, id)
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "note_not_found", "no such note")
		return
	}
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, toJSON(n))
}

func (s *Server) handlePutNote(w http.ResponseWriter, r *http.Request) {
	id, ok := noteID(w, r)
	if !ok {
		return
	}
	var in noteWriteJSON
	if !s.decodeJSON(w, r, &in) {
		return
	}
	nw, problem := s.toWrite(id, in)
	if problem != "" {
		writeError(w, http.StatusBadRequest, "invalid_note", problem)
		return
	}
	if in.Body != nil && int64(len(*in.Body)) > s.cfg.MaxBodyBytes {
		writeError(w, http.StatusRequestEntityTooLarge, "body_too_large",
			fmt.Sprintf("note body exceeds %d bytes", s.cfg.MaxBodyBytes))
		return
	}

	note, err := s.store.PutNote(r.Context(), deviceFrom(r.Context()).UserID, nw)
	var conflict *store.ConflictError
	switch {
	case errors.As(err, &conflict):
		writeJSON(w, http.StatusConflict, map[string]any{
			"error": errorBody{
				Code:    "rev_conflict",
				Message: fmt.Sprintf("base_rev %d is stale; the server is at rev %d", nw.BaseRev, conflict.Server.Rev),
			},
			"server_note": toJSON(conflict.Server),
		})
	case errors.Is(err, store.ErrNotFound):
		writeError(w, http.StatusNotFound, "note_not_found",
			"base_rev is non-zero but the server has no such note; resend with base_rev 0 to create it")
	case err != nil:
		s.internalError(w, r, err)
	default:
		writeJSON(w, http.StatusOK, toJSON(note))
	}
}

// MARK: Changes feed

// Cursors are opaque to clients. Internally: base64url("1:<seq>"), where 1 is the cursor version.
func encodeCursor(seq int64) string {
	return base64.RawURLEncoding.EncodeToString([]byte("1:" + strconv.FormatInt(seq, 10)))
}

func decodeCursor(c string) (int64, error) {
	raw, err := base64.RawURLEncoding.DecodeString(c)
	if err != nil {
		return 0, errors.New("malformed cursor")
	}
	rest, ok := strings.CutPrefix(string(raw), "1:")
	if !ok {
		return 0, errors.New("unsupported cursor version")
	}
	seq, err := strconv.ParseInt(rest, 10, 64)
	if err != nil || seq < 0 {
		return 0, errors.New("malformed cursor")
	}
	return seq, nil
}

func (s *Server) handleChanges(w http.ResponseWriter, r *http.Request) {
	var since int64
	if c := r.URL.Query().Get("since"); c != "" {
		var err error
		if since, err = decodeCursor(c); err != nil {
			writeError(w, http.StatusBadRequest, "invalid_cursor", err.Error())
			return
		}
	}
	limit := 100
	if l := r.URL.Query().Get("limit"); l != "" {
		n, err := strconv.Atoi(l)
		if err != nil || n < 1 || n > 500 {
			writeError(w, http.StatusBadRequest, "invalid_limit", "limit must be between 1 and 500")
			return
		}
		limit = n
	}

	notes, next, more, err := s.store.Changes(r.Context(), deviceFrom(r.Context()).UserID, since, limit)
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	out := make([]noteJSON, len(notes))
	for i, n := range notes {
		out[i] = toJSON(n)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"notes":    out,
		"cursor":   encodeCursor(next),
		"has_more": more,
	})
}
