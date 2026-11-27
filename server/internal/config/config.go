// Package config reads the server configuration from environment variables.
package config

import (
	"fmt"
	"os"
	"strconv"
)

// Registration policies.
const (
	RegistrationFirst  = "first"  // only the very first account can register (default)
	RegistrationOpen   = "open"   // anyone can register
	RegistrationClosed = "closed" // nobody can register
)

type Config struct {
	Addr         string // SEAL_ADDR, default ":8080"
	DBPath       string // SEAL_DB, default "./data/seal.db"
	Registration string // SEAL_REGISTRATION: first | open | closed
	MaxBodyBytes int64  // SEAL_MAX_BODY_BYTES, per-note body limit, default 5 MiB
}

func Load() (Config, error) {
	c := Config{
		Addr:         getenv("SEAL_ADDR", ":8080"),
		DBPath:       getenv("SEAL_DB", "./data/seal.db"),
		Registration: getenv("SEAL_REGISTRATION", RegistrationFirst),
		MaxBodyBytes: 5 << 20,
	}
	switch c.Registration {
	case RegistrationFirst, RegistrationOpen, RegistrationClosed:
	default:
		return c, fmt.Errorf("SEAL_REGISTRATION must be first, open or closed (got %q)", c.Registration)
	}
	if v := os.Getenv("SEAL_MAX_BODY_BYTES"); v != "" {
		n, err := strconv.ParseInt(v, 10, 64)
		if err != nil || n <= 0 {
			return c, fmt.Errorf("SEAL_MAX_BODY_BYTES must be a positive integer (got %q)", v)
		}
		c.MaxBodyBytes = n
	}
	return c, nil
}

func getenv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
