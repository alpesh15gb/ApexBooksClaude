# ApexBooks sync server

A small API that lets ApexBooks sign in and keep the same books on every
browser and device. It runs as one Docker container next to a PostgreSQL
container.

## How sync works

- The app keeps working on the device's own database, online or offline.
- Signed in, each company's books are uploaded a few seconds after any
  change. The upload is the same data as an ApexBooks backup (JSON,
  gzip-compressed) and is stored as is.
- Every upload is a numbered version. A device uploads "on top of" the
  version it last saw. If another device uploaded first, the server refuses
  (HTTP 409) and the app asks which books to keep. The copy that isn't kept
  stays on the server (as an older version, or a "conflict" copy), so nothing
  typed is lost.
- Each upload carries the format of the app's data (none counts as 1). Once a
  newer app has uploaded, older apps are told to update instead of replacing
  the books with data they don't fully understand.
- Every 45 seconds, and when a company is opened, the app checks for newer
  books from other devices and downloads them.
- The server keeps the last 30 versions of each company (`KEEP_VERSIONS`)
  and the last 10 conflict copies.

## API

All under `/api`. Signed-in calls send `Authorization: Bearer <token>`.

| Method and path | What it does |
| --- | --- |
| `GET /api/health` | `{"ok":true}` when the database answers |
| `GET /api/config` | whether a new account can be made, and if it needs a code |
| `POST /api/auth/signup` | `{email, password, name, code}` → `{token, user}` |
| `POST /api/auth/login` | `{email, password}` → `{token, user}` |
| `POST /api/auth/logout` | ends this sign-in |
| `POST /api/auth/logout-others` | ends every other sign-in of the account |
| `POST /api/auth/password` | `{current, password}`: new password; other sign-ins end, this one stays |
| `GET /api/me` | the signed-in user |
| `GET /api/companies` | the user's companies with their versions, and `deleted`: ids of companies deleted from the account |
| `POST /api/companies` | `{name, gstin}` → a new, empty company |
| `GET /api/companies/{id}` | one company |
| `PATCH /api/companies/{id}` | `{name}` → renames the company |
| `DELETE /api/companies/{id}` | deletes the company's books and every kept copy; other devices then drop it |
| `GET /api/companies/{id}/snapshot` | the current books (`X-Version` header); 204 when none yet |
| `PUT /api/companies/{id}/snapshot?base=N&format=F[&force=1]&name=..&gstin=..` | upload books as version N+1; 409 `version_clash` with `{version}` if the server is past N, 409 `update_app` if the stored books are in a newer format than F |
| `POST /api/companies/{id}/conflict-copy` | keep a device's books that lost a clash |
| `GET /api/companies/{id}/history` | kept versions and conflict copies |
| `GET /api/companies/{id}/history/{snapshotId}` | one kept copy |

Passwords are stored as bcrypt hashes. Sign-in tokens are random and only
their SHA-256 is stored; they last 90 days from last use. Sign-in is limited
to 10 wrong tries per email and 30 per IP address every 15 minutes.

## Settings (environment)

| Variable | Default | Meaning |
| --- | --- | --- |
| `DATABASE_URL` | (required) | PostgreSQL connection string |
| `ADDR` | `:8080` | where the API listens inside the container |
| `SIGNUP_MODE` | `first` | `first`: only the first account; `code`: anyone with `SIGNUP_CODE`; `open`: anyone; `closed`: no one |
| `SIGNUP_CODE` | | needed for `SIGNUP_MODE=code` (8+ characters) |
| `ALLOWED_ORIGINS` | | other web addresses allowed to call the API from a browser, comma-separated |
| `TRUST_PROXY` | `true` | read the client IP from nginx's `X-Real-IP` |
| `MAX_SNAPSHOT_MB` | `50` | largest upload of one company's books |
| `KEEP_VERSIONS` | `30` | versions kept per company |
| `MAX_COMPANIES` | `20` | companies per account |
| `SESSION_DAYS` | `90` | how long a sign-in lasts without use |

## Commands

```sh
apexbooks-server                       # run the API
apexbooks-server migrate               # apply database changes and exit
apexbooks-server list-users            # list accounts
apexbooks-server reset-password EMAIL  # new password from stdin; signs that account out everywhere
apexbooks-server healthcheck           # used by Docker
```

With Docker Compose, for example:

```sh
docker compose exec api /apexbooks-server list-users
docker compose exec -T api /apexbooks-server reset-password you@example.com <<< 'new-password-here'
```

## Tests

```sh
# Server (needs a PostgreSQL database it may wipe)
TEST_DATABASE_URL='postgres://postgres@127.0.0.1:5432/apex_test?sslmode=disable' go test ./...

# The app against a running server (needs a fresh database)
APEX_TEST_SERVER=http://127.0.0.1:8080 flutter test test/sync_server_test.dart
```

## Deploying on the VPS (apexbooks.in)

The VPS also runs other apps behind the system nginx. This setup only adds a
new Compose project (`apexbooks-sync`), a port on 127.0.0.1 and one
`location` block in the apexbooks.in site. Leave everything else alone.

1. **Get the code at a fixed commit**

   ```sh
   git clone https://github.com/alpesh15gb/ApexBooksClaude.git /opt/apexbooks-sync-src   # or git fetch in an existing clone
   cd /opt/apexbooks-sync-src && git checkout <commit>
   cd server
   ```

2. **Pick a free port** (default 8787):

   ```sh
   ss -ltnp | grep -E ':8787\b' || echo "8787 is free"
   ```

3. **Make `.env`** (not committed, readable by root only):

   ```sh
   cp .env.example .env && chmod 600 .env
   # Fill in at least:
   #   POSTGRES_PASSWORD=$(openssl rand -hex 24)
   #   API_PORT=8787            (or the free port from step 2)
   #   APEX_COMMIT=<commit>
   ```

4. **Start it** (the API is limited to 256 MB and half a CPU, the database
   to 512 MB and half a CPU):

   ```sh
   docker compose up -d --build
   docker compose ps                         # both healthy
   curl -s http://127.0.0.1:8787/api/health  # {"ok":true}
   ```

5. **Route `/api/` on apexbooks.in to it.** In the apexbooks.in nginx site
   only, inside the `server { ... }` block that serves HTTPS, add:

   ```nginx
   location /api/ {
       proxy_pass http://127.0.0.1:8787;
       proxy_set_header Host $host;
       proxy_set_header X-Real-IP $remote_addr;
       proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
       proxy_set_header X-Forwarded-Proto $scheme;
       client_max_body_size 60m;
       proxy_read_timeout 300s;
       proxy_send_timeout 300s;
   }
   ```

   Then `nginx -t && systemctl reload nginx`, and check
   `curl -s https://apexbooks.in/api/health`.

6. **Rebuild the web app on apexbooks.in from the same commit**, the way it
   is built today, so the site has the sign-in screen. The web app on
   apexbooks.in calls `/api` on its own site; apexbooks.vercel.app and the
   phone and desktop apps call `https://apexbooks.in/api` (allowed by
   `ALLOWED_ORIGINS`).

7. **Make your account**: open apexbooks.in, choose "Have an account? Sign
   in", then "Create an account". With `SIGNUP_MODE=first`, the first
   account is the only one allowed.

### Backups

The books are in the `apexbooks-sync_apexbooks-sync-db` Docker volume. A
daily dump, for example from root's crontab:

```sh
cd /opt/apexbooks-sync-src/server && docker compose exec -T db pg_dump -U apexbooks apexbooks | gzip > /root/backups/apexbooks-sync-$(date +\%F).sql.gz
```

### Updating

```sh
cd /opt/apexbooks-sync-src && git fetch && git checkout <new commit>
cd server && sed -i "s/^APEX_COMMIT=.*/APEX_COMMIT=<new commit>/" .env
docker compose up -d --build api
```

Database changes apply by themselves when the API starts. Rebuild the web app
on apexbooks.in from the same commit, so the app and the API match.
