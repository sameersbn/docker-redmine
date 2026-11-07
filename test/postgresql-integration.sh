#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export IMAGE=${1:?image is required}
export REDMINE_FLAVOR=${2:?flavor is required}
export REDMINE_VERSION=${3:?version is required}
export RUBY_IMAGE=unused IMAGE_REVISION=4 TZ=Asia/Tokyo APP_PORT=80
export DATA_DIR=/unused LOG_DIR=/unused POSTGRES_DATA_DIR=/unused
export DB_HOST=postgresql DB_PORT=5432 DB_USER=redmine DB_PASS=integration-password DB_NAME=redmine_test
export POSTGRES_SUPERUSER_PASSWORD=integration-superuser-password
PROJECT="plan00007-${REDMINE_FLAVOR}-$$"
compose=(docker compose -p "${PROJECT}" -f "${ROOT_DIR}/docker-compose.yml" \
  -f "${ROOT_DIR}/test/docker-compose.postgresql.yml")
cleanup() {
  local result=$?
  if (( result != 0 )); then "${compose[@]}" logs --tail 100 >&2 || true; fi
  "${compose[@]}" down --volumes --remove-orphans >/dev/null 2>&1 || true
}
trap cleanup EXIT

WITH_PLUGINS=0
if [[ -n ${PLUGIN_ROOT:-} ]]; then
  CHECKLISTS_SOURCE=redmine-checklists-light/redmine_checklists-4.1.1
  for source in "${CHECKLISTS_SOURCE}" redmine_logs redmine_theme_changer redmine-view-customize; do
    test -f "${PLUGIN_ROOT}/${source}/init.rb"
  done
  # Copy local sources into this project's data volume; source checkouts remain
  # read-only and are never included in the application image or registry.
  # shellcheck disable=SC2016
  tar --exclude-vcs \
    --transform "s,^${CHECKLISTS_SOURCE},redmine_checklists," \
    --transform 's,^redmine-view-customize,view_customize,' \
    -C "${PLUGIN_ROOT}" -cf - "${CHECKLISTS_SOURCE}" \
      redmine_logs redmine_theme_changer redmine-view-customize \
    | "${compose[@]}" run --rm --no-deps -T --entrypoint bash redmine -c \
      'mkdir -p "$REDMINE_DATA_DIR/plugins"; tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
  WITH_PLUGINS=1
fi

"${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 360 postgresql redmine restoredb
"${compose[@]}" exec -T postgresql postgres --version | grep -F '18.4'
for client in psql pg_dump pg_restore; do
  "${compose[@]}" exec -T redmine "${client}" --version | grep -E 'PostgreSQL\) 18\.'
done
pg_query() {
  "${compose[@]}" exec -T -e PGPASSWORD="${DB_PASS}" "$1" \
    psql -X --set ON_ERROR_STOP=1 -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -Atc "$2"
}
data_directory=$("${compose[@]}" exec -T -e PGPASSWORD="${POSTGRES_SUPERUSER_PASSWORD}" \
  postgresql psql -X -h 127.0.0.1 -U postgres -d postgres -Atc 'SHOW data_directory')
test "${data_directory}" = /var/lib/postgresql/data/pgdata
test "$(pg_query postgresql 'SELECT rolsuper OR rolcreatedb OR rolcreaterole FROM pg_roles WHERE rolname = current_user')" = f

# Seed a record that must survive restart/recreate and the runtime's backup.
pg_query postgresql "CREATE TABLE plan00007_probe (id integer PRIMARY KEY, value text); INSERT INTO plan00007_probe VALUES (1, '日本語 PostgreSQL 18.4');" >/dev/null
"${compose[@]}" exec -T redmine curl -fsS http://localhost/up >/dev/null
"${compose[@]}" exec -T -e FIXTURE_ACTION=seed -e WITH_PLUGINS="${WITH_PLUGINS}" redmine \
  sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/postgresql-fixture.rb"
"${compose[@]}" restart postgresql >/dev/null
"${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 120 postgresql >/dev/null
test "$(pg_query postgresql 'SELECT value FROM plan00007_probe')" = '日本語 PostgreSQL 18.4'
"${compose[@]}" up -d --force-recreate --no-build --pull never --wait --wait-timeout 240 postgresql redmine >/dev/null
test "$(pg_query postgresql 'SELECT value FROM plan00007_probe')" = '日本語 PostgreSQL 18.4'

# Call the actual runtime dump and restore functions, including gzip and config
# parsing. The target is the empty database on restoredb, never the source DB.
# shellcheck disable=SC2016
"${compose[@]}" exec -T redmine bash -lc \
  'source "$REDMINE_RUNTIME_ASSETS_DIR/functions"; backup_dump_database'
# shellcheck disable=SC2016
"${compose[@]}" exec -T redmine bash -lc \
  'source "$REDMINE_RUNTIME_ASSETS_DIR/functions"; sed -i "s/host: postgresql/host: restoredb/" "$REDMINE_DATABASE_CONFIG"; backup_restore_database'
source_tables=$(pg_query postgresql "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename")
restored_tables=$(pg_query restoredb "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename")
test "${source_tables}" = "${restored_tables}"
tables=(schema_migrations users projects issues plan00007_probe)
if [[ ${WITH_PLUGINS} == 1 ]]; then tables+=(checklists theme_changer_user_settings view_customizes); fi
for table in "${tables[@]}"; do
  test "$(pg_query postgresql "SELECT count(*) FROM ${table}")" = "$(pg_query restoredb "SELECT count(*) FROM ${table}")"
done
test "$(pg_query restoredb 'SELECT value FROM plan00007_probe')" = '日本語 PostgreSQL 18.4'
test "$(pg_query restoredb "SELECT count(*) FROM pg_tables WHERE schemaname = 'public' AND tableowner <> current_user")" = 0
# Recreate the app against the restored DB, reusing its attachments volume.
export DB_HOST=restoredb
"${compose[@]}" up -d --force-recreate --no-build --pull never --wait --wait-timeout 240 redmine >/dev/null
"${compose[@]}" exec -T redmine curl -fsS http://localhost/up >/dev/null
"${compose[@]}" exec -T -e FIXTURE_ACTION=verify -e WITH_PLUGINS="${WITH_PLUGINS}" redmine \
  sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/postgresql-fixture.rb"
echo "PASS: ${REDMINE_FLAVOR} ${REDMINE_VERSION}, PostgreSQL 18.4 initialization, persistence, runtime dump/restore"
