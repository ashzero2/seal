package api_test

import (
	"net/http"
	"strings"
	"testing"

	"shuin/server/internal/config"
)

func TestHealth(t *testing.T) {
	e := newEnv(t)
	status, out := e.call("GET", "/healthz", "", nil)
	if status != 200 || out["status"] != "ok" || num(out["protocol"]) != 1 {
		t.Fatalf("health: %d %v", status, out)
	}
}

func TestRegistrationPolicies(t *testing.T) {
	cred := func(u string) obj { return obj{"username": u, "password": "correct horse battery", "device_name": "d"} }

	t.Run("first: only the first account", func(t *testing.T) {
		e := newEnv(t)
		if s, out := e.call("POST", "/v1/auth/register", "", cred("alice")); s != 201 || out["token"] == "" {
			t.Fatalf("first register: %d %v", s, out)
		}
		s, out := e.call("POST", "/v1/auth/register", "", cred("bob"))
		if s != 403 || out["error"].(obj)["code"] != "registration_closed" {
			t.Fatalf("second register should be closed: %d %v", s, out)
		}
	})

	t.Run("open: anyone, but usernames are unique case-insensitively", func(t *testing.T) {
		e := newEnv(t, func(c *config.Config) { c.Registration = config.RegistrationOpen })
		e.register("alice", "d")
		e.register("bob", "d")
		s, out := e.call("POST", "/v1/auth/register", "", cred("ALICE"))
		if s != 409 || out["error"].(obj)["code"] != "username_taken" {
			t.Fatalf("duplicate username: %d %v", s, out)
		}
	})

	t.Run("closed: nobody", func(t *testing.T) {
		e := newEnv(t, func(c *config.Config) { c.Registration = config.RegistrationClosed })
		if s, _ := e.call("POST", "/v1/auth/register", "", cred("alice")); s != 403 {
			t.Fatalf("closed server accepted a registration: %d", s)
		}
	})

	t.Run("validation", func(t *testing.T) {
		e := newEnv(t)
		for name, body := range map[string]obj{
			"empty username": {"username": "  ", "password": "correct horse battery", "device_name": "d"},
			"short password": {"username": "alice", "password": "short", "device_name": "d"},
			"control char":   {"username": "al\x07ice", "password": "correct horse battery", "device_name": "d"},
			"long username":  {"username": strings.Repeat("a", 65), "password": "correct horse battery", "device_name": "d"},
		} {
			if s, out := e.call("POST", "/v1/auth/register", "", body); s != 400 {
				t.Errorf("%s: want 400, got %d %v", name, s, out)
			}
		}
		if s, _, _ := e.callRaw("POST", "/v1/auth/register", "", "{not json", true); s != 400 {
			t.Errorf("malformed JSON: want 400, got %d", s)
		}
	})

	t.Run("concurrent first registrations create exactly one account", func(t *testing.T) {
		e := newEnv(t)
		results := make(chan int, 8)
		for i := 0; i < 8; i++ {
			go func(i int) {
				s, _, _ := e.callRaw("POST", "/v1/auth/register", "", cred("user"+string(rune('a'+i))), false)
				results <- s
			}(i)
		}
		created := 0
		for i := 0; i < 8; i++ {
			if <-results == http.StatusCreated {
				created++
			}
		}
		if created != 1 {
			t.Fatalf("expected exactly one account, got %d", created)
		}
	})
}

func TestLoginAndDevices(t *testing.T) {
	e := newEnv(t)
	first := e.register("alice", "MacBook")

	s1, out1 := e.login("alice", "correct horse battery", "Pixel")
	s2, out2 := e.login("ALICE", "correct horse battery", "Another")
	if s1 != 200 || s2 != 200 {
		t.Fatalf("login: %d %d", s1, s2)
	}
	if out1["token"] == out2["token"] || out1["token"] == first || out1["device_id"] == out2["device_id"] {
		t.Fatal("every login must create a distinct device and token")
	}
	if out1["user_id"] != out2["user_id"] {
		t.Fatal("same account must keep the same user_id")
	}

	// Wrong password and unknown user are indistinguishable.
	sw, ow := e.login("alice", "wrong password!", "x")
	su, ou := e.login("nobody", "wrong password!", "x")
	if sw != 401 || su != 401 || ow["error"].(obj)["message"] != ou["error"].(obj)["message"] {
		t.Fatalf("failed logins must look identical: %d %v / %d %v", sw, ow, su, ou)
	}
}

func TestLoginRateLimit(t *testing.T) {
	e := newEnv(t)
	e.register("alice", "d")
	for i := 0; i < 10; i++ {
		if s, _ := e.login("alice", "wrong password!", "d"); s != 401 {
			t.Fatalf("attempt %d: want 401, got %d", i+1, s)
		}
	}
	s, out, hdr := e.callRaw("POST", "/v1/auth/login", "", obj{"username": "alice", "password": "correct horse battery", "device_name": "d"}, true)
	if s != 429 || out["error"].(obj)["code"] != "rate_limited" || hdr.Get("Retry-After") == "" {
		t.Fatalf("11th attempt should be rate limited: %d %v", s, out)
	}
}

func TestRegisterRateLimit(t *testing.T) {
	e := newEnv(t, func(c *config.Config) { c.Registration = config.RegistrationOpen })
	for i := 0; i < 10; i++ {
		body := obj{"username": "user" + strings.Repeat("x", i), "password": "correct horse battery", "device_name": "d"}
		if s, out := e.call("POST", "/v1/auth/register", "", body); s != 201 {
			t.Fatalf("attempt %d: want 201, got %d %v", i+1, s, out)
		}
	}
	s, out, hdr := e.callRaw(
		"POST", "/v1/auth/register", "",
		obj{"username": "one-too-many", "password": "correct horse battery", "device_name": "d"}, true)
	if s != 429 || out["error"].(obj)["code"] != "rate_limited" || hdr.Get("Retry-After") == "" {
		t.Fatalf("11th registration should be rate limited: %d %v", s, out)
	}
}

func TestAuthRequiredAndLogout(t *testing.T) {
	e := newEnv(t)
	token := e.register("alice", "d")

	for _, path := range []struct{ method, path string }{
		{"GET", "/v1/changes"}, {"GET", "/v1/notes/" + idA}, {"PUT", "/v1/notes/" + idA}, {"POST", "/v1/auth/logout"},
	} {
		if s, _ := e.call(path.method, path.path, "", nil); s != 401 {
			t.Errorf("%s %s without a token: want 401, got %d", path.method, path.path, s)
		}
		if s, _ := e.call(path.method, path.path, "shuin_bogus", nil); s != 401 {
			t.Errorf("%s %s with a bad token: want 401, got %d", path.method, path.path, s)
		}
	}

	if s, _ := e.call("GET", "/v1/changes", token, nil); s != 200 {
		t.Fatalf("valid token rejected: %d", s)
	}
	if s, _, _ := e.callRaw("POST", "/v1/auth/logout", token, nil, true); s != 204 {
		t.Fatalf("logout: %d", s)
	}
	if s, _ := e.call("GET", "/v1/changes", token, nil); s != 401 {
		t.Fatalf("token still works after logout: %d", s)
	}
}

func TestLogoutRevokesOnlyThatDevice(t *testing.T) {
	e := newEnv(t)
	t1 := e.register("alice", "one")
	_, out := e.login("alice", "correct horse battery", "two")
	t2 := out["token"].(string)

	e.callRaw("POST", "/v1/auth/logout", t1, nil, true)
	if s, _ := e.call("GET", "/v1/changes", t2, nil); s != 200 {
		t.Fatalf("other device was logged out too: %d", s)
	}
}

func TestUnknownEndpointIsJSON404(t *testing.T) {
	e := newEnv(t)
	s, out, _ := e.callRaw("GET", "/nope", "", nil, false)
	if s != 404 || out["error"].(obj)["code"] != "not_found" {
		t.Fatalf("unknown endpoint: %d %v", s, out)
	}
}
