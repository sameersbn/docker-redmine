#!/bin/bash
# Smoke-test docker-compose file(s) with throwaway volumes (no sudo required).
#
# For each compose file: layer the test overrides that swap the persistent bind
# mounts for throwaway named volumes (and mount the repo certs), build + `up -d`,
# check every container in the stack runs the same CPU architecture, wait for
# /up, log in as admin, verify the versions reported on /admin/info, then
# `down -v`.
#
# Overrides (in test/), merged by Compose on top of each compose file:
#   docker-compose.testvols.yml    - redmine data/logs volumes + certs (all files)
#   docker-compose.postgresvols.yml- postgresql data volume (postgres-backed files)
#   docker-compose.mariadbvols.yml - mariadb data volume
#   docker-compose.mysqlvols.yml   - mysql data volume
# sqlite3 keeps its db inside the redmine data volume, so needs no db override.
#
# Usage:
#   ./test/smoke-compose.sh [compose-file ...]
# With no arguments, tests the locally-runnable compose files (incl. ssl).
# Env overrides:
#   PORT           (default 10083)
#   ADMIN_PW       (default test1234)
#   SMOKE_NO_BUILD (default unset) - if set, reuse the already-built
#                  sameersbn/redmine:<version> image instead of `up --build`
#                  (CI builds+loads it once, then runs this to test that exact image).
#   SMOKE_OVERRIDE (default unset) - extra compose override file layered last,
#                  e.g. to point the redmine service at an image built for
#                  another platform.
#
# To smoke-test another architecture under QEMU, set DOCKER_DEFAULT_PLATFORM
# (e.g. linux/arm64) so the redmine image and the sidecars all resolve to it.
#
# docker-compose-aws.yml is skipped by default (needs an external AWS RDS).
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO" || exit 1

# shellcheck source=test/redmine_curl.sh
source "$REPO/test/redmine_curl.sh"

PORT="${PORT:-10083}"
BASE="http://localhost:${PORT}"
ADMIN_PW="${ADMIN_PW:-test1234}"
TESTVOLS="test/docker-compose.testvols.yml"
# Build the image per-stack unless SMOKE_NO_BUILD is set (then reuse a pre-built one).
BUILD_FLAG="--build"; [ -n "${SMOKE_NO_BUILD:-}" ] && BUILD_FLAG=""

# Expected Redmine version comes from the Dockerfile (source of truth), e.g. 7.0.0
EXPECT_REDMINE="$(grep -E '^\s*ENV REDMINE_VERSION=' Dockerfile | head -1 | sed -E 's/.*REDMINE_VERSION=([0-9.]+).*/\1/')"

# certs are mounted into the container by the testvols override; make sure they exist
if [ ! -f certs/redmine.crt ] || [ ! -f certs/redmine.key ]; then
  echo "certs missing -> make generate-certs"; make generate-certs >/dev/null 2>&1 || true
fi

FILES=("$@")
if [ ${#FILES[@]} -eq 0 ]; then
  FILES=(docker-compose.yml docker-compose-mariadb.yml docker-compose-mysql.yml \
         docker-compose-memcached.yml docker-compose-sqlite3.yml docker-compose-ssl.yml)
fi

results=()

# Echo the db-specific volume override (-f ...) for a given compose file, if any.
db_override() {
  case "$1" in
    *mariadb*) echo "-f test/docker-compose.mariadbvols.yml" ;;
    *mysql*)   echo "-f test/docker-compose.mysqlvols.yml" ;;
    *sqlite*)  echo "" ;;                                   # db lives in the redmine data volume
    *)         echo "-f test/docker-compose.postgresvols.yml" ;;  # postgres: default, memcached, ssl
  esac
}

smoke_one() {
  local f="$1"
  [ -f "$f" ] || { echo ">>> $f : MISSING, skipping"; results+=("$f|SKIP|file not found"); return; }
  local proj; proj="smoke-$(echo "$f" | tr './' '__')"
  local DC
  # shellcheck disable=SC2086  # db_override output is intentionally word-split into -f flags
  DC="docker compose -p $proj -f $f -f $TESTVOLS $(db_override "$f")${SMOKE_OVERRIDE:+ -f $SMOKE_OVERRIDE}"

  # HTTPS compose files publish :443 - hit /up over https on that mapped host port
  local url="$BASE" curlk=""
  if grep -qE '"[0-9]+:443"' "$f"; then
    local hp; hp=$(grep -oE '"[0-9]+:443"' "$f" | head -1 | sed -E 's/"([0-9]+):443"/\1/')
    url="https://localhost:${hp}"; curlk="-k"
  fi

  echo "=================================================================="
  echo ">>> $f  (project $proj, base $url)"
  $DC down -v --remove-orphans >/dev/null 2>&1
  if ! $DC up -d $BUILD_FLAG >/tmp/smoke_up.log 2>&1; then
    echo "   UP FAILED"; tail -6 /tmp/smoke_up.log
    results+=("$f|FAIL|up failed")
    $DC down -v --remove-orphans >/dev/null 2>&1; return
  fi

  # Every container in the stack must run the same CPU architecture. A sidecar
  # image that lacks the platform the redmine image runs on would otherwise only
  # work under emulation (or not pull at all on a real host of that platform).
  local svc arch archs="" arch_ref=""
  for svc in $($DC ps --services 2>/dev/null); do
    arch=$($DC exec -T "$svc" uname -m 2>/dev/null | tr -d '\r')
    archs+="$svc=${arch:-unknown} "
    [ -z "$arch_ref" ] && arch_ref="${arch:-unknown}"
    if [ "${arch:-unknown}" != "$arch_ref" ] || [ -z "$arch" ]; then
      echo "   ARCH CHECK FAILED: $archs"
      results+=("$f|FAIL(arch)|$archs")
      $DC down -v --remove-orphans >/dev/null 2>&1; return
    fi
  done
  echo "   arch: $archs"

  local code=000 i
  for i in $(seq 1 80); do
    code=$(curl -s $curlk -o /dev/null -w "%{http_code}" "$url/up" 2>/dev/null || echo 000)
    [ "$code" = "200" ] && break
    sleep 3
  done
  if [ "$code" != "200" ]; then
    echo "   /up never returned 200 (last=$code)"; $DC logs redmine 2>/dev/null | tail -15
    results+=("$f|FAIL|/up=$code")
    $DC down -v --remove-orphans >/dev/null 2>&1; return
  fi
  echo "   /up 200 OK"

  # set a known admin password using the in-container helper script
  $DC exec -T redmine redmine-admin-password "$ADMIN_PW" >/dev/null 2>&1

  local cookie; cookie="$(mktemp)"
  local login redmine_version rails_version errs
  # shellcheck disable=SC2086  # $curlk is intentionally word-split (empty or -k)
  login=$(redmine_login "$url" "$cookie" admin "$ADMIN_PW" $curlk)
  # shellcheck disable=SC2086
  redmine_get "$url" "$cookie" /admin/info $curlk > /tmp/smoke_info.html
  redmine_version=$(sed -e 's/<[^>]*>/ /g' /tmp/smoke_info.html | grep -i "redmine version" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[.a-z]*' | head -1)
  rails_version=$(sed -e 's/<[^>]*>/ /g' /tmp/smoke_info.html | grep -i "rails version"   | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  errs=$(grep -oE 'icon-error' /tmp/smoke_info.html | wc -l | tr -d ' ')

  # Propshaft static assets (/assets/<name>-<digest>.<ext>) must be served by
  # nginx with a long-lived immutable Cache-Control. Guards the asset-caching
  # location regex, which silently breaks for the default relative-url-root (a
  # missing header means the request fell through to puma instead).
  local asset cache="no-asset"
  asset=$(grep -oE '/assets/[^"?]+\.(css|js)' /tmp/smoke_info.html | head -1)
  if [ -n "$asset" ]; then
    # shellcheck disable=SC2086  # $curlk is intentionally word-split (empty or -k)
    if curl -s $curlk -o /dev/null -D - "$url$asset" 2>/dev/null | grep -qiE '^cache-control:.*immutable'; then
      cache="ok"
    else
      cache="FAIL"
    fi
  fi
  echo "   login=$login  Redmine=$redmine_version  Rails=$rails_version  icon-error=$errs (1 expected: async queue adapter)  cache-control=$cache"

  local verdict="PASS"
  [ "$login" = "302" ] || verdict="FAIL(login=$login)"
  case "$redmine_version" in "$EXPECT_REDMINE"|"$EXPECT_REDMINE".*) ;; *) verdict="FAIL(redmine=$redmine_version want=$EXPECT_REDMINE)";; esac
  [ "$cache" = "FAIL" ] && [ "$verdict" = "PASS" ] && verdict="FAIL(cache-control)"
  echo "   => $verdict"
  results+=("$f|$verdict|Redmine=$redmine_version Rails=$rails_version errs=$errs cache=$cache")

  $DC down -v --remove-orphans >/dev/null 2>&1
  rm -f "$cookie"
}

echo "Expected Redmine version (from Dockerfile): ${EXPECT_REDMINE:-<unknown>}"
for f in "${FILES[@]}"; do smoke_one "$f"; done

echo ""
echo "================= MATRIX SUMMARY ================="
printf "%-32s %-24s %s\n" "COMPOSE FILE" "VERDICT" "DETAIL"
fail=0
for r in "${results[@]}"; do
  IFS='|' read -r f v d <<< "$r"
  printf "%-32s %-24s %s\n" "$f" "$v" "$d"
  case "$v" in PASS) ;; SKIP) ;; *) fail=1;; esac
done
exit $fail
