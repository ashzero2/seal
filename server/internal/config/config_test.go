package config

import "testing"

func TestDefaults(t *testing.T) {
	for _, k := range []string{"SEAL_ADDR", "SEAL_DB", "SEAL_REGISTRATION", "SEAL_MAX_BODY_BYTES", "SEAL_TRUST_PROXY"} {
		t.Setenv(k, "")
	}
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if c.Addr != ":8080" || c.DBPath != "./data/seal.db" || c.Registration != RegistrationFirst || c.MaxBodyBytes != 5<<20 || c.TrustProxy {
		t.Fatalf("defaults: %+v", c)
	}
}

func TestOverridesAndValidation(t *testing.T) {
	t.Setenv("SEAL_ADDR", "127.0.0.1:9000")
	t.Setenv("SEAL_DB", "/data/x.db")
	t.Setenv("SEAL_REGISTRATION", "open")
	t.Setenv("SEAL_MAX_BODY_BYTES", "2048")
	c, err := Load()
	if err != nil || c.Addr != "127.0.0.1:9000" || c.DBPath != "/data/x.db" || c.Registration != RegistrationOpen || c.MaxBodyBytes != 2048 {
		t.Fatalf("overrides: %+v, %v", c, err)
	}

	for key, bad := range map[string]string{"SEAL_REGISTRATION": "everyone", "SEAL_MAX_BODY_BYTES": "-1"} {
		t.Setenv("SEAL_REGISTRATION", "first")
		t.Setenv("SEAL_MAX_BODY_BYTES", "")
		t.Setenv(key, bad)
		if _, err := Load(); err == nil {
			t.Errorf("%s=%q should be rejected", key, bad)
		}
	}
}
