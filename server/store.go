package main

import (
	"context"
	"crypto/rand"
	"embed"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed migrations/*.sql
var migrationFiles embed.FS

// Store keeps users, sessions, companies and their book snapshots in
// PostgreSQL.
type Store struct {
	pool *pgxpool.Pool
}

var (
	errNotFound     = errors.New("not found")
	errEmailTaken   = errors.New("email taken")
	errVersionClash = errors.New("version clash")
	errOldFormat    = errors.New("older format than the stored books")
)

func openStore(ctx context.Context, url string) (*Store, error) {
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		return nil, fmt.Errorf("DATABASE_URL: %w", err)
	}
	if cfg.MaxConns > 10 {
		cfg.MaxConns = 10
	}
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, err
	}
	// The database container may still be starting.
	deadline := time.Now().Add(60 * time.Second)
	for {
		err = pool.Ping(ctx)
		if err == nil || time.Now().After(deadline) {
			break
		}
		time.Sleep(2 * time.Second)
	}
	if err != nil {
		pool.Close()
		return nil, fmt.Errorf("database not reachable: %w", err)
	}
	return &Store{pool: pool}, nil
}

func (s *Store) Close() { s.pool.Close() }

// Migrate applies every migration in migrations/ that has not run yet, in
// file-name order, each in its own transaction.
func (s *Store) Migrate(ctx context.Context) error {
	if _, err := s.pool.Exec(ctx, `CREATE TABLE IF NOT EXISTS schema_migrations (
		name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())`); err != nil {
		return err
	}
	names, err := fs.Glob(migrationFiles, "migrations/*.sql")
	if err != nil {
		return err
	}
	sort.Strings(names)
	for _, name := range names {
		var done bool
		if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM schema_migrations WHERE name = $1)`, name).Scan(&done); err != nil {
			return err
		}
		if done {
			continue
		}
		sql, err := migrationFiles.ReadFile(name)
		if err != nil {
			return err
		}
		err = pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
			// Serialise concurrent starts of several server copies.
			if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(727274)`); err != nil {
				return err
			}
			var again bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM schema_migrations WHERE name = $1)`, name).Scan(&again); err != nil || again {
				return err
			}
			if _, err := tx.Exec(ctx, string(sql)); err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
			_, err := tx.Exec(ctx, `INSERT INTO schema_migrations (name) VALUES ($1)`, name)
			return err
		})
		if err != nil {
			return err
		}
	}
	return nil
}

func newID() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	h := hex.EncodeToString(b[:])
	return h[0:8] + "-" + h[8:12] + "-" + h[12:16] + "-" + h[16:20] + "-" + h[20:32]
}

// ---- users -----------------------------------------------------------------

type User struct {
	ID        string    `json:"id"`
	Email     string    `json:"email"`
	Name      string    `json:"name"`
	CreatedAt time.Time `json:"createdAt"`
}

func (s *Store) CountUsers(ctx context.Context) (int, error) {
	var n int
	err := s.pool.QueryRow(ctx, `SELECT count(*) FROM users`).Scan(&n)
	return n, err
}

func (s *Store) CreateUser(ctx context.Context, email, name, passwordHash string) (User, error) {
	u := User{ID: newID(), Email: email, Name: name}
	err := s.pool.QueryRow(ctx,
		`INSERT INTO users (id, email, name, password_hash) VALUES ($1, $2, $3, $4) RETURNING created_at`,
		u.ID, email, name, passwordHash).Scan(&u.CreatedAt)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return User{}, errEmailTaken
	}
	return u, err
}

// UserByEmail returns the user and their password hash.
func (s *Store) UserByEmail(ctx context.Context, email string) (User, string, error) {
	var u User
	var hash string
	err := s.pool.QueryRow(ctx, `SELECT id, email, name, created_at, password_hash FROM users WHERE email = $1`, email).
		Scan(&u.ID, &u.Email, &u.Name, &u.CreatedAt, &hash)
	if errors.Is(err, pgx.ErrNoRows) {
		return User{}, "", errNotFound
	}
	return u, hash, err
}

func (s *Store) SetPassword(ctx context.Context, userID, passwordHash string) error {
	tag, err := s.pool.Exec(ctx, `UPDATE users SET password_hash = $2 WHERE id = $1`, userID, passwordHash)
	if err == nil && tag.RowsAffected() == 0 {
		return errNotFound
	}
	return err
}

func (s *Store) PasswordHash(ctx context.Context, userID string) (string, error) {
	var hash string
	err := s.pool.QueryRow(ctx, `SELECT password_hash FROM users WHERE id = $1`, userID).Scan(&hash)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", errNotFound
	}
	return hash, err
}

func (s *Store) ListUsers(ctx context.Context) ([]User, error) {
	rows, err := s.pool.Query(ctx, `SELECT id, email, name, created_at FROM users ORDER BY created_at`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (User, error) {
		var u User
		err := r.Scan(&u.ID, &u.Email, &u.Name, &u.CreatedAt)
		return u, err
	})
}

// ---- sessions --------------------------------------------------------------

func (s *Store) CreateSession(ctx context.Context, tokenHash []byte, userID, device string, expires time.Time) error {
	_, err := s.pool.Exec(ctx,
		`INSERT INTO sessions (token_hash, user_id, device, expires_at) VALUES ($1, $2, $3, $4)`,
		tokenHash, userID, device, expires)
	return err
}

// SessionUser returns the user a live session belongs to, and extends the
// session (at most once an hour) so devices in regular use stay signed in.
func (s *Store) SessionUser(ctx context.Context, tokenHash []byte, extendTo time.Time) (User, error) {
	var u User
	var lastSeen time.Time
	err := s.pool.QueryRow(ctx, `SELECT u.id, u.email, u.name, u.created_at, s.last_seen_at
		FROM sessions s JOIN users u ON u.id = s.user_id
		WHERE s.token_hash = $1 AND s.expires_at > now()`, tokenHash).
		Scan(&u.ID, &u.Email, &u.Name, &u.CreatedAt, &lastSeen)
	if errors.Is(err, pgx.ErrNoRows) {
		return User{}, errNotFound
	}
	if err != nil {
		return User{}, err
	}
	if time.Since(lastSeen) > time.Hour {
		_, _ = s.pool.Exec(ctx, `UPDATE sessions SET last_seen_at = now(), expires_at = $2 WHERE token_hash = $1`, tokenHash, extendTo)
	}
	return u, nil
}

func (s *Store) DeleteSession(ctx context.Context, tokenHash []byte) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE token_hash = $1`, tokenHash)
	return err
}

func (s *Store) DeleteUserSessions(ctx context.Context, userID string) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE user_id = $1`, userID)
	return err
}

// DeleteOtherSessions signs a user out everywhere except the session [keep].
func (s *Store) DeleteOtherSessions(ctx context.Context, userID string, keep []byte) (int64, error) {
	tag, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE user_id = $1 AND token_hash <> $2`, userID, keep)
	return tag.RowsAffected(), err
}

func (s *Store) DeleteExpiredSessions(ctx context.Context) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM sessions WHERE expires_at <= now()`)
	return err
}

// ---- companies and snapshots ----------------------------------------------

type Company struct {
	ID        string    `json:"id"`
	Name      string    `json:"name"`
	GSTIN     string    `json:"gstin"`
	Version   int       `json:"version"`
	Size      int       `json:"size"`
	Format    int       `json:"format"`
	CreatedAt time.Time `json:"createdAt"`
	UpdatedAt time.Time `json:"updatedAt"`
	Device    string    `json:"updatedBy"`
}

const companyCols = `id, name, gstin, version, size, format, created_at, updated_at, updated_by`

func scanCompany(r pgx.Row) (Company, error) {
	var c Company
	err := r.Scan(&c.ID, &c.Name, &c.GSTIN, &c.Version, &c.Size, &c.Format, &c.CreatedAt, &c.UpdatedAt, &c.Device)
	return c, err
}

func (s *Store) ListCompanies(ctx context.Context, userID string) ([]Company, error) {
	rows, err := s.pool.Query(ctx, `SELECT `+companyCols+` FROM companies WHERE user_id = $1 AND deleted_at IS NULL ORDER BY created_at`, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Company, error) { return scanCompany(r) })
}

func (s *Store) CountCompanies(ctx context.Context, userID string) (int, error) {
	var n int
	err := s.pool.QueryRow(ctx, `SELECT count(*) FROM companies WHERE user_id = $1 AND deleted_at IS NULL`, userID).Scan(&n)
	return n, err
}

func (s *Store) CreateCompany(ctx context.Context, userID, name, gstin, device string) (Company, error) {
	return scanCompany(s.pool.QueryRow(ctx,
		`INSERT INTO companies (id, user_id, name, gstin, updated_by) VALUES ($1, $2, $3, $4, $5) RETURNING `+companyCols,
		newID(), userID, name, gstin, device))
}

func (s *Store) GetCompany(ctx context.Context, userID, id string) (Company, error) {
	c, err := scanCompany(s.pool.QueryRow(ctx, `SELECT `+companyCols+` FROM companies WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL`, id, userID))
	if errors.Is(err, pgx.ErrNoRows) {
		return Company{}, errNotFound
	}
	return c, err
}

// DeletedCompanies lists the ids of the user's deleted companies, so devices
// that still hold one remove it instead of uploading it again.
func (s *Store) DeletedCompanies(ctx context.Context, userID string) ([]string, error) {
	rows, err := s.pool.Query(ctx, `SELECT id FROM companies WHERE user_id = $1 AND deleted_at IS NOT NULL ORDER BY deleted_at`, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// DeleteCompany removes a company's books and every kept copy of them,
// leaving only a marker that it was deleted.
func (s *Store) DeleteCompany(ctx context.Context, userID, id, device string) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE companies SET deleted_at = now(), name = '', gstin = '', size = 0,
			updated_at = now(), updated_by = $3 WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL`, id, userID, device)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errNotFound
		}
		_, err = tx.Exec(ctx, `DELETE FROM snapshots WHERE company_id = $1`, id)
		return err
	})
}

// RenameCompany changes the name shown for a company on every device.
func (s *Store) RenameCompany(ctx context.Context, userID, id, name string) (Company, error) {
	c, err := scanCompany(s.pool.QueryRow(ctx, `UPDATE companies SET name = $3, updated_at = now()
		WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL RETURNING `+companyCols, id, userID, name))
	if errors.Is(err, pgx.ErrNoRows) {
		return Company{}, errNotFound
	}
	return c, err
}

// Snapshot returns the company's current books (nil when none were uploaded).
func (s *Store) Snapshot(ctx context.Context, userID, id string) (Company, []byte, error) {
	c, err := s.GetCompany(ctx, userID, id)
	if err != nil || c.Version == 0 {
		return c, nil, err
	}
	var data []byte
	err = s.pool.QueryRow(ctx, `SELECT data FROM snapshots WHERE company_id = $1 AND version = $2 AND kind = 'books'`, id, c.Version).Scan(&data)
	if errors.Is(err, pgx.ErrNoRows) {
		return c, nil, errNotFound
	}
	return c, data, err
}

// PutSnapshot stores new books for the company as version base+1. It fails
// with errVersionClash when another device uploaded since [base], unless
// [force] is set, and always with errOldFormat when the stored books are in a
// newer format. Older versions are kept up to [keep] per company.
func (s *Store) PutSnapshot(ctx context.Context, userID, id string, base int, force bool, format int, data []byte, name, gstin, device string, keep int) (Company, error) {
	var out Company
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		var current, storedFormat int
		err := tx.QueryRow(ctx, `SELECT version, format FROM companies WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL FOR UPDATE`, id, userID).Scan(&current, &storedFormat)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		if format < storedFormat {
			return errOldFormat
		}
		if current != base && !force {
			out.Version = current
			return errVersionClash
		}
		next := current + 1
		if _, err := tx.Exec(ctx, `INSERT INTO snapshots (company_id, version, kind, data, size, device, format) VALUES ($1, $2, 'books', $3, $4, $5, $6)`,
			id, next, data, len(data), device, format); err != nil {
			return err
		}
		out, err = scanCompany(tx.QueryRow(ctx, `UPDATE companies SET version = $2, size = $3,
			name = CASE WHEN $4 = '' THEN name ELSE $4 END, gstin = $5, updated_at = now(), updated_by = $6, format = $7
			WHERE id = $1 RETURNING `+companyCols, id, next, len(data), name, gstin, device, format))
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `DELETE FROM snapshots WHERE company_id = $1 AND kind = 'books' AND version <= $2`, id, next-keep)
		return err
	})
	if errors.Is(err, errVersionClash) {
		return out, err
	}
	return out, err
}

// PutConflictCopy keeps a device's books that lost a clash, so nothing a
// user typed is ever thrown away on the server. The newest 10 per company
// are kept.
func (s *Store) PutConflictCopy(ctx context.Context, userID, id string, format int, data []byte, device string) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		var version int
		err := tx.QueryRow(ctx, `SELECT version FROM companies WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL`, id, userID).Scan(&version)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO snapshots (company_id, version, kind, data, size, device, format) VALUES ($1, $2, 'conflict', $3, $4, $5, $6)`,
			id, version, data, len(data), device, format); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `DELETE FROM snapshots WHERE company_id = $1 AND kind = 'conflict' AND id NOT IN
			(SELECT id FROM snapshots WHERE company_id = $1 AND kind = 'conflict' ORDER BY id DESC LIMIT 10)`, id)
		return err
	})
}

type SnapshotInfo struct {
	ID        int64     `json:"id"`
	Version   int       `json:"version"`
	Kind      string    `json:"kind"`
	Size      int       `json:"size"`
	Format    int       `json:"format"`
	CreatedAt time.Time `json:"createdAt"`
	Device    string    `json:"device"`
}

func (s *Store) History(ctx context.Context, userID, id string) ([]SnapshotInfo, error) {
	if _, err := s.GetCompany(ctx, userID, id); err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT id, version, kind, size, format, created_at, device FROM snapshots
		WHERE company_id = $1 ORDER BY id DESC`, id)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (SnapshotInfo, error) {
		var i SnapshotInfo
		err := r.Scan(&i.ID, &i.Version, &i.Kind, &i.Size, &i.Format, &i.CreatedAt, &i.Device)
		return i, err
	})
}

// OldSnapshot returns one kept snapshot (current, older or conflict copy).
func (s *Store) OldSnapshot(ctx context.Context, userID, id string, snapID int64) ([]byte, error) {
	var data []byte
	err := s.pool.QueryRow(ctx, `SELECT s.data FROM snapshots s JOIN companies c ON c.id = s.company_id
		WHERE s.id = $1 AND c.id = $2 AND c.user_id = $3 AND c.deleted_at IS NULL`, snapID, id, userID).Scan(&data)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errNotFound
	}
	return data, err
}

func (s *Store) Ping(ctx context.Context) error { return s.pool.Ping(ctx) }

func normaliseEmail(e string) string { return strings.ToLower(strings.TrimSpace(e)) }

func atoiDefault(s string, d int) int {
	if v, err := strconv.Atoi(s); err == nil {
		return v
	}
	return d
}
