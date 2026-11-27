package api_test

import (
	"fmt"
	"strings"
	"sync"
	"testing"

	"seal/server/internal/config"
)

func TestCreateReadUpdate(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")

	s, n := e.put(tok, idA, noteBody(0, "# Hello\n#tag"))
	if s != 200 || num(n["rev"]) != 1 || n["id"] != idA || n["body"] != "# Hello\n#tag" {
		t.Fatalf("create: %d %v", s, n)
	}
	if s, got := e.call("GET", "/v1/notes/"+idA, tok, nil); s != 200 || num(got["rev"]) != 1 || got["body"] != n["body"] {
		t.Fatalf("read back: %d %v", s, got)
	}

	s, n = e.put(tok, idA, noteBody(1, "# Hello\n#tag\nmore", obj{"pinned": true}))
	if s != 200 || num(n["rev"]) != 2 || n["pinned"] != true {
		t.Fatalf("update: %d %v", s, n)
	}

	// Ids are case-insensitive UUIDs and canonicalised.
	if s, got := e.call("GET", "/v1/notes/"+strings.ToUpper(idA), tok, nil); s != 200 || got["id"] != idA {
		t.Fatalf("upper-case id: %d %v", s, got)
	}
}

func TestRevisionConflict(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	e.put(tok, idA, noteBody(0, "v1"))
	e.put(tok, idA, noteBody(1, "v2 from device one"))

	// A second device still thinks the note is at rev 1.
	s, out := e.put(tok, idA, noteBody(1, "v2 from device two"))
	if s != 409 {
		t.Fatalf("stale base_rev: want 409, got %d %v", s, out)
	}
	if out["error"].(obj)["code"] != "rev_conflict" {
		t.Fatalf("conflict code: %v", out["error"])
	}
	server := out["server_note"].(obj)
	if num(server["rev"]) != 2 || server["body"] != "v2 from device one" {
		t.Fatalf("conflict must carry the server note: %v", server)
	}
	// Nothing was written by the rejected call.
	if _, got := e.call("GET", "/v1/notes/"+idA, tok, nil); got["body"] != "v2 from device one" || num(got["rev"]) != 2 {
		t.Fatalf("rejected write changed the note: %v", got)
	}

	// Client merges and retries on top of the server revision.
	if s, n := e.put(tok, idA, noteBody(2, "merged")); s != 200 || num(n["rev"]) != 3 {
		t.Fatalf("retry after merge: %d %v", s, n)
	}

	// Creating a note that already exists is a conflict, not an overwrite.
	if s, out := e.put(tok, idA, noteBody(0, "oops")); s != 409 || num(out["server_note"].(obj)["rev"]) != 3 {
		t.Fatalf("create over existing: %d %v", s, out)
	}
}

func TestIdempotentRetry(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	e.put(tok, idA, noteBody(0, "v1"))
	s, applied := e.put(tok, idA, noteBody(1, "v2"))
	if s != 200 || num(applied["rev"]) != 2 {
		t.Fatalf("first apply: %d %v", s, applied)
	}
	// The response was lost; the client sends the identical write again with the old base_rev.
	s, again := e.put(tok, idA, noteBody(1, "v2"))
	if s != 200 || num(again["rev"]) != 2 {
		t.Fatalf("identical retry must succeed without bumping rev: %d %v", s, again)
	}
	_, feed := e.call("GET", "/v1/changes", tok, nil)
	if len(feed["notes"].([]any)) != 1 {
		t.Fatalf("retry must not duplicate the change: %v", feed)
	}
}

func TestNoteValidation(t *testing.T) {
	e := newEnv(t, func(c *config.Config) { c.MaxBodyBytes = 1000 })
	tok := e.register("alice", "d")

	cases := map[string]obj{
		"missing base_rev":    noteBody(0, "x", obj{"base_rev": nil}),
		"negative base_rev":   noteBody(-1, "x"),
		"missing body":        noteBody(0, "x", obj{"body": nil}),
		"unknown body_format": noteBody(0, "x", obj{"body_format": "rtf"}),
		"missing created_at":  noteBody(0, "x", obj{"created_at": nil}),
		"bad timestamp":       noteBody(0, "x", obj{"updated_at": "yesterday"}),
	}
	for name, body := range cases {
		s, _, _ := e.callRaw("PUT", "/v1/notes/"+idA, tok, body, true)
		if s != 400 {
			t.Errorf("%s: want 400, got %d", name, s)
		}
	}
	if s, _, _ := e.callRaw("PUT", "/v1/notes/not-a-uuid", tok, noteBody(0, "x"), true); s != 400 {
		t.Errorf("bad id: want 400, got %d", s)
	}
	if s, _, _ := e.callRaw("PUT", "/v1/notes/"+idA, tok, "{broken", true); s != 400 {
		t.Errorf("malformed JSON: want 400, got %d", s)
	}

	// Body limit (1000 bytes here), counted in bytes not characters.
	if s, _ := e.put(tok, idA, noteBody(0, strings.Repeat("a", 1000))); s != 200 {
		t.Errorf("body at the limit should be accepted: %d", s)
	}
	if s, out := e.put(tok, idB, noteBody(0, strings.Repeat("a", 1001))); s != 413 || out["error"].(obj)["code"] != "body_too_large" {
		t.Errorf("body over the limit: %d %v", s, out)
	}
	if s, _ := e.put(tok, idB, noteBody(0, strings.Repeat("é", 501))); s != 413 {
		t.Errorf("limit counts bytes: want 413 for 1002 bytes, got %d", s)
	}

	// Unknown extra fields are ignored (forward compatibility).
	if s, _ := e.put(tok, idC, noteBody(0, "x", obj{"future_field": 1})); s != 200 {
		t.Errorf("unknown fields must be ignored: %d", s)
	}
}

func TestUnknownNote(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	if s, out := e.call("GET", "/v1/notes/"+idA, tok, nil); s != 404 || out["error"].(obj)["code"] != "note_not_found" {
		t.Fatalf("GET unknown: %d %v", s, out)
	}
	// A client that believes the note exists at rev 5 but the server has never seen it.
	if s, out := e.put(tok, idA, noteBody(5, "x")); s != 404 || out["error"].(obj)["code"] != "note_not_found" {
		t.Fatalf("PUT unknown with base_rev>0: %d %v", s, out)
	}
}

func TestTombstonesAndFlags(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	e.put(tok, idA, noteBody(0, "hello"))

	trashedAt := "2026-11-27T11:00:00Z"
	s, n := e.put(tok, idA, noteBody(1, "hello", obj{"trashed": true, "trashed_at": trashedAt}))
	if s != 200 || n["trashed"] != true || n["trashed_at"] != trashedAt {
		t.Fatalf("trash: %d %v", s, n)
	}
	s, n = e.put(tok, idA, noteBody(2, "", obj{"deleted": true}))
	if s != 200 || n["deleted"] != true || num(n["rev"]) != 3 || n["trashed_at"] != nil {
		t.Fatalf("tombstone: %d %v", s, n)
	}
	// Tombstones are still readable and appear in the feed, so other devices learn of the delete.
	if s, got := e.call("GET", "/v1/notes/"+idA, tok, nil); s != 200 || got["deleted"] != true {
		t.Fatalf("read tombstone: %d %v", s, got)
	}
	_, feed := e.call("GET", "/v1/changes", tok, nil)
	notes := feed["notes"].([]any)
	if len(notes) != 1 || notes[0].(obj)["deleted"] != true {
		t.Fatalf("feed must carry the tombstone: %v", feed)
	}
}

func TestChangesFeed(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")

	// Empty feed: [] not null, and a stable cursor.
	s, empty := e.call("GET", "/v1/changes", tok, nil)
	if s != 200 || empty["has_more"] != false {
		t.Fatalf("empty feed: %d %v", s, empty)
	}
	if notes, ok := empty["notes"].([]any); !ok || len(notes) != 0 {
		t.Fatalf("empty feed must have notes: [] — got %v", empty["notes"])
	}
	emptyCursor := empty["cursor"].(string)
	_, again := e.call("GET", "/v1/changes?since="+emptyCursor, tok, nil)
	if again["cursor"] != emptyCursor {
		t.Fatalf("cursor must not advance with no changes: %v vs %v", again["cursor"], emptyCursor)
	}

	ids := make([]string, 5)
	for i := range ids {
		ids[i] = fmt.Sprintf("00000000-0000-4000-8000-%012d", i+1)
		e.put(tok, ids[i], noteBody(0, fmt.Sprintf("note %d", i)))
	}

	// Page through two at a time: every note exactly once, in write order.
	var seen []string
	cursor := ""
	pages := 0
	for {
		path := "/v1/changes?limit=2"
		if cursor != "" {
			path += "&since=" + cursor
		}
		s, page := e.call("GET", path, tok, nil)
		if s != 200 {
			t.Fatalf("page: %d %v", s, page)
		}
		pages++
		for _, n := range page["notes"].([]any) {
			seen = append(seen, n.(obj)["id"].(string))
		}
		cursor = page["cursor"].(string)
		if page["has_more"] == false {
			break
		}
		if pages > 10 {
			t.Fatal("paging does not terminate")
		}
	}
	if fmt.Sprint(seen) != fmt.Sprint(ids) || pages != 3 {
		t.Fatalf("paging: pages=%d seen=%v want %v", pages, seen, ids)
	}

	// Editing an old note moves it to the head: only it shows up after the saved cursor.
	e.put(tok, ids[1], noteBody(1, "edited"))
	_, delta := e.call("GET", "/v1/changes?since="+cursor, tok, nil)
	dn := delta["notes"].([]any)
	if len(dn) != 1 || dn[0].(obj)["id"] != ids[1] || dn[0].(obj)["body"] != "edited" {
		t.Fatalf("delta after edit: %v", delta)
	}

	// An edited note appears once, at its newest position, in a full re-sync.
	_, full := e.call("GET", "/v1/changes", tok, nil)
	fn := full["notes"].([]any)
	if len(fn) != 5 || fn[4].(obj)["id"] != ids[1] {
		t.Fatalf("full re-sync: %v", full)
	}
}

func TestChangesParameterValidation(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	for _, q := range []string{"?since=!!!", "?since=" + "MTpub3BlCg", "?limit=0", "?limit=501", "?limit=abc"} {
		if s, _ := e.call("GET", "/v1/changes"+q, tok, nil); s != 400 {
			t.Errorf("%s: want 400, got %d", q, s)
		}
	}
	if s, _ := e.call("GET", "/v1/changes?limit=500", tok, nil); s != 200 {
		t.Errorf("limit=500 is allowed: %d", s)
	}
}

func TestUsersAreIsolated(t *testing.T) {
	e := newEnv(t, func(c *config.Config) { c.Registration = config.RegistrationOpen })
	alice := e.register("alice", "d")
	bob := e.register("bob", "d")

	e.put(alice, idA, noteBody(0, "alice's secret"))
	if s, _ := e.call("GET", "/v1/notes/"+idA, bob, nil); s != 404 {
		t.Fatalf("bob must not read alice's note: %d", s)
	}
	if _, feed := e.call("GET", "/v1/changes", bob, nil); len(feed["notes"].([]any)) != 0 {
		t.Fatalf("bob's feed leaks alice's notes: %v", feed)
	}
	// The same note id can exist independently for two users.
	if s, n := e.put(bob, idA, noteBody(0, "bob's note")); s != 200 || num(n["rev"]) != 1 {
		t.Fatalf("bob creating the same id: %d %v", s, n)
	}
	if _, got := e.call("GET", "/v1/notes/"+idA, alice, nil); got["body"] != "alice's secret" {
		t.Fatalf("bob overwrote alice: %v", got)
	}
}

func TestSecondDeviceSeesChanges(t *testing.T) {
	e := newEnv(t)
	mac := e.register("alice", "Mac")
	_, out := e.login("alice", "correct horse battery", "Phone")
	phone := out["token"].(string)

	e.put(mac, idA, noteBody(0, "written on the Mac"))
	_, feed := e.call("GET", "/v1/changes", phone, nil)
	notes := feed["notes"].([]any)
	if len(notes) != 1 || notes[0].(obj)["body"] != "written on the Mac" {
		t.Fatalf("phone feed: %v", feed)
	}
}

// Many devices racing to create or update the same note: exactly one write wins, the rest get 409.
func TestConcurrentWritesAreAtomic(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")

	race := func(baseRev int) (wins, conflicts int) {
		var wg sync.WaitGroup
		var mu sync.Mutex
		for i := 0; i < 16; i++ {
			wg.Add(1)
			go func(i int) {
				defer wg.Done()
				s, _, _ := e.callRaw("PUT", "/v1/notes/"+idA, tok, noteBody(baseRev, fmt.Sprintf("writer %d", i)), false)
				mu.Lock()
				defer mu.Unlock()
				switch s {
				case 200:
					wins++
				case 409:
					conflicts++
				default:
					t.Errorf("unexpected status %d", s)
				}
			}(i)
		}
		wg.Wait()
		return
	}
	if w, c := race(0); w != 1 || c != 15 {
		t.Fatalf("racing creates: wins=%d conflicts=%d", w, c)
	}
	if w, c := race(1); w != 1 || c != 15 {
		t.Fatalf("racing updates: wins=%d conflicts=%d", w, c)
	}
	if _, n := e.call("GET", "/v1/notes/"+idA, tok, nil); num(n["rev"]) != 2 {
		t.Fatalf("exactly two accepted writes expected, rev=%v", n["rev"])
	}
}

func TestE2EEBodiesAreOpaque(t *testing.T) {
	e := newEnv(t)
	tok := e.register("alice", "d")
	blob := "AAECAwQFBgcICQoLDA0ODw==" // would be ciphertext
	s, n := e.put(tok, idA, noteBody(0, blob, obj{"body_format": "e2ee-v1"}))
	if s != 200 || n["body"] != blob || n["body_format"] != "e2ee-v1" {
		t.Fatalf("e2ee body must round-trip untouched: %d %v", s, n)
	}
}
