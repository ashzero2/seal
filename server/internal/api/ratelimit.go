package api

import (
	"sync"
	"time"
)

// limiter counts recent failures per key (client address) in a sliding window.
type limiter struct {
	mu      sync.Mutex
	max     int
	window  time.Duration
	fails   map[string][]time.Time
	now     func() time.Time
	maxKeys int
}

func newLimiter(max int, window time.Duration) *limiter {
	return &limiter{max: max, window: window, fails: map[string][]time.Time{}, now: time.Now, maxKeys: 4096}
}

func (l *limiter) prune(key string) []time.Time {
	cutoff := l.now().Add(-l.window)
	kept := l.fails[key][:0]
	for _, t := range l.fails[key] {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	if len(kept) == 0 {
		delete(l.fails, key)
		return nil
	}
	l.fails[key] = kept
	return kept
}

func (l *limiter) allow(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.prune(key)) < l.max
}

func (l *limiter) fail(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.prune(key)
	// Keys are only pruned when revisited; a client cycling addresses would grow the map forever.
	if len(l.fails) >= l.maxKeys {
		cutoff := l.now().Add(-l.window)
		for k, times := range l.fails {
			if len(times) == 0 || !times[len(times)-1].After(cutoff) {
				delete(l.fails, k)
			}
		}
	}
	if len(l.fails) >= l.maxKeys {
		for k := range l.fails {
			delete(l.fails, k)
			break
		}
	}
	l.fails[key] = append(l.fails[key], l.now())
}

func (l *limiter) reset(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	delete(l.fails, key)
}
