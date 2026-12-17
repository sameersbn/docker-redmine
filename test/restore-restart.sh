#!/bin/bash
# Regression test: a container must start again after `app:backup:restore`.
#
# version_check moves the image's gems into the data volume
# (${DATA}/tmp/bundle) and replaces vendor/bundle with a symlink to them.
# app:backup:restore used to `rm -rf ${DATA}/tmp` (to force migrations on the
# next start). After that:
#   - restarting the SAME container found vendor/bundle as a dangling symlink,
#     `cp -a` copied the symlink itself, and tmp/bundle became a symlink to
#     itself -> "Errno::ELOOP ... vendor/bundle/ruby/x/specifications".
#   - that state was persisted in the volume, so recreating the container failed
#     too.
#
#   1. clean boot
#   2. create a backup, stop, restore it in a throwaway container (what
#      `docker compose run --rm redmine app:backup:restore` does)
#   3. start the same container again               -> /up must return 200
#   4. restore again, then recreate the container   -> /up must return 200
#   5. corrupt the volume as the old bug did (tmp/bundle -> itself, same for
#      Gemfile.lock) and
#      recreate the container                        -> must recover
#   6. plain stop/start still works
#
# The probe uses `docker exec curl`; no host port is published.
#
# Usage:  ./test/restore-restart.sh
# Env overrides:
#   IMAGE  (default sameersbn/redmine:<VERSION from repo VERSION file>)
#   FUNCS  (optional path to an assets/runtime/functions file to bind-mount
#           over the image's copy, to try entrypoint changes without a rebuild)
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO" || exit 1

IMAGE="${IMAGE:-sameersbn/redmine:$(cat VERSION)}"
FUNCS="${FUNCS:-}"
CONTAINER="restore-restart"
VOL="restore-restart-data"
fails=0

cleanup() {
  docker rm -f "$CONTAINER" >/dev/null 2>&1
  docker volume rm -f "$VOL" >/dev/null 2>&1
}
trap cleanup EXIT

die() { echo "FATAL: $1"; docker logs "$CONTAINER" 2>&1 | tail -30; exit 2; }
check() {
  if eval "$2"; then echo "   ok:   $1"; else echo "   FAIL: $1"; fails=$((fails+1)); fi
}

mount=()
[ -n "$FUNCS" ] && mount=(-v "$(readlink -f "$FUNCS"):/etc/docker-redmine/runtime/functions:ro")
ENVS=(-e DB_ADAPTER=sqlite3 -e DB_NAME=db.sqlite3 -e REDMINE_HTTPS=false
      -e REDMINE_RELATIVE_URL_ROOT= -e SMTP_ENABLED=false -e IMAP_ENABLED=false)

vol_sh() { docker run --rm -v "${VOL}:/data" busybox sh -c "$1"; }

# true if /up answers 200 within ~6 minutes; false if the container exits first
up() {
  local i
  for i in $(seq 1 120); do
    [ "$(docker exec "$CONTAINER" curl -s -o /dev/null -m 5 -w '%{http_code}' http://localhost/up 2>/dev/null)" = 200 ] && return 0
    docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true || return 1
    sleep 3
  done
  return 1
}

# fresh container filesystem against the persistent volume
recreate_container() {
  docker rm -f "$CONTAINER" >/dev/null 2>&1
  docker run -d --name "$CONTAINER" "${ENVS[@]}" \
    -v "${VOL}:/home/redmine/data" "${mount[@]}" "$IMAGE" >/dev/null || die "docker run failed"
}

# like `docker compose run --rm redmine app:backup:restore BACKUP=<newest>`
restore() {
  local f
  f=$(vol_sh 'ls /data/backups | grep _redmine_backup.tar | sort | tail -1')
  [ -n "$f" ] || die "no backup found"
  docker run --rm "${ENVS[@]}" -v "${VOL}:/home/redmine/data" "${mount[@]}" "$IMAGE" \
    app:backup:restore "BACKUP=$f" >/dev/null 2>&1 || die "restore failed"
}

echo ">>> restore-restart regression test (image ${IMAGE}${FUNCS:+, functions ${FUNCS}})"
cleanup
docker volume create "$VOL" >/dev/null || die "could not create volume"

echo "== Step 1: clean boot =="
recreate_container
up || die "initial boot failed"
check "/up is 200" true

echo "== Step 2: backup, stop, restore in a throwaway container =="
docker exec "$CONTAINER" redmine-backup-create >/dev/null 2>&1 || die "backup failed"
docker stop "$CONTAINER" >/dev/null
restore

echo "== Step 3: start the same container again =="
docker start "$CONTAINER" >/dev/null
check "/up is 200 after restore + restart" 'up'
check "tmp/bundle is a real directory" 'vol_sh "[ -d /data/tmp/bundle ] && [ ! -L /data/tmp/bundle ]"'

echo "== Step 4: restore again, recreate the container =="
docker stop "$CONTAINER" >/dev/null
restore
recreate_container
check "/up is 200 after restore + recreate" 'up'

echo "== Step 5: volume already broken (tmp/bundle, tmp/Gemfile.lock -> themselves), recreate =="
docker stop "$CONTAINER" >/dev/null
vol_sh 'rm -rf /data/tmp/bundle /data/tmp/Gemfile.lock
  ln -s /home/redmine/data/tmp/bundle /data/tmp/bundle
  ln -s /home/redmine/data/tmp/Gemfile.lock /data/tmp/Gemfile.lock'
recreate_container
check "/up is 200, broken volume recovered" 'up'
check "tmp/bundle is a real directory" 'vol_sh "[ -d /data/tmp/bundle ] && [ ! -L /data/tmp/bundle ]"'

echo "== Step 6: plain stop/start =="
docker stop "$CONTAINER" >/dev/null
docker start "$CONTAINER" >/dev/null
check "/up is 200 after plain restart" 'up'

if [ "$fails" -eq 0 ]; then
  echo "PASS: restore-restart"
  exit 0
fi
echo "FAIL: ${fails} check(s) failed"
exit 1
