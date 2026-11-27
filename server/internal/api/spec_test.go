package api_test

import (
	"net/http"
	"testing"
)

// The other tests validate every response against spec/openapi.yaml. This one proves the validator
// is actually capable of failing, so a passing suite means something.
func TestSpecValidatorRejectsDrift(t *testing.T) {
	e := newEnv(t)
	respond := func(status int) *http.Response {
		return &http.Response{StatusCode: status, Header: http.Header{"Content-Type": []string{"application/json"}}}
	}
	valid := `{"id":"` + idA + `","body":"x","body_format":"markdown","pinned":false,"archived":false,` +
		`"trashed":false,"deleted":false,"created_at":"2026-11-27T10:00:00Z","updated_at":"2026-11-27T10:00:00Z",` +
		`"trashed_at":null,"rev":1}`

	for name, tc := range map[string]struct {
		status int
		body   string
		ok     bool
	}{
		"valid note":                  {200, valid, true},
		"missing required rev":        {200, `{"id":"` + idA + `","body":"x","body_format":"markdown","created_at":"2026-11-27T10:00:00Z","updated_at":"2026-11-27T10:00:00Z"}`, false},
		"wrong type for rev":          {200, `{"id":"` + idA + `","body":"x","body_format":"markdown","created_at":"2026-11-27T10:00:00Z","updated_at":"2026-11-27T10:00:00Z","rev":"one"}`, false},
		"unknown body_format":         {200, `{"id":"` + idA + `","body":"x","body_format":"rtf","created_at":"2026-11-27T10:00:00Z","updated_at":"2026-11-27T10:00:00Z","rev":1}`, false},
		"undocumented status":         {418, `{"error":{"code":"teapot","message":"x"}}`, false},
		"error without code":          {404, `{"error":{"message":"x"}}`, false},
		"documented error is allowed": {404, `{"error":{"code":"note_not_found","message":"x"}}`, true},
	} {
		err := e.checkResponse("GET", "/v1/notes/"+idA, respond(tc.status), []byte(tc.body))
		if tc.ok && err != nil {
			t.Errorf("%s: should conform but got: %v", name, err)
		}
		if !tc.ok && err == nil {
			t.Errorf("%s: should have been rejected by the spec validator", name)
		}
	}
}
