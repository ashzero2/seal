package api_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"path/filepath"
	"testing"
	"time"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/getkin/kin-openapi/openapi3filter"
	"github.com/getkin/kin-openapi/routers"
	"github.com/getkin/kin-openapi/routers/legacy"

	"seal/server/internal/api"
	"seal/server/internal/config"
	"seal/server/internal/store"
)

// env is a running server plus a client that checks every response against spec/openapi.yaml.
type env struct {
	t      *testing.T
	srv    *httptest.Server
	router routers.Router
}

type obj = map[string]any

func newEnv(t *testing.T, tweak ...func(*config.Config)) *env {
	t.Helper()
	cfg := config.Config{Addr: ":0", Registration: config.RegistrationFirst, MaxBodyBytes: 5 << 20}
	for _, f := range tweak {
		f(&cfg)
	}
	st, err := store.Open(context.Background(), filepath.Join(t.TempDir(), "seal.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { st.Close() })
	srv := httptest.NewServer(api.New(cfg, st, nil).Handler())
	t.Cleanup(srv.Close)

	// The spec is the contract: load it once per env.
	doc, err := openapi3.NewLoader().LoadFromFile("../../../spec/openapi.yaml")
	if err != nil {
		t.Fatalf("load spec: %v", err)
	}
	if err := doc.Validate(context.Background()); err != nil {
		t.Fatalf("spec is invalid: %v", err)
	}
	router, err := legacy.NewRouter(doc)
	if err != nil {
		t.Fatal(err)
	}
	return &env{t: t, srv: srv, router: router}
}

// call performs a request and validates the response against the OpenAPI document.
func (e *env) call(method, path, token string, body any) (int, obj) {
	e.t.Helper()
	status, out, _ := e.callRaw(method, path, token, body, true)
	return status, out
}

// callUnchecked is for requests that intentionally violate the spec (malformed input); the
// response is still checked against the spec when validate is true.
func (e *env) callRaw(method, path, token string, body any, validate bool) (int, obj, http.Header) {
	e.t.Helper()
	var rdr io.Reader
	switch b := body.(type) {
	case nil:
	case string:
		rdr = bytes.NewBufferString(b)
	default:
		raw, err := json.Marshal(b)
		if err != nil {
			e.t.Fatal(err)
		}
		rdr = bytes.NewReader(raw)
	}
	req, err := http.NewRequest(method, e.srv.URL+path, rdr)
	if err != nil {
		e.t.Fatal(err)
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatal(err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(resp.Body)

	if validate {
		e.validateResponse(method, path, resp, raw)
	}
	var out obj
	if len(raw) > 0 {
		if err := json.Unmarshal(raw, &out); err != nil {
			e.t.Fatalf("%s %s: response is not JSON: %q", method, path, raw)
		}
	}
	return resp.StatusCode, out, resp.Header
}

func (e *env) validateResponse(method, path string, resp *http.Response, raw []byte) {
	e.t.Helper()
	if err := e.checkResponse(method, path, resp, raw); err != nil {
		e.t.Fatalf("%s %s -> %d does not match spec/openapi.yaml: %v\nbody: %s", method, path, resp.StatusCode, err, raw)
	}
}

// checkResponse returns nil if the response conforms to the spec.
func (e *env) checkResponse(method, path string, resp *http.Response, raw []byte) error {
	// Route lookup uses the spec's server URL; the request itself went to the test server.
	u, _ := url.Parse("http://localhost:8080" + path)
	specReq, _ := http.NewRequest(method, u.String(), nil)
	route, params, err := e.router.FindRoute(specReq)
	if err != nil {
		return fmt.Errorf("not in spec: %w", err)
	}
	in := &openapi3filter.ResponseValidationInput{
		RequestValidationInput: &openapi3filter.RequestValidationInput{
			Request: specReq, PathParams: params, Route: route,
			Options: &openapi3filter.Options{AuthenticationFunc: openapi3filter.NoopAuthenticationFunc},
		},
		Status: resp.StatusCode,
		Header: resp.Header,
		Body:   io.NopCloser(bytes.NewReader(raw)),
		// Without this, status codes the spec does not document pass silently.
		Options: &openapi3filter.Options{IncludeResponseStatus: true},
	}
	return openapi3filter.ValidateResponse(context.Background(), in)
}

// MARK: Domain helpers

func (e *env) register(username, device string) string {
	e.t.Helper()
	status, out := e.call("POST", "/v1/auth/register", "", obj{"username": username, "password": "correct horse battery", "device_name": device})
	if status != http.StatusCreated {
		e.t.Fatalf("register %s: %d %v", username, status, out)
	}
	return out["token"].(string)
}

func (e *env) login(username, password, device string) (int, obj) {
	e.t.Helper()
	return e.call("POST", "/v1/auth/login", "", obj{"username": username, "password": password, "device_name": device})
}

var base = time.Date(2026, 11, 27, 10, 0, 0, 0, time.UTC)

// noteBody builds a valid PUT body. Override fields by passing a map.
func noteBody(baseRev int, body string, extra ...obj) obj {
	n := obj{
		"base_rev": baseRev, "body": body, "body_format": "markdown",
		"pinned": false, "archived": false, "trashed": false, "deleted": false,
		"created_at": base.Format(time.RFC3339), "updated_at": base.Add(time.Minute).Format(time.RFC3339),
		"trashed_at": nil,
	}
	for _, x := range extra {
		for k, v := range x {
			n[k] = v
		}
	}
	return n
}

const (
	idA = "11111111-1111-4111-8111-111111111111"
	idB = "22222222-2222-4222-8222-222222222222"
	idC = "33333333-3333-4333-8333-333333333333"
)

func (e *env) put(token, id string, body obj) (int, obj) {
	e.t.Helper()
	return e.call("PUT", "/v1/notes/"+id, token, body)
}

func num(v any) int { f, _ := v.(float64); return int(f) }
