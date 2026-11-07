#!/bin/bash
set -euo pipefail

IMAGE=${1:?image is required}
EXPECTED_FLAVOR=${2:?flavor is required}
EXPECTED_VERSION=${3:?version is required}
EXPECTED_RUBY=${4:?expected Ruby version is required}
RUN_KEY=${GITHUB_RUN_ID:-local}-$$
CONTAINER="redmine-ci-${EXPECTED_FLAVOR}-${RUN_KEY}"
VOLUME="redmine-ci-${EXPECTED_FLAVOR}-${RUN_KEY}"

cleanup() {
  docker rm -f "${CONTAINER}" >/dev/null 2>&1 || true
  docker volume rm "${VOLUME}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker volume create "${VOLUME}" >/dev/null
docker run -d --name "${CONTAINER}" \
  -e DB_ADAPTER=sqlite3 \
  -e DB_NAME=db.sqlite3 \
  -e REDMINE_SECRET_TOKEN=ci-smoke-test-secret \
  -v "${VOLUME}:/home/redmine/data" \
  "${IMAGE}" >/dev/null

ready=false
for _ in $(seq 1 90); do
  if docker exec "${CONTAINER}" curl -fsS http://127.0.0.1/up >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 2
done

if [[ ${ready} != true ]]; then
  docker logs "${CONTAINER}" >&2
  exit 1
fi

test "$(docker exec "${CONTAINER}" printenv REDMINE_FLAVOR)" = "${EXPECTED_FLAVOR}"
test "$(docker exec "${CONTAINER}" printenv REDMINE_VERSION)" = "${EXPECTED_VERSION}"
test "$(docker exec "${CONTAINER}" ruby -e 'print RUBY_VERSION')" = "${EXPECTED_RUBY}"
docker exec "${CONTAINER}" test -f /home/redmine/data/tmp/assets/.manifest.json

asset=$(docker exec "${CONTAINER}" bash -lc \
  'curl -fsS http://127.0.0.1/ | sed -n '\''s/.*href="\([^"]*\/assets\/[^"]*\.css\)".*/\1/p'\'' | head -1')
test -n "${asset}"
docker exec "${CONTAINER}" curl -fsSI "http://127.0.0.1${asset}" \
  | grep -Eiq '^Cache-Control: public, max-age=31536000, immutable'

echo "CI smoke test passed: ${EXPECTED_FLAVOR} ${EXPECTED_VERSION}"
