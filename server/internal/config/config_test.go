package config

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDefaults(t *testing.T) {
	for _, k := range []string{"SHUIN_ADDR", "SHUIN_DB", "SHUIN_REGISTRATION", "SHUIN_MAX_BODY_BYTES", "SHUIN_TRUST_PROXY"} {
		t.Setenv(k, "")
		t.Setenv("SEAL_"+k[len("SHUIN_"):], "")
	}
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if c.Addr != ":8080" || c.DBPath != "./data/shuin.db" || c.Registration != RegistrationFirst || c.MaxBodyBytes != 5<<20 || c.TrustProxy {
		t.Fatalf("defaults: %+v", c)
	}
}

func TestOverridesAndValidation(t *testing.T) {
	t.Setenv("SHUIN_ADDR", "127.0.0.1:9000")
	t.Setenv("SHUIN_DB", "/data/x.db")
	t.Setenv("SHUIN_REGISTRATION", "open")
	t.Setenv("SHUIN_MAX_BODY_BYTES", "2048")
	c, err := Load()
	if err != nil || c.Addr != "127.0.0.1:9000" || c.DBPath != "/data/x.db" || c.Registration != RegistrationOpen || c.MaxBodyBytes != 2048 {
		t.Fatalf("overrides: %+v, %v", c, err)
	}

	for key, bad := range map[string]string{"SHUIN_REGISTRATION": "everyone", "SHUIN_MAX_BODY_BYTES": "-1"} {
		t.Setenv("SHUIN_REGISTRATION", "first")
		t.Setenv("SHUIN_MAX_BODY_BYTES", "")
		t.Setenv(key, bad)
		if _, err := Load(); err == nil {
			t.Errorf("%s=%q should be rejected", key, bad)
		}
	}
}

func TestLegacySettings(t *testing.T) {
	t.Setenv("SHUIN_REGISTRATION", "")
	t.Setenv("SEAL_REGISTRATION", "closed")
	t.Setenv("SHUIN_DB", "/data/new.db")
	t.Setenv("SEAL_DB", "/data/old.db")
	c, err := Load()
	if err != nil || c.Registration != RegistrationClosed || c.DBPath != "/data/new.db" {
		t.Fatalf("a SEAL_ setting applies only when the SHUIN_ one is unset: %+v, %v", c, err)
	}
}

func TestMoveLegacyDatabase(t *testing.T) {
	dir := t.TempDir()
	write := func(name, body string) {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	read := func(name string) string {
		b, _ := os.ReadFile(filepath.Join(dir, name))
		return string(b)
	}
	write("seal.db", "db")
	write("seal.db-wal", "wal")
	path := filepath.Join(dir, "shuin.db")
	if err := MoveLegacyDatabase(path); err != nil {
		t.Fatal(err)
	}
	if read("shuin.db") != "db" || read("shuin.db-wal") != "wal" || read("seal.db") != "" {
		t.Fatalf("seal.db and its WAL should move to shuin.db: %q %q", read("shuin.db"), read("shuin.db-wal"))
	}

	write("seal.db", "stale")
	if err := MoveLegacyDatabase(path); err != nil || read("shuin.db") != "db" {
		t.Fatalf("an existing shuin.db is never replaced: %q, %v", read("shuin.db"), err)
	}
}
