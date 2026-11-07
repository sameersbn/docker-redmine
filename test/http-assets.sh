#!/usr/bin/env bash
set -euo pipefail

IMAGE=${1:?image required}
RUN_KEY="redmine-assets-$$"
VOLUME=
CONTAINER=
cleanup_case() {
  if [[ -n ${CONTAINER} ]]; then docker rm -f "${CONTAINER}" >/dev/null 2>&1 || true; fi
  if [[ -n ${VOLUME} ]]; then docker volume rm "${VOLUME}" >/dev/null 2>&1 || true; fi
}
cleanup() {
  local result=$?
  if (( result != 0 )) && [[ -n ${CONTAINER} ]]; then docker logs "${CONTAINER}" >&2 || true; fi
  cleanup_case
}
trap cleanup EXIT

for protocol in http https; do
  for prefix in / /redmine; do
    CONTAINER="${RUN_KEY}-${protocol}-${prefix//\//root}"
    VOLUME=${CONTAINER}
    docker volume create "${VOLUME}" >/dev/null
    if [[ -n ${PLUGIN_ROOT:-} ]]; then
      # shellcheck disable=SC2016
      tar --exclude-vcs \
        --transform 's,^redmine-checklists-light/redmine_checklists-4.1.1,redmine_checklists,' \
        --transform 's,^redmine-view-customize,view_customize,' \
        -C "${PLUGIN_ROOT}" -cf - redmine-checklists-light/redmine_checklists-4.1.1 \
          redmine_logs redmine_theme_changer redmine-view-customize \
        | docker run --rm -i -v "${VOLUME}:/home/redmine/data" --entrypoint bash "${IMAGE}" -c \
          'mkdir -p "$REDMINE_DATA_DIR/plugins"; tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
    fi
    secure=false
    port=80
    if [[ ${protocol} == https ]]; then secure=true; port=443; fi
    # Certificates are temporary test inputs, held only in this test volume.
    # shellcheck disable=SC2016
    docker run -d --name "${CONTAINER}" -v "${VOLUME}:/home/redmine/data" \
      -e DB_ADAPTER=sqlite3 -e DB_NAME=db.sqlite3 -e REDMINE_SECRET_TOKEN=asset-test-secret \
      -e REDMINE_RELATIVE_URL_ROOT="${prefix}" -e REDMINE_HTTPS="${secure}" \
      --entrypoint bash "${IMAGE}" -c \
      'set -e; mkdir -p "$REDMINE_DATA_DIR/certs"; openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost -keyout "$REDMINE_DATA_DIR/certs/redmine.key" -out "$REDMINE_DATA_DIR/certs/redmine.crt" 2>/dev/null; exec /sbin/entrypoint.sh app:start' >/dev/null
    base="${protocol}://localhost:${port}${prefix%/}"
    ready=false
    for _ in $(seq 1 120); do
      if docker exec "${CONTAINER}" curl -kfsS "${base}/login" > /dev/null 2>&1; then ready=true; break; fi
      sleep 2
    done
    test "${ready}" = true
    docker exec "${CONTAINER}" nginx -t
    page=$(docker exec "${CONTAINER}" curl -kfsS "${base}/login")
    asset=$(sed -n 's/.*href="\([^"]*\/assets\/[^"?]*\.css\)".*/\1/p' <<< "${page}" | head -1)
    test -n "${asset}"
    [[ ${asset} == "${prefix%/}/assets/"* ]]
    headers=$(docker exec "${CONTAINER}" curl -kfsSI "${protocol}://localhost:${port}${asset}")
    grep -Eiq '^Cache-Control: public, max-age=31536000, immutable' <<< "${headers}"
    grep -Eiq '^X-Content-Type-Options: nosniff' <<< "${headers}"
    echo "PASS: ${IMAGE} ${protocol} ${prefix}, login, digest asset, immutable/nosniff"
    cleanup_case
    CONTAINER=''
    VOLUME=''
  done
done
