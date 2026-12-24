package main

// These tests need a PostgreSQL database they may wipe:
//
//	TEST_DATABASE_URL=postgres://postgres@127.0.0.1:5432/apex_test?sslmode=disable go test ./...
//
// Without TEST_DATABASE_URL they are skipped.

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"testing"
)

type harness struct {
	t   *testing.T
	srv *Server
	ts  *httptest.Server
}

func newHarness(t *testing.T, mutate func(*Config)) *harness {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	store, err := openStore(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.pool.Exec(ctx, `DROP SCHEMA public CASCADE; CREATE SCHEMA public`); err != nil {
		t.Fatal(err)
	}
	if err := store.Migrate(ctx); err != nil {
		t.Fatal(err)
	}
	cfg := Config{SignupMode: "first", MaxSnapshotMB: 1, KeepVersions: 3, MaxCompanies: 3, SessionDays: 90, BcryptCost: 4,
		AllowedOrigins: []string{"https://apexbooks.vercel.app"}}
	if mutate != nil {
		mutate(&cfg)
	}
	srv := newServer(cfg, store)
	ts := httptest.NewServer(srv.routes())
	t.Cleanup(func() { ts.Close(); store.Close() })
	return &harness{t: t, srv: srv, ts: ts}
}

type resp struct {
	status int
	header http.Header
	body   []byte
}

func (r resp) json(t *testing.T) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(r.body, &m); err != nil {
		t.Fatalf("not JSON (%d): %s", r.status, r.body)
	}
	return m
}

func (h *harness) do(method, path, token string, body any, headers ...string) resp {
	h.t.Helper()
	var rd io.Reader
	switch b := body.(type) {
	case nil:
	case []byte:
		rd = bytes.NewReader(b)
	default:
		j, _ := json.Marshal(b)
		rd = bytes.NewReader(j)
	}
	req, _ := http.NewRequest(method, h.ts.URL+path, rd)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		h.t.Fatal(err)
	}
	defer res.Body.Close()
	data, _ := io.ReadAll(res.Body)
	return resp{res.StatusCode, res.Header, data}
}

func (h *harness) signup(email, pw string, extra ...string) string {
	h.t.Helper()
	body := map[string]string{"email": email, "password": pw, "name": "Test"}
	if len(extra) > 0 {
		body["code"] = extra[0]
	}
	r := h.do("POST", "/api/auth/signup", "", body)
	if r.status != http.StatusCreated {
		h.t.Fatalf("signup %s: %d %s", email, r.status, r.body)
	}
	return r.json(h.t)["token"].(string)
}

func (h *harness) newCompany(token, name string) string {
	h.t.Helper()
	r := h.do("POST", "/api/companies", token, map[string]string{"name": name, "gstin": ""})
	if r.status != http.StatusCreated {
		h.t.Fatalf("create company: %d %s", r.status, r.body)
	}
	return r.json(h.t)["company"].(map[string]any)["id"].(string)
}

func TestFirstAccountOnlyByDefault(t *testing.T) {
	h := newHarness(t, nil)
	if c := h.do("GET", "/api/config", "", nil).json(t); c["signup"] != true {
		t.Fatalf("first signup should be open: %v", c)
	}
	tok := h.signup("Owner@Example.com ", "correct horse")
	if c := h.do("GET", "/api/config", "", nil).json(t); c["signup"] != false {
		t.Fatalf("signup should close after the first account: %v", c)
	}
	r := h.do("POST", "/api/auth/signup", "", map[string]string{"email": "other@example.com", "password": "password123"})
	if r.status != http.StatusForbidden {
		t.Fatalf("second signup: want 403, got %d", r.status)
	}
	me := h.do("GET", "/api/me", tok, nil).json(t)
	if me["user"].(map[string]any)["email"] != "owner@example.com" {
		t.Fatalf("email not normalised: %v", me)
	}
}

func TestSignupWithCode(t *testing.T) {
	h := newHarness(t, func(c *Config) { c.SignupMode = "code"; c.SignupCode = "letmein-2026" })
	h.signup("owner@example.com", "password123") // first account needs no code
	r := h.do("POST", "/api/auth/signup", "", map[string]string{"email": "b@example.com", "password": "password123", "code": "wrong"})
	if r.status != http.StatusForbidden {
		t.Fatalf("wrong code: want 403, got %d", r.status)
	}
	h.signup("b@example.com", "password123", "letmein-2026")
	r = h.do("POST", "/api/auth/signup", "", map[string]string{"email": "b@example.com", "password": "password123", "code": "letmein-2026"})
	if r.status != http.StatusConflict {
		t.Fatalf("duplicate email: want 409, got %d", r.status)
	}
}

func TestSignupValidation(t *testing.T) {
	h := newHarness(t, nil)
	if r := h.do("POST", "/api/auth/signup", "", map[string]string{"email": "not-an-email", "password": "password123"}); r.status != 400 {
		t.Fatalf("bad email: %d", r.status)
	}
	if r := h.do("POST", "/api/auth/signup", "", map[string]string{"email": "a@example.com", "password": "short"}); r.status != 400 {
		t.Fatalf("short password: %d", r.status)
	}
}

func TestLoginLogout(t *testing.T) {
	h := newHarness(t, nil)
	h.signup("owner@example.com", "password123")
	if r := h.do("POST", "/api/auth/login", "", map[string]string{"email": "owner@example.com", "password": "nope-nope"}); r.status != 401 {
		t.Fatalf("wrong password: %d", r.status)
	}
	if r := h.do("POST", "/api/auth/login", "", map[string]string{"email": "nobody@example.com", "password": "password123"}); r.status != 401 {
		t.Fatalf("unknown email: %d", r.status)
	}
	r := h.do("POST", "/api/auth/login", "", map[string]string{"email": "OWNER@example.com", "password": "password123"})
	if r.status != 200 {
		t.Fatalf("login: %d %s", r.status, r.body)
	}
	tok := r.json(t)["token"].(string)
	if r := h.do("GET", "/api/me", tok, nil); r.status != 200 {
		t.Fatalf("me: %d", r.status)
	}
	if r := h.do("POST", "/api/auth/logout", tok, nil); r.status != 200 {
		t.Fatalf("logout: %d", r.status)
	}
	if r := h.do("GET", "/api/me", tok, nil); r.status != 401 {
		t.Fatalf("token should be dead after logout: %d", r.status)
	}
	if r := h.do("GET", "/api/companies", "made-up-token", nil); r.status != 401 {
		t.Fatalf("made-up token: %d", r.status)
	}
}

func TestLoginRateLimit(t *testing.T) {
	h := newHarness(t, nil)
	h.signup("owner@example.com", "password123")
	var last int
	for i := 0; i < 11; i++ {
		last = h.do("POST", "/api/auth/login", "", map[string]string{"email": "owner@example.com", "password": "wrong-password"}).status
	}
	if last != http.StatusTooManyRequests {
		t.Fatalf("11th wrong try: want 429, got %d", last)
	}
}

func TestSnapshotsAndVersions(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	id := h.newCompany(tok, "Shree Traders")

	if r := h.do("GET", "/api/companies/"+id+"/snapshot", tok, nil); r.status != http.StatusNoContent || r.header.Get("X-Version") != "0" {
		t.Fatalf("empty company: %d %s", r.status, r.header.Get("X-Version"))
	}
	put := func(base int, body string, extra string) resp {
		return h.do("PUT", "/api/companies/"+id+"/snapshot?base="+strconv.Itoa(base)+"&name=Shree%20Traders&gstin=27AAAAA0000A1Z5"+extra, tok, []byte(body), "X-Device", "Laptop")
	}
	r := put(0, "books v1", "")
	if r.status != 200 || r.json(t)["company"].(map[string]any)["version"].(float64) != 1 {
		t.Fatalf("first upload: %d %s", r.status, r.body)
	}
	// A second device still on version 0 must not overwrite version 1.
	r = put(0, "stale books", "")
	if r.status != http.StatusConflict || r.json(t)["version"].(float64) != 1 {
		t.Fatalf("stale upload: want 409 at v1, got %d %s", r.status, r.body)
	}
	r = h.do("GET", "/api/companies/"+id+"/snapshot", tok, nil)
	if r.status != 200 || string(r.body) != "books v1" || r.header.Get("X-Version") != "1" {
		t.Fatalf("download: %d %q v%s", r.status, r.body, r.header.Get("X-Version"))
	}
	// Forcing replaces it anyway (the user chose this device's books).
	if r = put(0, "forced", "&force=1"); r.status != 200 {
		t.Fatalf("forced: %d", r.status)
	}
	for v := 2; v < 6; v++ {
		if r = put(v, "books v"+strconv.Itoa(v+1), ""); r.status != 200 {
			t.Fatalf("upload v%d: %d %s", v+1, r.status, r.body)
		}
	}
	list := h.do("GET", "/api/companies", tok, nil).json(t)["companies"].([]any)
	c := list[0].(map[string]any)
	if len(list) != 1 || c["version"].(float64) != 6 || c["gstin"] != "27AAAAA0000A1Z5" || c["updatedBy"] != "Laptop" {
		t.Fatalf("list: %v", list)
	}
	// Only the newest KeepVersions (3) are kept.
	hist := h.do("GET", "/api/companies/"+id+"/history", tok, nil).json(t)["snapshots"].([]any)
	if len(hist) != 3 {
		t.Fatalf("history kept %d, want 3: %v", len(hist), hist)
	}

	// A device that lost a clash can park its copy without changing the books.
	if r = h.do("POST", "/api/companies/"+id+"/conflict-copy", tok, []byte("my offline edits")); r.status != 200 {
		t.Fatalf("conflict copy: %d", r.status)
	}
	hist = h.do("GET", "/api/companies/"+id+"/history", tok, nil).json(t)["snapshots"].([]any)
	newest := hist[0].(map[string]any)
	if newest["kind"] != "conflict" {
		t.Fatalf("newest should be the conflict copy: %v", newest)
	}
	snapID := strconv.Itoa(int(newest["id"].(float64)))
	if r = h.do("GET", "/api/companies/"+id+"/history/"+snapID, tok, nil); string(r.body) != "my offline edits" {
		t.Fatalf("conflict copy body: %q", r.body)
	}
	if r = h.do("GET", "/api/companies/"+id+"/snapshot", tok, nil); string(r.body) != "books v6" {
		t.Fatalf("conflict copy must not change the books: %q", r.body)
	}
}

func TestOldAppCannotReplaceNewerFormat(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	id := h.newCompany(tok, "Shree Traders")
	put := func(query, body string) resp {
		return h.do("PUT", "/api/companies/"+id+"/snapshot?"+query, tok, []byte(body))
	}
	// Apps that send no format work until a newer app has uploaded.
	if r := put("base=0", "old app"); r.status != 200 || r.json(t)["company"].(map[string]any)["format"].(float64) != 1 {
		t.Fatalf("first upload: %d %s", r.status, r.body)
	}
	if r := put("base=1&format=2", "new app"); r.status != 200 || r.json(t)["company"].(map[string]any)["format"].(float64) != 2 {
		t.Fatalf("newer app: %d %s", r.status, r.body)
	}
	for _, q := range []string{"base=2", "base=2&format=1", "base=1", "base=2&force=1", "base=2&format=nonsense"} {
		r := put(q, "old app again")
		if r.status != http.StatusConflict || r.json(t)["error"] != "update_app" {
			t.Fatalf("%s: want 409 update_app, got %d %s", q, r.status, r.body)
		}
	}
	if r := h.do("GET", "/api/companies/"+id+"/snapshot", tok, nil); string(r.body) != "new app" || r.header.Get("X-Version") != "2" {
		t.Fatalf("refused uploads must not change the books: %q v%s", r.body, r.header.Get("X-Version"))
	}
	if r := put("base=2&format=2", "new app again"); r.status != 200 {
		t.Fatalf("same format: %d %s", r.status, r.body)
	}
	// The old app's copy can still be parked, marked with its own format.
	if r := h.do("POST", "/api/companies/"+id+"/conflict-copy", tok, []byte("mine")); r.status != 200 {
		t.Fatalf("conflict copy: %d %s", r.status, r.body)
	}
	hist := h.do("GET", "/api/companies/"+id+"/history", tok, nil).json(t)["snapshots"].([]any)
	if f := hist[0].(map[string]any)["format"].(float64); f != 1 {
		t.Fatalf("conflict copy format: %v", f)
	}
	if f := hist[1].(map[string]any)["format"].(float64); f != 2 {
		t.Fatalf("books format: %v", f)
	}
}

func TestUploadTooBig(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	id := h.newCompany(tok, "A")
	big := bytes.Repeat([]byte("x"), 2<<20)
	if r := h.do("PUT", "/api/companies/"+id+"/snapshot?base=0", tok, big); r.status != http.StatusRequestEntityTooLarge {
		t.Fatalf("want 413, got %d", r.status)
	}
}

func TestUsersCannotSeeEachOther(t *testing.T) {
	h := newHarness(t, func(c *Config) { c.SignupMode = "open" })
	a := h.signup("a@example.com", "password123")
	b := h.signup("b@example.com", "password123")
	id := h.newCompany(a, "A's books")
	h.do("PUT", "/api/companies/"+id+"/snapshot?base=0", a, []byte("secret"))
	for _, p := range []string{"/api/companies/" + id, "/api/companies/" + id + "/snapshot", "/api/companies/" + id + "/history"} {
		if r := h.do("GET", p, b, nil); r.status != 404 {
			t.Fatalf("%s as another user: want 404, got %d", p, r.status)
		}
	}
	if r := h.do("PUT", "/api/companies/"+id+"/snapshot?base=1&force=1", b, []byte("x")); r.status != 404 {
		t.Fatalf("overwrite as another user: %d", r.status)
	}
	if list := h.do("GET", "/api/companies", b, nil).json(t)["companies"].([]any); len(list) != 0 {
		t.Fatalf("b sees %v", list)
	}
}

func TestCompanyLimit(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	for i := 0; i < 3; i++ {
		h.newCompany(tok, "C")
	}
	if r := h.do("POST", "/api/companies", tok, map[string]string{"name": "one too many"}); r.status != 403 {
		t.Fatalf("want 403, got %d", r.status)
	}
}

func TestCORS(t *testing.T) {
	h := newHarness(t, nil)
	r := h.do("OPTIONS", "/api/companies", "", nil, "Origin", "https://apexbooks.vercel.app", "Access-Control-Request-Method", "GET")
	if r.status != 204 || r.header.Get("Access-Control-Allow-Origin") != "https://apexbooks.vercel.app" {
		t.Fatalf("allowed origin: %d %v", r.status, r.header)
	}
	r = h.do("OPTIONS", "/api/companies", "", nil, "Origin", "https://evil.example", "Access-Control-Request-Method", "GET")
	if r.header.Get("Access-Control-Allow-Origin") != "" {
		t.Fatalf("other origin must not be allowed")
	}
}

func TestBadCompanyID(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	if r := h.do("GET", "/api/companies/'; drop table users;--/snapshot", tok, nil); r.status != 404 {
		t.Fatalf("want 404, got %d", r.status)
	}
}

func TestChangePassword(t *testing.T) {
	h := newHarness(t, nil)
	laptop := h.signup("owner@example.com", "password123")
	login := func(pw string) resp {
		return h.do("POST", "/api/auth/login", "", map[string]string{"email": "owner@example.com", "password": pw})
	}
	phone := login("password123").json(t)["token"].(string)

	change := func(tok, current, pw string) resp {
		return h.do("POST", "/api/auth/password", tok, map[string]string{"current": current, "password": pw})
	}
	if r := change(laptop, "not-my-password", "new-password-1"); r.status != http.StatusForbidden {
		t.Fatalf("wrong current password: want 403, got %d %s", r.status, r.body)
	}
	if r := change(laptop, "password123", "short"); r.status != http.StatusBadRequest {
		t.Fatalf("short new password: want 400, got %d", r.status)
	}
	if r := change("", "password123", "new-password-1"); r.status != http.StatusUnauthorized {
		t.Fatalf("not signed in: want 401, got %d", r.status)
	}
	r := change(laptop, "password123", "new-password-1")
	if r.status != 200 || r.json(t)["signedOut"].(float64) != 1 {
		t.Fatalf("change: %d %s", r.status, r.body)
	}
	if r := h.do("GET", "/api/me", laptop, nil); r.status != 200 {
		t.Fatalf("this device should stay signed in: %d", r.status)
	}
	if r := h.do("GET", "/api/me", phone, nil); r.status != 401 {
		t.Fatalf("other device should be signed out: %d", r.status)
	}
	if r := login("password123"); r.status != 401 {
		t.Fatalf("old password still works: %d", r.status)
	}
	if r := login("new-password-1"); r.status != 200 {
		t.Fatalf("new password: %d", r.status)
	}
}

func TestLogoutOthers(t *testing.T) {
	h := newHarness(t, nil)
	laptop := h.signup("owner@example.com", "password123")
	phone := h.do("POST", "/api/auth/login", "", map[string]string{"email": "owner@example.com", "password": "password123"}).json(t)["token"].(string)
	r := h.do("POST", "/api/auth/logout-others", laptop, nil)
	if r.status != 200 || r.json(t)["signedOut"].(float64) != 1 {
		t.Fatalf("logout-others: %d %s", r.status, r.body)
	}
	if r := h.do("GET", "/api/me", laptop, nil); r.status != 200 {
		t.Fatalf("this device: %d", r.status)
	}
	if r := h.do("GET", "/api/me", phone, nil); r.status != 401 {
		t.Fatalf("other device: %d", r.status)
	}
}

func TestDeleteCompany(t *testing.T) {
	h := newHarness(t, func(c *Config) { c.SignupMode = "open" })
	tok := h.signup("owner@example.com", "password123")
	keep := h.newCompany(tok, "Keep")
	gone := h.newCompany(tok, "Gone")
	h.do("PUT", "/api/companies/"+gone+"/snapshot?base=0", tok, []byte("books"))

	other := h.signup("other@example.com", "password123")
	if r := h.do("DELETE", "/api/companies/"+gone, other, nil); r.status != 404 {
		t.Fatalf("delete as another user: want 404, got %d", r.status)
	}
	if r := h.do("DELETE", "/api/companies/"+gone, tok, nil); r.status != 200 {
		t.Fatalf("delete: %d %s", r.status, r.body)
	}
	m := h.do("GET", "/api/companies", tok, nil).json(t)
	list := m["companies"].([]any)
	if len(list) != 1 || list[0].(map[string]any)["id"] != keep {
		t.Fatalf("listed after delete: %v", list)
	}
	if d := m["deleted"].([]any); len(d) != 1 || d[0] != gone {
		t.Fatalf("deleted: %v", d)
	}
	for _, p := range []string{"/api/companies/" + gone, "/api/companies/" + gone + "/snapshot", "/api/companies/" + gone + "/history"} {
		if r := h.do("GET", p, tok, nil); r.status != 404 {
			t.Fatalf("%s after delete: want 404, got %d", p, r.status)
		}
	}
	if r := h.do("PUT", "/api/companies/"+gone+"/snapshot?base=1&force=1", tok, []byte("again")); r.status != 404 {
		t.Fatalf("upload after delete: want 404, got %d", r.status)
	}
	if r := h.do("DELETE", "/api/companies/"+gone, tok, nil); r.status != 404 {
		t.Fatalf("second delete: want 404, got %d", r.status)
	}
	var n int
	if err := h.srv.store.pool.QueryRow(context.Background(), `SELECT count(*) FROM snapshots WHERE company_id = $1`, gone).Scan(&n); err != nil || n != 0 {
		t.Fatalf("snapshots left: %d %v", n, err)
	}
	// A deleted company no longer counts toward the limit.
	h.newCompany(tok, "B")
	h.newCompany(tok, "C")
}

func TestRenameCompany(t *testing.T) {
	h := newHarness(t, nil)
	tok := h.signup("owner@example.com", "password123")
	id := h.newCompany(tok, "Old name")
	r := h.do("PATCH", "/api/companies/"+id, tok, map[string]string{"name": "  New name  "})
	if r.status != 200 || r.json(t)["company"].(map[string]any)["name"] != "New name" {
		t.Fatalf("rename: %d %s", r.status, r.body)
	}
	if r := h.do("PATCH", "/api/companies/"+id, tok, map[string]string{"name": " "}); r.status != 400 {
		t.Fatalf("empty name: want 400, got %d", r.status)
	}
	h.do("DELETE", "/api/companies/"+id, tok, nil)
	if r := h.do("PATCH", "/api/companies/"+id, tok, map[string]string{"name": "x"}); r.status != 404 {
		t.Fatalf("rename deleted: want 404, got %d", r.status)
	}
}
