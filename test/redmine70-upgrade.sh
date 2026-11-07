#!/usr/bin/env bash
set -euo pipefail

# Three isolated projects: untouched old source, restored/upgraded copy, and
# recovery from the pre-upgrade backup. No host ports or production data paths.
ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OLD_IMAGE=${1:?Redmine 6.1.6 image required}
NEW_IMAGE=${2:?Redmine 7.0.3 image required}
MICA_IMAGE=${3:?RedMica 4.1.8 image required}
: "${PLUGIN_ROOT:?local plugin sources required}"
RUN_KEY="plan00010-$$"
ARTIFACTS=$(mktemp -d)
export IMAGE=${OLD_IMAGE} REDMINE_FLAVOR=redmine REDMINE_VERSION=6.1.6
export RUBY_IMAGE=unused IMAGE_REVISION=4 TZ=Asia/Tokyo APP_PORT=80
export DATA_DIR=/unused LOG_DIR=/unused POSTGRES_DATA_DIR=/unused
export DB_HOST=postgresql DB_PORT=5432 DB_USER=redmine DB_PASS=upgrade-test-password DB_NAME=redmine_test
export POSTGRES_SUPERUSER_PASSWORD=upgrade-test-superuser
compose() {
  local stage=$1
  shift
  docker compose -p "${RUN_KEY}-${stage}" -f "${ROOT_DIR}/docker-compose.yml" \
    -f "${ROOT_DIR}/test/docker-compose.postgresql.yml" "$@"
}
cleanup() {
  local result=$?
  for stage in source upgraded recovery; do
    if (( result != 0 )); then compose "${stage}" logs --tail 100 >&2 || true; fi
    compose "${stage}" down --volumes --remove-orphans >/dev/null 2>&1 || true
  done
  rm -rf "${ARTIFACTS}"
}
trap cleanup EXIT
query() {
  local stage=$1 sql=$2
  compose "${stage}" exec -T -e PGPASSWORD="${DB_PASS}" postgresql \
    psql -X -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -At --set ON_ERROR_STOP=1 -c "${sql}"
}
fixture() {
  compose "$1" exec -T -e FIXTURE_ACTION="$2" -e WITH_PLUGINS=1 redmine \
    sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/postgresql-fixture.rb"
}
snapshot() {
  query "$1" "SELECT version FROM schema_migrations ORDER BY version" > "${ARTIFACTS}/$2.migrations"
  query "$1" "SELECT id, subject, project_id, author_id FROM issues ORDER BY id" > "${ARTIFACTS}/$2.issues"
  query "$1" "SELECT id, digest, disk_filename, filesize FROM attachments ORDER BY id" > "${ARTIFACTS}/$2.attachments"
  query "$1" "SELECT id, text FROM wiki_contents ORDER BY id" > "${ARTIFACTS}/$2.wiki"
  query "$1" "SELECT user_id, project_id FROM members ORDER BY id" > "${ARTIFACTS}/$2.members"
}
compare_data() {
  for part in issues attachments wiki members; do
    cmp "${ARTIFACTS}/source.${part}" "${ARTIFACTS}/$1.${part}"
  done
}
backup() {
  local stage=$1 output=$2
  compose "${stage}" stop redmine >/dev/null
  compose "${stage}" run --rm --no-deps -T redmine app:backup:create
  # Only this project's freshly created numeric archive matches the pattern.
  # shellcheck disable=SC2016
  compose "${stage}" run --rm --no-deps -T --entrypoint bash redmine -c \
    'cat "$REDMINE_DATA_DIR"/backups/[0-9]*_redmine_backup.tar' > "${ARTIFACTS}/${output}"
  tar -tf "${ARTIFACTS}/${output}" | grep -Fx 'backup_information.yml'
  tar -xOf "${ARTIFACTS}/${output}" backup_information.yml
}
stage_archive() {
  # shellcheck disable=SC2016
  compose "$1" run --rm --no-deps -T --entrypoint bash redmine -c \
    'mkdir -p "$REDMINE_DATA_DIR/backups"; cat > "$REDMINE_DATA_DIR/backups/input_redmine_backup.tar"' \
    < "${ARTIFACTS}/$2"
}
restore() {
  compose "$1" run --rm --no-deps -T redmine app:backup:restore BACKUP=input_redmine_backup.tar
}
start_app() {
  compose "$1" up -d --no-build --pull never --wait --wait-timeout 360 redmine
}

# Seed the old application, including the same approved plugin sources used by
# the PostgreSQL integration suite. Original checkouts are read-only inputs.
# shellcheck disable=SC2016
tar --exclude-vcs \
  --transform 's,^redmine-checklists-light/redmine_checklists-4.1.1,redmine_checklists,' \
  --transform 's,^redmine-view-customize,view_customize,' \
  -C "${PLUGIN_ROOT}" -cf - redmine-checklists-light/redmine_checklists-4.1.1 \
    redmine_logs redmine_theme_changer redmine-view-customize \
  | compose source run --rm --no-deps -T --entrypoint bash redmine -c \
    'mkdir -p "$REDMINE_DATA_DIR/plugins"; tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
start_app source
fixture source seed
snapshot source source
# A dotfile and a custom theme check the directory components of the archive.
# shellcheck disable=SC2016
compose source exec -T redmine bash -c \
  'echo backup-dotfile > "$REDMINE_DATA_DIR/dotfiles/.upgrade-marker"; mkdir -p "$REDMINE_DATA_DIR/themes/upgrade-test/stylesheets"; echo "/* upgrade-theme */" > "$REDMINE_DATA_DIR/themes/upgrade-test/stylesheets/application.css"; chown -R redmine:redmine "$REDMINE_DATA_DIR/dotfiles" "$REDMINE_DATA_DIR/themes"'
backup source before.tar
tar -xOf "${ARTIFACTS}/before.tar" backup_information.yml | grep -Fx '  redmine_version: 6.1.6'

# Restore the old archive using the new image's real restore entrypoint, then
# let its normal startup perform migrations and refresh persisted gems/assets.
export IMAGE=${NEW_IMAGE} REDMINE_VERSION=7.0.3
compose upgraded up -d --wait postgresql
stage_archive upgraded before.tar
restore upgraded
start_app upgraded
fixture upgraded verify
snapshot upgraded upgraded
compare_data upgraded
test "$(query upgraded 'SELECT count(*) FROM schema_migrations')" -gt "$(query source 'SELECT count(*) FROM schema_migrations')"
test -z "$(comm -23 "${ARTIFACTS}/source.migrations" "${ARTIFACTS}/upgraded.migrations")"
# shellcheck disable=SC2016
compose upgraded exec -T redmine bash -c \
  'test "$(cat "$REDMINE_DATA_DIR/tmp/VERSION")" = 7.0.3; grep -Fx application_version=7.0.3 "$REDMINE_DATA_DIR/tmp/BUILD_IDENTITY"; test -f "$REDMINE_DATA_DIR/tmp/assets/.manifest.json"; grep -Fx backup-dotfile "$REDMINE_DATA_DIR/dotfiles/.upgrade-marker"; grep -F upgrade-theme "$REDMINE_DATA_DIR/themes/upgrade-test/stylesheets/application.css"'
compose upgraded restart redmine >/dev/null
start_app upgraded
fixture upgraded verify
backup upgraded after.tar
tar -xOf "${ARTIFACTS}/after.tar" backup_information.yml | grep -Fx '  redmine_version: 7.0.3'

# The old image must reject both the upgraded persisted volume and the new
# archive, before it can migrate or import any data.
export IMAGE=${OLD_IMAGE} REDMINE_VERSION=6.1.6
if compose upgraded run --rm --no-deps -T redmine app:init > "${ARTIFACTS}/downgrade.log" 2>&1; then
  echo 'ERROR: old image accepted upgraded data' >&2
  exit 1
fi
grep -F 'Cannot downgrade from redmine 7.0.3' "${ARTIFACTS}/downgrade.log"
snapshot upgraded guard
cmp "${ARTIFACTS}/upgraded.migrations" "${ARTIFACTS}/guard.migrations"
compare_data guard
export IMAGE=${MICA_IMAGE} REDMINE_FLAVOR=redmica REDMINE_VERSION=4.1.8
if compose upgraded run --rm --no-deps -T redmine app:init > "${ARTIFACTS}/flavor-rejected.log" 2>&1; then
  echo 'ERROR: RedMica accepted Redmine 7 data' >&2
  exit 1
fi
grep -F 'Cannot change from redmine 7.0.3 to redmica 4.1.8' "${ARTIFACTS}/flavor-rejected.log"
snapshot upgraded flavor-guard
cmp "${ARTIFACTS}/upgraded.migrations" "${ARTIFACTS}/flavor-guard.migrations"
compare_data flavor-guard
export IMAGE=${OLD_IMAGE} REDMINE_FLAVOR=redmine REDMINE_VERSION=6.1.6
compose recovery up -d --wait postgresql
stage_archive recovery after.tar
if restore recovery > "${ARTIFACTS}/restore-rejected.log" 2>&1; then
  echo 'ERROR: old image accepted new backup' >&2
  exit 1
fi
grep -F 'Cannot restore backup for redmine 7.0.3' "${ARTIFACTS}/restore-rejected.log"
test "$(query recovery "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")" = 0
export IMAGE=${MICA_IMAGE} REDMINE_FLAVOR=redmica REDMINE_VERSION=4.1.8
if restore recovery > "${ARTIFACTS}/flavor-restore-rejected.log" 2>&1; then
  echo 'ERROR: RedMica accepted Redmine 7 backup' >&2
  exit 1
fi
grep -F 'Cannot change from redmine 7.0.3 to redmica 4.1.8' "${ARTIFACTS}/flavor-restore-rejected.log"
test "$(query recovery "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")" = 0

# Recover to a fresh DB/data volume with the old archive and old image.
export IMAGE=${OLD_IMAGE} REDMINE_FLAVOR=redmine REDMINE_VERSION=6.1.6
stage_archive recovery before.tar
restore recovery
start_app recovery
fixture recovery verify
snapshot recovery recovered
compare_data recovered
cmp "${ARTIFACTS}/source.migrations" "${ARTIFACTS}/recovered.migrations"
# shellcheck disable=SC2016
compose recovery exec -T redmine bash -c \
  'grep -Fx backup-dotfile "$REDMINE_DATA_DIR/dotfiles/.upgrade-marker"; grep -F upgrade-theme "$REDMINE_DATA_DIR/themes/upgrade-test/stylesheets/application.css"'
echo 'PASS: Redmine 6.1.6 -> 7.0.3, full backup entrypoints, downgrade rejection, and pre-upgrade recovery with four plugins'
