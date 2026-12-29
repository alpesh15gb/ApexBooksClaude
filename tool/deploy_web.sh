#!/usr/bin/env bash
# Puts main on apexbooks.in, on the VPS that serves it.
#
#   build   save the database and build the site; the live site is not touched
#   live    switch the live site to the version that was built
#   back    return to the version before, unless new-format books were synced
#
# It only handles the website. When server/ changed, see server/README.md.
set -euo pipefail

W=${APEX_WEB:-/opt/apexbooks-claude-web}
SRC=${APEX_SRC:-/opt/apexbooks-sync-src}
BACKUPS=${APEX_BACKUPS:-/root/apexbooks-sync-backups}
SITE=${APEX_SITE:-https://apexbooks.in}
DB=apexbooks-sync-db-1

stop() { echo "STOP: $*"; exit 1; }

switch_to() {
  rm -f "$W/current.new"
  ln -s "$1" "$W/current.new"
  mv -T "$W/current.new" "$W/current"
}

showing() {
  test "$(sha256sum < "$W/current/main.dart.js")" = "$(curl -fsS "$SITE/main.dart.js" | sha256sum)"
}

build() {
  # The commit of the server that is running, to see if server/ changed since.
  local running
  running=$(docker inspect -f '{{.Config.Image}}' apexbooks-sync-api-1); running=${running##*:}
  git -C "$SRC" diff --quiet "$running" "$S" -- server || stop "the sync server changed too, so this script is not enough"
  if test -s "$W/releases/$S/main.dart.js"; then echo "OK: ${S:0:7} is already built. Run live next."; return; fi
  test "$(df --output=avail -BG "$W" | tail -1 | tr -dc 0-9)" -ge 8 || stop "less than 8 GB free"

  local dump="$BACKUPS/pre-${S:0:7}-$(date +%Y%m%d-%H%M%S).dump"
  (umask 077; docker exec "$DB" pg_dump -U apexbooks -d apexbooks -Fc > "$dump") || stop "the database could not be saved"
  docker exec -i "$DB" pg_restore -l < "$dump" > /dev/null || stop "the saved database can't be read"
  echo "Database saved in $dump"

  local out="$W/releases/$S.building" log="$W/build-${S:0:7}.log"
  rm -rf "$out"; mkdir "$out"
  T=$(mktemp -d "$W/src-XXXX"); trap 'rm -rf "$T"' EXIT
  git -C "$SRC" archive "$S" | tar -x -C "$T"
  echo "Building ${S:0:7}. This takes 6 to 10 minutes, please wait."
  timeout 1500 docker run --rm --name apexbooks-claude-web-build \
    --cpus 2 --memory 4g --memory-swap 4g --pids-limit 1024 \
    -v "$T:/src:ro" -v "$W/cache:/cache" -v "$out:/out" -v "$W/build.sh:/build.sh:ro" \
    debian:bookworm-slim bash /build.sh < /dev/null > "$log" 2>&1 ||
    { tail -20 "$log"; stop "the build failed, the live site is unchanged"; }
  test -s "$out/index.html" -a -s "$out/main.dart.js" || stop "the build is not complete, the live site is unchanged"
  mv -T "$out" "$W/releases/$S"
  echo "OK: built ${S:0:7}. The live site has not changed yet."
}

live() {
  test -s "$W/releases/$S/main.dart.js" || stop "this version is not built yet, run build first"
  local old; old=$(readlink "$W/current")
  if test "$old" != "$W/releases/$S"; then
    echo "$old" > "$W/previous"
    switch_to "$W/releases/$S"
  fi
  showing || stop "$SITE is not showing the new version"
  curl -fsS "$SITE/api/health" > /dev/null || stop "the sync server does not answer"
  echo "OK: $SITE now has ${S:0:7}."
}

back() {
  test -s "$W/previous" || stop "there is no version to go back to"
  local old was now newer; old=$(cat "$W/previous")
  test -s "$old/main.dart.js" || stop "the version before is not there any more"
  format() { git -C "$SRC" show "$1:lib/data/backup.dart" | sed -n 's/^const booksFormat = \([0-9]*\);.*/\1/p'; }
  was=$(format "$(basename "$old")"); now=$(format "$S")
  test -n "$was" -a -n "$now" || stop "the books format is not known"
  newer=$(docker exec "$DB" psql -U apexbooks -d apexbooks -Atc "SELECT count(*) FROM companies WHERE format > $was") ||
    stop "the database did not answer"
  test "$newer" = 0 || stop "$newer companies were already saved in the new format, which the version before can't open"
  switch_to "$old"
  showing || stop "$SITE is not showing the version before"
  echo "OK: $SITE is back on $(basename "$old" | cut -c1-7)."
}

git -C "$SRC" fetch -q origin main
S=$(git -C "$SRC" rev-parse origin/main)
case "${1:-}" in
  build) build ;;
  live) live ;;
  back) back ;;
  *) stop "say build, live or back" ;;
esac
