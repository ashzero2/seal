package config

import (
	"fmt"
	"os"
	"strconv"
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
		Addr:         getenv("SEAL_ADDR", ":8080"),
		DBPath:       getenv("SEAL_DB", "./data/seal.db"),
		Registration: getenv("SEAL_REGISTRATION", RegistrationFirst),
		MaxBodyBytes: 5 << 20,
		TrustProxy:   getenv("SEAL_TRUST_PROXY", "") == "1" || getenv("SEAL_TRUST_PROXY", "") == "true",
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
