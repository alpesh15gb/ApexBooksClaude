// Command apexbooks-server stores ApexBooks users and their books, so the
// app can sign in from any browser or device and see the same books.
//
//	apexbooks-server                      run the API (default)
//	apexbooks-server migrate              apply database migrations and exit
//	apexbooks-server list-users           print every account
//	apexbooks-server reset-password EMAIL set a new password (read from stdin) and sign out everywhere
//	apexbooks-server healthcheck          exit 0 when the API answers (for Docker)
package main

import (
	"bufio"
	"context"
	"crypto/subtle"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	"golang.org/x/crypto/bcrypt"
)

func env(key, def string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return def
}

func loadConfig() (Config, error) {
	cfg := Config{
		Addr:          env("ADDR", ":8080"),
		DatabaseURL:   env("DATABASE_URL", ""),
		SignupMode:    strings.ToLower(env("SIGNUP_MODE", "first")),
		SignupCode:    env("SIGNUP_CODE", ""),
		TrustProxy:    env("TRUST_PROXY", "true") == "true",
		MaxSnapshotMB: atoiDefault(env("MAX_SNAPSHOT_MB", "50"), 50),
		KeepVersions:  atoiDefault(env("KEEP_VERSIONS", "30"), 30),
		MaxCompanies:  atoiDefault(env("MAX_COMPANIES", "20"), 20),
		SessionDays:   atoiDefault(env("SESSION_DAYS", "90"), 90),
		BcryptCost:    atoiDefault(env("BCRYPT_COST", "12"), 12),
	}
	for _, o := range strings.Split(env("ALLOWED_ORIGINS", ""), ",") {
		if o = strings.TrimSpace(o); o != "" {
			cfg.AllowedOrigins = append(cfg.AllowedOrigins, o)
		}
	}
	if cfg.DatabaseURL == "" {
		return cfg, errors.New("DATABASE_URL is not set")
	}
	switch cfg.SignupMode {
	case "first", "code", "open", "closed":
	default:
		return cfg, fmt.Errorf("SIGNUP_MODE must be first, code, open or closed, not %q", cfg.SignupMode)
	}
	if cfg.SignupMode == "code" && len(cfg.SignupCode) < 8 {
		return cfg, errors.New("SIGNUP_MODE=code needs a SIGNUP_CODE of at least 8 characters")
	}
	if cfg.KeepVersions < 1 {
		cfg.KeepVersions = 1
	}
	if cfg.BcryptCost < bcrypt.MinCost {
		cfg.BcryptCost = bcrypt.DefaultCost
	}
	return cfg, nil
}

func main() {
	log.SetFlags(log.LstdFlags | log.LUTC)
	cmd := "serve"
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	if cmd == "healthcheck" {
		os.Exit(healthcheck())
	}
	cfg, err := loadConfig()
	if err != nil {
		log.Fatal(err)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	store, err := openStore(ctx, cfg.DatabaseURL)
	if err != nil {
		log.Fatal(err)
	}
	defer store.Close()
	if err := store.Migrate(ctx); err != nil {
		log.Fatalf("migrate: %v", err)
	}
	switch cmd {
	case "serve":
		serve(ctx, cfg, store)
	case "migrate":
		log.Print("migrations applied")
	case "list-users":
		users, err := store.ListUsers(ctx)
		if err != nil {
			log.Fatal(err)
		}
		for _, u := range users {
			fmt.Printf("%s  %s  %s\n", u.CreatedAt.Format("2006-01-02"), u.Email, u.Name)
		}
	case "reset-password":
		if len(os.Args) < 3 {
			log.Fatal("usage: apexbooks-server reset-password EMAIL  (new password on stdin)")
		}
		if err := resetPassword(ctx, store, os.Args[2], cfg.BcryptCost); err != nil {
			log.Fatal(err)
		}
		fmt.Println("Password changed; that account is signed out on every device.")
	default:
		log.Fatalf("unknown command %q", cmd)
	}
}

func resetPassword(ctx context.Context, store *Store, email string, cost int) error {
	u, _, err := store.UserByEmail(ctx, normaliseEmail(email))
	if err != nil {
		return fmt.Errorf("no account for %s", email)
	}
	fmt.Fprint(os.Stderr, "New password: ")
	line, err := bufio.NewReader(os.Stdin).ReadString('\n')
	if err != nil && line == "" {
		return err
	}
	pw := strings.TrimRight(line, "\r\n")
	if len([]rune(pw)) < minPassword || len(pw) > 72 {
		return errors.New("use a password of 8 to 72 characters")
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(pw), cost)
	if err != nil {
		return err
	}
	if err := store.SetPassword(ctx, u.ID, string(hash)); err != nil {
		return err
	}
	return store.DeleteUserSessions(ctx, u.ID)
}

func serve(ctx context.Context, cfg Config, store *Store) {
	srv := newServer(cfg, store)
	httpSrv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           logRequests(srv.routes()),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       5 * time.Minute,
		WriteTimeout:      5 * time.Minute,
		IdleTimeout:       2 * time.Minute,
	}
	go func() {
		t := time.NewTicker(6 * time.Hour)
		defer t.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-t.C:
				if err := store.DeleteExpiredSessions(ctx); err != nil {
					log.Printf("cleaning sessions: %v", err)
				}
				srv.limiter.sweep()
			}
		}
	}()
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		_ = httpSrv.Shutdown(shutdown)
	}()
	log.Printf("apexbooks-server listening on %s (signup: %s)", cfg.Addr, cfg.SignupMode)
	if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(code int) {
	r.status = code
	r.ResponseWriter.WriteHeader(code)
}

// logRequests logs method, path, status and time; never bodies or tokens.
func logRequests(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		rec := &statusRecorder{ResponseWriter: w, status: 200}
		next.ServeHTTP(rec, r)
		if r.URL.Path != "/api/health" {
			log.Printf("%s %s %d %s", r.Method, r.URL.Path, rec.status, time.Since(start).Round(time.Millisecond))
		}
	})
}

func healthcheck() int {
	addr := env("ADDR", ":8080")
	if strings.HasPrefix(addr, ":") {
		addr = "127.0.0.1" + addr
	}
	c := http.Client{Timeout: 4 * time.Second}
	resp, err := c.Get("http://" + addr + "/api/health")
	if err != nil {
		return 1
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return 1
	}
	return 0
}

func constantEq(a, b string) bool {
	return b != "" && subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1
}

// limiter counts attempts per key in fixed windows, in memory.
type limiter struct {
	mu   sync.Mutex
	hits map[string]*window
}

type window struct {
	start time.Time
	n     int
	span  time.Duration
}

func newLimiter() *limiter { return &limiter{hits: map[string]*window{}} }

func (l *limiter) allow(key string, max int, span time.Duration) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	w := l.hits[key]
	if w == nil || now.Sub(w.start) > span {
		w = &window{start: now, span: span}
		l.hits[key] = w
	}
	w.n++
	return w.n <= max
}

func (l *limiter) reset(key string) {
	l.mu.Lock()
	delete(l.hits, key)
	l.mu.Unlock()
}

func (l *limiter) sweep() {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	for k, w := range l.hits {
		if now.Sub(w.start) > w.span {
			delete(l.hits, k)
		}
	}
}
