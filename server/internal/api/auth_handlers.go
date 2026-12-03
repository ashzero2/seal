package api

import (
	"errors"
	"net"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"shuin/server/internal/auth"
	"shuin/server/internal/config"
	"shuin/server/internal/store"
)

type credentials struct {
	Username   string `json:"username"`
	Password   string `json:"password"`
	DeviceName string `json:"device_name"`
}

type sessionJSON struct {
	Token    string `json:"token"`
	DeviceID string `json:"device_id"`
	UserID   string `json:"user_id"`
}

// clientKey is the rate-limit identity: normally the socket address. Behind a proxy all clients
// share that address, so when TrustProxy is set the last X-Forwarded-For hop is used instead.
func clientKey(r *http.Request, trustProxy bool) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	if !trustProxy {
		return host
	}
	forwarded := r.Header.Values("X-Forwarded-For")
	if len(forwarded) == 0 {
		return host
	}
	// Caddy appends the address it saw, so the rightmost entry is the one it can vouch for.
	parts := strings.Split(forwarded[len(forwarded)-1], ",")
	last := strings.TrimSpace(parts[len(parts)-1])
	if last == "" {
		return host
	}
	if h, _, err := net.SplitHostPort(last); err == nil {
		last = h
	}
	return last
}

func (c *credentials) validate() (problem string) {
	c.Username = strings.TrimSpace(c.Username)
	c.DeviceName = strings.TrimSpace(c.DeviceName)
	if n := utf8.RuneCountInString(c.Username); n < 1 || n > 64 {
		return "username must be 1-64 characters"
	}
	if strings.IndexFunc(c.Username, unicode.IsControl) >= 0 {
		return "username must not contain control characters"
	}
	if n := utf8.RuneCountInString(c.Password); n < 8 || n > 1024 {
		return "password must be 8-1024 characters"
	}
	if utf8.RuneCountInString(c.DeviceName) > 128 {
		return "device_name must be at most 128 characters"
	}
	if c.DeviceName == "" {
		c.DeviceName = "Unnamed device"
	}
	return ""
}

func (s *Server) newSession(w http.ResponseWriter, r *http.Request, status int, user store.User, deviceName string) {
	token, hash, err := auth.NewToken()
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	dev, err := s.store.CreateDevice(r.Context(), user.ID, deviceName, hash)
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	writeJSON(w, status, sessionJSON{Token: token, DeviceID: dev.ID, UserID: user.ID})
}

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	key := clientKey(r, s.cfg.TrustProxy)
	if !s.registerLimiter.allow(key) {
		w.Header().Set("Retry-After", "900")
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many registration attempts; try again later")
		return
	}
	s.registerLimiter.fail(key) // every attempt costs an Argon2 hash, so successes count too

	var c credentials
	if !s.decodeJSON(w, r, &c) {
		return
	}
	if msg := c.validate(); msg != "" {
		writeError(w, http.StatusBadRequest, "invalid_credentials_format", msg)
		return
	}

	// Policy check and user creation must be atomic, or two concurrent first registrations both succeed.
	s.registerMu.Lock()
	defer s.registerMu.Unlock()

	switch s.cfg.Registration {
	case config.RegistrationClosed:
		writeError(w, http.StatusForbidden, "registration_closed", "registration is closed on this server")
		return
	case config.RegistrationFirst:
		n, err := s.store.CountUsers(r.Context())
		if err != nil {
			s.internalError(w, r, err)
			return
		}
		if n > 0 {
			writeError(w, http.StatusForbidden, "registration_closed", "this server already has an account")
			return
		}
	}

	hash, err := auth.HashPassword(c.Password)
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	user, err := s.store.CreateUser(r.Context(), c.Username, hash)
	if errors.Is(err, store.ErrUsernameTaken) {
		writeError(w, http.StatusConflict, "username_taken", "that username is already taken")
		return
	}
	if err != nil {
		s.internalError(w, r, err)
		return
	}
	s.newSession(w, r, http.StatusCreated, user, c.DeviceName)
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	var c credentials
	if !s.decodeJSON(w, r, &c) {
		return
	}
	key := clientKey(r, s.cfg.TrustProxy)
	if !s.limiter.allow(key) {
		w.Header().Set("Retry-After", "900")
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many failed logins; try again later")
		return
	}
	// Same shape rules as register minus the password length floor, so login does not reveal policy.
	c.Username = strings.TrimSpace(c.Username)
	c.DeviceName = strings.TrimSpace(c.DeviceName)
	if c.DeviceName == "" {
		c.DeviceName = "Unnamed device"
	}
	if utf8.RuneCountInString(c.DeviceName) > 128 {
		writeError(w, http.StatusBadRequest, "invalid_credentials_format", "device_name must be at most 128 characters")
		return
	}

	user, err := s.store.UserByUsername(r.Context(), c.Username)
	switch {
	case errors.Is(err, store.ErrNotFound):
		auth.BurnPasswordCheck(c.Password)
	case err != nil:
		s.internalError(w, r, err)
		return
	}
	if err != nil || !auth.VerifyPassword(c.Password, user.PasswordHash) {
		s.limiter.fail(key)
		writeError(w, http.StatusUnauthorized, "invalid_credentials", "wrong username or password")
		return
	}
	s.limiter.reset(key)
	s.newSession(w, r, http.StatusOK, user, c.DeviceName)
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteDevice(r.Context(), deviceFrom(r.Context()).ID); err != nil {
		s.internalError(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
