package api

import (
	"testing"
	"time"
)

func TestCursorRoundTrip(t *testing.T) {
	for _, seq := range []int64{0, 1, 42, 1 << 40} {
		got, err := decodeCursor(encodeCursor(seq))
		if err != nil || got != seq {
			t.Errorf("seq %d: got %d, %v", seq, got, err)
		}
	}
	for _, bad := range []string{"!!!", "", "MTp4", "Mjox", "MTotMQ"} { // not base64 / not "1:<n>" / negative
		if _, err := decodeCursor(bad); err == nil {
			t.Errorf("decodeCursor(%q) should fail", bad)
		}
	}
}

func TestLimiterWindow(t *testing.T) {
	now := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	l := newLimiter(3, time.Minute)
	l.now = func() time.Time { return now }

	for i := 0; i < 3; i++ {
		if !l.allow("ip") {
			t.Fatalf("attempt %d should be allowed", i+1)
		}
		l.fail("ip")
	}
	if l.allow("ip") {
		t.Fatal("should be blocked after 3 failures")
	}
	if !l.allow("other") {
		t.Fatal("other clients are unaffected")
	}
	now = now.Add(61 * time.Second)
	if !l.allow("ip") {
		t.Fatal("failures should expire after the window")
	}
	l.fail("ip")
	l.reset("ip")
	if len(l.fails) != 0 {
		t.Fatal("reset should clear the key")
	}
}
