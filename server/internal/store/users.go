package store

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"github.com/google/uuid"
)

type User struct {
	ID           string
	Username     string
	PasswordHash string
}

type Device struct {
	ID       string
	UserID   string
	Name     string
	LastSeen time.Time
}

func (s *Store) CountUsers(ctx context.Context) (int, error) {
	var n int
	err := s.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM users`).Scan(&n)
	return n, err
}

// CreateUser returns ErrUsernameTaken if the username exists (case-insensitively).
func (s *Store) CreateUser(ctx context.Context, username, passwordHash string) (User, error) {
	u := User{ID: uuid.NewString(), Username: username, PasswordHash: passwordHash}
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO users (id, username, password_hash, created_at) VALUES (?, ?, ?, ?)`,
		u.ID, u.Username, u.PasswordHash, formatTime(time.Now()))
	if isUniqueViolation(err) {
		return User{}, ErrUsernameTaken
	}
	return u, err
}

func (s *Store) UserByUsername(ctx context.Context, username string) (User, error) {
	var u User
	err := s.db.QueryRowContext(ctx,
		`SELECT id, username, password_hash FROM users WHERE username = ?`, username,
	).Scan(&u.ID, &u.Username, &u.PasswordHash)
	if errors.Is(err, sql.ErrNoRows) {
		return User{}, ErrNotFound
	}
	return u, err
}

// CreateDevice registers a device. tokenHash is the hash of the bearer token handed to the client.
func (s *Store) CreateDevice(ctx context.Context, userID, name, tokenHash string) (Device, error) {
	now := time.Now()
	d := Device{ID: uuid.NewString(), UserID: userID, Name: name, LastSeen: now}
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO devices (id, user_id, name, token_hash, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?)`,
		d.ID, d.UserID, d.Name, tokenHash, formatTime(now), formatTime(now))
	return d, err
}

// DeviceByTokenHash resolves a bearer token to its device. It refreshes last_seen_at at most hourly.
func (s *Store) DeviceByTokenHash(ctx context.Context, tokenHash string) (Device, error) {
	var d Device
	var seen string
	err := s.db.QueryRowContext(ctx,
		`SELECT id, user_id, name, last_seen_at FROM devices WHERE token_hash = ?`, tokenHash,
	).Scan(&d.ID, &d.UserID, &d.Name, &seen)
	if errors.Is(err, sql.ErrNoRows) {
		return Device{}, ErrNotFound
	}
	if err != nil {
		return Device{}, err
	}
	if t, perr := parseTime(seen); perr == nil {
		d.LastSeen = t
	}
	if time.Since(d.LastSeen) > time.Hour {
		now := time.Now()
		if _, err := s.db.ExecContext(ctx, `UPDATE devices SET last_seen_at = ? WHERE id = ?`, formatTime(now), d.ID); err == nil {
			d.LastSeen = now
		}
	}
	return d, nil
}

func (s *Store) DeleteDevice(ctx context.Context, id string) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM devices WHERE id = ?`, id)
	return err
}
