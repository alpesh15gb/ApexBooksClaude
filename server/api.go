package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"net/mail"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"golang.org/x/crypto/bcrypt"
)

// Config is read from the environment (see README.md in this folder).
type Config struct {
	Addr           string
	DatabaseURL    string
	SignupMode     string // first, code, open, closed
	SignupCode     string
	AllowedOrigins []string
	TrustProxy     bool
	MaxSnapshotMB  int
	KeepVersions   int
	MaxCompanies   int
	SessionDays    int
	BcryptCost     int
}

type Server struct {
	cfg     Config
	store   *Store
	limiter *limiter
	now     func() time.Time
}

func newServer(cfg Config, store *Store) *Server {
	return &Server{cfg: cfg, store: store, limiter: newLimiter(), now: time.Now}
}

func (s *Server) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/health", s.health)
	mux.HandleFunc("GET /api/config", s.config)
	mux.HandleFunc("POST /api/auth/signup", s.signup)
	mux.HandleFunc("POST /api/auth/login", s.login)
	mux.HandleFunc("POST /api/auth/logout", s.authed(s.logout))
	mux.HandleFunc("POST /api/auth/password", s.authed(s.changePassword))
	mux.HandleFunc("POST /api/auth/logout-others", s.authed(s.logoutOthers))
	mux.HandleFunc("GET /api/me", s.authed(s.me))
	mux.HandleFunc("GET /api/companies", s.authed(s.listCompanies))
	mux.HandleFunc("POST /api/companies", s.authed(s.createCompany))
	mux.HandleFunc("GET /api/companies/{id}", s.authed(s.getCompany))
	mux.HandleFunc("PATCH /api/companies/{id}", s.authed(s.renameCompany))
	mux.HandleFunc("DELETE /api/companies/{id}", s.authed(s.deleteCompany))
	mux.HandleFunc("GET /api/companies/{id}/snapshot", s.authed(s.getSnapshot))
	mux.HandleFunc("PUT /api/companies/{id}/snapshot", s.authed(s.putSnapshot))
	mux.HandleFunc("POST /api/companies/{id}/conflict-copy", s.authed(s.putConflictCopy))
	mux.HandleFunc("GET /api/companies/{id}/history", s.authed(s.history))
	mux.HandleFunc("GET /api/companies/{id}/history/{snap}", s.authed(s.getOldSnapshot))
	mux.HandleFunc("/api/", func(w http.ResponseWriter, r *http.Request) {
		writeErr(w, http.StatusNotFound, "not_found", "No such API.")
	})
	return s.cors(mux)
}

// ---- helpers ---------------------------------------------------------------

type ctxKey struct{}

type authInfo struct {
	user      User
	tokenHash []byte
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

// writeErr sends {"error": code, "message": text}. The app shows message.
func writeErr(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]string{"error": code, "message": message})
}

func (s *Server) serverErr(w http.ResponseWriter, r *http.Request, err error) {
	log.Printf("error %s %s: %v", r.Method, r.URL.Path, err)
	writeErr(w, http.StatusInternalServerError, "server_error", "Something went wrong on the server. Please try again.")
}

func readJSON(w http.ResponseWriter, r *http.Request, v any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 64<<10)
	if err := json.NewDecoder(r.Body).Decode(v); err != nil {
		writeErr(w, http.StatusBadRequest, "bad_request", "The request could not be read.")
		return false
	}
	return true
}

func (s *Server) clientIP(r *http.Request) string {
	if s.cfg.TrustProxy {
		if ip := strings.TrimSpace(r.Header.Get("X-Real-IP")); ip != "" {
			return ip
		}
		if f := r.Header.Get("X-Forwarded-For"); f != "" {
			return strings.TrimSpace(strings.Split(f, ",")[0])
		}
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func deviceName(r *http.Request) string {
	d := strings.TrimSpace(r.Header.Get("X-Device"))
	if utf8.RuneCountInString(d) > 80 {
		d = string([]rune(d)[:80])
	}
	return d
}

func hashToken(token string) []byte {
	h := sha256.Sum256([]byte(token))
	return h[:]
}

func newToken() string {
	var b [32]byte
	_, _ = rand.Read(b[:])
	return base64.RawURLEncoding.EncodeToString(b[:])
}

func (s *Server) cors(next http.Handler) http.Handler {
	allowed := map[string]bool{}
	for _, o := range s.cfg.AllowedOrigins {
		allowed[strings.TrimRight(o, "/")] = true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		if origin != "" && allowed[origin] {
			h := w.Header()
			h.Set("Access-Control-Allow-Origin", origin)
			h.Add("Vary", "Origin")
			h.Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
			h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Device")
			h.Set("Access-Control-Expose-Headers", "X-Version, X-Company-Name")
			h.Set("Access-Control-Max-Age", "600")
		}
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) authed(h func(http.ResponseWriter, *http.Request, authInfo)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		auth := r.Header.Get("Authorization")
		token, ok := strings.CutPrefix(auth, "Bearer ")
		if !ok || token == "" {
			writeErr(w, http.StatusUnauthorized, "signed_out", "Please sign in again.")
			return
		}
		th := hashToken(token)
		u, err := s.store.SessionUser(r.Context(), th, s.now().Add(s.sessionLife()))
		if errors.Is(err, errNotFound) {
			writeErr(w, http.StatusUnauthorized, "signed_out", "Please sign in again.")
			return
		}
		if err != nil {
			s.serverErr(w, r, err)
			return
		}
		h(w, r, authInfo{user: u, tokenHash: th})
	}
}

func (s *Server) sessionLife() time.Duration {
	return time.Duration(s.cfg.SessionDays) * 24 * time.Hour
}

// ---- health and config ----------------------------------------------------

func (s *Server) health(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()
	if err := s.store.Ping(ctx); err != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

// signupAllowed says whether a new account may be made, and whether it
// needs the signup code.
func (s *Server) signupAllowed(ctx context.Context) (allowed, needsCode bool, err error) {
	n, err := s.store.CountUsers(ctx)
	if err != nil {
		return false, false, err
	}
	if n == 0 && s.cfg.SignupMode != "closed" {
		return true, false, nil // the first account, for the server's owner
	}
	switch s.cfg.SignupMode {
	case "open":
		return true, false, nil
	case "code":
		return s.cfg.SignupCode != "", true, nil
	}
	return false, false, nil
}

func (s *Server) config(w http.ResponseWriter, r *http.Request) {
	allowed, needsCode, err := s.signupAllowed(r.Context())
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"signup": allowed, "signupNeedsCode": needsCode})
}

// ---- accounts ----------------------------------------------------------------

type credentials struct {
	Email    string `json:"email"`
	Password string `json:"password"`
	Name     string `json:"name"`
	Code     string `json:"code"`
}

const minPassword = 8

func (s *Server) signup(w http.ResponseWriter, r *http.Request) {
	ip := s.clientIP(r)
	if !s.limiter.allow("signup:"+ip, 10, time.Hour) {
		writeErr(w, http.StatusTooManyRequests, "too_many", "Too many tries. Please wait a while and try again.")
		return
	}
	var c credentials
	if !readJSON(w, r, &c) {
		return
	}
	email := normaliseEmail(c.Email)
	if a, err := mail.ParseAddress(email); err != nil || a.Address != email || len(email) > 200 {
		writeErr(w, http.StatusBadRequest, "bad_email", "Please enter a valid email address.")
		return
	}
	if utf8.RuneCountInString(c.Password) < minPassword || len(c.Password) > 72 {
		writeErr(w, http.StatusBadRequest, "weak_password", "Use a password of 8 to 72 characters.")
		return
	}
	allowed, needsCode, err := s.signupAllowed(r.Context())
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if !allowed {
		writeErr(w, http.StatusForbidden, "signup_closed", "New accounts can't be made on this server. Ask its owner for access.")
		return
	}
	if needsCode && !constantEq(strings.TrimSpace(c.Code), s.cfg.SignupCode) {
		writeErr(w, http.StatusForbidden, "bad_code", "That signup code isn't right.")
		return
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(c.Password), s.cfg.BcryptCost)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	name := strings.TrimSpace(c.Name)
	if utf8.RuneCountInString(name) > 100 {
		name = string([]rune(name)[:100])
	}
	u, err := s.store.CreateUser(r.Context(), email, name, string(hash))
	if errors.Is(err, errEmailTaken) {
		writeErr(w, http.StatusConflict, "email_taken", "An account with this email already exists. Please sign in.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	log.Printf("account created %s", u.ID)
	s.startSession(w, r, u, http.StatusCreated)
}

func (s *Server) startSession(w http.ResponseWriter, r *http.Request, u User, status int) {
	token := newToken()
	if err := s.store.CreateSession(r.Context(), hashToken(token), u.ID, deviceName(r), s.now().Add(s.sessionLife())); err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, status, map[string]any{"token": token, "user": u})
}

// A real hash to compare against when the email is unknown, so a wrong
// email takes as long as a wrong password.
var dummyHash, _ = bcrypt.GenerateFromPassword([]byte("apexbooks-dummy-password"), bcrypt.DefaultCost)

func (s *Server) login(w http.ResponseWriter, r *http.Request) {
	var c credentials
	if !readJSON(w, r, &c) {
		return
	}
	email := normaliseEmail(c.Email)
	ip := s.clientIP(r)
	if !s.limiter.allow("login-ip:"+ip, 30, 15*time.Minute) || !s.limiter.allow("login-email:"+email, 10, 15*time.Minute) {
		writeErr(w, http.StatusTooManyRequests, "too_many", "Too many sign-in tries. Please wait 15 minutes and try again.")
		return
	}
	u, hash, err := s.store.UserByEmail(r.Context(), email)
	if err != nil && !errors.Is(err, errNotFound) {
		s.serverErr(w, r, err)
		return
	}
	if errors.Is(err, errNotFound) {
		_ = bcrypt.CompareHashAndPassword(dummyHash, []byte(c.Password))
		writeErr(w, http.StatusUnauthorized, "bad_login", "That email and password don't match an account.")
		return
	}
	if bcrypt.CompareHashAndPassword([]byte(hash), []byte(c.Password)) != nil {
		writeErr(w, http.StatusUnauthorized, "bad_login", "That email and password don't match an account.")
		return
	}
	s.limiter.reset("login-email:" + email)
	s.startSession(w, r, u, http.StatusOK)
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request, a authInfo) {
	if err := s.store.DeleteSession(r.Context(), a.tokenHash); err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

// changePassword sets a new password after checking the current one, and
// signs the account out on every other device.
func (s *Server) changePassword(w http.ResponseWriter, r *http.Request, a authInfo) {
	var body struct {
		Current  string `json:"current"`
		Password string `json:"password"`
	}
	if !readJSON(w, r, &body) {
		return
	}
	if !s.limiter.allow("password:"+a.user.ID, 10, 15*time.Minute) {
		writeErr(w, http.StatusTooManyRequests, "too_many", "Too many tries. Please wait 15 minutes and try again.")
		return
	}
	if utf8.RuneCountInString(body.Password) < minPassword || len(body.Password) > 72 {
		writeErr(w, http.StatusBadRequest, "weak_password", "Use a password of 8 to 72 characters.")
		return
	}
	hash, err := s.store.PasswordHash(r.Context(), a.user.ID)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	// 403, not 401: the session is fine, only the typed password is wrong.
	if bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Current)) != nil {
		writeErr(w, http.StatusForbidden, "wrong_password", "Your current password isn't right.")
		return
	}
	newHash, err := bcrypt.GenerateFromPassword([]byte(body.Password), s.cfg.BcryptCost)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if err := s.store.SetPassword(r.Context(), a.user.ID, string(newHash)); err != nil {
		s.serverErr(w, r, err)
		return
	}
	n, err := s.store.DeleteOtherSessions(r.Context(), a.user.ID, a.tokenHash)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	s.limiter.reset("password:" + a.user.ID)
	log.Printf("password changed %s", a.user.ID)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "signedOut": n})
}

// logoutOthers signs the account out on every device but this one.
func (s *Server) logoutOthers(w http.ResponseWriter, r *http.Request, a authInfo) {
	n, err := s.store.DeleteOtherSessions(r.Context(), a.user.ID, a.tokenHash)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "signedOut": n})
}

func (s *Server) me(w http.ResponseWriter, r *http.Request, a authInfo) {
	writeJSON(w, http.StatusOK, map[string]any{"user": a.user})
}

// ---- companies ----------------------------------------------------------------

func (s *Server) listCompanies(w http.ResponseWriter, r *http.Request, a authInfo) {
	cs, err := s.store.ListCompanies(r.Context(), a.user.ID)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if cs == nil {
		cs = []Company{}
	}
	deleted, err := s.store.DeletedCompanies(r.Context(), a.user.ID)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if deleted == nil {
		deleted = []string{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"companies": cs, "deleted": deleted})
}

func clip(s string, n int) string {
	s = strings.TrimSpace(s)
	if utf8.RuneCountInString(s) > n {
		return string([]rune(s)[:n])
	}
	return s
}

func (s *Server) createCompany(w http.ResponseWriter, r *http.Request, a authInfo) {
	var body struct {
		Name  string `json:"name"`
		GSTIN string `json:"gstin"`
	}
	if !readJSON(w, r, &body) {
		return
	}
	n, err := s.store.CountCompanies(r.Context(), a.user.ID)
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if n >= s.cfg.MaxCompanies {
		writeErr(w, http.StatusForbidden, "too_many_companies", "This account already has the most companies this server allows.")
		return
	}
	c, err := s.store.CreateCompany(r.Context(), a.user.ID, clip(body.Name, 200), clip(body.GSTIN, 20), deviceName(r))
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"company": c})
}

func validID(id string) bool {
	if len(id) != 36 {
		return false
	}
	for i, ch := range id {
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if ch != '-' {
				return false
			}
		} else if !strings.ContainsRune("0123456789abcdef", ch) {
			return false
		}
	}
	return true
}

func (s *Server) companyID(w http.ResponseWriter, r *http.Request) (string, bool) {
	id := r.PathValue("id")
	if !validID(id) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return "", false
	}
	return id, true
}

func (s *Server) getCompany(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	c, err := s.store.GetCompany(r.Context(), a.user.ID, id)
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"company": c})
}

// renameCompany: PATCH /api/companies/{id} with {"name": ...}.
func (s *Server) renameCompany(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	var body struct {
		Name string `json:"name"`
	}
	if !readJSON(w, r, &body) {
		return
	}
	name := clip(body.Name, 200)
	if name == "" {
		writeErr(w, http.StatusBadRequest, "bad_request", "A company needs a name.")
		return
	}
	c, err := s.store.RenameCompany(r.Context(), a.user.ID, id, name)
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"company": c})
}

// deleteCompany: DELETE /api/companies/{id}. The books and every kept copy
// are removed; the company is then listed under "deleted" so other devices
// drop it too.
func (s *Server) deleteCompany(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	err := s.store.DeleteCompany(r.Context(), a.user.ID, id, deviceName(r))
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func writeBlob(w http.ResponseWriter, version int, data []byte) {
	h := w.Header()
	h.Set("Content-Type", "application/octet-stream")
	h.Set("Cache-Control", "no-store")
	h.Set("X-Version", strconv.Itoa(version))
	h.Set("Content-Length", strconv.Itoa(len(data)))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func (s *Server) getSnapshot(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	c, data, err := s.store.Snapshot(r.Context(), a.user.ID, id)
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if data == nil {
		w.Header().Set("X-Version", "0")
		w.WriteHeader(http.StatusNoContent)
		return
	}
	writeBlob(w, c.Version, data)
}

func (s *Server) readBlob(w http.ResponseWriter, r *http.Request) ([]byte, bool) {
	limit := int64(s.cfg.MaxSnapshotMB) << 20
	r.Body = http.MaxBytesReader(w, r.Body, limit)
	data, err := io.ReadAll(r.Body)
	var tooBig *http.MaxBytesError
	if errors.As(err, &tooBig) {
		writeErr(w, http.StatusRequestEntityTooLarge, "too_big", "These books are larger than this server accepts.")
		return nil, false
	}
	if err != nil {
		writeErr(w, http.StatusBadRequest, "bad_request", "The upload could not be read.")
		return nil, false
	}
	if len(data) == 0 {
		writeErr(w, http.StatusBadRequest, "empty", "The upload was empty.")
		return nil, false
	}
	return data, true
}

// uploadFormat reads the format of the app's data. Apps from before it was
// sent use format 1.
func uploadFormat(r *http.Request) int {
	if f, err := strconv.Atoi(r.URL.Query().Get("format")); err == nil && f > 0 && f < 1_000_000 {
		return f
	}
	return 1
}

// putSnapshot: PUT /api/companies/{id}/snapshot?base=N&format=F[&force=1][&name=..&gstin=..]
// with the books as the body. 409 with the server's version when another
// device uploaded since version N, and 409 "update_app" when the stored books
// came from a newer app than this upload.
func (s *Server) putSnapshot(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	q := r.URL.Query()
	base, err := strconv.Atoi(q.Get("base"))
	if err != nil || base < 0 {
		writeErr(w, http.StatusBadRequest, "bad_request", "Missing base version.")
		return
	}
	data, ok := s.readBlob(w, r)
	if !ok {
		return
	}
	c, err := s.store.PutSnapshot(r.Context(), a.user.ID, id, base, q.Get("force") == "1", uploadFormat(r), data,
		clip(q.Get("name"), 200), clip(q.Get("gstin"), 20), deviceName(r), s.cfg.KeepVersions)
	switch {
	case errors.Is(err, errOldFormat):
		writeErr(w, http.StatusConflict, "update_app",
			"Update ApexBooks on this device. These books were saved by a newer version of the app on another device.")
	case errors.Is(err, errVersionClash):
		writeJSON(w, http.StatusConflict, map[string]any{"error": "version_clash",
			"message": "These books were changed on another device.", "version": c.Version})
	case errors.Is(err, errNotFound):
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
	case err != nil:
		s.serverErr(w, r, err)
	default:
		writeJSON(w, http.StatusOK, map[string]any{"company": c})
	}
}

func (s *Server) putConflictCopy(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	data, ok := s.readBlob(w, r)
	if !ok {
		return
	}
	err := s.store.PutConflictCopy(r.Context(), a.user.ID, id, uploadFormat(r), data, deviceName(r))
	switch {
	case errors.Is(err, errNotFound):
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
	case err != nil:
		s.serverErr(w, r, err)
	default:
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	}
}

func (s *Server) history(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	h, err := s.store.History(r.Context(), a.user.ID, id)
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_company", "That company isn't in this account.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	if h == nil {
		h = []SnapshotInfo{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"snapshots": h})
}

func (s *Server) getOldSnapshot(w http.ResponseWriter, r *http.Request, a authInfo) {
	id, ok := s.companyID(w, r)
	if !ok {
		return
	}
	snap, err := strconv.ParseInt(r.PathValue("snap"), 10, 64)
	if err != nil {
		writeErr(w, http.StatusNotFound, "no_snapshot", "That copy isn't kept.")
		return
	}
	data, err := s.store.OldSnapshot(r.Context(), a.user.ID, id, snap)
	if errors.Is(err, errNotFound) {
		writeErr(w, http.StatusNotFound, "no_snapshot", "That copy isn't kept.")
		return
	}
	if err != nil {
		s.serverErr(w, r, err)
		return
	}
	writeBlob(w, 0, data)
}
