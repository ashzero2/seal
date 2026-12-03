package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"shuin/server/internal/api"
	"shuin/server/internal/config"
	"shuin/server/internal/store"
)

func main() {
	log := slog.New(slog.NewTextHandler(os.Stderr, nil))
	run := serve
	// `shuind backup <file>`: a consistent copy of the live database, taken without stopping the server.
	if len(os.Args) == 3 && os.Args[1] == "backup" {
		run = func(log *slog.Logger) error { return backup(log, os.Args[2]) }
	} else if len(os.Args) > 1 {
		log.Error("usage: shuind [backup <file>]")
		os.Exit(2)
	}
	if err := run(log); err != nil {
		log.Error("fatal", "err", err)
		os.Exit(1)
	}
}

func backup(log *slog.Logger, dest string) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	if err := config.MoveLegacyDatabase(cfg.DBPath); err != nil {
		return err
	}
	if _, err := os.Stat(cfg.DBPath); err != nil {
		return fmt.Errorf("no database at %s: %w", cfg.DBPath, err)
	}
	ctx := context.Background()
	st, err := store.OpenExisting(ctx, cfg.DBPath)
	if err != nil {
		return err
	}
	defer st.Close()
	// VACUUM INTO refuses an existing file; write beside it and rename so a failed backup never
	// leaves a partial file in the rotation.
	tmp := dest + ".tmp"
	_ = os.Remove(tmp)
	if err := st.Backup(ctx, tmp); err != nil {
		_ = os.Remove(tmp)
		return fmt.Errorf("backup to %s: %w", dest, err)
	}
	if err := os.Rename(tmp, dest); err != nil {
		_ = os.Remove(tmp)
		return fmt.Errorf("backup to %s: %w", dest, err)
	}
	if err := os.Chmod(dest, 0o600); err != nil {
		return err
	}
	log.Info("backup written", "file", dest)
	return nil
}

func serve(log *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	if err := config.MoveLegacyDatabase(cfg.DBPath); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(cfg.DBPath), 0o700); err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	st, err := store.Open(ctx, cfg.DBPath)
	if err != nil {
		return err
	}
	defer st.Close()
	// Owner-only: the DB holds password hashes and notes (SQLite copies the mode to -wal/-shm).
	if err := os.Chmod(cfg.DBPath, 0o600); err != nil {
		log.Warn("could not restrict database permissions", "err", err)
	}

	srv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           api.New(cfg, st, log).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       60 * time.Second,
		WriteTimeout:      60 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	errc := make(chan error, 1)
	go func() {
		log.Info("shuin server listening", "addr", cfg.Addr, "db", cfg.DBPath, "registration", cfg.Registration)
		errc <- srv.ListenAndServe()
	}()

	select {
	case err := <-errc:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
	case <-ctx.Done():
		log.Info("shutting down")
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		return srv.Shutdown(shutdownCtx)
	}
	return nil
}
