package config

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const (
	RegistrationFirst  = "first"
	RegistrationOpen   = "open"
	RegistrationClosed = "closed"
)

type Config struct {
	Addr         string
	DBPath       string
	Registration string
	MaxBodyBytes int64 // per-note body, not the whole request
	// TrustProxy takes the client address from the last X-Forwarded-For hop. Set it only behind a
	// reverse proxy that appends to that header (the deploy kit's Caddy does).
	TrustProxy bool
}

func Load() (Config, error) {
	c := Config{
		Addr:         getenv("SHUIN_ADDR", ":8080"),
		DBPath:       getenv("SHUIN_DB", "./data/shuin.db"),
		Registration: getenv("SHUIN_REGISTRATION", RegistrationFirst),
		MaxBodyBytes: 5 << 20,
		TrustProxy:   getenv("SHUIN_TRUST_PROXY", "") == "1" || getenv("SHUIN_TRUST_PROXY", "") == "true",
	}
	switch c.Registration {
	case RegistrationFirst, RegistrationOpen, RegistrationClosed:
	default:
		return c, fmt.Errorf("SHUIN_REGISTRATION must be first, open or closed (got %q)", c.Registration)
	}
	if v := getenv("SHUIN_MAX_BODY_BYTES", ""); v != "" {
		n, err := strconv.ParseInt(v, 10, 64)
		if err != nil || n <= 0 {
			return c, fmt.Errorf("SHUIN_MAX_BODY_BYTES must be a positive integer (got %q)", v)
		}
		c.MaxBodyBytes = n
	}
	return c, nil
}

// Servers set up before the rename to Shuin (ADR-009) still have SEAL_* settings.
func getenv(key, fallback string) string {
	for _, k := range []string{key, "SEAL_" + strings.TrimPrefix(key, "SHUIN_")} {
		if v := os.Getenv(k); v != "" {
			return v
		}
	}
	return fallback
}

// MoveLegacyDatabase renames a seal.db beside path, with its WAL files, to path's name. It does
// nothing once path exists, so an interrupted move finishes on the next start.
func MoveLegacyDatabase(path string) error {
	if filepath.Base(path) != "shuin.db" {
		return nil
	}
	legacy := filepath.Join(filepath.Dir(path), "seal.db")
	if _, err := os.Stat(path); !errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if _, err := os.Stat(legacy); err != nil {
		return nil
	}
	// The WAL first: a database moved without its WAL would open without the latest writes.
	for _, suffix := range []string{"-wal", "-shm", ""} {
		if err := os.Rename(legacy+suffix, path+suffix); err != nil && !errors.Is(err, fs.ErrNotExist) {
			return fmt.Errorf("move %s to %s: %w", legacy+suffix, path+suffix, err)
		}
	}
	return nil
}
